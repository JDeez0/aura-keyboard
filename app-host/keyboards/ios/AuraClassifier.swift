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

enum AuraClass: String, CaseIterable {
    case neutral
    case escalating
    case highRegretRisk = "high_regret_risk"
}

struct AuraSignal {
    let predictedClass: AuraClass
    let confidence: Double  // normalized 0-1, max posterior probability
    let logScores: [AuraClass: Double]  // raw log probabilities
}

class AuraClassifier {
    // MARK: - Model data
    
    private var classPriors: [AuraClass: Double] = [:]
    private var featureLogProbs: [String: [AuraClass: Double]] = [:]
    private var featureCount: Int = 0
    
    // MARK: - Feature extraction config
    
    private let wordNGramSizes = [1, 2]  // unigrams + bigrams
    private let charNGramSizes = [2, 3]  // 2-char + 3-char n-grams
    private let maxWordNGrams = 200      // cap to keep keyboard fast
    private let maxCharNGrams = 100
    
    // MARK: - Initialization
    
    /// Load model from JSON file in bundle
    /// - Parameter bundle: Bundle containing the model file (use Bundle.main for host app, Bundle(for:) for extension)
    convenience init?(bundle: Bundle = Bundle.main) {
        guard let modelURL = bundle.url(forResource: "nb_v0", withExtension: "json"),
              let data = try? Data(contentsOf: modelURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        self.init(json: json)
    }
    
    /// Initialize from JSON dictionary (for testing/fallback)
    init?(json: [String: Any]) {
        // Parse class priors
        guard let priorsJSON = json["class_priors"] as? [String: Double] else {
            return nil
        }
        
        for (clsStr, prior) in priorsJSON {
            if let cls = AuraClass(rawValue: clsStr) {
                classPriors[cls] = log(prior)
            }
        }
        
        // Must have all three classes
        guard classPriors.count == AuraClass.allCases.count else {
            return nil
        }
        
        // Parse feature log probabilities
        guard let featuresJSON = json["feature_log_probs"] as? [String: [String: Double]] else {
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
            return nil
        }
    }
    
    // MARK: - Feature extraction
    
    /// Extract features from input text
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
                let gram = words[i..<min(i + n, words.count)].joined(separator: "_")
                if !gram.isEmpty {
                    features.insert("w_\(gram)")
                }
            }
        }
        
        // Character n-grams (within words)
        for word in words.prefix(20) {  // limit to avoid too many features
            for n in charNGramSizes {
                let chars = Array(word)
                for i in 0...(max(0, chars.count - n)) {
                    let gram = String(chars[i..<min(i + n, chars.count)])
                    if gram.count == n {
                        features.insert("c_\(gram)")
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
    
    /// Classify text and return signal
    func classify(_ text: String) -> AuraSignal? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            // Empty text -> neutral
            return AuraSignal(
                predictedClass: .neutral,
                confidence: 1.0,
                logScores: [.neutral: 0.0, .escalating: -Double.infinity, .highRegretRisk: -Double.infinity]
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
        guard let predictedClass = logScores.max(by: { $0.value < $1.value })?.key else {
            return nil
        }
        
        // Convert log scores to probabilities for confidence
        let maxLogScore = logScores[predictedClass] ?? 0.0
        var sumExp = 0.0
        for (_, score) in logScores {
            sumExp += exp(score - maxLogScore)  // log-sum-exp trick for numerical stability
        }
        
        let confidence = exp(logScores[predictedClass]! - maxLogScore) / sumExp
        
        return AuraSignal(
            predictedClass: predictedClass,
            confidence: confidence,
            logScores: logScores
        )
    }
    
    // MARK: - Utilities
    
    /// Check if signal indicates intervention needed
    func needsIntervention(_ signal: AuraSignal, threshold: Double = 0.6) -> Bool {
        // High-regret-risk always triggers
        if signal.predictedClass == .highRegretRisk && signal.confidence >= 0.5 {
            return true
        }
        // Escalating triggers at threshold
        if signal.predictedClass == .escalating && signal.confidence >= threshold {
            return true
        }
        return false
    }
}

// MARK: - Stub classifier (fallback when model not loaded)

class StubClassifier: AuraClassifier {
    override init?(json: [String: Any]) {
        // Stub: don't call super, just return nil in production
        super.init(json: [:])
    }
    
    override func classify(_ text: String) -> AuraSignal? {
        // Stub classifier: rule-based fallback
        let lowercased = text.lowercased()
        
        // Check for obvious high-regret-risk patterns
        let highRiskPatterns = [
            "never forgive", "hate you forever", "wish you were dead",
            "done with you", "never speak to you again", "ruined everything"
        ]
        
        let escalatingPatterns = [
            "you always", "you never", "i can't believe", "seriously",
            "what is wrong with", "why do you always", "i'm so done"
        ]
        
        for pattern in highRiskPatterns {
            if lowercased.contains(pattern) {
                return AuraSignal(
                    predictedClass: .highRegretRisk,
                    confidence: 0.8,
                    logScores: [.neutral: -2.0, .escalating: -1.0, .highRegretRisk: 0.0]
                )
            }
        }
        
        for pattern in escalatingPatterns {
            if lowercased.contains(pattern) {
                return AuraSignal(
                    predictedClass: .escalating,
                    confidence: 0.7,
                    logScores: [.neutral: -1.5, .escalating: 0.0, .highRegretRisk: -2.0]
                )
            }
        }
        
        // Default to neutral
        return AuraSignal(
            predictedClass: .neutral,
            confidence: 0.9,
            logScores: [.neutral: 0.0, .escalating: -2.0, .highRegretRisk: -3.0]
        )
    }
}