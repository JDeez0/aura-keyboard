//
//  AuraClassifier.swift
//  Aura Keyboard Extension
//
//  Multinomial Naive Bayes inference over word + char n-gram features.
//  This is a byte-exact port of the Python reference. The authority is:
//
//      classifier/src/nb.py        — class InferenceModel  ("THIS is the Swift contract")
//      classifier/src/featurize.py — featurize() / normalize() / feature_config()
//
//  Port from `nb.InferenceModel` only. `classifier/src/predict.py` is a CLI over the same
//  object — it used to inline its own copy of the featurizer, which is precisely how the
//  two sides drifted into KNOWN-1. Do not reintroduce a second copy on either side.
//
//  MODEL JSON SCHEMA
//  -----------------
//  Required (v0 and v2):
//    classes     [String]                      class names, sorted, as trained
//    log_prior   { class: Double }             ALREADY log-space — do not log() again
//    default_ll  { class: Double }             log P(feature | class) for in-vocab
//                                              features unseen in that class
//    fll         { class: { feature: Double } } sparse log-likelihoods
//    vocab_size  Int                           informational
//  Added in v2 (optional; absent ⇒ the same defaults nb.InferenceModel applies):
//    schema_version  Int              2
//    feature_config  { … }            featurizer parameters — VALIDATED below
//    scoring         { … }            how log-scores become the 0…1 nudge score
//
//  PARITY CONTRACT — read before changing anything in this file.
//  Any edit to feature strings, feature weights, accumulation order, or the score
//  formula MUST be mirrored in tools/parity/swift_reference.py and re-verified with
//  `python3 tools/parity/check_parity.py verify`. See tools/parity/README.md.
//
//  This file hardcodes no featurizer parameters silently: the ones it does implement
//  literally (token pattern, n-gram widths, pad char) are checked against the model's
//  `feature_config` at load time, and loading FAILS if they disagree. Silent drift is
//  what produced KNOWN-1; it should not be able to happen twice.
//
//  PORTABILITY
//  Inference is pure Swift stdlib plus Foundation for JSON. Apple-only APIs (OSLog) sit
//  behind `#if canImport(os)` so this file compiles and unit-tests on Linux CI.
//
//  PRIVACY
//  Never logs input text. Diagnostics carry counts and error kinds only.
//

import Foundation

#if canImport(os)
import os
/// File-scope logger. Deliberately NOT an instance property named `log`: that shadowed the
/// global `log()` function, which made `log(prior)` and `log(1.0 / …)` compile errors.
private let classifierLog = OSLog(subsystem: "com.jasperdeen.aura.keyboard", category: "classifier")
#endif

/// The complete set of things this file may say out loud.
///
/// A CLOSED ENUM, not a `String`. The previous sink took a `String` parameter and
/// forwarded it to `os_log` at `%{public}` — an unconstrained public log sink. None of
/// its four existing callers leaked anything, but that is not the property that matters:
/// with a `String` parameter the leak lives at the *call site*, where a static checker
/// cannot see it, and every caller added later inherits unredacted logging by default.
/// PG002's own remedy is "take a closed enum/StaticString instead of a String"; this is
/// that. Adding a case is a deliberate, reviewable act. Interpolating a runtime value
/// into one is not possible.
///
/// The detail that used to be interpolated is not lost, only kept out of the system log:
/// `AuraClassifier.load(bundle:)` returns the failure as a structured
/// `AuraModelLoadError`, and the loaded `AuraNBModel` (class count, vocab size, binary,
/// closed-vocab, threshold) is in the caller's hand. Anything that needs those has them
/// in-process — they just no longer go to a store that persists on the device and is
/// readable off it.
enum AuraClassifierDiagnostic {
    case modelLoaded
    case modelLoadFailed
    case fellBackToStub
}

/// Diagnostic sink. No-op off Apple platforms. Structurally incapable of receiving user
/// text: its only parameter is a three-case enum and every message below is a literal.
@inline(__always)
private func auraDiag(_ event: AuraClassifierDiagnostic) {
    #if canImport(os)
    switch event {
    case .modelLoaded:
        os_log("classifier: model loaded", log: classifierLog, type: .info)
    case .modelLoadFailed:
        os_log("classifier: model load failed", log: classifierLog, type: .error)
    case .fellBackToStub:
        os_log("classifier: falling back to stub detector", log: classifierLog, type: .error)
    }
    #endif
}

// MARK: - Scalar math (ports of nb.py's module-level helpers)

/// `nb._sigmoid` — branch on the sign so neither `exp` call can overflow.
/// The branching is not cosmetic: it is what makes this bit-identical to Python.
@inline(__always)
func auraSigmoid(_ x: Double) -> Double {
    if x >= 0 { return 1.0 / (1.0 + exp(-x)) }
    let e = exp(x)
    return e / (1.0 + e)
}

/// `nb._logit` — clamped to (eps, 1-eps) so the log can never see 0 or 1.
@inline(__always)
func auraLogit(_ p: Double, eps: Double = 1e-12) -> Double {
    let q = min(max(p, eps), 1.0 - eps)
    return log(q / (1.0 - q))
}

/// `nb._apply_platt`. The `a == 1 && b == 0` short-circuit is reproduced because it makes
/// identity calibration exactly a no-op rather than a round-trip through logit/sigmoid.
@inline(__always)
func auraApplyPlatt(_ raw: Double, a: Double, b: Double) -> Double {
    if a == 1.0 && b == 0.0 { return raw }
    return auraSigmoid(a * auraLogit(raw) + b)
}

/// Python's built-in `sum()` over floats — **which is not a naive accumulation loop.**
///
/// Since CPython 3.12 (gh-100425) `sum()` applies Neumaier (improved Kahan–Babuška)
/// compensated summation to float inputs. `nb._softmax` computes its denominator as
/// `z = sum(e.values())`, so a port that writes the obvious `for v in e { z += v }` gets a
/// *different* `z` — by one ulp — and therefore probabilities that differ in the last bit.
///
/// Measured on this repo's model, fixture case `two_chars` ("ok"):
///
///     naive      z = 1.2370900908296718
///     sum()      z = 1.237090090829672
///     probs[escalating]  naive 0.8083485652442144  vs Python 0.8083485652442142
///
/// That is 2.22e-16, comfortably inside the fixture's 1e-9 tolerance for `probs`, so it is
/// invisible to a pass/fail check — and it stays invisible right up until someone tightens
/// the tolerance or compares serialized output byte-for-byte. Reproducing the compensation
/// costs three extra flops per class and makes the port bit-identical instead of merely
/// within tolerance.
///
/// NOTE: this applies **only** where Python uses `sum()` over floats.
/// `InferenceModel.log_scores` and `raw_score` accumulate with an explicit `s += …` loop,
/// which is naive on both sides, so those must NOT use this function. `raw_score`'s
/// `n = sum(feats.values())` is a sum over *ints*, where CPython uses exact integer
/// arithmetic and no compensation applies. See the call sites.
///
/// Mirrors `auraPythonSum` in the Kotlin port
/// (`android/classifier/src/main/kotlin/com/jasper/aura/classifier/AuraClassifier.kt`).
@inline(__always)
func auraPythonSum(_ values: [Double]) -> Double {
    var s = 0.0
    var c = 0.0
    for x in values {
        let t = s + x
        c += abs(s) >= abs(x) ? (s - t) + x : (x - t) + s
        s = t
    }
    return s + c
}

// MARK: - Feature keys

/// Features are keyed by their **exact UTF-8 bytes**, not by `String`.
///
/// Swift `String` equality and hashing use Unicode *canonical equivalence*, so
/// `"e\u{0301}"` and `"\u{00E9}"` are the same dictionary key in Swift but two different
/// keys in a Python `dict`. With `String` keys the Swift feature table would silently
/// merge counts that Python keeps apart, and would hit `fll` entries Python would miss.
/// Byte keys eliminate the whole class of bug, and avoid a `String` allocation per n-gram.
public typealias AuraFeatureKey = [UInt8]

// MARK: - Featurizer

/// Port of `classifier/src/featurize.py`.
///
/// Emission order is load-bearing and is preserved exactly: word unigrams in
/// first-occurrence order, then word bigrams, then char 3-, 4- and 5-grams left to right.
/// Python `dict` is insertion-ordered and `InferenceModel.log_scores` accumulates
/// `s += ll * w` in that order; reproducing the order makes the accumulated double sum
/// bit-identical rather than merely close.
public enum AuraFeaturizer {

    /// The featurizer parameters this file implements literally. Checked against the
    /// model's `feature_config` at load time.
    public static let tokenPattern = "[a-z0-9']+"
    public static let charNGrams   = [3, 4, 5]
    public static let wordNGrams   = [1, 2]
    public static let padChar      = " "
    /// `featurize.FEATURE_SCHEMA_VERSION`. A model trained with a newer featurizer than
    /// this build implements must be rejected, not scored.
    ///
    /// v3 adds `s:` structural features (punctuation runs, elongation) — see
    /// `structuralFeatures` and `classifier/src/featurize.py`'s "Typo/noise robustness"
    /// section. A v2 model still loads and scores correctly under this build: `structural
    /// Features` just emits keys absent from that model's vocabulary, dropped by closed-
    /// vocab filtering like any other OOV feature. The rejected direction is the other one —
    /// see the `unsupportedFeatureConfig` check in `AuraNBModel.init`.
    public static let schemaVersion = 3

    /// Hard ceiling on input size in Unicode scalars; longer input is truncated to its
    /// first `maxInputScalars` scalars before featurization.
    ///
    /// Featurization is O(n) in scalars with a ~3x constant (three char-gram widths). A
    /// hostile multi-megabyte paste would otherwise allocate tens of millions of feature
    /// keys inside a keyboard extension, which lives under a hard memory cap and is
    /// jetsam-killed when it exceeds it. 4096 is 8x `TextRingBuffer.capacity` (512), so
    /// this never fires on the production path.
    ///
    /// Truncation is by scalar, not by grapheme, so it is deterministic and is mirrored in
    /// tools/parity/swift_reference.py. It does not affect parity.
    public static let maxInputScalars = 4096

    /// Python `re`'s `\s` for `str` patterns, enumerated (29 code points). Verified equal
    /// to `str.isspace()` over the entire scalar range by
    /// `swift_reference.test_whitespace_set_matches_python()`, so this one predicate covers
    /// both the `re.sub(r"\s+", " ", …)` and the `.strip()` inside `featurize.normalize`.
    ///
    /// This is NOT `CharacterSet.whitespacesAndNewlines` (which omits U+001C–U+001F).
    /// Do not substitute Foundation's set here.
    @inline(__always)
    public static func isPythonWhitespace(_ v: UInt32) -> Bool {
        switch v {
        case 0x09, 0x0A, 0x0B, 0x0C, 0x0D,
             0x1C, 0x1D, 0x1E, 0x1F,
             0x20, 0x85, 0xA0,
             0x1680,
             0x2000...0x200A,
             0x2028, 0x2029, 0x202F, 0x205F,
             0x3000:
            return true
        default:
            return false
        }
    }

    /// `[a-z0-9']` — ASCII only, applied to the ALREADY-LOWERCASED string.
    /// The apostrophe U+0027 is KEPT inside the token. (The previous Swift split words on
    /// `CharacterSet.punctuationCharacters`, which contains U+0027, so "i'm" became
    /// ["i", "m"] where Python keeps "i'm". Non-ASCII letters are not tokens in either.)
    @inline(__always)
    public static func isWordScalar(_ v: UInt32) -> Bool {
        (v >= 0x61 && v <= 0x7A) || (v >= 0x30 && v <= 0x39) || v == 0x27
    }

    /// U+0020, built through the non-failable `Unicode.Scalar(UInt8)` initializer:
    /// `Unicode.Scalar(0x20)!` is ambiguous between the failable UInt32/UInt16 overloads
    /// and the non-failable UInt8 one.
    public static let space = Unicode.Scalar(UInt8(0x20))

    @inline(__always)
    public static func appendUTF8(_ scalar: Unicode.Scalar, to out: inout [UInt8]) {
        UTF8.encode(scalar) { out.append($0) }
    }

    /// Port of `featurize.structural_features` — punctuation runs, letter elongation, mixed
    /// `!?` punctuation. Deliberately NOT ported: Python's caps-ratio/"shouting" feature,
    /// pulled before it shipped because reading letter case conflicts with this file's own
    /// case-folding discipline (`text.lowercased()` below) — see `featurize.py`'s "Typo/noise
    /// robustness" section.
    ///
    /// Operates on the scalars of the ORIGINAL `text` argument, not the lowercased/truncated
    /// `scalars` computed inside `featurize` — matching Python's `structural_features(text)`
    /// call site, which receives the untouched parameter. None of these features depend on
    /// case, and the fixture cases are all short enough that `maxInputScalars` truncation
    /// never applies, but matching the untruncated/uncased input exactly is what keeps this
    /// comparable to Python rather than merely close.
    ///
    /// STRICTLY EVIDENCE-BASED, same as Python: nothing fires for "nothing notable", and
    /// there is deliberately no length feature — either would reintroduce, through this side
    /// door, the exact defect closed-vocab scoring exists to prevent (a score that drifts
    /// with input length/presence alone rather than with matched content). See nb.py's
    /// `test_out_of_vocabulary_text_does_not_drift_with_length`.
    public static func structuralFeatures(_ text: String) -> [AuraFeatureKey] {
        var feats: [AuraFeatureKey] = []
        let cps = Array(text.unicodeScalars)

        func bucket(_ n: Int) -> String {
            if n < 2 { return "1" }
            if n < 3 { return "2" }
            return "3plus"
        }
        func key(_ s: String) -> AuraFeatureKey { Array(s.utf8) }

        var exclMax = 0, questMax = 0
        var run = 0, runValue: UInt32 = 0
        for s in cps {
            if s.value == 0x21 || s.value == 0x3F {           // "!" or "?"
                if s.value == runValue { run += 1 } else { run = 1; runValue = s.value }
                if s.value == 0x21 { exclMax = max(exclMax, run) }
                if s.value == 0x3F { questMax = max(questMax, run) }
            } else {
                run = 0; runValue = 0
            }
        }
        if exclMax >= 1 { feats.append(key("s:excl_run_\(bucket(exclMax))")) }
        if questMax >= 1 { feats.append(key("s:quest_run_\(bucket(questMax))")) }

        // Mixed "!?"/"?!": both characters present, and two of {!, ?} separated by only
        // Python-whitespace somewhere.
        var mixedAdjacent = false
        var i = 0
        while i < cps.count {
            if cps[i].value == 0x21 || cps[i].value == 0x3F {
                var j = i + 1
                while j < cps.count, isPythonWhitespace(cps[j].value) { j += 1 }
                if j < cps.count, cps[j].value == 0x21 || cps[j].value == 0x3F {
                    mixedAdjacent = true
                    break
                }
            }
            i += 1
        }
        let hasExcl = cps.contains { $0.value == 0x21 }
        let hasQuest = cps.contains { $0.value == 0x3F }
        if mixedAdjacent, hasExcl, hasQuest { feats.append(key("s:mixed_punct")) }

        // Elongation: an ASCII letter repeated 3+ times in a row, matching Python's
        // `re.compile(r"([a-zA-Z])\1{2,}")` EXACTLY — including that it is case-SENSITIVE.
        // A regex backreference requires the literal same character, not a case-folded
        // equivalent: "SoOoO" does not match (alternating case = different characters to a
        // backreference) even though "sooo"/"SOOO" both do (uniform case within the run).
        // Folding case here would silently diverge from Python.
        var letterRun = 0
        var letterRunValue: UInt32 = 0
        var elongated = false
        for s in cps {
            let v = s.value
            let isLetter = (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
            if isLetter, v == letterRunValue {
                letterRun += 1
            } else if isLetter {
                letterRun = 1; letterRunValue = v
            } else {
                letterRun = 0; letterRunValue = 0
            }
            if letterRun >= 3 { elongated = true; break }
        }
        if elongated { feats.append(key("s:elongated")) }

        return feats
    }

    /// Ordered feature multiset — `(key, weight)` in Python dict insertion order.
    ///
    /// Returning an array rather than a `Dictionary` is deliberate. Swift `Dictionary`
    /// iteration order is randomized per process, so summing log-likelihoods over a
    /// dictionary makes the score non-reproducible between runs of the same binary.
    ///
    /// - Parameter binary: `feature_config.binary`. When true every weight is 1
    ///   (presence), matching `featurize(text, binary=True)`.
    public static func featurize(_ text: String, binary: Bool) -> [(key: AuraFeatureKey, weight: Int)] {
        var order: [AuraFeatureKey] = []
        var counts: [Int] = []
        var index: [AuraFeatureKey: Int] = [:]

        func bump(_ key: AuraFeatureKey) {
            if let i = index[key] {
                counts[i] += 1
            } else {
                index[key] = order.count
                order.append(key)
                counts.append(1)
            }
        }

        // featurize.py lowercases in tokenize_words() and again in normalize(); one call
        // is equivalent. Swift `lowercased()` and Python `str.lower()` both apply full,
        // locale-independent Unicode case mapping.
        let lowered = text.lowercased()

        // Deterministic size guard — see maxInputScalars.
        var scalars = Array(lowered.unicodeScalars)
        if scalars.count > maxInputScalars {
            scalars = Array(scalars.prefix(maxInputScalars))
        }

        // ---- word unigrams + bigrams: _TOKEN_RE.findall(text.lower()) ----
        var words: [[UInt8]] = []
        var current: [UInt8] = []
        for s in scalars {
            if isWordScalar(s.value) {
                current.append(UInt8(s.value))   // 1 ASCII byte by construction
            } else if !current.isEmpty {
                words.append(current)
                current = []
            }
        }
        if !current.isEmpty { words.append(current) }

        for w in words {
            var key: [UInt8] = [0x77, 0x3A]                 // "w:"
            key.append(contentsOf: w)
            bump(key)
        }
        if words.count >= 2 {
            for i in 0..<(words.count - 1) {
                var key: [UInt8] = [0x77, 0x62, 0x3A]       // "wb:"
                key.append(contentsOf: words[i])
                key.append(0x5F)                            // "_"
                key.append(contentsOf: words[i + 1])
                bump(key)
            }
        }

        // ---- char n-grams over normalize(text) = " " + collapse_ws(lower).strip() + " " ----
        // `_WS_RE.sub(" ", s)` collapses every whitespace RUN to one U+0020; `.strip()`
        // then removes the at-most-one leading and trailing space that leaves.
        var collapsed: [Unicode.Scalar] = []
        var inWhitespaceRun = false
        for s in scalars {
            if isPythonWhitespace(s.value) {
                if !inWhitespaceRun {
                    collapsed.append(space)
                    inWhitespaceRun = true
                }
            } else {
                collapsed.append(s)
                inWhitespaceRun = false
            }
        }
        var lo = 0
        var hi = collapsed.count
        while lo < hi, collapsed[lo].value == 0x20 { lo += 1 }
        while hi > lo, collapsed[hi - 1].value == 0x20 { hi -= 1 }

        // Python indexes `s` by CODE POINT, not by grapheme cluster. `Character` is a
        // grapheme cluster in Swift, so an emoji or a combining sequence would be one
        // Character but several code points — never touch `Character` here.
        var sScalars: [Unicode.Scalar] = []
        sScalars.reserveCapacity(hi - lo + 2)
        sScalars.append(space)
        if lo < hi { sScalars.append(contentsOf: collapsed[lo..<hi]) }
        sScalars.append(space)

        // Byte offset of every scalar boundary, so each slice is O(1) and byte-exact.
        var bytes: [UInt8] = []
        var offsets: [Int] = []
        offsets.reserveCapacity(sScalars.count + 1)
        for s in sScalars {
            offsets.append(bytes.count)
            appendUTF8(s, to: &bytes)
        }
        offsets.append(bytes.count)

        let n0 = sScalars.count
        for n in charNGrams {
            guard n0 >= n else { continue }
            let prefix: [UInt8] = [0x63, UInt8(0x30 + n), 0x3A]   // "c3:" / "c4:" / "c5:"
            for i in 0...(n0 - n) {
                var key = prefix
                key.append(contentsOf: bytes[offsets[i]..<offsets[i + n]])
                bump(key)
            }
        }

        // Structural features read the ORIGINAL `text`, not `lowered`/`scalars` — see
        // structuralFeatures' doc for why (matches Python's call site exactly).
        for key in structuralFeatures(text) { bump(key) }

        var out: [(key: AuraFeatureKey, weight: Int)] = []
        out.reserveCapacity(order.count)
        for i in order.indices {
            // Tuple element labels are spelled out: Swift will not always widen an
            // unlabeled tuple into a labeled one inside a generic container.
            out.append((key: order[i], weight: binary ? 1 : counts[i]))
        }
        return out
    }

    /// Debug/test view with `String` keys. Used only for comparing against Python
    /// fixtures — never for scoring (see `AuraFeatureKey`).
    public static func featurizeStrings(_ text: String, binary: Bool) -> [(key: String, weight: Int)] {
        featurize(text, binary: binary).map {
            (key: String(decoding: $0.key, as: UTF8.self), weight: $0.weight)
        }
    }
}

// MARK: - Load errors

public enum AuraModelLoadError: Error, Equatable, CustomStringConvertible {
    case resourceNotFound(name: String)
    case unreadable(reason: String)
    case malformedJSON(reason: String)
    case unsupportedSchemaVersion(found: Int, maxSupported: Int)
    /// The model was trained with a featurizer this build does not implement.
    case unsupportedFeatureConfig(field: String, expected: String, found: String)
    /// `scoring.method` names a formula this build does not implement.
    case unsupportedScoringMethod(found: String)
    /// `scoring.calibration.method` names a map this build does not implement.
    case unsupportedCalibrationMethod(found: String)
    case duplicateClass(name: String)
    case missingLogPrior(cls: String)
    case missingDefaultLL(cls: String)
    case emptyLikelihoods(cls: String)
    case nonFiniteParameter(cls: String)
    /// `scoring.neutral_class` is not in `classes`, or no `scoring.risk_classes` are.
    case scoringClassesUnresolvable(neutral: String, risk: [String], classes: [String])
    case unknown

    public var description: String {
        switch self {
        case .resourceNotFound(let n):
            return "resourceNotFound(\(n))"
        case .unreadable(let r):
            return "unreadable(\(r))"
        case .malformedJSON(let r):
            return "malformedJSON(\(r))"
        case .unsupportedSchemaVersion(let f, let m):
            return "unsupportedSchemaVersion(found: \(f), maxSupported: \(m))"
        case .unsupportedFeatureConfig(let field, let e, let f):
            return "unsupportedFeatureConfig(\(field): expected \(e), found \(f))"
        case .unsupportedScoringMethod(let f):
            return "unsupportedScoringMethod(\(f))"
        case .unsupportedCalibrationMethod(let f):
            return "unsupportedCalibrationMethod(\(f))"
        case .duplicateClass(let n):
            return "duplicateClass(\(n))"
        case .missingLogPrior(let c):
            return "missingLogPrior(\(c))"
        case .missingDefaultLL(let c):
            return "missingDefaultLL(\(c))"
        case .emptyLikelihoods(let c):
            return "emptyLikelihoods(\(c))"
        case .nonFiniteParameter(let c):
            return "nonFiniteParameter(\(c))"
        case .scoringClassesUnresolvable(let n, let r, let c):
            return "scoringClassesUnresolvable(neutral: \(n), risk: \(r), classes: \(c))"
        case .unknown:
            return "unknown"
        }
    }
}

// MARK: - Model

/// Decoded, inference-ready model. Parallel arrays indexed by class position, in the
/// order `classes` appears in the JSON — that order is Python's `sorted()` order and is
/// what `InferenceModel` iterates, so preserving it keeps float accumulation identical.
public struct AuraNBModel {

    /// Highest `schema_version` this build understands. v0 files carry no version.
    public static let maxSchemaVersion = 2
    public static let scoringMethod = "length_normalized_logodds"
    public static let calibrationMethod = "platt_logit"

    public let classNames: [String]
    public let logPrior: [Double]
    public let defaultLL: [Double]
    public let fll: [[AuraFeatureKey: Double]]
    public let vocabSize: Int

    /// `feature_config.binary` — presence features rather than raw counts.
    public let binary: Bool
    /// `feature_config.closed_vocab` — drop features absent from every class's `fll`.
    public let closedVocab: Bool
    /// Union of every class's `fll` keys. Only populated when `closedVocab` is true.
    public let vocab: Set<AuraFeatureKey>

    /// Resolved index of `scoring.neutral_class` in `classNames`.
    public let neutralIndex: Int
    /// Resolved indices of `scoring.risk_classes`, in the order the JSON lists them.
    public let riskIndices: [Int]
    /// `scoring.threshold` — the nudge operating point. Read it; do not hardcode one.
    public let threshold: Double
    /// `scoring.calibration` — Platt-in-logit-space parameters. (1, 0) is identity.
    public let calibrationA: Double
    public let calibrationB: Double
    /// `scoring.min_matched_features` — evidence floor. Texts producing fewer matched
    /// features than this never nudge, regardless of score. 0 (the default for models that
    /// predate the field) disables the floor. See the classifier false-positive report.
    public let minMatchedFeatures: Int

    // MARK: JSON shape

    private struct RawFeatureConfig: Decodable {
        let schemaVersion: Int?
        let tokenPattern: String?
        let lowercase: Bool?
        let charNgrams: [Int]?
        let wordNgrams: [Int]?
        let padChar: String?
        let binary: Bool?
        let closedVocab: Bool?

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case tokenPattern  = "token_pattern"
            case lowercase
            case charNgrams    = "char_ngrams"
            case wordNgrams    = "word_ngrams"
            case padChar       = "pad_char"
            case binary
            case closedVocab   = "closed_vocab"
        }
    }

    private struct RawCalibration: Decodable {
        let method: String?
        let a: Double?
        let b: Double?
    }

    private struct RawScoring: Decodable {
        let method: String?
        let neutralClass: String?
        let riskClasses: [String]?
        let threshold: Double?
        let minMatchedFeatures: Int?
        let calibration: RawCalibration?

        enum CodingKeys: String, CodingKey {
            case method
            case neutralClass = "neutral_class"
            case riskClasses  = "risk_classes"
            case threshold
            case minMatchedFeatures = "min_matched_features"
            case calibration
        }
    }

    private struct Raw: Decodable {
        let schemaVersion: Int?
        let classes: [String]
        let logPrior: [String: Double]
        let defaultLL: [String: Double]
        let fll: [String: [String: Double]]
        let vocabSize: Int?
        let featureConfig: RawFeatureConfig?
        let scoring: RawScoring?

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case classes
            case logPrior      = "log_prior"
            case defaultLL     = "default_ll"
            case fll
            case vocabSize     = "vocab_size"
            case featureConfig = "feature_config"
            case scoring
        }
    }

    // MARK: Load

    public init(data: Data) throws {
        let raw: Raw
        do {
            raw = try JSONDecoder().decode(Raw.self, from: data)
        } catch {
            throw AuraModelLoadError.malformedJSON(reason: "\(error)")
        }

        if let v = raw.schemaVersion, v > Self.maxSchemaVersion {
            throw AuraModelLoadError.unsupportedSchemaVersion(found: v,
                                                              maxSupported: Self.maxSchemaVersion)
        }

        // --- featurizer contract: fail loudly rather than score noise (KNOWN-1) ---
        // Defaults mirror nb.InferenceModel: `fc = m.get("feature_config") or feature_config()`,
        // i.e. an absent block means binary=true, closed_vocab=true.
        let fc = raw.featureConfig
        if let v = fc?.schemaVersion, v > AuraFeaturizer.schemaVersion {
            throw AuraModelLoadError.unsupportedFeatureConfig(
                field: "schema_version",
                expected: "<= \(AuraFeaturizer.schemaVersion)", found: "\(v)")
        }
        if let p = fc?.tokenPattern, p != AuraFeaturizer.tokenPattern {
            throw AuraModelLoadError.unsupportedFeatureConfig(
                field: "token_pattern", expected: AuraFeaturizer.tokenPattern, found: p)
        }
        if let l = fc?.lowercase, l != true {
            throw AuraModelLoadError.unsupportedFeatureConfig(
                field: "lowercase", expected: "true", found: "\(l)")
        }
        if let c = fc?.charNgrams, c != AuraFeaturizer.charNGrams {
            throw AuraModelLoadError.unsupportedFeatureConfig(
                field: "char_ngrams", expected: "\(AuraFeaturizer.charNGrams)", found: "\(c)")
        }
        if let w = fc?.wordNgrams, w != AuraFeaturizer.wordNGrams {
            throw AuraModelLoadError.unsupportedFeatureConfig(
                field: "word_ngrams", expected: "\(AuraFeaturizer.wordNGrams)", found: "\(w)")
        }
        if let p = fc?.padChar, p != AuraFeaturizer.padChar {
            throw AuraModelLoadError.unsupportedFeatureConfig(
                field: "pad_char", expected: "\"\(AuraFeaturizer.padChar)\"", found: "\"\(p)\"")
        }
        let binary = fc?.binary ?? true
        let closedVocab = fc?.closedVocab ?? true

        if let method = raw.scoring?.method, method != Self.scoringMethod {
            throw AuraModelLoadError.unsupportedScoringMethod(found: method)
        }
        if let calMethod = raw.scoring?.calibration?.method, calMethod != Self.calibrationMethod {
            throw AuraModelLoadError.unsupportedCalibrationMethod(found: calMethod)
        }

        // --- classes, priors, likelihoods (file order preserved, never re-sorted) ---
        var seen = Set<String>()
        for name in raw.classes {
            if !seen.insert(name).inserted {
                throw AuraModelLoadError.duplicateClass(name: name)
            }
        }

        var priors: [Double] = []
        var defaults: [Double] = []
        var tables: [[AuraFeatureKey: Double]] = []
        var vocabUnion = Set<AuraFeatureKey>()

        for name in raw.classes {
            guard let p = raw.logPrior[name] else {
                throw AuraModelLoadError.missingLogPrior(cls: name)
            }
            guard let d = raw.defaultLL[name] else {
                throw AuraModelLoadError.missingDefaultLL(cls: name)
            }
            guard let table = raw.fll[name], !table.isEmpty else {
                throw AuraModelLoadError.emptyLikelihoods(cls: name)
            }
            guard p.isFinite, d.isFinite else {
                throw AuraModelLoadError.nonFiniteParameter(cls: name)
            }
            var byteTable: [AuraFeatureKey: Double] = [:]
            byteTable.reserveCapacity(table.count)
            for (feature, ll) in table {
                guard ll.isFinite else {
                    throw AuraModelLoadError.nonFiniteParameter(cls: name)
                }
                let key = Array(feature.utf8)
                byteTable[key] = ll
                if closedVocab { vocabUnion.insert(key) }
            }
            priors.append(p)
            defaults.append(d)
            tables.append(byteTable)
        }

        // --- scoring class resolution (defaults mirror nb.py's module constants) ---
        let neutralName = raw.scoring?.neutralClass ?? "neutral"
        let riskNames = raw.scoring?.riskClasses ?? ["escalating", "high_regret_risk"]
        guard let nIdx = raw.classes.firstIndex(of: neutralName) else {
            throw AuraModelLoadError.scoringClassesUnresolvable(
                neutral: neutralName, risk: riskNames, classes: raw.classes)
        }
        // `max(per[c] for c in risk_classes if c in per)` — risk classes absent from the
        // model are skipped, but an empty result would raise in Python. Reject at load.
        let rIdx = riskNames.compactMap { raw.classes.firstIndex(of: $0) }
        guard !rIdx.isEmpty else {
            throw AuraModelLoadError.scoringClassesUnresolvable(
                neutral: neutralName, risk: riskNames, classes: raw.classes)
        }

        self.classNames    = raw.classes
        self.logPrior      = priors
        self.defaultLL     = defaults
        self.fll           = tables
        self.vocabSize     = raw.vocabSize ?? 0
        self.binary        = binary
        self.closedVocab   = closedVocab
        self.vocab         = vocabUnion
        self.neutralIndex  = nIdx
        self.riskIndices   = rIdx
        self.threshold     = raw.scoring?.threshold ?? 0.60
        self.calibrationA  = raw.scoring?.calibration?.a ?? 1.0
        self.calibrationB  = raw.scoring?.calibration?.b ?? 0.0
        self.minMatchedFeatures = raw.scoring?.minMatchedFeatures ?? 0
    }
}

// MARK: - Result

/// Full inference output. `logScores` and `probabilities` are parallel to `classes`.
public struct ClassificationResult {
    public let classes: [String]
    public let logScores: [Double]
    public let probabilities: [Double]
    /// argmax over probabilities.
    public let predictedClass: String
    /// Max posterior probability. NB posteriors saturate badly on long text — prefer
    /// `score` for any decision. See tools/parity/README.md.
    public let confidence: Double
    /// Uncalibrated nudge score in (0, 1). 0.5 means "no in-vocabulary evidence".
    public let rawScore: Double
    /// Calibrated nudge score in (0, 1) — this is `AuraSignal.escalationScore`.
    public let score: Double
    /// Number of features retained after the closed-vocabulary filter.
    public let featureCount: Int

    public func probability(of cls: String) -> Double {
        guard let i = classes.firstIndex(of: cls) else { return 0.0 }
        return probabilities[i]
    }
}

// MARK: - Detector protocol

/// Implemented by both the real classifier and the fallback so the host and tests can tell
/// which one is running. `AuraKeyboardController` currently infers this with
/// `classifier is StubClassifier`; `ruleID` / `isFallback` make it explicit.
public protocol EscalationDetecting {
    /// Nudge score. For `AuraClassifier` this is in (0, 1) with 0.5 = no evidence.
    func score(text: String) -> Double

    /// The score, plus whether there was enough evidence to trust it.
    ///
    /// The model declares `scoring.min_matched_features`, and `nudge(text:)`
    /// has always honoured it — but the SHIPPING path samples through
    /// `score(text:)`, which does not, so the floor the model ships was never
    /// applied to a single real nudge (found 2026-08-15). Either the floor
    /// matters, in which case the live path must use it, or it does not, in
    /// which case shipping it is noise. It matters: its whole purpose is to
    /// stop short and half-typed texts producing confident scores from a
    /// handful of features, which is the dominant mid-typing false positive.
    ///
    /// One featurisation, not two — the reason this returns a pair instead of
    /// exposing a separate `meetsEvidenceFloor(text:)`. This runs on the main
    /// thread of a memory-capped extension every few seconds.
    func scoredSample(text: String) -> (score: Double, hasEnoughEvidence: Bool)
    /// Goes straight into `AuraSignal.ruleID`.
    var ruleID: String { get }
    /// True when this detector is NOT the trained model.
    var isFallback: Bool { get }
    /// The operating point this detector expects the host to compare `score` against.
    var nudgeThreshold: Double { get }
}

extension EscalationDetecting {
    /// A detector that declares no evidence floor always has enough of it.
    /// `StubClassifier` scores from length alone and has nothing to count.
    public func scoredSample(text: String) -> (score: Double, hasEnoughEvidence: Bool) {
        (score(text: text), true)
    }

    public var ruleID: String { "unknown" }
    public var isFallback: Bool { false }
    public var nudgeThreshold: Double { 0.60 }
}

// MARK: - Classifier

/// Port of `nb.InferenceModel`. The four steps below are reproduced in the same order and
/// with the same arithmetic as the Python.
public final class AuraClassifier: EscalationDetecting {

    public let model: AuraNBModel

    public var ruleID: String { "nb-v0" }
    public var isFallback: Bool { false }
    public var nudgeThreshold: Double { model.threshold }

    public init(model: AuraNBModel) {
        self.model = model
    }

    public convenience init(data: Data) throws {
        let decoded = try AuraNBModel(data: data)
        self.init(model: decoded)
        auraDiag(.modelLoaded)
    }

    public convenience init(contentsOf url: URL) throws {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw AuraModelLoadError.unreadable(reason: "\(error)")
        }
        try self.init(data: data)
    }

    /// Throwing bundle loader — use this when you want to know *why* loading failed.
    /// `resource` and `extension` deliberately have NO default values: a defaulted
    /// `init(bundle:) throws` would be ambiguous against the failable `init?(bundle:)`
    /// below at every call site.
    public convenience init(bundle: Bundle, resource: String, extension ext: String) throws {
        guard let url = bundle.url(forResource: resource, withExtension: ext) else {
            throw AuraModelLoadError.resourceNotFound(name: "\(resource).\(ext)")
        }
        try self.init(contentsOf: url)
    }

    /// Source-compatible failable initializer. Prefer `AuraClassifier.load(bundle:)`,
    /// which reports the failure reason instead of swallowing it.
    ///
    /// NOTE: nothing on `self` is touched before delegation. The previous revision called
    /// `os_log(…, log: log, …)` — an instance property — *before* `self.init`, which is a
    /// hard compile error ("'self' used before 'self.init' call").
    public convenience init?(bundle: Bundle = Bundle.main) {
        do {
            try self.init(bundle: bundle, resource: "nb_v0", extension: "json")
        } catch {
            auraDiag(.modelLoadFailed)
            return nil
        }
    }

    // MARK: Step 1 — features

    /// `InferenceModel.features`: featurize, then (closed vocab) drop anything absent from
    /// every class's `fll`. Order is preserved throughout, as Python's dict comprehension
    /// preserves it.
    public func features(_ text: String) -> [(key: AuraFeatureKey, weight: Int)] {
        let feats = AuraFeaturizer.featurize(text, binary: model.binary)
        guard model.closedVocab else { return feats }
        return feats.filter { model.vocab.contains($0.key) }
    }

    // MARK: Steps 2–4 — log-scores, posterior, nudge score

    public func classify(_ text: String) -> ClassificationResult {
        classify(features: features(text))
    }

    public func classify(features feats: [(key: AuraFeatureKey, weight: Int)]) -> ClassificationResult {
        let n = model.classNames.count

        // --- log_scores ---
        var logScores = [Double](repeating: 0, count: n)
        for ci in 0..<n {
            var s = model.logPrior[ci]
            let table = model.fll[ci]
            let dflt = model.defaultLL[ci]
            for (key, weight) in feats {          // Python dict insertion order
                s += (table[key] ?? dflt) * Double(weight)
            }
            logScores[ci] = s
        }

        // --- probs: _softmax, iterated in class order ---
        var maxLog = logScores[0]
        for i in 1..<n where logScores[i] > maxLog { maxLog = logScores[i] }
        var expv = [Double](repeating: 0, count: n)
        for i in 0..<n { expv[i] = exp(logScores[i] - maxLog) }
        // `z = sum(e.values())` in nb._softmax. Python's `sum()` is Neumaier-compensated
        // over floats, so a naive `z += expv[i]` loop lands one ulp away. See auraPythonSum.
        // Iteration order is class order, matching the dict's insertion order.
        let z = auraPythonSum(expv)
        var probs = [Double](repeating: 0, count: n)
        for i in 0..<n { probs[i] = expv[i] / z }

        // --- predict: max(sorted(p), key=p.get) — scan class names ascending, first
        //     strict max wins, so ties resolve to the lexicographically smallest name. ---
        let ascending = model.classNames.indices.sorted {
            model.classNames[$0] < model.classNames[$1]
        }
        var best = ascending[0]
        for i in ascending.dropFirst() where probs[i] > probs[best] { best = i }

        // --- raw_score: length-normalized log-odds, priors DELIBERATELY EXCLUDED ---
        // raw = sigmoid( mean_ll[strongest risk class] - mean_ll[neutral] ).
        // 0 retained features ⇒ exactly 0.5, the no-evidence point.
        //
        // The previous Swift instead computed a class-weighted probability and then
        // multiplied it by an invented `(0.7 + 0.3 * confidence)` taper that had no Python
        // counterpart at all. Both are gone. The formula now lives in exactly one place
        // (nb.InferenceModel.raw_score / .score) and is mirrored here.
        var totalWeight = 0
        for (_, w) in feats { totalWeight += w }

        // Named with a `Value` suffix so they cannot shadow the `score(text:)` /
        // `rawScore(text:)` methods — shadowing is what produced the original
        // `let log = OSLog(...)` vs `log()` compile error.
        let rawScoreValue: Double
        if totalWeight == 0 {
            rawScoreValue = 0.5
        } else {
            var per = [Double](repeating: 0, count: n)
            for ci in 0..<n {
                var s = 0.0
                let table = model.fll[ci]
                let dflt = model.defaultLL[ci]
                for (key, weight) in feats {
                    s += (table[key] ?? dflt) * Double(weight)
                }
                per[ci] = s / Double(totalWeight)
            }
            var risk = per[model.riskIndices[0]]
            for i in model.riskIndices.dropFirst() where per[i] > risk { risk = per[i] }
            rawScoreValue = auraSigmoid(risk - per[model.neutralIndex])
        }

        // --- score: Platt map in logit space, fitted out-of-fold on the Python side.
        //     Strictly monotone, so it changes the NUMBER, not the ranking. ---
        let scoreValue = auraApplyPlatt(rawScoreValue,
                                        a: model.calibrationA, b: model.calibrationB)

        return ClassificationResult(
            classes: model.classNames,
            logScores: logScores,
            probabilities: probs,
            predictedClass: model.classNames[best],
            confidence: probs[best],
            rawScore: rawScoreValue,
            score: scoreValue,
            featureCount: feats.count
        )
    }

    // MARK: EscalationDetecting

    public func score(text: String) -> Double {
        classify(text).score
    }

    /// See `EscalationDetecting.scoredSample`. Features are computed once and
    /// used for both the floor and the score — `nudge(text:)` featurises twice
    /// because it predates this and is kept as the parity mirror of `nb.py`.
    ///
    /// `binary` is true in the shipped config, so every weight is 1 and the sum
    /// equals the count; the sum is used anyway, because that is what `nb.py`
    /// compares and a future non-binary model would otherwise diverge silently.
    public func scoredSample(text: String) -> (score: Double, hasEnoughEvidence: Bool) {
        let feats = features(text)
        guard model.minMatchedFeatures > 0 else {
            return (classify(features: feats).score, true)
        }
        let matched = feats.reduce(0) { $0 + $1.weight }
        return (classify(features: feats).score, matched >= model.minMatchedFeatures)
    }

    /// `InferenceModel.raw_score` — the uncalibrated score, for diagnostics and for
    /// re-fitting calibration.
    public func rawScore(text: String) -> Double {
        classify(text).rawScore
    }

    /// `InferenceModel.nudge`.
    ///
    /// Applies the evidence floor first: if fewer than `model.minMatchedFeatures` matched
    /// features are present, returns `false` regardless of score. This mirrors `nb.py`'s
    /// `InferenceModel.nudge` and stops short/prefix texts from producing unreliable high
    /// scores on very few features — the dominant cause of mid-typing false positives.
    public func nudge(text: String, threshold: Double? = nil) -> Bool {
        // Evidence floor: short texts with few matched features cannot be scored reliably.
        if model.minMatchedFeatures > 0 {
            let feats = features(text)
            let nMatched = feats.reduce(0) { $0 + $1.weight }
            if nMatched < model.minMatchedFeatures { return false }
        }
        return score(text: text) >= (threshold ?? model.threshold)
    }

    /// Debug/analytics view. Non-optional: once the model has loaded, classification of
    /// any input — including "" — succeeds. The previous revision returned `nil` for empty
    /// features and `score()` mapped that to 0.0, silently reporting "not escalating"
    /// for a state that is really "no evidence".
    public func classifyDetails(_ text: String) -> (cls: String, confidence: Double, score: Double) {
        let r = classify(text)
        return (r.predictedClass, r.confidence, r.score)
    }
}

// MARK: - Load outcome (observable fallback)

/// The result of trying to bring up the real classifier.
///
/// The keyboard previously fell back to `StubClassifier` with no way for the host app or a
/// test to detect it — the only tell was an os_log line that was itself wrong ("model not
/// found in bundle" when the file was present but the wrong schema). That is KNOWN-1's
/// second half: a silent substitution. `failureReason` makes it observable.
public enum AuraDetectorLoad {
    case model(AuraClassifier)
    case fallback(StubClassifier, reason: AuraModelLoadError)

    public var detector: EscalationDetecting {
        switch self {
        case .model(let c):       return c
        case .fallback(let s, _): return s
        }
    }

    public var isFallback: Bool {
        if case .fallback = self { return true }
        return false
    }

    /// Feed straight into `AuraSignal.ruleID` so analytics can never confuse stub output
    /// with model output.
    public var ruleID: String { detector.ruleID }

    public var failureReason: AuraModelLoadError? {
        if case .fallback(_, let r) = self { return r }
        return nil
    }
}

extension AuraClassifier {
    /// Preferred entry point for the keyboard: always returns a working detector AND the
    /// reason the real one could not be used.
    public static func load(bundle: Bundle = Bundle.main,
                     resource: String = "nb_v0",
                     extension ext: String = "json") -> AuraDetectorLoad {
        do {
            let classifier = try AuraClassifier(bundle: bundle, resource: resource, extension: ext)
            return .model(classifier)
        } catch let e as AuraModelLoadError {
            // The reason is returned to the caller in `.fallback(_, reason:)`, which is
            // where it belongs — structured, in-process, and not in the system log.
            auraDiag(.fellBackToStub)
            return .fallback(StubClassifier(), reason: e)
        } catch {
            auraDiag(.fellBackToStub)
            return .fallback(StubClassifier(), reason: .unknown)
        }
    }
}

// MARK: - Stub classifier (fallback when the model cannot be loaded)

/// Rule-based fallback. NOT the trained model — anything from this path is tagged
/// `stub-v0`. Behaviour is unchanged from the previous revision so the fallback's
/// characteristics do not shift while KNOWN-1 is being closed. Its heuristics are
/// over-broad and its score is on a different scale from `AuraClassifier.score`
/// (0 = neutral here, 0.5 = neutral there) — see the issues filed with this change.
public struct StubClassifier: EscalationDetecting {

    public init() {}

    public var ruleID: String { "stub-v0" }
    public var isFallback: Bool { true }
    public var nudgeThreshold: Double { 0.60 }

    private static let highRiskPatterns = [
        "never forgive", "hate you forever", "wish you were dead",
        "done with you", "never speak to you again", "ruined everything",
        "i wish", "you deserve", "i hate you", "you're the worst"
    ]

    private static let escalatingPatterns = [
        "you always", "you never", "i can't believe", "seriously",
        "what is wrong with", "why do you always", "i'm so done",
        "every time", "why can't you", "i'm tired of"
    ]

    public func score(text: String) -> Double {
        // Named `haystack`, not `lowercased`: a local named after a method it calls is the
        // shape of bug that broke the previous revision of this file.
        let haystack = text.lowercased()
        var value = 0.0

        for pattern in Self.highRiskPatterns where haystack.contains(pattern) {
            value = max(value, 0.85)
            break
        }

        if value < 0.7 {
            let hits = Self.escalatingPatterns.filter { haystack.contains($0) }.count
            value = max(value, Double(hits) * 0.2)
        }

        // NOTE: AuraKeyboardController.sampleOnce adds its own length bonus on top of
        // this, so message length is currently counted twice on the stub path.
        let lengthBonus = min(Double(text.count) / 1000.0, 0.15)
        value += lengthBonus

        return min(1.0, value)
    }
}
