//
//  AuraDocumentStore.swift
//  AuraHost — Core/Persistence
//
//  Load / migrate / save / erase / export for `AuraDocument`.
//

import Foundation
#if canImport(OSLog)
import OSLog
#endif

/// What happened on load. Surfaced in Settings → Diagnostics rather than swallowed,
/// because "your rules disappeared" with no explanation is worse than an honest banner.
enum DocumentLoadOutcome: Equatable {
    case freshInstall
    case loaded
    case migrated(from: Int, to: Int)
    /// The file could not be decoded. It has been quarantined (not deleted) and a fresh
    /// document is in use. The user is told, and offered a way to discard the quarantine.
    case recoveredFromCorruption(reason: String)
    /// The file came from a newer build. Aura refuses to touch it and runs read-only on
    /// a fresh document, so a downgrade cannot destroy data.
    case refusedFutureVersion(found: Int, supported: Int)

    var isProblem: Bool {
        switch self {
        case .freshInstall, .loaded, .migrated: return false
        case .recoveredFromCorruption, .refusedFutureVersion: return true
        }
    }
}

protocol DocumentStoring: AnyObject {
    func load() -> (document: AuraDocument, outcome: DocumentLoadOutcome)
    func save(_ document: AuraDocument) throws
    func erase() throws
    func exportJSON(_ document: AuraDocument) throws -> Data
    var hasQuarantinedDocument: Bool { get }
    func discardQuarantine() throws
}

final class AuraDocumentStore: DocumentStoring {

    private let files: FileStoring
    #if canImport(OSLog)
    private let log = Logger(subsystem: AppGroup.hostBundleID, category: "persistence")
    #endif

    /// When true, `save` refuses. Set after a future-version refusal so a downgraded
    /// build cannot overwrite a newer file.
    private(set) var isReadOnly = false

    init(files: FileStoring) {
        self.files = files
    }

    func load() -> (document: AuraDocument, outcome: DocumentLoadOutcome) {
        let raw: Data?
        do {
            raw = try files.read(.document)
        } catch {
            #if canImport(OSLog)
            log.error("document read failed: \(String(describing: error), privacy: .public)")
            #endif
            return (.empty, .recoveredFromCorruption(reason: "unreadable"))
        }

        guard let raw, !raw.isEmpty else {
            return (.empty, .freshInstall)
        }

        let foundVersion = (try? DocumentMigration.version(of: raw)) ?? -1

        let migrated: Data
        do {
            migrated = try DocumentMigration.migrateToCurrent(raw)
        } catch MigrationError.futureVersion(let found, let supported) {
            isReadOnly = true
            #if canImport(OSLog)
            log.error("refusing document from newer build: v\(found) > v\(supported)")
            #endif
            return (.empty, .refusedFutureVersion(found: found, supported: supported))
        } catch {
            quarantine(raw)
            return (.empty, .recoveredFromCorruption(reason: "migration"))
        }

        do {
            let document = try AuraCoders.documentDecoder.decode(AuraDocument.self, from: migrated)
            if foundVersion != AuraDocument.currentVersion && foundVersion > 0 {
                return (document, .migrated(from: foundVersion, to: AuraDocument.currentVersion))
            }
            return (document, .loaded)
        } catch {
            // Note: the decode error is deliberately not logged verbatim. `DecodingError`
            // descriptions embed the offending value, and this file holds the user's own
            // written text. Only the failure *kind* is recorded.
            #if canImport(OSLog)
            log.error("document decode failed; quarantining")
            #endif
            quarantine(raw)
            return (.empty, .recoveredFromCorruption(reason: "decode"))
        }
    }

    func save(_ document: AuraDocument) throws {
        guard !isReadOnly else { return }
        var toSave = document
        toSave.version = AuraDocument.currentVersion
        let data = try AuraCoders.documentEncoder.encode(toSave)
        try files.write(data, to: .document)
    }

    func erase() throws {
        try files.delete(.document)
        try files.delete(.quarantinedDocument)
        try files.delete(.sharedState)
        try files.delete(.keyboardConfig)
        AppGroup.sharedDefaults()?.removeObject(forKey: AppGroup.Key.recentSignals)
        AppGroup.sharedDefaults()?.removeObject(forKey: AppGroup.Key.activeLockoutSummary)
        isReadOnly = false
    }

    /// Backs Settings → "Export everything Aura has about me". The exported bytes are
    /// exactly the persisted bytes: the export cannot show less than is stored, which is
    /// what makes it a meaningful transparency feature rather than a curated summary.
    func exportJSON(_ document: AuraDocument) throws -> Data {
        try AuraCoders.documentEncoder.encode(document)
    }

    var hasQuarantinedDocument: Bool { files.exists(.quarantinedDocument) }

    func discardQuarantine() throws { try files.delete(.quarantinedDocument) }

    private func quarantine(_ data: Data) {
        do { try files.write(data, to: .quarantinedDocument) }
        catch {
            #if canImport(OSLog)
            log.error("quarantine write failed")
            #endif
        }
    }
}
