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
        [{"timestamp":\(referenceSeconds),"escalationScore":0.82,"ruleID":"nb-v0","messageLengthSnapshot":214}]
        """

        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)

        XCTAssertTrue(result.rejections.isEmpty, "unexpected rejections: \(result.rejections)")
        XCTAssertEqual(result.signals.count, 1)
        let signal = try XCTUnwrap(result.signals.first)
        XCTAssertEqual(signal.escalationScore, 0.82, accuracy: 0.0001)
        XCTAssertEqual(signal.source.rawValue, "nb-v0")
        XCTAssertEqual(signal.messageLength, 214)
        XCTAssertNil(signal.appBundleID)
        XCTAssertEqual(signal.timestamp.timeIntervalSinceReferenceDate, referenceSeconds, accuracy: 0.001)
    }

    func testRoundTripsThroughTheWireCoders() throws {
        let original = [
            Fixture.signal(score: 0.4, bundle: "com.example.app", length: 88),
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
        [{"timestamp":0,"escalationScore":0.9,"ruleID":"nb-v0","messageLengthSnapshot":10,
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
        [{"timestamp":0,"escalationScore":0.9,"ruleID":"nb-v0","messageLengthSnapshot":10,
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
        let good = "{\"timestamp\":0,\"escalationScore\":0.5,\"ruleID\":\"nb-v0\",\"messageLengthSnapshot\":10}"
        let bad = "{\"timestamp\":0,\"escalationScore\":5.0,\"ruleID\":\"nb-v0\",\"messageLengthSnapshot\":10}"
        let json = "[\(good),\(bad),\(good)]"

        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)

        XCTAssertEqual(result.signals.count, 2)
        XCTAssertEqual(result.rejections.count, 1)
        XCTAssertEqual(result.rejections.first?.reason, .malformedValue)
    }

    func testScoresOutsideZeroToOneAreRejected() {
        for score in ["-0.1", "1.1", "1e9"] {
            let json = "[{\"timestamp\":0,\"escalationScore\":\(score),\"ruleID\":\"nb-v0\",\"messageLengthSnapshot\":10}]"
            let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
            XCTAssertTrue(result.signals.isEmpty, "score \(score) should be rejected")
        }
    }

    func testNegativeMessageLengthIsRejected() {
        let json = "[{\"timestamp\":0,\"escalationScore\":0.5,\"ruleID\":\"nb-v0\",\"messageLengthSnapshot\":-1}]"
        XCTAssertTrue(SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now).signals.isEmpty)
    }

    func testMissingRequiredFieldIsReportedAsMissingNotMalformed() {
        let json = "[{\"timestamp\":0,\"escalationScore\":0.5,\"ruleID\":\"nb-v0\"}]"
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertEqual(result.rejections.first?.reason, .missingField)
        XCTAssertEqual(result.rejections.first?.field, "messagelengthsnapshot")
    }

    /// A `ruleID` that is not a constrained slug is refused — which is what makes a
    /// `String` tolerable on the inbound wire at all.
    func testProseInTheSourceTagIsRejected() {
        let json = """
        [{"timestamp":0,"escalationScore":0.5,"ruleID":"i hate you so much right now","messageLengthSnapshot":10}]
        """
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertEqual(result.rejections.first?.reason, .malformedValue)
    }

    func testProseInTheBundleIdentifierIsRejected() {
        let json = """
        [{"timestamp":0,"escalationScore":0.5,"ruleID":"nb-v0","appBundleID":"why did you say that","messageLengthSnapshot":10}]
        """
        XCTAssertTrue(SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now).signals.isEmpty)
    }

    func testNonArrayPayloadIsRejectedWholesale() {
        let result = SignalDecoding.decodeBatch(Data("{\"nope\":1}".utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertEqual(result.rejections.first?.reason, .notAnObject)
    }

    func testFutureSchemaVersionIsRefusedRatherThanGuessedAt() {
        let json = """
        [{"schemaVersion":2,"timestamp":0,"escalationScore":0.5,"ruleID":"nb-v0","messageLengthSnapshot":10}]
        """
        let result = SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now)
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertEqual(result.rejections.first?.reason, .unsupportedSchemaVersion)
    }

    func testAnExplicitVersionOneIsAccepted() {
        let json = """
        [{"schemaVersion":1,"timestamp":0,"escalationScore":0.5,"ruleID":"nb-v0","messageLengthSnapshot":10}]
        """
        XCTAssertEqual(SignalDecoding.decodeBatch(Data(json.utf8), now: Fixture.now).signals.count, 1)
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
        [{"timestamp":0,"escalationScore":0.9,"ruleID":"nb-v0","messageLengthSnapshot":9,"draft":"hello"}]
        """)
        let read = store.readAll(now: Fixture.now)
        XCTAssertTrue(read.signals.isEmpty)
        XCTAssertEqual(read.rejections.first?.reason, .unexpectedField)
    }
}
