//
//  AuraCoders.swift
//  AuraHost — Core/Persistence
//
//  Two coder configurations, and it matters which is used where.
//
//  `wire` MUST stay at the JSONEncoder/JSONDecoder defaults, because the keyboard's
//  `SignalEmitter` uses plain `JSONEncoder()` / `JSONDecoder()`. That means `Date` is a
//  `Double` of `timeIntervalSinceReferenceDate` and nothing is sorted. Changing the wire
//  date strategy on this side silently breaks ingestion — every signal would decode with
//  a nonsense timestamp and be filtered out by the watermark.
//
//  `document` is host-private, so it optimises for auditability: ISO-8601 dates and
//  sorted keys make the persisted file something a privacy reviewer can read and diff.
//

import Foundation

enum AuraCoders {

    /// Keyboard ↔ host wire format. Defaults only. Do not "improve" this.
    static var wireEncoder: JSONEncoder { JSONEncoder() }
    static var wireDecoder: JSONDecoder { JSONDecoder() }

    /// On-disk documents.
    static var documentEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return encoder
    }

    static var documentDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
