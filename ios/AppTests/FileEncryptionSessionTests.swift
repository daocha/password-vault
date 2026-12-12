import Foundation
import XCTest
@testable import PassVault

/// The File encryption screen's job. Cancel frees the screen at once, even while the worker is still waiting for its file, and
/// nothing that worker makes is offered afterwards. A running job keeps the screen on, as Android does, because auto-lock would
/// lock the vault and cancel it.
@MainActor
final class FileEncryptionSessionTests: XCTestCase {
    /// The first job waits until the test releases it; later jobs finish at once. Each returns its own staged file.
    private final class Worker: @unchecked Sendable {
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var calls = 0
        private var staged: [StagedAgeFile] = []
        /// A copy taken under the lock: the workers add to the list on other threads.
        var made: [StagedAgeFile] { lock.withLock { staged } }
        func run() throws -> StagedAgeFile {
            let call = lock.withLock { calls += 1; return calls }
            if call == 1 { started.signal(); release.wait() }
            let staged = try StagedAgeFile(name: "job-\(call).age", decrypting: false)
            lock.withLock { self.staged.append(staged) }
            return staged
        }
    }

    private let source = URL(fileURLWithPath: "/dev/null")
    private let encrypt = AgeFiles.Operation.encrypt(recipient: "unused by the stand-in worker")

    private func waitUntil(_ condition: () -> Bool, _ what: String) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition() {
            if Date() > deadline { return XCTFail("timed out: \(what)") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func testCancelFreesTheScreenAtOnceAndDropsWhatTheOldWorkerMakesLater() async throws {
        let worker = Worker()
        var awake: [Bool] = []
        var failures: [Error] = []
        let session = FileEncryptionSession(process: { _, _, _ in try worker.run() }, keepAwake: { awake.append($0) })
        let first = UUID()
        session.start(source, operation: encrypt, owner: first) { failures.append($0) }
        XCTAssertEqual(session.progress, false)
        XCTAssertEqual(awake, [true], "the screen stays on while the job runs")
        // The job starts from the main actor, so wait for it without blocking that.
        try await waitUntil({ worker.started.wait(timeout: .now()) == .success }, "the worker starting")

        // The worker is stuck, as on a cloud file that is not downloaded.
        session.cancel(owner: first)
        XCTAssertNil(session.progress, "the form is usable again at once")
        XCTAssertEqual(awake, [true, false], "auto-lock works again")
        XCTAssertFalse(session.belongs(to: first))

        let second = UUID()
        session.start(source, operation: encrypt, owner: second) { failures.append($0) }
        try await waitUntil({ session.output != nil }, "the second job's output")
        XCTAssertTrue(session.belongs(to: second))
        XCTAssertEqual(awake, [true, false, true, false])
        let kept = try XCTUnwrap(session.output)

        worker.release.signal()
        try await waitUntil({ worker.made.count == 2 }, "the first worker finishing")
        let late = try XCTUnwrap(worker.made.first { $0.id != kept.id })
        try await waitUntil({ !FileManager.default.fileExists(atPath: late.directory.path) }, "the late output being deleted")
        XCTAssertEqual(session.output?.id, kept.id, "the cancelled job never replaces the current output")
        XCTAssertTrue(failures.isEmpty, "a cancelled job reports nothing: \(failures)")
        XCTAssertEqual(awake, [true, false, true, false], "the late worker does not touch the screen setting")

        session.discardOutput(owner: second)
        XCTAssertNil(session.output)
        XCTAssertFalse(FileManager.default.fileExists(atPath: kept.directory.path))
    }

    func testFailureReleasesTheScreenAndIsReported() async throws {
        var awake: [Bool] = []
        var failures: [Error] = []
        let session = FileEncryptionSession(process: { _, _, _ in throw AgeFileError.damaged }, keepAwake: { awake.append($0) })
        let owner = UUID()
        session.start(source, operation: .decrypt(identities: "unused"), owner: owner) { failures.append($0) }
        XCTAssertEqual(session.progress, true)
        try await waitUntil({ session.progress == nil }, "the job ending")
        XCTAssertEqual(awake, [true, false])
        XCTAssertEqual(failures.map { $0 as? AgeFileError }, [.damaged])
        XCTAssertFalse(session.belongs(to: owner))
        XCTAssertNil(session.output)
    }

    func testABusySessionRefusesASecondJob() async throws {
        let worker = Worker()
        var failures: [Error] = []
        let session = FileEncryptionSession(process: { _, _, _ in try worker.run() })
        session.start(source, operation: encrypt, owner: UUID()) { failures.append($0) }
        session.start(source, operation: encrypt, owner: UUID()) { failures.append($0) }
        XCTAssertEqual(failures.map { $0 as? AgeFileError }, [.busy])
        session.cancel()
        worker.release.signal()
        try await waitUntil({ worker.made.count == 1 }, "the worker finishing")
        try await waitUntil({ !FileManager.default.fileExists(atPath: worker.made[0].directory.path) }, "its output being deleted")
        XCTAssertNil(session.output)
    }
}
