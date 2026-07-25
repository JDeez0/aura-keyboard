//
//  AuraClassifier.swift
//  Aura Keyboard Extension
//
//  Lightweight content classifier for detecting escalating/high-regret-risk text.
//  Ports the Python Naive Bayes baseline (classifier/models/nb_v0.json) to pure Swift.
//  Features: word + character n-grams, no external dependencies, <1ms inference.
//
//  Model format (JSON):
//  {
//    "class_priors": { "neutral": 0.6, "escalating": 0.3, "high_regret_risk": 0.1 },
//    "feature_log_probs": {
//      "word_love": { "neutral": -2.1, "escalating": -1.8, "high_regret_risk": -3.0 },
//      ...
//    },
//    "feature_counts": 1234  // for Laplace smoothing
//  }
//

import Foundation
import OSLog

// MARK: - Signal structure (matches AuraKeyboardController)

struct AuraSignal: Codable {
    let timestamp: Date
    let escalationScore: Double      // 0.0 ... 1.0 (combined from classes)
    let ruleID: String               // which rule/version produced this
    let appBundleID: String?         // where the user is typing, if visible
    let messageLengthSnapshot: Int   // chars in buffer at sample time (context, not content)
}

// MARK: - Classification result

private enum AuraClass: String, CaseIterable {
    case neutral
    case escalating
    case highRegretRisk = "high_regret_risk"
}

private struct ClassificationResult {
    let predictedClass: AuraClass
    let confidence: Double  // normalized 0-1, max posterior probability
    let classProbs: [AuraClass: Double]  // normalized probabilities
}

// MARK: - Classifier protocol (matches AuraKeyboardController)

protocol EscalationDetecting {
    func score(text: String) -> Double   // 0.0 ... 1.0
}

// MARK: - Main classifier

class AuraClassifier: EscalationDetecting {
    
    private let log = OSLog(subsystem: "com.jasper.aura.keyboard", category: "classifier")
    
    // Model data
    private var classPriors: [AuraClass: Double] = [:]
    private var featureLogProbs: [String: [AuraClass: Double]] = [:]
    private var featureCount: Int = 0
    
    // Score weights for converting classes to 0-1 score
    private let classWeights: [AuraClass: Double] = [
        .neutral: 0.0,
        .escalating: 0.6,
        .highRegretRisk: 1.0
    ]
    
    // Feature extraction config
    private let wordNGramSizes = [1, 2]  // unigrams + bigrams
    private let charNGramSizes = [2, 3]  // 2-char + 3-char n-grams
    private let maxWordNGrams = 200      // cap to keep keyboard fast
    private let maxCharNGrams = 100
    
    // MARK: - Initialization
    
    /// Load model from JSON file in bundle
    convenience init?(bundle: Bundle = Bundle.main) {
        guard let modelURL = bundle.url(forResource: "nb_v0", withExtension: "json"),
              let data = try? Data(contentsOf: modelURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            os_log("Model file not found or invalid in bundle", log: log, type: .error)
            return nil
        }
        self.init(json: json)
    }
    
    /// Initialize from JSON dictionary (for testing/fallback)
    init?(json: [String: Any]) {
        // Parse class priors
        guard let priorsJSON = json["class_priors"] as? [String: Double] else {
            os_log("Missing class_priors in model JSON", log: log, type: .error)
            return nil
        }
        
        for (clsStr, prior) in priorsJSON {
            if let cls = AuraClass(rawValue: clsStr) {
                classPriors[cls] = log(prior)
            }
        }
        
        // Must have all three classes
        guard classPriors.count == AuraClass.allCases.count else {
            os_log("Incomplete class priors: %{public}@", log: log, type: .error, String(classPriors.count))
            return nil
        }
        
        // Parse feature log probabilities
        guard let featuresJSON = json["feature_log_probs"] as? [String: [String: Double]] else {
            os_log("Missing feature_log_probs in model JSON", log: log, type: .error)
            return nil
        }
        
        for (feature, classLogProbs) in featuresJSON {
            var logProbs: [AuraClass: Double] = [:]
            for (clsStr, logProb) in classLogProbs {
                if let cls = AuraClass(rawValue: clsStr) {
                    logProbs[cls] = logProb
                }
            }
            if logProbs.count == AuraClass.allCases.count {
                featureLogProbs[feature] = logProbs
            }
        }
        
        // Parse feature count for smoothing
        featureCount = json["feature_counts"] as? Int ?? 1000
        
        // Must have at least some features
        guard !featureLogProbs.isEmpty else {
            os_log("No features loaded from model", log: log, type: .error)
            return nil
        }
        
        os_log("Classifier loaded: %{public}d features", log: log, type: .info, featureLogProbs.count)
    }
    
    // MARK: - Feature extraction
    
    private func extractFeatures(from text: String) -> Set<String> {
        var features = Set<String>()
        let normalized = text.lowercased()
        
        // Word n-grams
        let words = normalized.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .flatMap { $0.components(separatedBy: .punctuationCharacters) }
            .filter { !$0.isEmpty }
        
        // Word unigrams + bigrams
        for n in wordNGramSizes {
            for i in 0...(max(0, words.count - n)) {
                let endIdx = min(i + n, words.count)
                if endIdx > i {
                    let gram = words[i..<endIdx].joined(separator: "_")
                    if !gram.isEmpty {
                        features.insert("w_\(gram)")
                    }
                }
            }
        }
        
        // Character n-grams (within words)
        for word in words.prefix(20) {  // limit to avoid too many features
            let chars = Array(word)
            for n in charNGramSizes {
                for i in 0...(max(0, chars.count - n)) {
                    let endIdx = min(i + n, chars.count)
                    if endIdx > i && endIdx <= chars.count {
                        let gram = String(chars[i..<endIdx])
                        if gram.count == n {
                            features.insert("c_\(gram)")
                        }
                    }
                }
            }
        }
        
        // Cap feature count for performance
        if features.count > maxWordNGrams + maxCharNGrams {
            features = Set(features.shuffled().prefix(maxWordNGrams + maxCharNGrams))
        }
        
        return features
    }
    
    // MARK: - Inference
    
    private func classify(_ text: String) -> ClassificationResult? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            // Empty text -> neutral
            return ClassificationResult(
                predictedClass: .neutral,
                confidence: 1.0,
                classProbs: [.neutral: 1.0, .escalating: 0.0, .highRegretRisk: 0.0]
            )
        }
        
        let features = extractFeatures(from: text)
        guard !features.isEmpty else {
            return nil
        }
        
        var logScores: [AuraClass: Double] = [:]
        
        // Naive Bayes: log P(class) + sum(log P(feature|class))
        for cls in AuraClass.allCases {
            var score = classPriors[cls] ?? -Double.infinity
            
            for feature in features {
                if let featureProbs = featureLogProbs[feature],
                   let logProb = featureProbs[cls] {
                    score += logProb
                } else {
                    // Laplace smoothing for unknown features
                    score += log(1.0 / Double(featureCount + 1))
                }
            }
            
            logScores[cls] = score
        }
        
        // Find predicted class (max log score)
        guard let (predictedClass, maxLogScore) = logScores.max(by: { $0.value < $1.value }) else {
            return nil
        }
        
        // Convert log scores to probabilities for confidence (log-sum-exp trick)
        var sumExp = 0.0
        for (_, score) in logScores {
            sumExp += exp(score - maxLogScore)
        }
        
        var classProbs: [AuraClass: Double] = [:]
        for (cls, score) in logScores {
            classProbs[cls] = exp(score - maxLogScore) / sumExp
        }
        
        let confidence = classProbs[predictedClass] ?? 0.0
        
        return ClassificationResult(
            predictedClass: predictedClass,
            confidence: confidence,
            classProbs: classProbs
        )
    }
    
    // MARK: - EscalationDetecting conformance
    
    func score(text: String) -> Double {
        guard let result = classify(text) else {
            return 0.0
        }
        
        // Weighted score: sum of (class_probability * class_weight)
        let weightedScore = AuraClass.allCases.reduce(0.0) { sum, cls in
            sum + (result.classProbs[cls] ?? 0.0) * (classWeights[cls] ?? 0.0)
        }
        
        // Confidence modulates: lower confidence -> slightly lower score
        let confidenceModulated = weightedScore * (0.7 + 0.3 * result.confidence)
        
        return min(1.0, max(0.0, confidenceModulated))
    }
    
    // MARK: - Utilities
    
    /// Get full classification details (for debugging/analytics)
    func classifyDetails(_ text: String) -> (class: String, confidence: Double, score: Double)? {
        guard let result = classify(text) else {
            return nil
        }
        return (
            class: result.predictedClass.rawValue,
            confidence: result.confidence,
            score: score(text: text)
        )
    }
}

// MARK: - Stub classifier (fallback when model not loaded)

struct StubClassifier: EscalationDetecting {
    
    private let highRiskPatterns = [
        "never forgive", "hate you forever", "wish you were dead",
        "done with you", "never speak to you again", "ruined everything",
        "i wish", "you deserve", "i hate you", "you're the worst"
    ]
    
    private let escalatingPatterns = [
        "you always", "you never", "i can't believe", "seriously",
        "what is wrong with", "why do you always", "i'm so done",
        "every time", "why can't you", "i'm tired of"
    ]
    
    func score(text: String) -> Double {
        let lowercased = text.lowercased()
        var score = 0.0
        
        // Check high-regret-risk patterns
        for pattern in highRiskPatterns {
            if lowercased.contains(pattern) {
                score = max(score, 0.85)
                break
            }
        }
        
        // Check escalating patterns
        if score < 0.7 {
            let escalatingCount = escalatingPatterns.filter { lowercased.contains($0) }.count
            score = max(score, Double(escalatingCount) * 0.2)
        }
        
        // Length heuristic (longer messages -> slightly higher baseline)
        let lengthBonus = min(Double(text.count) / 1000.0, 0.15)
        score += lengthBonus
        
        return min(1.0, score)
    }
}