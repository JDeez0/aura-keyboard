//
//  SignalPrivacyTests.swift
//  KeyboardTests
//
//  NOT RUN IN THIS REPO — no Swift toolchain here.
//
//  This file is the executable form of the most important invariant in the
//  product: pre-flight/03-privacy-posture.md §1, "no raw-text persistence,
//  anywhere". If `AuraSignal` ever grows a field that could carry text, these
//  fail.
//

import XCTest
// The module name must match the Xcode target that compiles the keyboard
// sources. See README.md → "Adding the targets in Xcode".
@testable import AuraKeyboard

final class SignalPrivacyTests: XCTestCase {

    private func makeSignal(score: Double = 0.5,
                            rule: String = "nb-v0",
                            length: Int = 120,
                            bundle: String? = nil) -> AuraSignal {
        AuraSignal(timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                   escalationScore: score,
                   ruleID: rule,
                   messageLengthSnapshot: length,
                   appBundleID: bundle)
    }

    // MARK: The allowlist

    func testEncodedSignalContainsOnlyAllowedKeys() throws {
        let keys = try SignalEmitter.encodedKeys(of: makeSignal(bundle: "com.example.app"))
        XCTAssertFalse(keys.isEmpty)
        XCTAssertTrue(keys.isSubset(of: SignalEmitter.allowedSignalKeys),
                      "AuraSignal encoded unexpected keys: \(keys.subtracting(SignalEmitter.allowedSignalKeys))")
    }

    func testAllowlistItselfContainsNoTextFieldNames() {
        let forbidden = ["text", "message", "content", "body", "buffer", "snapshot",
                         "words", "typed", "input", "excerpt", "sample", "payload"]
        for key in SignalEmitter.allowedSignalKeys {
            let lowered = key.lowercased()
            for banned in forbidden {
                XCTAssertFalse(lowered.contains(banned),
                               "allowlisted key '\(key)' looks like it could carry text")
            }
        }
    }

    func testEncodedSignalPayloadDoesNotContainArbitraryStrings() throws {
        // Only two string-valued fields exist (ruleID, appBundleID) and both are
        // developer-controlled identifiers. Prove the encoded form carries
        // nothing else.
        let data = try JSONEncoder().encode(makeSignal(rule: "nb-v0", bundle: "com.example.app"))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let stringValues = (object ?? [:]).compactMapValues { $0 as? String }
        XCTAssertEqual(Set(stringValues.values), ["nb-v0", "com.example.app"])
    }

    // MARK: Round trip

    func testRoundTripsLosslessly() throws {
        let original = makeSignal(score: 0.83, rule: "stub-v0", length: 411, bundle: nil)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AuraSignal.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testSchemaVersionIsEncoded() throws {
        let keys = try SignalEmitter.encodedKeys(of: makeSignal())
        XCTAssertTrue(keys.contains("schemaVersion"),
                      "the host app needs a version to migrate against")
    }

    // MARK: Validation

    func testRejectsOutOfRangeScores() {
        XCTAssertFalse(SignalEmitter.isValid(makeSignal(score: 1.5)))
        XCTAssertFalse(SignalEmitter.isValid(makeSignal(score: -0.1)))
        XCTAssertFalse(SignalEmitter.isValid(makeSignal(score: .nan)))
        XCTAssertFalse(SignalEmitter.isValid(makeSignal(score: .infinity)))
    }

    func testRejectsNegativeLength() {
        XCTAssertFalse(SignalEmitter.isValid(makeSignal(length: -1)))
    }

    func testRejectsEmptyRuleID() {
        XCTAssertFalse(SignalEmitter.isValid(makeSignal(rule: "")))
    }

    func testAcceptsWellFormedSignal() {
        XCTAssertTrue(SignalEmitter.isValid(makeSignal()))
        XCTAssertTrue(SignalEmitter.isValid(makeSignal(score: 0)))
        XCTAssertTrue(SignalEmitter.isValid(makeSignal(score: 1)))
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
        for _ in 0..<100 { sink.emit(makeSignal()) }
        sink.flush()
        XCTAssertTrue(true)
    }
}
