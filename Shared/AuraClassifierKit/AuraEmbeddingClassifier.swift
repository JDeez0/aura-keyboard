import Foundation

// MARK: - Embedding-Based Hostility Classifier

public class AuraEmbeddingClassifier {
    private let embedder: AuraEmbedder
    private let neutralAnchor: [Float]  // Mean embedding of neutral messages
    private let hostileAnchor: [Float]  // Mean embedding of hostile messages
    private let threshold: Float  // Decision boundary: score > threshold → hostile

    public enum ClassifierError: Error {
        case embeddingFailed(String)
        case anchorsMissing(String)
    }

    /// Initialize with embedder and pre-computed anchor embeddings.
    /// Anchors are 384-dim vectors representing typical neutral vs. hostile message semantics.
    public init(embedder: AuraEmbedder,
                neutralAnchor: [Float],
                hostileAnchor: [Float],
                threshold: Float = 0.5) throws {
        guard neutralAnchor.count == 384, hostileAnchor.count == 384 else {
            throw ClassifierError.anchorsMissing("Anchors must be 384-dimensional")
        }

        self.embedder = embedder
        self.neutralAnchor = neutralAnchor
        self.hostileAnchor = hostileAnchor
        self.threshold = threshold
    }

    // MARK: - Classification

    /// Classify message as hostile or neutral based on embedding similarity to anchors.
    /// Returns:
    /// - score: [0.0, 1.0], 0 = similar to neutral, 1 = similar to hostile
    /// - isHostile: score > threshold
    public func classify(_ text: String) throws -> (score: Float, isHostile: Bool) {
        // Compute embedding
        let embedding = try embedder.embed(text)

        // Compute similarity to both anchors (cosine similarity, [-1, 1] → normalized to [0, 1])
        let neutralSim = cosineSimilarity(embedding, neutralAnchor)
        let hostileSim = cosineSimilarity(embedding, hostileAnchor)

        // Score: how much "more hostile" than neutral (via sigmoid for smooth [0, 1] output)
        let logit = hostileSim - neutralSim
        let score = sigmoid(logit)
        let isHostile = score > threshold

        return (score: score, isHostile: isHostile)
    }

    // MARK: - Helpers: Similarity & Sigmoid

    /// Cosine similarity between two unit vectors: dot(a, b) / (||a|| * ||b||).
    /// Range: [-1.0, 1.0], where 1.0 = identical direction, -1.0 = opposite.
    private func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count else { return 0.0 }

        var dotProduct: Float = 0.0
        var normA: Float = 0.0
        var normB: Float = 0.0

        for i in 0..<a.count {
            dotProduct += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }

        let denom = sqrt(normA) * sqrt(normB)
        return denom > 1e-6 ? dotProduct / denom : 0.0
    }

    /// Logistic sigmoid: 1 / (1 + exp(-x)), maps ℝ → [0, 1].
    private func sigmoid(_ x: Float) -> Float {
        // Clamp to avoid overflow
        let clamped = max(-100.0, min(100.0, x))
        return 1.0 / (1.0 + exp(-clamped))
    }
}

// MARK: - Anchor Loading

extension AuraEmbeddingClassifier {
    /// Load pre-computed anchor embeddings from app bundle (JSON fixture).
    /// File format: { "neutral_anchor": [...], "hostile_anchor": [...] }
    public static func loadAnchors() throws -> (neutral: [Float], hostile: [Float]) {
        guard let url = Bundle.main.url(forResource: "anchor_embeddings",
                                         withExtension: "json") else {
            throw ClassifierError.anchorsMissing("anchor_embeddings.json not found in bundle")
        }

        let data = try Data(contentsOf: url)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClassifierError.anchorsMissing("Invalid JSON format")
        }

        guard let neutralData = json["neutral_anchor"] as? [Float],
              let hostileData = json["hostile_anchor"] as? [Float] else {
            throw ClassifierError.anchorsMissing("Missing neutral_anchor or hostile_anchor in JSON")
        }

        guard neutralData.count == 384, hostileData.count == 384 else {
            throw ClassifierError.anchorsMissing("Anchors must be exactly 384-dimensional")
        }

        return (neutral: neutralData, hostile: hostileData)
    }
}
