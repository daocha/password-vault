import Combine
import Darwin
import Foundation
import PassVaultAge

enum AgeFileError: Error, Equatable {
    case failed, notAge, noMatch, passphrase, damaged, cancelled, busy
}

/// The worker owns both descriptors. A cancel request may race with a provider
/// read, so only the worker closes them, and no further bytes are processed.
final class AgeFileCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var coordinator: NSFileCoordinator?
    var cancelled: Bool { lock.withLock { stopped } }
    /// Also ends a wait for the file: a cloud file still downloading, or another app writing it.
    func cancel() {
        let coordinator = lock.withLock { stopped = true; return self.coordinator }
        coordinator?.cancel()
    }
    func check() throws { if cancelled { throw AgeFileError.cancelled } }
    fileprivate func watch(_ coordinator: NSFileCoordinator) throws {
        try lock.withLock {
            guard !stopped else { throw AgeFileError.cancelled }
            self.coordinator = coordinator
        }
    }
}

/// One worker per vault model. A lock or dismissal immediately revokes its
/// ability to publish an output, even if a provider read is still in progress.
/// Cancelling also frees the screen at once: a worker still waiting for its
/// file finishes on its own and throws away what it made.
@MainActor final class FileEncryptionSession: ObservableObject {
    typealias Process = @Sendable (URL, AgeFiles.Operation, AgeFileCancellation) throws -> StagedAgeFile
    @Published private(set) var progress: Bool?
    @Published private(set) var output: StagedAgeFile?
    private var owner: UUID?
    private var cancellation: AgeFileCancellation?
    private let process: Process
    private let keepAwake: (Bool) -> Void

    /// `keepAwake` keeps the screen on while a job runs. Auto-lock would lock the vault, which cancels the job, as on Android.
    init(process: @escaping Process = { try AgeFiles.process($0, operation: $1, cancellation: $2) },
         keepAwake: @escaping (Bool) -> Void = { _ in }) {
        self.process = process
        self.keepAwake = keepAwake
    }

    func start(_ url: URL, operation: AgeFiles.Operation, owner: UUID, onFailure: @escaping (Error) -> Void) {
        guard cancellation == nil, output == nil else {
            onFailure(AgeFileError.busy)
            return
        }
        let ticket = AgeFileCancellation()
        self.owner = owner
        cancellation = ticket
        progress = operation.decrypting
        keepAwake(true)
        let process = process
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try process(url, operation, ticket) }
            }.value
            // Cancelled: the session has moved on, perhaps to another job.
            guard cancellation === ticket, !ticket.cancelled else {
                if case .success(let staged) = result { staged.discard() }
                return
            }
            finish()
            switch result {
            case .success(let staged): output = staged
            case .failure(let error):
                self.owner = nil
                onFailure(error)
            }
        }
    }

    func belongs(to owner: UUID) -> Bool { self.owner == owner }

    func cancel(owner: UUID? = nil) {
        guard owner == nil || owner == self.owner else { return }
        if let cancellation {
            cancellation.cancel()
            finish()
        }
        clearOutput()
    }

    func discardOutput(owner: UUID) {
        guard belongs(to: owner) else { return }
        clearOutput()
    }

    private func finish() {
        cancellation = nil
        progress = nil
        keepAwake(false)
    }

    private func clearOutput() {
        output?.discard()
        output = nil
        if cancellation == nil { owner = nil }
    }
}

/// The picker sees this file only after the Go writer has finished and the file
/// has closed. Until then it is private, file-protected, and outside backups.
final class StagedAgeFile: Identifiable, Sendable {
    private static let root = FileManager.default.temporaryDirectory.appendingPathComponent("PassVaultAge", isDirectory: true)
    private static let recovered: Void = { try? FileManager.default.removeItem(at: root) }()

    let directory: URL
    let url: URL
    let decrypting: Bool
    /// The file that was encrypted, which the user may delete once the encrypted copy is saved, as on Android. Nil after decrypting.
    let source: URL?
    var id: URL { directory }

    static func recoverInterruptedFiles() { _ = recovered }

    init(name: String, decrypting: Bool, source: URL? = nil) throws {
        Self.recoverInterruptedFiles()
        let directory = Self.root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            try Data().write(to: url, options: [.completeFileProtection, .withoutOverwriting])
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        self.directory = directory
        self.url = url
        self.decrypting = decrypting
        self.source = decrypting ? nil : source
    }

    func discard() { try? FileManager.default.removeItem(at: directory) }
    deinit { discard() }
}

enum AgeFiles {
    enum Operation: Sendable {
        case encrypt(recipient: String)
        case decrypt(identities: String)

        var decrypting: Bool {
            if case .decrypt = self { return true }
            return false
        }
    }

    static func generate() throws -> String { try outputString { PVAgeGenerate($0, $1) } }
    static func recipient(_ identity: String) throws -> String {
        try identity.withCString { identity in
            try outputString { PVAgeRecipient(UnsafeMutablePointer(mutating: identity), $0, $1) }
        }
    }

    private static func outputString(_ call: (UnsafeMutablePointer<CChar>, Int32) -> Int32) throws -> String {
        // The Bech32 hybrid recipient encodes the full ML-KEM and X25519 public keys.
        try withUnsafeTemporaryAllocation(of: CChar.self, capacity: 4_096) { buffer in
            let output = buffer.baseAddress!
            defer { _ = memset_s(output, buffer.count, 0, buffer.count) }
            guard call(output, Int32(buffer.count)) == PV_AGE_OPENED else { throw AgeFileError.failed }
            return String(cString: output)
        }
    }

    static func suggestedName(_ input: String, decrypting: Bool) -> String {
        let name = input.isEmpty ? "file" : input
        let stem = decrypting && name.lowercased().hasSuffix(".age") && name.count > 4 ? String(name.dropLast(4)) : name
        // Removing .age from a crafted filename must never yield a path component such as "..".
        if decrypting, stem != name, stem != ".", stem != ".." { return stem }
        let suffix = decrypting ? ".decrypted" : ".age"
        var shortened = ""
        for character in name {
            guard shortened.utf8.count + String(character).utf8.count <= 255 - suffix.utf8.count else { break }
            shortened.append(character)
        }
        return (shortened.isEmpty ? "file" : shortened) + suffix
    }

    static func process(_ source: URL, operation: Operation, cancellation: AgeFileCancellation) throws -> StagedAgeFile {
        try cancellation.check()
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }

        let coordinator = NSFileCoordinator()
        try cancellation.watch(coordinator)
        var coordinationError: NSError?
        var result: Result<StagedAgeFile, Error>?
        coordinator.coordinate(readingItemAt: source, options: [], error: &coordinationError) { input in
            result = Result {
                try cancellation.check()
                let sourceFD = open(input.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
                guard sourceFD >= 0 else { throw AgeFileError.failed }
                defer { close(sourceFD) }
                var info = stat()
                guard fstat(sourceFD, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { throw AgeFileError.failed }

                let staging = try StagedAgeFile(name: suggestedName(source.lastPathComponent, decrypting: operation.decrypting),
                                                decrypting: operation.decrypting, source: source)
                let output = try FileHandle(forWritingTo: staging.url)
                defer { try? output.close() }
                let streams = Streams(source: sourceFD, output: output.fileDescriptor, cancellation: cancellation)
                try withExtendedLifetime(streams) {
                    let context = Unmanaged.passUnretained(streams).toOpaque()
                    let status: Int32
                    switch operation {
                    case .encrypt(let recipient):
                        status = recipient.withCString { PVAgeEncrypt(context, readChunk, writeChunk, UnsafeMutablePointer(mutating: $0)) }
                    case .decrypt(let identities):
                        status = identities.withCString { PVAgeDecrypt(context, readChunk, writeChunk, UnsafeMutablePointer(mutating: $0)) }
                    }
                    try cancellation.check()
                    switch Int(status) {
                    case PV_AGE_OPENED: break
                    case PV_AGE_NOT_AGE: throw AgeFileError.notAge
                    case PV_AGE_NO_MATCH: throw AgeFileError.noMatch
                    case PV_AGE_PASSPHRASE: throw AgeFileError.passphrase
                    case PV_AGE_DAMAGED: throw AgeFileError.damaged
                    default: throw AgeFileError.failed
                    }
                }
                try output.close()
                return staging
            }
        }
        try cancellation.check()
        guard coordinationError == nil, let result else { throw AgeFileError.failed }
        return try result.get()
    }

    /// Deletes the original of a file just encrypted, through file coordination so a file provider sees the deletion. False when the
    /// provider does not allow it, or the file is gone. May wait for the provider: call it off the main thread.
    static func deleteOriginal(_ url: URL) -> Bool {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var deleted = false
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { target in
            deleted = (try? FileManager.default.removeItem(at: target)) != nil
        }
        return deleted && coordinationError == nil
    }

    private final class Streams {
        let source: Int32
        let output: Int32
        let cancellation: AgeFileCancellation
        init(source: Int32, output: Int32, cancellation: AgeFileCancellation) {
            self.source = source
            self.output = output
            self.cancellation = cancellation
        }
    }

    private static let readChunk: PVAgeRead = { context, buffer, size in
        guard let context, let buffer else { return -1 }
        let streams = Unmanaged<Streams>.fromOpaque(context).takeUnretainedValue()
        while !streams.cancellation.cancelled {
            let count = Darwin.read(streams.source, buffer, Int(size))
            if count >= 0 || errno != EINTR { return Int32(count) }
        }
        return -1
    }

    private static let writeChunk: PVAgeWrite = { context, buffer, size in
        guard let context, let buffer else { return -1 }
        let streams = Unmanaged<Streams>.fromOpaque(context).takeUnretainedValue()
        var offset = 0
        while offset < Int(size) && !streams.cancellation.cancelled {
            let count = Darwin.write(streams.output, buffer.advanced(by: offset), Int(size) - offset)
            if count > 0 { offset += count }
            else if count == 0 || errno != EINTR { return -1 }
        }
        return offset == Int(size) ? 0 : -1
    }
}
