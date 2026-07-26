//
//  SignalIngestionTests.swift
//  AuraHostTests
//
//  The App Group boundary. These tests double as the executable specification of the
//  keyboard↔host wire format — if the keyboard's `SignalEmitter` changes, they break.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class SignalWireFormatTests: XCTestCase {

    /// Byte-for-byte compatibility with what
    /// `app-host/keyboards/ios/AuraKeyboardController.swift` writes today: a plain
    /// `JSONEncoder`, so `Date` is a `Double` of `timeIntervalSinceReferenceDate` and
    /// `nil` optionals are omitted.
    func testDecodesTheKeyboardsExactOutput() throws {
        let referenceSeconds = Fixture.now.timeIntervalSinceReferenceDate
        let json = """
        [{"schemaVersion":2,"timestamp":\(referenceSeconds),"level":"elevated",\
        "lengthBucket":"long","source":"nb-v0"}]
        """

        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)

        XCTAssertTrue(result.rejections.isEmpty, "unexpected rejections: \(result.rejections)")
        XCTAssertEqual(result.signals.count, 1)
        let signal = try XCTUnwrap(result.signals.first)
        XCTAssertEqual(signal.level, .elevated)
        XCTAssertEqual(signal.source.rawValue, "nb-v0")
        XCTAssertEqual(signal.lengthBucket, .long)
        XCTAssertEqual(signal.timestamp.timeIntervalSinceReferenceDate, referenceSeconds, accuracy: 0.001)
    }

    func testRoundTripsThroughTheWireCoders() throws {
        let original = [
            Fixture.signal(score: 0.4, length: 88),
            Fixture.signal(at: Fixture.now.addingTimeInterval(3), score: 0.91)
        ]
        let data = try SignalDecoding.encodeBatch(original)
        let result = SignalDecoding.decodeBatch(data, now: Fixture.now)

        XCTAssertTrue(result.rejections.isEmpty)
        XCTAssertEqual(result.signals, original)
    }

    func testStubSourceTagFromTheCurrentKeyboardIsAccepted() {
        let signal = Fixture.signal(source: "stub-v0")
        XCTAssertEqual(signal.source.rawValue, "stub-v0")
    }

    // MARK: The privacy tripwire

    /// The single most important test in the target. A keyboard build that starts
    /// sending typed text must be refused, not silently stored.
    func testASignalCarryingATextFieldIsRejected() {
        let json = """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"short","source":"nb-v0",
          "text":"i cannot believe you would say that to me"}]
        """

        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)

        XCTAssertTrue(result.signals.isEmpty, "a signal with an unknown field must not be accepted")
        XCTAssertEqual(result.rejections.count, 1)
        XCTAssertEqual(result.rejections.first?.reason, .unexpectedField)
        XCTAssertEqual(result.rejections.first?.field, "text")
    }

    /// Rejection bookkeeping must not become a back door for the very content it exists
    /// to keep out.
    func testRejectionsNeverCarryTheOffendingValue() throws {
        let secret = "the message they must never see"
        let json = """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"short","source":"nb-v0",
          "\(secret)":"\(secret)"}]
        """

        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        let encoded = try JSONEncoder().encode(result.rejections)
        let text = String(decoding: encoded, as: UTF8.self)

        XCTAssertFalse(text.contains(secret), "the rejection record leaked the payload")
        XCTAssertFalse(text.contains(" "), "sanitized field names cannot contain whitespace")
    }

    func testFieldNamesAreSanitizedAndTruncated() {
        let sanitized = SignalRejection.sanitize("A Very Long Field Name With Spaces And !!! Punctuation And More Words")
        XCTAssertLessThanOrEqual(sanitized.count, 32)
        XCTAssertFalse(sanitized.contains(" "))
        XCTAssertFalse(sanitized.contains("!"))
    }

    // MARK: Malformed input

    func testOneBadSignalDoesNotDestroyTheBatch() {
        let good = #"{"schemaVersion":2,"timestamp":0,"level":"calm","lengthBucket":"short","source":"nb-v0"}"#
        let bad = #"{"schemaVersion":2,"timestamp":0,"level":"furious","lengthBucket":"short","source":"nb-v0"}"#
        let json = "[\(good),\(bad),\(good)]"

        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)

        XCTAssertEqual(result.signals.count, 2)
        XCTAssertEqual(result.rejections.count, 1)
        XCTAssertEqual(result.rejections.first?.reason, .malformedValue)
    }

    /// Replaces `testScoresOutsideZeroToOneAreRejected` and
    /// `testNegativeMessageLengthIsRejected`. Both tested range checks on an
    /// `escalationScore: Double` and a `messageLengthSnapshot: Int` — fields schema v2
    /// deleted (privacy audit B1, B2), so there is no range left to violate. The
    /// equivalent hostile input against the new schema is a value outside the closed
    /// enum, which is what this asserts.
    func testAValueOutsideTheClosedEnumsIsRejected() {
        for (key, value) in [("level", "critical"), ("lengthBucket", "enormous"), ("level", "0.82")] {
            var object = ["schemaVersion": "2", "timestamp": "0",
                          "level": "\"high\"", "lengthBucket": "\"long\"", "source": "\"nb-v0\""]
            object[key] = "\"\(value)\""
            let json = "[{" + object.map { "\"\($0.key)\":\($0.value)" }.joined(separator: ",") + "}]"
            let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
            XCTAssertTrue(result.signals.isEmpty, "\(key)=\(value) should be rejected")
            XCTAssertEqual(result.rejections.first?.reason, .malformedValue)
        }
    }

    func testMissingRequiredFieldIsReportedAsMissingNotMalformed() {
        let json = #"[{"schemaVersion":2,"timestamp":0,"level":"high","source":"nb-v0"}]"#
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertEqual(result.rejections.first?.reason, .missingField)
        XCTAssertEqual(result.rejections.first?.field, "lengthbucket")
    }

    /// A `source` that is not a constrained slug is refused — which is what makes a
    /// `String` tolerable on the inbound wire at all.
    func testProseInTheSourceTagIsRejected() {
        let json = """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"long",\
        "source":"i hate you so much right now"}]
        """
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertEqual(result.rejections.first?.reason, .malformedValue)
    }

    /// B3. `appBundleID` is not "accepted and ignored" — it is outside the allowlist, so a
    /// keyboard build that started sending it is refused and the rejection is surfaced.
    /// Replaces `testProseInTheBundleIdentifierIsRejected`, which asserted that a *valid*
    /// bundle id would have been accepted.
    func testAnAppBundleIDIsRejectedAsAnUnexpectedField() {
        let json = """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"long",\
        "source":"nb-v0","appBundleID":"com.apple.MobileSMS"}]
        """
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertEqual(result.rejections.first?.reason, .unexpectedField)
        XCTAssertEqual(result.rejections.first?.field, "appbundleid")
    }

    func testNonArrayPayloadIsRejectedWholesale() {
        let result = SignalDecoding.decodeBatch(Data("{\"nope\":1}".utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertEqual(result.rejections.first?.reason, .notAnObject)
    }

    func testFutureSchemaVersionIsRefusedRatherThanGuessedAt() {
        let json = """
        [{"schemaVersion":3,"timestamp":0,"level":"high","lengthBucket":"long","source":"nb-v0"}]
        """
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertEqual(result.rejections.first?.reason, .unsupportedSchemaVersion)
    }

    /// Was `testAnExplicitVersionOneIsAccepted`. v1 is now refused, on purpose: a v1
    /// payload carries the full-precision score and timestamp that B1/B3 exist to stop
    /// storing, so "migrate it" would mean reading exactly what must not be read. Nothing
    /// has shipped, so there is no user data to lose — see the header of `AuraSignal.swift`.
    func testAVersionOnePayloadIsRefusedRatherThanMigrated() {
        let json = """
        [{"schemaVersion":1,"timestamp":0,"escalationScore":0.5,"ruleID":"nb-v0","messageLengthSnapshot":10}]
        """
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        // Caught by the field allowlist before the version is even read: `escalationScore`
        // is not a v2 key. Either rejection reason is fail-closed; this pins which.
        XCTAssertEqual(result.rejections.first?.reason, .unexpectedField)
    }

    /// v2 requires `schemaVersion` on the wire, where v1 treated its absence as "1". An
    /// unversioned payload is now evidence of an old writer, not of a fixture helper.
    func testAnAbsentSchemaVersionIsRefused() {
        let json = #"[{"timestamp":0,"level":"high","lengthBucket":"long","source":"nb-v0"}]"#
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertEqual(result.rejections.first?.reason, .missingField)
        XCTAssertEqual(result.rejections.first?.field, "schemaversion")
    }
}

// MARK: - The v2 schema itself

/// The Swift half of Android's `SignalSchemaTest`. The rounding contract, the band edges
/// and the bucket boundaries are the parts of the design the two platforms must agree on.
final class SignalSchemaTests: XCTestCase {

    // MARK: Timestamp rounding (CI-1d, finding B3)

    /// Android: `SignalSchemaTest.createRoundsTheTimestampDown`.
    func testCreateRoundsTheTimestampDown() {
        let precise = ISO8601DateFormatter().date(from: "2026-07-26T22:37:41Z")!
            .addingTimeInterval(0.812)
        let signal = AuraSignal.create(at: precise, level: .high, lengthBucket: .long, source: .unknown)
        XCTAssertEqual(signal.timestamp,
                       ISO8601DateFormatter().date(from: "2026-07-26T22:30:00Z")!)
    }

    /// Android: `SignalSchemaTest.roundingIsCorrectAcrossTheHourAndTheEpoch`.
    ///
    /// The pre-epoch case is the one that catches a truncating implementation: C-style
    /// integer division rounds toward zero, so `-600 / 900` is `0` and 1969-12-31T23:50
    /// would round *up* to 1970-01-01T00:00. `Date`'s own zero is 2001, which makes it
    /// easy to write this bug and never notice.
    func testRoundingIsCorrectAcrossTheHourAndTheEpoch() {
        func iso(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

        XCTAssertEqual(AuraSignal.roundDown(iso("2026-07-26T23:59:59Z")), iso("2026-07-26T23:45:00Z"))
        XCTAssertEqual(AuraSignal.roundDown(iso("2026-07-27T00:00:00Z")), iso("2026-07-27T00:00:00Z"))
        XCTAssertEqual(AuraSignal.roundDown(iso("1969-12-31T23:50:00Z")), iso("1969-12-31T23:45:00Z"))
        XCTAssertEqual(AuraSignal.roundDown(iso("1969-12-31T23:45:00Z")), iso("1969-12-31T23:45:00Z"))
    }

    func testRoundingIsIdempotentAndDetectable() {
        let rounded = AuraSignal.roundDown(Fixture.now.addingTimeInterval(431))
        XCTAssertEqual(AuraSignal.roundDown(rounded), rounded)
        XCTAssertTrue(AuraSignal.isRounded(rounded))
        XCTAssertFalse(AuraSignal.isRounded(rounded.addingTimeInterval(1)))
    }

    func testGranularityIsFifteenMinutes() {
        XCTAssertEqual(AuraSignal.timestampGranularity, 900)
    }

    // MARK: Quantisation boundaries

    func testEveryBandBoundaryIsInclusiveBelow() {
        XCTAssertEqual(SignalLevel(quantising: 0.85), .high)
        XCTAssertEqual(SignalLevel(quantising: 0.8499), .elevated)
        XCTAssertEqual(SignalLevel(quantising: 0.70), .elevated)
        XCTAssertEqual(SignalLevel(quantising: 0.6999), .watchful)
        XCTAssertEqual(SignalLevel(quantising: 0.55), .watchful)
        XCTAssertEqual(SignalLevel(quantising: 0.5499), .calm)
        XCTAssertEqual(SignalLevel(quantising: 0.0), .calm)
        XCTAssertEqual(SignalLevel(quantising: 1.0), .high)
    }

    /// A malfunctioning classifier must produce silence, never a firing. `.calm` cannot
    /// clear any rule's bar.
    func testANonFiniteScoreQuantisesToCalm() {
        XCTAssertEqual(SignalLevel(quantising: .nan), .calm)
        XCTAssertEqual(SignalLevel(quantising: .infinity), .calm)
        XCTAssertEqual(SignalLevel(quantising: -.infinity), .calm)
    }

    /// Android: `SignalSchemaTest.lengthBucketsAreOrdered`.
    func testLengthBucketBoundaries() {
        XCTAssertEqual(LengthBucket(containing: 59), .short)
        XCTAssertEqual(LengthBucket(containing: 60), .medium)
        XCTAssertEqual(LengthBucket(containing: 199), .medium)
        XCTAssertEqual(LengthBucket(containing: 200), .long)
        XCTAssertEqual(LengthBucket(containing: 0), .short)

        XCTAssertTrue(LengthBucket.long >= .medium)
        XCTAssertTrue(LengthBucket.medium >= .medium)
        XCTAssertFalse(LengthBucket.short >= .medium)
    }

    func testLevelsAreOrdered() {
        XCTAssertEqual(SignalLevel.allCases, [.calm, .watchful, .elevated, .high])
        XCTAssertEqual(SignalLevel.allCases.sorted(), SignalLevel.allCases)
        XCTAssertTrue(SignalLevel.high > .elevated)
        XCTAssertTrue(SignalLevel.calm < .watchful)
    }

    // MARK: Fingerprints

    /// Android: `SignalSchemaTest.fingerprintsCollideForSamplesInTheSameBucket`.
    ///
    /// The collision is the design, not a defect: a fingerprint built from a `Double`
    /// would be a near-unique per-sample identifier. `RuleEvaluator.mergedPool` is what
    /// keeps the collision from costing the sustain count.
    func testFingerprintsCollideForSamplesInTheSameBucket() {
        func iso(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
        let a = AuraSignal.create(at: iso("2026-07-26T22:31:00Z"), level: .high,
                                  lengthBucket: .long, source: .unknown)
        let b = AuraSignal.create(at: iso("2026-07-26T22:44:59Z"), level: .high,
                                  lengthBucket: .long, source: .unknown)
        XCTAssertEqual(a.fingerprint, b.fingerprint)
        XCTAssertEqual(a, b)
    }

    func testFingerprintsDifferAcrossBuckets() {
        let base = AuraSignal.create(at: Fixture.now, level: .high, lengthBucket: .long, source: .unknown)
        let later = AuraSignal.create(at: Fixture.now.addingTimeInterval(900),
                                      level: .high, lengthBucket: .long, source: .unknown)
        let calmer = AuraSignal.create(at: Fixture.now, level: .elevated,
                                       lengthBucket: .long, source: .unknown)
        XCTAssertNotEqual(base.fingerprint, later.fingerprint)
        XCTAssertNotEqual(base.fingerprint, calmer.fingerprint)
    }
}

final class SignalIngestionTests: XCTestCase {

    func testFirstReadIngestsEverything() {
        let signals = Fixture.burst(count: 3)
        let result = SignalIngestor.ingest(
            SignalReadResult(signals: signals, rejections: []),
            state: .fresh
        )

        XCTAssertEqual(result.newSignals.count, 3)
        XCTAssertEqual(result.state.totalAccepted, 3)
        XCTAssertEqual(result.state.watermark, signals.last?.timestamp)
    }

    /// The keyboard rewrites its whole 200-entry rolling array on every emit, so the host
    /// re-reads the same signals constantly. Ingestion must be idempotent or every rule
    /// would fire on every pass.
    func testRereadingTheSameBufferYieldsNothingNew() {
        let signals = Fixture.burst(count: 3)
        let read = SignalReadResult(signals: signals, rejections: [])

        let first = SignalIngestor.ingest(read, state: .fresh)
        let second = SignalIngestor.ingest(read, state: first.state)

        XCTAssertTrue(second.newSignals.isEmpty)
        XCTAssertEqual(second.state.totalAccepted, 3, "count must not double")
    }

    func testOnlySignalsNewerThanTheWatermarkAreIngested() {
        let old = Fixture.burst(count: 2, endingAt: Fixture.now)
        let fresh = Fixture.signal(at: Fixture.now.addingTimeInterval(3), score: 0.5)

        let first = SignalIngestor.ingest(SignalReadResult(signals: old, rejections: []), state: .fresh)
        let second = SignalIngestor.ingest(
            SignalReadResult(signals: old + [fresh], rejections: []),
            state: first.state
        )

        XCTAssertEqual(second.newSignals, [fresh])
    }

    /// Two signals can share a timestamp — the keyboard samples on a timer and `Date` has
    /// finite resolution. A pure timestamp watermark would silently drop one of them.
    func testSignalsSharingTheWatermarkTimestampAreNotLost() {
        let a = Fixture.signal(at: Fixture.now, score: 0.5, length: 100)
        let b = Fixture.signal(at: Fixture.now, score: 0.9, length: 300)

        let first = SignalIngestor.ingest(SignalReadResult(signals: [a], rejections: []), state: .fresh)
        let second = SignalIngestor.ingest(SignalReadResult(signals: [a, b], rejections: []), state: first.state)

        XCTAssertEqual(second.newSignals, [b], "the sibling at the same instant must still be ingested")

        let third = SignalIngestor.ingest(SignalReadResult(signals: [a, b], rejections: []), state: second.state)
        XCTAssertTrue(third.newSignals.isEmpty, "…but only once")
    }

    func testOutOfOrderSignalsAreSortedBeforeIngestion() {
        let earlier = Fixture.signal(at: Fixture.now.addingTimeInterval(-10))
        let later = Fixture.signal(at: Fixture.now)

        let result = SignalIngestor.ingest(
            SignalReadResult(signals: [later, earlier], rejections: []),
            state: .fresh
        )

        XCTAssertEqual(result.newSignals, [earlier, later])
    }

    func testRejectionsAreCountedAndBounded() {
        let rejections = (0..<(IngestionState.maxRecentRejections + 10)).map { _ in
            SignalRejection(reason: .malformedValue, field: "score", at: Fixture.now)
        }

        let result = SignalIngestor.ingest(
            SignalReadResult(signals: [], rejections: rejections),
            state: .fresh
        )

        XCTAssertEqual(result.state.totalRejected, rejections.count)
        XCTAssertEqual(result.state.recentRejections.count, IngestionState.maxRecentRejections)
    }

    func testUnexpectedFieldRejectionsAreFlaggedForTheUser() {
        let result = SignalIngestor.ingest(
            SignalReadResult(
                signals: [],
                rejections: [SignalRejection(reason: .unexpectedField, field: "text", at: Fixture.now)]
            ),
            state: .fresh
        )
        XCTAssertTrue(result.state.hasUnexpectedFieldRejections)
    }

    // MARK: Store

    func testInMemoryStoreRoundTripsThroughTheRealDecoder() {
        let store = InMemorySignalStore(signals: Fixture.burst(count: 4))
        XCTAssertEqual(store.readAll(now: Fixture.now).signals.count, 4)
        store.clear()
        XCTAssertTrue(store.readAll(now: Fixture.now).signals.isEmpty)
    }

    func testStoreSurfacesHostilePayloadsAsRejections() {
        let store = InMemorySignalStore(rawJSON: """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"short",\
        "source":"nb-v0","draft":"hello"}]
        """)
        let read = store.readAll(now: Fixture.now)
        XCTAssertTrue(read.signals.isEmpty)
        XCTAssertEqual(read.rejections.first?.reason, .unexpectedField)
    }
}
