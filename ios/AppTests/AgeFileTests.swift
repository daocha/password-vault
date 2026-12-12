import Foundation
import XCTest
@testable import PassVault

final class AgeFileTests: XCTestCase {
    private var temporary: URL!
    private var fixtures: URL { Bundle(for: Self.self).bundleURL.appendingPathComponent("age-before-go", isDirectory: true) }
    private func identities() throws -> String {
        try String(contentsOf: fixtures.appendingPathComponent("keys.txt"), encoding: .utf8)
    }

    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temporary)
    }

    func testOpensFilesFromOlderAndroidBuild() throws {
        let keys = try identities()
        for (file, size) in [("classic-0", 0), ("classic-1000", 1000), ("pq-65536", 65536), ("pq-65537", 65537)] {
            let encrypted = fixtures.appendingPathComponent(file).appendingPathExtension("age")
            let opened = try AgeFiles.process(encrypted, operation: .decrypt(identities: keys), cancellation: AgeFileCancellation())
            let expected = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 * 31 + 7) })
            XCTAssertEqual(try Data(contentsOf: opened.url), expected)
            XCTAssertEqual(opened.url.lastPathComponent, file)
        }
    }

    func testRoundTripThroughGoArchiveAndRejectsWrongKey() throws {
        let plaintext = temporary.appendingPathComponent("example.txt")
        let expected = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0) })
        try expected.write(to: plaintext)
        let identity = try AgeFiles.generate()
        let recipient = try AgeFiles.recipient(identity)
        XCTAssertTrue(recipient.hasPrefix("age1pq1"))
        let sealed = try AgeFiles.process(plaintext, operation: .encrypt(recipient: recipient), cancellation: AgeFileCancellation())
        XCTAssertEqual(sealed.url.lastPathComponent, "example.txt.age")
        XCTAssertThrowsError(try AgeFiles.process(sealed.url, operation: .decrypt(identities: identities()), cancellation: AgeFileCancellation())) {
            XCTAssertEqual($0 as? AgeFileError, .noMatch)
        }
        let opened = try AgeFiles.process(sealed.url, operation: .decrypt(identities: identity), cancellation: AgeFileCancellation())
        XCTAssertEqual(try Data(contentsOf: opened.url), expected)
        XCTAssertEqual(try Data(contentsOf: plaintext), expected)
        // Only an encrypted copy offers to delete its original, as on Android.
        XCTAssertEqual(sealed.source, plaintext)
        XCTAssertNil(opened.source)
    }

    func testDeletingTheOriginalRemovesOnlyThatFile() throws {
        let original = temporary.appendingPathComponent("report.pdf"), other = temporary.appendingPathComponent("other.pdf")
        try Data("secret".utf8).write(to: original)
        try Data("keep".utf8).write(to: other)
        XCTAssertTrue(AgeFiles.deleteOriginal(original))
        XCTAssertFalse(FileManager.default.fileExists(atPath: original.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
        XCTAssertFalse(AgeFiles.deleteOriginal(original), "a file that is already gone reports that it was not deleted")
    }

    func testArmorAndDamagedFileLeaveNoPartialPlaintext() throws {
        let input = try Data(contentsOf: fixtures.appendingPathComponent("pq-65537.age"))
        let armor = "-----BEGIN AGE ENCRYPTED FILE-----\n"
            + input.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
            + "\n-----END AGE ENCRYPTED FILE-----\n"
        let armored = temporary.appendingPathComponent("armored.age")
        try Data(armor.utf8).write(to: armored)
        let keys = try identities()
        let opened = try AgeFiles.process(armored, operation: .decrypt(identities: keys), cancellation: AgeFileCancellation())
        XCTAssertEqual(try Data(contentsOf: opened.url).count, 65_537)
        let stagingRoot = opened.directory.deletingLastPathComponent()
        let before = try FileManager.default.contentsOfDirectory(atPath: stagingRoot.path)

        let damaged = temporary.appendingPathComponent("damaged.age")
        try input.dropLast().write(to: damaged)
        XCTAssertThrowsError(try AgeFiles.process(damaged, operation: .decrypt(identities: keys), cancellation: AgeFileCancellation())) {
            XCTAssertEqual($0 as? AgeFileError, .damaged)
        }
        let cancelled = AgeFileCancellation()
        cancelled.cancel()
        XCTAssertThrowsError(try AgeFiles.process(armored, operation: .decrypt(identities: keys), cancellation: cancelled)) {
            XCTAssertEqual($0 as? AgeFileError, .cancelled)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stagingRoot.path), before)
    }

    /// Cancel must not wait for the file: a cloud file still downloading, or another app writing it, can hold a coordinated read
    /// for as long as the provider likes.
    func testCancelEndsAWaitForTheFile() throws {
        let file = temporary.appendingPathComponent("busy.txt")
        try Data("still being written".utf8).write(to: file)
        let writing = DispatchSemaphore(value: 0), stopWriting = DispatchSemaphore(value: 0), writerDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            var error: NSError?
            NSFileCoordinator().coordinate(writingItemAt: file, options: [], error: &error) { _ in
                writing.signal()
                stopWriting.wait()
            }
            writerDone.signal()
        }
        defer { stopWriting.signal(); _ = writerDone.wait(timeout: .now() + 10) }
        XCTAssertEqual(writing.wait(timeout: .now() + 10), .success)

        let recipient = try AgeFiles.recipient(AgeFiles.generate())
        let cancellation = AgeFileCancellation()
        let finished = DispatchSemaphore(value: 0)
        let outcome = Outcome()
        DispatchQueue.global().async {
            outcome.result = Result { try AgeFiles.process(file, operation: .encrypt(recipient: recipient), cancellation: cancellation) }
            finished.signal()
        }
        XCTAssertEqual(finished.wait(timeout: .now() + 0.5), .timedOut, "the read waits for the writer")
        cancellation.cancel()
        XCTAssertEqual(finished.wait(timeout: .now() + 5), .success, "cancel ends the wait while the writer still holds the file")
        XCTAssertThrowsError(try XCTUnwrap(outcome.result).get()) { XCTAssertEqual($0 as? AgeFileError, .cancelled) }
    }

    private final class Outcome: @unchecked Sendable { var result: Result<StagedAgeFile, Error>? }

    func testSuggestedNameCannotBecomeDirectoryComponent() {
        XCTAssertEqual(AgeFiles.suggestedName("...age", decrypting: true), "...age.decrypted")
        XCTAssertEqual(AgeFiles.suggestedName("file", decrypting: true), "file.decrypted")
        XCTAssertEqual(AgeFiles.suggestedName("report.AGE", decrypting: true), "report")
    }
}
