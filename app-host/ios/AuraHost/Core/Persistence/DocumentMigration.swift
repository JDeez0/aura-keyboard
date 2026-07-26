//
//  DocumentMigration.swift
//  AuraHost — Core/Persistence
//
//  Explicit, version-chained, testable migration.
//
//  The rule this machinery exists to enforce: an Aura build must never silently discard
//  a user's rules and reflection history because it did not understand the file. It
//  either migrates the file forward, or it refuses and quarantines — never "oh well,
//  start fresh" without saying so.
//
//  There is exactly one shipped version today, so the chain is empty. The machinery is
//  here anyway, with tests, because migration code written after the first user has data
//  is migration code written under pressure.
//

import Foundation

/// One step: read a JSON object at version `from`, return the object at version `to`.
///
/// Steps operate on the untyped JSON object rather than on `AuraDocument`, because the
/// whole point is to handle shapes the *current* `AuraDocument` cannot decode.
struct SchemaMigration {
    let from: Int
    let to: Int
    let transform: ([String: Any]) throws -> [String: Any]
}

enum MigrationError: Error, Equatable {
    /// The file was produced by a newer build. Downgrading would lose data, so the load
    /// refuses rather than truncating.
    case futureVersion(found: Int, supported: Int)
    /// No path from the found version to current — a version was skipped when a
    /// migration should have been added.
    case noPath(from: Int, to: Int)
    case notAJSONObject
    case missingVersion
}

enum DocumentMigration {

    /// Ordered chain. Append a step here whenever `AuraDocument.currentVersion` is bumped.
    ///
    /// Example of the shape a real step takes (kept as a comment, not as dead code):
    ///
    ///     SchemaMigration(from: 1, to: 2) { object in
    ///         var next = object
    ///         next["version"] = 2
    ///         // v2 split `preferences.lockoutPolicy` out to the top level
    ///         if var prefs = next["preferences"] as? [String: Any],
    ///            let policy = prefs.removeValue(forKey: "lockoutPolicy") {
    ///             next["lockoutPolicy"] = policy
    ///             next["preferences"] = prefs
    ///         }
    ///         return next
    ///     }
    ///
    static let chain: [SchemaMigration] = []

    /// Reads the `version` field without decoding the rest, so an unmigrated shape does
    /// not have to be decodable by the current `AuraDocument`.
    static func version(of data: Data) throws -> Int {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MigrationError.notAJSONObject
        }
        guard let version = object["version"] as? Int else {
            throw MigrationError.missingVersion
        }
        return version
    }

    /// Migrate raw bytes forward to `AuraDocument.currentVersion`. Returns the input
    /// untouched when it is already current.
    static func migrateToCurrent(_ data: Data) throws -> Data {
        let found = try version(of: data)
        let target = AuraDocument.currentVersion

        if found == target { return data }
        if found > target { throw MigrationError.futureVersion(found: found, supported: target) }

        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MigrationError.notAJSONObject
        }

        var current = found
        while current < target {
            guard let step = chain.first(where: { $0.from == current }) else {
                throw MigrationError.noPath(from: current, to: target)
            }
            object = try step.transform(object)
            object["version"] = step.to
            current = step.to
        }

        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}
