//
//  SignalPrivacyTests.swift
//  KeyboardTests
//
//  This file is the executable form of the most important invariant in the
//  product: pre-flight/03-privacy-posture.md §1, "no raw-text persistence,
//  anywhere". If `AuraSignal` ever grows a field that could carry text, these
//  fail.
//
//  `AuraSignal` now lives in `Shared/AuraSignalKit/` — one declaration, linked by both
//  the keyboard and the host app. The assertions below were rewritten for its (stricter)
//  API and extended with the wire-compatibility checks that the move made necessary:
//  the bytes this target writes must not have changed.
//

import XCTest
// The module name must match the Xcode target that compiles the keyboard
// sources. See README.md → "Adding the targets in Xcode".
@testable import AuraKeyboard
import AuraSignalKit

final class SignalPrivacyTests: XCTestCase {

    private func makeSignal(score: Double = 0.5,
                            rule: String = "nb-v0",
                            length: Int = 120,
                            bundle: String? = nil) throws -> AuraSignal {
        try AuraSignal(timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                       escalationScore: score,
                       source: SignalSourceTag(unsafeTrusted: rule),
                       appBundleID: bundle.map { BundleIdentifier(unsafeTrusted: $0) },
                       messageLength: length)
    }

    // MARK: The allowlist

    func testEncodedSignalContainsOnlyAllowedKeys() throws {
        let keys = try SignalEmitter.encodedKeys(of: makeSignal(bundle: "com.example.app"))
        XCTAssertFalse(keys.isEmpty)
        XCTAssertTrue(keys.isSubset(of: SignalEmitter.allowedSignalKeys),
                      "AuraSignal encoded unexpected keys: \(keys.subtracting(SignalEmitter.allowedSignalKeys))")
    }

    /// A name check, not a type check: if someone adds a wire key called `messageBody`,
    /// this fails before anyone has to notice what it holds.
    ///
    /// The `length`/`count` exemption is load-bearing rather than a fudge, and it is the
    /// same distinction `scripts/privacy_guard.py` draws with its `NON_TAINT_SUFFIXES`:
    /// a *measurement of* text is not text. `messageLengthSnapshot` is an `Int` and has
    /// been on this wire since the first build; without the exemption the assertion trips
    /// on the substrings "message" and "snapshot" and this test can never pass — which is
    /// exactly what it did before, silently, because nothing ran it.
    func testAllowlistItselfContainsNoTextFieldNames() {
        let forbidden = ["text", "message", "content", "body", "buffer", "snapshot",
                         "words", "typed", "input", "excerpt", "sample", "payload"]
        let measurementWords = ["length", "count", "size"]

        for key in SignalEmitter.allowedSignalKeys {
            let lowered = key.lowercased()
            if measurementWords.contains(where: lowered.contains) { continue }
            for banned in forbidden {
                XCTAssertFalse(lowered.contains(banned),
                               "allowlisted key '\(key)' looks like it could carry text")
            }
        }
    }

    /// The exemption above is only safe while the exempted keys really are numbers.
    /// Assert that directly against encoded bytes rather than trusting the name.
    func testEveryMeasurementKeyEncodesAsANumber() throws {
        let data = try JSONEncoder().encode(makeSignal(length: 411))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for (key, value) in object where key.lowercased().contains("length") {
            XCTAssertTrue(value is NSNumber, "\(key) must encode as a number, got \(type(of: value))")
        }
    }

    /// The emitter's allowlist used to be a hand-maintained second copy of the wire
    /// format, one edit away from disagreeing with the encoder it polices. It is now the
    /// same value; this asserts that and fails loudly if anyone re-forks it.
    func testEmitterAllowlistIsTheWireFormatItself() {
        XCTAssertEqual(SignalEmitter.allowedSignalKeys, AuraSignal.WireKey.all)
    }

    func testEncodedSignalPayloadDoesNotContainArbitraryStrings() throws {
        // Only two string-valued fields exist (ruleID, appBundleID) and both are
        // charset-constrained identifiers that cannot represent a sentence. Prove the
        // encoded form carries nothing else.
        let data = try JSONEncoder().encode(makeSignal(rule: "nb-v0", bundle: "com.example.app"))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let stringValues = (object ?? [:]).compactMapValues { $0 as? String }
        XCTAssertEqual(Set(stringValues.values), ["nb-v0", "com.example.app"])
    }

    // MARK: Wire compatibility (the move must not have changed the bytes)

    func testWireKeysAreExactlyTheSixTheHostExpects() {
        XCTAssertEqual(
            AuraSignal.WireKey.all,
            ["schemaVersion", "timestamp", "escalationScore",
             "ruleID", "messageLengthSnapshot", "appBundleID"]
        )
    }

    func testEncodedKeyNamesAreUnchangedFromThePreviousEmitter() throws {
        // `source` and `messageLength` are the Swift property names; the wire must still
        // say `ruleID` and `messageLengthSnapshot`, which is what the host reads.
        let keys = try SignalEmitter.encodedKeys(of: makeSignal())
        XCTAssertEqual(keys, ["schemaVersion", "timestamp", "escalationScore",
                              "ruleID", "messageLengthSnapshot"])
    }

    func testSchemaVersionIsEncoded() throws {
        let keys = try SignalEmitter.encodedKeys(of: makeSignal())
        XCTAssertTrue(keys.contains("schemaVersion"),
                      "the host app needs a version to migrate against")
    }

    func testAppGroupAndStorageKeyAreUnchanged() {
        XCTAssertEqual(SignalEmitter.appGroupID, "group.com.jasper.aura")
        XCTAssertEqual(SignalEmitter.storageKey, "aura.recentSignals")
    }

    /// Plain `JSONEncoder` means `Date` is a `Double` of `timeIntervalSinceReferenceDate`.
    /// The host's `AuraCoders.wireDecoder` is documented to stay at the defaults because
    /// of this; if either side ever "improves" it, every timestamp decodes to nonsense
    /// and the watermark silently drops every signal.
    func testDateIsEncodedAsAReferenceDateDouble() throws {
        let signal = try makeSignal()
        let data = try JSONEncoder().encode(signal)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let raw = try XCTUnwrap(object["timestamp"] as? Double)
        XCTAssertEqual(raw, signal.timestamp.timeIntervalSinceReferenceDate, accuracy: 1e-9)
    }

    /// Bytes in the shape the previous emitter wrote. Decoding them must still work.
    func testDecodesPayloadWrittenByThePreviousBuild() throws {
        let legacy = """
        [{"schemaVersion":1,"timestamp":0,"escalationScore":0.5,\
        "ruleID":"nb-v0","messageLengthSnapshot":10}]
        """
        let signals = SignalEmitter.decodeBatch(Data(legacy.utf8))
        XCTAssertEqual(signals.count, 1)
        XCTAssertEqual(signals.first?.source.rawValue, "nb-v0")
        XCTAssertEqual(signals.first?.messageLength, 10)
    }

    /// A payload with no `schemaVersion` at all — what the host app's own fixture helper
    /// used to produce — must still decode as v1.
    func testAbsentSchemaVersionDecodesAsVersionOne() {
        let noVersion = """
        [{"timestamp":0,"escalationScore":0.5,"ruleID":"nb-v0","messageLengthSnapshot":10}]
        """
        XCTAssertEqual(SignalEmitter.decodeBatch(Data(noVersion.utf8)).count, 1)
    }

    // MARK: The tripwire

    /// The whole point of adopting the host app's stricter struct: a keyboard build that
    /// started emitting a text field would be *refused*, not silently ingested.
    func testUnknownFieldIsRejected() {
        let hostile = """
        [{"schemaVersion":1,"timestamp":0,"escalationScore":0.5,"ruleID":"nb-v0",\
        "messageLengthSnapshot":10,"text":"i hate you"}]
        """
        XCTAssertTrue(SignalEmitter.decodeBatch(Data(hostile.utf8)).isEmpty)
    }

    /// One bad element must not destroy the batch. Before element-wise decoding, a single
    /// rejected signal made the entire ring look empty.
    func testOneRejectedSignalDoesNotDestroyTheBatch() {
        let mixed = """
        [{"schemaVersion":1,"timestamp":0,"escalationScore":0.5,"ruleID":"nb-v0",\
        "messageLengthSnapshot":10,"text":"leak"},\
        {"schemaVersion":1,"timestamp":1,"escalationScore":0.5,"ruleID":"nb-v0",\
        "messageLengthSnapshot":10}]
        """
        XCTAssertEqual(SignalEmitter.decodeBatch(Data(mixed.utf8)).count, 1)
    }

    func testUnsupportedSchemaVersionIsRejected() {
        let future = """
        [{"schemaVersion":2,"timestamp":0,"escalationScore":0.5,"ruleID":"nb-v0",\
        "messageLengthSnapshot":10}]
        """
        XCTAssertTrue(SignalEmitter.decodeBatch(Data(future.utf8)).isEmpty)
    }

    /// `ruleID` is the one free-ish string on the inbound wire, and the reason it is
    /// tolerable is that its charset cannot represent a sentence.
    func testRuleIDCannotCarryProse() {
        let prose = """
        [{"schemaVersion":1,"timestamp":0,"escalationScore":0.5,\
        "ruleID":"i never want to see you again","messageLengthSnapshot":10}]
        """
        XCTAssertTrue(SignalEmitter.decodeBatch(Data(prose.utf8)).isEmpty)
    }

    // MARK: Round trip

    func testRoundTripsLosslessly() throws {
        let original = try makeSignal(score: 0.83, rule: "stub-v0", length: 411, bundle: nil)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AuraSignal.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    // MARK: Validation

    func testConstructionRejectsOutOfRangeScores() {
        XCTAssertThrowsError(try makeSignal(score: 1.5))
        XCTAssertThrowsError(try makeSignal(score: -0.1))
        XCTAssertThrowsError(try makeSignal(score: .nan))
        XCTAssertThrowsError(try makeSignal(score: .infinity))
    }

    func testConstructionRejectsNegativeLength() {
        XCTAssertThrowsError(try makeSignal(length: -1))
    }

    func testAcceptsWellFormedSignal() throws {
        XCTAssertTrue(SignalEmitter.isValid(try makeSignal()))
        XCTAssertTrue(SignalEmitter.isValid(try makeSignal(score: 0)))
        XCTAssertTrue(SignalEmitter.isValid(try makeSignal(score: 1)))
    }

    // MARK: The disabled emitter

    func testEmitterWithoutFullAccessWritesNothing() throws {
        // Without Full Access the App Group is closed. The emitter must not
        // even try, and must not crash.
        let emitter = SignalEmitter(appGroupID: "group.invalid.test", isEnabled: false)
        emitter.emit(try makeSignal())
        emitter.flush()
        // Reaching here without a trap is the assertion.
        XCTAssertTrue(true)
    }

    func testNullSinkSwallowsEverything() throws {
        let sink = NullSignalSink()
        let signal = try makeSignal()
        for _ in 0..<100 { sink.emit(signal) }
        sink.flush()
        XCTAssertTrue(true)
    }

    // MARK: Heartbeat

    func testHeartbeatIsNotWrittenWithoutFullAccess() {
        XCTAssertFalse(SignalEmitter.writeHeartbeat(hasFullAccess: false,
                                                    appGroupID: "group.invalid.test"))
    }

    /// The heartbeat crosses the same boundary as the signal and gets the same scrutiny:
    /// three fields, none of which can hold prose.
    func testHeartbeatCarriesNoText() throws {
        let beat = KeyboardHeartbeat(lastActiveAt: Date(timeIntervalSince1970: 1_700_000_000),
                                     hasFullAccess: true,
                                     keyboardBuild: AuraWire.keyboardBuildTag)
        let data = try JSONEncoder().encode(beat)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["lastActiveAt", "hasFullAccess", "keyboardBuild"])
        let strings = object.compactMapValues { $0 as? String }
        XCTAssertEqual(Set(strings.values), [AuraWire.keyboardBuildTag.rawValue])
    }

    func testHeartbeatKeyIsTheOneTheHostReads() {
        XCTAssertEqual(AuraWire.heartbeatKey, "aura.keyboardHeartbeat")
    }
}
