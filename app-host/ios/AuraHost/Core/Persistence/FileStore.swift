//
//  FileStore.swift
//  AuraHost — Core/Persistence
//
//  The byte layer. Everything above it (documents, migration, the app model) is pure
//  value manipulation and is tested against `InMemoryFileStore` with no filesystem,
//  no App Group, and no device.
//

import Foundation

/// A file Aura owns, with the data-protection class that file needs.
///
/// The protection class is attached to the file identity rather than passed at each
/// call, because getting it wrong is a silent, intermittent failure (an extension that
/// works when you test it with the phone unlocked and fails at 3am) rather than a crash.
enum StoreFile: String, CaseIterable, Sendable {

    /// Host-private state: rules, reflections, preferences, onboarding.
    case document = "aura-document.json"
    /// Quarantined copy of a document that failed to decode. Never read automatically.
    case quarantinedDocument = "aura-document.corrupt.json"
    /// State the Screen Time extensions must read at arbitrary times.
    case sharedState = "aura-shared-state.json"
    /// Config pushed host → keyboard extension.
    case keyboardConfig = "aura-keyboard-config.json"

    /// iOS Data Protection class.
    ///
    /// `.completeUnlessOpen` for host-private files: encrypted at rest, and the host app
    /// is only ever reading them with the device unlocked.
    ///
    /// `.completeUntilFirstUserAuthentication` for anything an extension reads.
    /// A `DeviceActivityMonitor` interval callback or a `ShieldConfiguration` request can
    /// arrive while the phone is locked in a pocket; a `.complete` file would be
    /// unreadable and the shield would render with the system default copy — or fail to
    /// lift. This is the OS default protection class, chosen here on purpose rather than
    /// by omission.
    var writingOptions: Data.WritingOptions {
        switch self {
        case .document, .quarantinedDocument:
            return [.atomic, .completeFileProtectionUnlessOpen]
        case .sharedState, .keyboardConfig:
            return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        }
    }
}

protocol FileStoring: Sendable {
    func read(_ file: StoreFile) throws -> Data?
    func write(_ data: Data, to file: StoreFile) throws
    func delete(_ file: StoreFile) throws
    func exists(_ file: StoreFile) -> Bool
}

enum FileStoreError: Error, Equatable {
    /// The App Group container is unreachable. On the keyboard side this means
    /// `RequestsOpenAccess` is off or Full Access was revoked; in the host app it means
    /// the App Groups capability is missing from the target's entitlements.
    case containerUnavailable(String)
    case writeFailed(String)
}

// MARK: - Real store

/// Writes into the shared App Group container so the host app, the keyboard, the
/// `DeviceActivityMonitor` extension and the shield extensions all see the same bytes.
///
/// Apple-only: `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)` does not
/// exist in swift-corelibs-foundation, so this type is compiled out on Linux. The
/// `FileStoring` protocol and `InMemoryFileStore` below are pure Foundation and are what
/// the Linux test suite exercises.
#if canImport(Darwin)
struct AppGroupFileStore: FileStoring {

    let appGroupIdentifier: String
    private let fileManager: FileManager

    init(appGroupIdentifier: String = AppGroup.identifier, fileManager: FileManager = .default) {
        self.appGroupIdentifier = appGroupIdentifier
        self.fileManager = fileManager
    }

    private func containerURL() throws -> URL {
        guard let url = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            throw FileStoreError.containerUnavailable(appGroupIdentifier)
        }
        return url
    }

    private func url(for file: StoreFile) throws -> URL {
        try containerURL().appendingPathComponent(file.rawValue, isDirectory: false)
    }

    func read(_ file: StoreFile) throws -> Data? {
        let url = try url(for: file)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func write(_ data: Data, to file: StoreFile) throws {
        let url = try url(for: file)
        do {
            // `.atomic` writes to a sibling temp file and renames — a crash mid-save
            // leaves the previous document intact rather than a truncated one.
            try data.write(to: url, options: file.writingOptions)
        } catch {
            throw FileStoreError.writeFailed(file.rawValue)
        }
    }

    func delete(_ file: StoreFile) throws {
        let url = try url(for: file)
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }

    func exists(_ file: StoreFile) -> Bool {
        guard let url = try? url(for: file) else { return false }
        return fileManager.fileExists(atPath: url.path)
    }
}
#endif

// MARK: - Test store

/// In-memory `FileStoring`. Also usable in SwiftUI previews.
final class InMemoryFileStore: FileStoring, @unchecked Sendable {

    private let lock = NSLock()
    private var contents: [StoreFile: Data] = [:]

    /// Set to make the next write throw, so recovery paths are testable.
    var writeFailure: FileStoreError?
    private(set) var writeCount = 0

    init(seed: [StoreFile: Data] = [:]) { contents = seed }

    func read(_ file: StoreFile) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return contents[file]
    }

    func write(_ data: Data, to file: StoreFile) throws {
        lock.lock(); defer { lock.unlock() }
        if let writeFailure { throw writeFailure }
        contents[file] = data
        writeCount += 1
    }

    func delete(_ file: StoreFile) throws {
        lock.lock(); defer { lock.unlock() }
        contents[file] = nil
    }

    func exists(_ file: StoreFile) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return contents[file] != nil
    }

    /// Test affordance: the raw bytes, so a test can assert on what actually hit "disk"
    /// — which is how `PrivacyInvariantTests` proves no prose is persisted.
    func rawBytes(_ file: StoreFile) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return contents[file]
    }
}
