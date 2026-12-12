import Foundation
import VaultCore

/// Android's ordinary secure-note file keys must survive imports and edits on iOS too.
func fileKeyChecks() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../..").standardized
    let hybrid = try String(contentsOf: root.appendingPathComponent("fixtures/age-spec/hybrid-key.txt"), encoding: .utf8).components(separatedBy: .newlines)[0]
    let classic = "AGE-SECRET-KEY-1GFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPQ4EGAEX"
    let password = "A lengthy test passphrase 1!", store = MemoryStorage(), engine = VaultEngine(storage: store)
    _ = try engine.create(password: password)
    func key(_ secret: String) -> VaultRecord {
        var r = VaultRecord(); r.type = "note"; r.name = "File key"
        r.fields = [.init(kind: .password, label: "age secret key", value: secret)]
        r.updatedAt = "2026-01-01T00:00:00Z"; return r
    }
    let keys = [key(classic), key(hybrid)]
    try check(keys.allSatisfy(\.isFileKey), "iOS recognizes classic and post-quantum keys")
    try engine.save(keys)
    var imported = VaultRecord(); imported.name = "Old backup login"
    let restored = try engine.replaceAll([imported])
    try check(restored.count == 3 && keys.allSatisfy { k in restored.contains { $0.fields == k.fields } }, "iOS replacement preserves both age key types")
    engine.lock()
    var loaded = try engine.unlock(password: password)
    try check(loaded.count == 3, "retained file keys persist across lock/unlock")
    try check(loaded.filter(\.isNote).allSatisfy { $0.legacy["fileKeyCreated"] == "2026-01-01T00:00:00Z" }, "iOS stamps old keys before editing")
    // Same id, another secret: keep both; the incoming record owns the original id.
    var collision = keys[0]; collision.fields[0].value = hybrid
    let merged = try engine.merge([collision])
    try check(merged.contains { $0.fields == keys[0].fields && $0.id != collision.id } && merged.contains { $0.id == collision.id && $0.fields == collision.fields }, "same-id import preserves displaced identity")
    // A login can reuse a key id too.
    imported.id = keys[1].id
    let reused = try engine.merge([imported])
    try check(reused.contains { $0.id == imported.id && !$0.isNote } && reused.contains { $0.isNote && $0.fields.first?.value == hybrid }, "same-id login cannot discard a file key")
    // Matching the same secret under a different id/case/whitespace does not create duplicates.
    var matching = key(" \n\u{1C}\u{85}" + classic.lowercased() + "\u{200B}\n")
    let matchingImport = try engine.replaceAll([matching])
    try check(matchingImport.count == 2, "equivalent imported secret is not retained twice")
    engine.lock(); loaded = try engine.unlock(password: password)
    matching = loaded.first { $0.id == matching.id }!
    matching.updatedAt = "2030-01-01T00:00:00Z"
    try engine.save([matching]) // An explicit save/delete remains allowed.
    engine.lock(); loaded = try engine.unlock(password: password)
    try check(loaded[0].legacy["fileKeyCreated"] == "2026-01-01T00:00:00Z", "editing does not rotate an old unstamped key")
    // Corrupted Bech32, mixed case and wrong record types are ordinary notes, not undeletable file keys.
    for secret in [String(classic.dropLast()) + "Y", "AGE-secret-KEY-" + String(classic.dropFirst(15)), "AGE-SECRET-KEY-PQ-1invalid", String(classic.prefix(20)) + "\u{85}" + String(classic.dropFirst(20))] {
        try engine.save([key(secret)])
        try check(try engine.replaceAll([]).isEmpty, "invalid age key is not preserved")
    }
    var wrongType = key(classic); wrongType.type = nil
    try engine.save([wrongType]); try check(try engine.replaceAll([]).isEmpty, "only note fields identify file keys")

    let otherHybrid = try String(contentsOf: root.appendingPathComponent("fixtures/age-before-go/keys.txt"), encoding: .utf8)
        .components(separatedBy: .newlines)[0]
    let importedClassic = try engine.addFileKey(classic, name: "Classic", notes: "", importing: true)
    try check(FileKeys.forEncryption(importedClassic) == nil, "classic keys only decrypt files")
    var future = key(hybrid)
    future.updatedAt = "2099-01-01T00:00:00.000Z"
    try engine.save(importedClassic + [future])
    let importedPQ = try engine.addFileKey(otherHybrid, name: "Imported", notes: "", importing: true)
    try check(FileKeys.forEncryption(importedPQ)?.id == future.id, "an imported key does not rotate encryption")
    do {
        _ = try engine.addFileKey(otherHybrid.lowercased(), name: "Duplicate", notes: "", importing: true)
        try check(false, "equivalent keys cannot be added twice")
    } catch VaultEngine.FileKeyProblem.duplicate {}
    try engine.save(importedPQ.filter { $0.ageIdentity != otherHybrid })
    let rotated = try engine.addFileKey(otherHybrid, name: "New", notes: "", importing: false)
    try check(FileKeys.forEncryption(rotated)?.ageIdentity == otherHybrid, "creating a key rotates even past a future stamp")

    // Android compares creation stamps to the nanosecond: within one millisecond the newer key still encrypts, wherever it is listed.
    var olderStamp = key(hybrid), newerStamp = key(otherHybrid)
    olderStamp.legacy["fileKeyCreated"] = "2026-01-01T00:00:00.000500Z"
    newerStamp.legacy["fileKeyCreated"] = "2026-01-01T00:00:00.000900Z"
    try check(FileKeys.forEncryption([olderStamp, newerStamp])?.id == newerStamp.id, "sub-millisecond stamps pick the newer key")
    newerStamp.legacy["fileKeyCreated"] = "2026-01-01T00:00:00.0005Z"
    try check(FileKeys.forEncryption([olderStamp, newerStamp])?.id == olderStamp.id
              && FileKeys.forEncryption([newerStamp, olderStamp])?.id == newerStamp.id, "equal stamps keep vault order, as on Android")
    // The shared table gives the accepted timestamps and the instants they represent.
    let table = try String(contentsOf: root.appendingPathComponent("fixtures/file-key-stamps.tsv"), encoding: .utf8)
    var stampRows = 0, stampMismatches: [String] = []
    for line in table.split(separator: "\n") where !line.hasPrefix("#") {
        let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        let parsed = FileKeys.Stamp(columns[0])
        let agrees = columns[1] == "reject" ? parsed == nil
            : parsed.map { "\($0.seconds)" == columns[1] && "\($0.nanos)" == columns[2] && FileKeys.Stamp($0.text) == $0 } ?? false
        if !agrees { stampMismatches.append(columns[0]) }
        stampRows += 1
    }
    try check(stampRows == 82 && stampMismatches.isEmpty, "creation stamps are read exactly as Android reads them: \(stampMismatches)")
    var trailingStamp = key(hybrid), datedStamp = key(otherHybrid)
    trailingStamp.legacy["fileKeyCreated"] = "2030-01-01T00:00:00Zjunk"
    datedStamp.legacy["fileKeyCreated"] = "2026-01-01T00:00:00Z"
    try check(FileKeys.forEncryption([trailingStamp, datedStamp])?.id == datedStamp.id, "a stamp Android rejects cannot take over encryption")
    trailingStamp.legacy["fileKeyCreated"] = "2030-01-01t00:00:00z"
    try check(FileKeys.forEncryption([datedStamp, trailingStamp])?.id == trailingStamp.id, "a lower-case stamp Android reads counts")
    var subMillisecond = key(hybrid)
    subMillisecond.legacy["fileKeyCreated"] = "2999-01-01T00:00:00.000000500Z"
    try engine.save([subMillisecond])
    let afterSubMillisecond = try engine.addFileKey(otherHybrid, name: "New", notes: "", importing: false)
    try check(afterSubMillisecond.first { $0.ageIdentity == otherHybrid }?.legacy["fileKeyCreated"] == "2999-01-01T00:00:00.001000500Z"
              && FileKeys.forEncryption(afterSubMillisecond)?.ageIdentity == otherHybrid, "a created key goes 1 ms after a sub-millisecond stamp")
    // An out-of-range creation date must fail before committing either a rotation or an import.
    for importing in [false, true] {
        var boundary = key(hybrid)
        boundary.legacy["fileKeyCreated"] = importing ? "-1000000000-01-01T00:00:00Z" : "+1000000000-12-31T23:59:59.999999999Z"
        try engine.save([boundary])
        do {
            _ = try engine.addFileKey(otherHybrid, name: "Another key", notes: "", importing: importing)
            try check(false, "adding beyond the creation timestamp range must fail")
        } catch VaultEngine.FileKeyProblem.stampOutOfRange {}
        engine.lock()
        try check(try engine.unlock(password: password) == [boundary], "the original key survives a rejected add")
    }
    try engine.save(rotated)

    let recipient = try String(contentsOf: root.appendingPathComponent("fixtures/age-spec/hybrid-key.txt"), encoding: .utf8)
        .components(separatedBy: .newlines)[1]
    try check(FileKeys.abbreviatedRecipient(recipient) == String(recipient.prefix(24)) + "…" + String(recipient.suffix(8)),
              "the public key is shown as on Android: first 24 and last 8 characters")

    let suite = "PassVault.FileKeyChecks.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let snapshot = try engine.prepareExport(password: password, csv: false)
    try engine.save(rotated.filter { $0.ageIdentity != otherHybrid })
    snapshot.recordBackup(defaults: defaults)
    try check(BackupStatus(defaults: defaults).fileKeyFingerprints == FileKeys.fingerprints(rotated),
              "backup coverage follows the snapshot, including keys edited before save completes")
    try check(BackupStatus(defaults: defaults, decoy: true).fileKeyFingerprints.isEmpty, "backup coverage belongs to its source vault")
}
