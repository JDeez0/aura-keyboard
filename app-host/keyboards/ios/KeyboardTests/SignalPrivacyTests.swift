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

    /// A fixed sample time, rounded. `1_700_000_000` is *not* a multiple of 900
    /// (1_700_000_000 / 900 = 1_888_888.88…), so it is put through `roundDown` rather
    /// than used raw — `SignalEmitter.isValid` refuses an unrounded timestamp, which the
    /// emitter tests below depend on.
    private static let sampledAt = AuraSignal.roundDown(Date(timeIntervalSince1970: 1_700_000_000))

    private func makeSignal(score: Double = 0.5,
                            rule: String = "nb-v0",
                            length: Int = 120) -> AuraSignal {
        AuraSignal.create(at: Self.sampledAt,
                          level: SignalLevel(quantising: score),
                          lengthBucket: LengthBucket(containing: length),
                          source: SignalSourceTag(unsafeTrusted: rule))
    }

    // MARK: The allowlist

    func testEncodedSignalContainsOnlyAllowedKeys() throws {
        let keys = try SignalEmitter.encodedKeys(of: makeSignal())
        XCTAssertFalse(keys.isEmpty)
        XCTAssertTrue(keys.isSubset(of: SignalEmitter.allowedSignalKeys),
                      "AuraSignal encoded unexpected keys: \(keys.subtracting(SignalEmitter.allowedSignalKeys))")
    }

    /// A name check, not a type check: if someone adds a wire key called `messageBody`,
    /// this fails before anyone has to notice what it holds.
    ///
    /// v1 needed a `length`/`count` exemption here, because `messageLengthSnapshot`
    /// tripped on the substrings "message" and "snapshot". Schema v2 deleted that key
    /// (finding B2), so the exemption is gone and the check is unconditional — which is
    /// strictly stronger, and one fewer carve-out that could be widened later.
    func testAllowlistItselfContainsNoTextFieldNames() {
        let forbidden = ["text", "message", "content", "body", "buffer", "snapshot",
                         "words", "typed", "input", "excerpt", "sample", "payload",
                         "score", "bundle", "package"]

        for key in SignalEmitter.allowedSignalKeys {
            let lowered = key.lowercased()
            for banned in forbidden {
                XCTAssertFalse(lowered.contains(banned),
                               "allowlisted key '\(key)' looks like it could carry text")
            }
        }
    }

    /// B1/B2 as a property of the bytes: nothing on this wire may be a real number
    /// derived from the typed text. `schemaVersion` is the only number left, and it is a
    /// build-time constant.
    func testNoValueOnTheWireIsAContentDerivedNumber() throws {
        let data = try JSONEncoder().encode(makeSignal(score: 0.8237, length: 411))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for (key, value) in object where key != AuraSignal.WireKey.timestamp {
            guard let number = value as? NSNumber else { continue }
            XCTAssertEqual(key, AuraSignal.WireKey.schemaVersion,
                           "\(key) encodes as the number \(number); the only permitted number is the schema version")
        }
        // And specifically: the score that produced this signal must not be recoverable.
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("0.82"))
        XCTAssertFalse(text.contains("411"))
    }

    /// The emitter's allowlist used to be a hand-maintained second copy of the wire
    /// format, one edit away from disagreeing with the encoder it polices. It is now the
    /// same value; this asserts that and fails loudly if anyone re-forks it.
    func testEmitterAllowlistIsTheWireFormatItself() {
        XCTAssertEqual(SignalEmitter.allowedSignalKeys, AuraSignal.WireKey.all)
    }

    func testEncodedSignalPayloadDoesNotContainArbitraryStrings() throws {
        // Three string-valued fields exist and every one of them is drawn from a closed
        // set: two enum raw values and a charset-constrained slug. Prove the encoded form
        // carries nothing else.
        let data = try JSONEncoder().encode(makeSignal(score: 0.9, rule: "nb-v0", length: 300))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let stringValues = (object ?? [:]).compactMapValues { $0 as? String }
        XCTAssertEqual(Set(stringValues.values), ["high", "long", "nb-v0"])
    }

    // MARK: Wire compatibility (the move must not have changed the bytes)

    /// Was `testWireKeysAreExactlyTheSixTheHostExpects`. Five keys now: `escalationScore`
    /// → `level`, `messageLengthSnapshot` → `lengthBucket`, `ruleID` → `source` (it never
    /// held a rule id), and `appBundleID` deleted. B1, B2, B3.
    func testWireKeysAreExactlyTheFiveTheHostExpects() {
        XCTAssertEqual(
            AuraSignal.WireKey.all,
            ["schemaVersion", "timestamp", "level", "lengthBucket", "source"]
        )
    }

    func testEveryAllowedKeyIsActuallyEmitted() throws {
        let keys = try SignalEmitter.encodedKeys(of: makeSignal())
        XCTAssertEqual(keys, AuraSignal.WireKey.all,
                       "an optional key would make a host fixture distinguishable from a keyboard signal")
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
        let signal = makeSignal()
        let data = try JSONEncoder().encode(signal)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let raw = try XCTUnwrap(object["timestamp"] as? Double)
        XCTAssertEqual(raw, signal.timestamp.timeIntervalSinceReferenceDate, accuracy: 1e-9)
    }

    func testDecodesAPayloadInTheCurrentShape() throws {
        let wire = """
        [{"schemaVersion":2,"timestamp":0,"level":"watchful",\
        "lengthBucket":"medium","source":"nb-v0"}]
        """
        let signals = SignalEmitter.decodeBatch(Data(wire.utf8))
        XCTAssertEqual(signals.count, 1)
        XCTAssertEqual(signals.first?.source.rawValue, "nb-v0")
        XCTAssertEqual(signals.first?.level, .watchful)
        XCTAssertEqual(signals.first?.lengthBucket, .medium)
    }

    /// Was `testDecodesPayloadWrittenByThePreviousBuild` / `testAbsentSchemaVersionDecodesAsVersionOne`.
    ///
    /// Both asserted that a v1 payload still decodes. It deliberately no longer does. A v1
    /// payload *is* the defect — it carries the full-precision score and timestamp that
    /// B1 and B3 exist to stop storing — so reading one to migrate it would mean reading
    /// exactly what must not be read. Nothing has shipped, and the keyboard refills the
    /// 64-entry buffer within a minute of use, so there is nothing to lose by dropping it.
    func testAVersionOnePayloadIsRefusedRatherThanMigrated() {
        let legacy = """
        [{"schemaVersion":1,"timestamp":0,"escalationScore":0.5,\
        "ruleID":"nb-v0","messageLengthSnapshot":10}]
        """
        XCTAssertTrue(SignalEmitter.decodeBatch(Data(legacy.utf8)).isEmpty)

        let unversioned = """
        [{"timestamp":0,"level":"watchful","lengthBucket":"medium","source":"nb-v0"}]
        """
        XCTAssertTrue(SignalEmitter.decodeBatch(Data(unversioned.utf8)).isEmpty,
                      "v2 requires an explicit schemaVersion")
    }

    // MARK: The tripwire

    /// The whole point of adopting the host app's stricter struct: a keyboard build that
    /// started emitting a text field would be *refused*, not silently ingested.
    func testUnknownFieldIsRejected() {
        let hostile = """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"long",\
        "source":"nb-v0","text":"i hate you"}]
        """
        XCTAssertTrue(SignalEmitter.decodeBatch(Data(hostile.utf8)).isEmpty)
    }

    /// One bad element must not destroy the batch. Before element-wise decoding, a single
    /// rejected signal made the entire ring look empty.
    func testOneRejectedSignalDoesNotDestroyTheBatch() {
        let mixed = """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"long",\
        "source":"nb-v0","text":"leak"},\
        {"schemaVersion":2,"timestamp":1,"level":"high","lengthBucket":"long",\
        "source":"nb-v0"}]
        """
        XCTAssertEqual(SignalEmitter.decodeBatch(Data(mixed.utf8)).count, 1)
    }

    func testUnsupportedSchemaVersionIsRejected() {
        let future = """
        [{"schemaVersion":3,"timestamp":0,"level":"high","lengthBucket":"long",\
        "source":"nb-v0"}]
        """
        XCTAssertTrue(SignalEmitter.decodeBatch(Data(future.utf8)).isEmpty)
    }

    /// `source` is the one free-ish string on the inbound wire, and the reason it is
    /// tolerable is that its charset cannot represent a sentence.
    func testSourceTagCannotCarryProse() {
        let prose = """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"long",\
        "source":"i never want to see you again"}]
        """
        XCTAssertTrue(SignalEmitter.decodeBatch(Data(prose.utf8)).isEmpty)
    }

    /// The two enum-valued keys cannot carry prose either — they are closed sets, so an
    /// unrecognised value is a rejection rather than a passthrough.
    func testTheBandAndBucketKeysCannotCarryProse() {
        for hostile in ["i hate you", "0.8237", "high; and also this"] {
            let json = """
            [{"schemaVersion":2,"timestamp":0,"level":"\(hostile)",\
            "lengthBucket":"long","source":"nb-v0"}]
            """
            XCTAssertTrue(SignalEmitter.decodeBatch(Data(json.utf8)).isEmpty, "accepted level=\(hostile)")
        }
    }

    // MARK: Round trip

    func testRoundTripsLosslessly() throws {
        let original = makeSignal(score: 0.83, rule: "stub-v0", length: 411)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AuraSignal.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    // MARK: Validation

    /// Replaces `testConstructionRejectsOutOfRangeScores` and
    /// `testConstructionRejectsNegativeLength`. Those asserted that the initialiser threw
    /// on a score outside 0…1 or a negative length. Neither field exists in schema v2, so
    /// there is no range left to violate — the failure mode they guarded is now
    /// unrepresentable rather than rejected, which is the stronger version of the same
    /// guarantee. What a malformed score *does* now is quantise to `.calm`, i.e. silence.
    func testAMalformedScoreBecomesSilenceRatherThanAnError() {
        // Above the top band saturates at `.high`; anything non-finite is `.calm`, i.e.
        // silence, because a classifier that has malfunctioned must not fire a lockout.
        XCTAssertEqual(makeSignal(score: 1.5).level, .high)
        XCTAssertEqual(makeSignal(score: -0.1).level, .calm)
        XCTAssertEqual(makeSignal(score: .nan).level, .calm)
        XCTAssertEqual(makeSignal(score: .infinity).level, .calm)
        XCTAssertEqual(makeSignal(score: -.infinity).level, .calm)
        XCTAssertEqual(makeSignal(length: -1).lengthBucket, .short)
    }

    func testAcceptsWellFormedSignal() {
        XCTAssertTrue(SignalEmitter.isValid(makeSignal()))
        XCTAssertTrue(SignalEmitter.isValid(makeSignal(score: 0)))
        XCTAssertTrue(SignalEmitter.isValid(makeSignal(score: 1)))
    }

    /// The write-site guarantee (CI-1d, finding B3). `create` rounds; the emitter refuses
    /// anything that did not go through it, so a future call site that reaches for the
    /// memberwise initialiser out of habit cannot put a precise typing time on the wire.
    func testTheEmitterRefusesAnUnroundedTimestamp() {
        let precise = AuraSignal(timestamp: Self.sampledAt.addingTimeInterval(41),
                                 level: .high, lengthBucket: .long,
                                 source: SignalSourceTag(unsafeTrusted: "nb-v0"))
        XCTAssertFalse(SignalEmitter.isValid(precise))
        XCTAssertTrue(SignalEmitter.isValid(AuraSignal.create(at: precise.timestamp,
                                                              level: .high, lengthBucket: .long,
                                                              source: SignalSourceTag(unsafeTrusted: "nb-v0"))))
    }

    // MARK: The disabled emitter

    func testEmitterWithoutFullAccessWritesNothing() {
        // Without Full Access the App Group is closed. The emitter must not
        // even try, and must not crash.
        let emitter = SignalEmitter(appGroupID: "group.invalid.test", isEnabled: false)
        emitter.emit(makeSignal())
        emitter.flush()
        // Reaching here without a trap is the assertion.
        XCTAssertTrue(true)
    }

    func testNullSinkSwallowsEverything() {
        let sink = NullSignalSink()
        let signal = makeSignal()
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
