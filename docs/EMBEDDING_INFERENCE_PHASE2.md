# Phase 2: Embedding Inference Implementation

**Status**: Ready to implement | **Timeline**: 1–2 days | **Dependencies**: Tokenizer (Phase 1 ✅), Core ML model export

---

## Overview

**Goal**: Load MiniLM-L6-v2 embedding model on iOS, compute embeddings for user messages, and use a linear probe to classify hostility.

**Architecture**: 
1. Tokenize input (Phase 1 complete)
2. Run tokens through MiniLM encoder → 384-dim embedding (mean-pooled over sequence)
3. Compute similarity to pre-computed "hostile" and "neutral" anchor embeddings
4. Apply linear threshold for binary decision

**Performance targets**:
- Model load: <100ms (once at app startup)
- Per-message tokenization: <5ms
- Per-message embedding inference: <20ms
- Total latency: <30ms

---

## Part A: Core ML Model Export

### Step 1: Export MiniLM-L6-v2 to ONNX

**Input**: HuggingFace `sentence-transformers/all-MiniLM-L6-v2`

**Output**: `minilm_embedder.onnx` (~100 MB, FP32)

```python
#!/usr/bin/env python3
"""Export MiniLM-L6-v2 embedding layer to ONNX."""
import torch
from sentence_transformers import SentenceTransformer
import onnx
import onnxruntime as ort

# Load model
model = SentenceTransformer('all-MiniLM-L6-v2')
encoder = model[0]  # Get the BERT encoder layer

# Export to ONNX
dummy_input_ids = torch.randint(0, 30522, (1, 64))  # Batch of 1, max 64 tokens
dummy_attention_mask = torch.ones(1, 64, dtype=torch.long)

torch.onnx.export(
    encoder,
    (dummy_input_ids, dummy_attention_mask),
    "minilm_embedder.onnx",
    input_names=["input_ids", "attention_mask"],
    output_names=["last_hidden_state"],
    opset_version=16,
    do_constant_folding=True,
)

print("✅ Exported minilm_embedder.onnx (~100 MB)")
```

### Step 2: Convert ONNX → Core ML

**Input**: `minilm_embedder.onnx`

**Output**: `MiniLMEmbedder.mlmodel` (~25 MB, quantized INT8)

```python
#!/usr/bin/env python3
"""Convert ONNX model to Core ML with int8 quantization."""
import onnx
from coremltools import convert
from coremltools.models import neural_network
from coremltools.proto import FeatureTypes_pb2
import coremltools as ct

# Load ONNX model
onnx_model = onnx.load("minilm_embedder.onnx")

# Convert to Core ML
mlmodel = convert(
    onnx_model,
    convert_to="mlprogram",  # Latest Core ML format
    compute_units=ct.ComputeUnit.CPU_AND_NE,  # Use Neural Engine on newer iPhones
    inputs=[
        ct.TensorType(name="input_ids", shape=(1, 64), dtype=np.int32),
        ct.TensorType(name="attention_mask", shape=(1, 64), dtype=np.int32),
    ],
    outputs=[ct.TensorType(name="embeddings", dtype=np.float32)],
)

# Apply quantization
from coremltools.optimize.coreml import quantize_weights
mlmodel = quantize_weights(
    mlmodel,
    nbits=8,  # int8
    weight_threshold=1024,
)

mlmodel.save("MiniLMEmbedder.mlmodel")
print("✅ Exported MiniLMEmbedder.mlmodel (~25 MB, int8 quantized)")
```

**Alternative**: If ONNX conversion fails, use HuggingFace's `coremltools` integration:
```python
from transformers import AutoModelForSentenceTransformers
import coremltools as ct

model = AutoModelForSentenceTransformers('all-MiniLM-L6-v2')
# Use model.transformer for BERT encoder only
mlmodel = ct.convert(model.transformer, ...)
```

---

## Part B: Swift Embedding Inference Layer

### File: `Shared/AuraClassifierKit/AuraEmbedder.swift`

```swift
import CoreML
import Foundation

// MARK: - Embedding Model

public class AuraEmbedder {
    private let model: MLModel
    private let tokenizer: AuraWordPieceTokenizer
    
    public enum EmbedderError: Error {
        case modelLoadFailed
        case tokenizationFailed
        case inferenceFailed(String)
        case invalidOutput
    }
    
    public init(modelName: String = "MiniLMEmbedder", 
                vocab: WordPieceVocab) throws {
        // Load Core ML model
        guard let modelURL = Bundle.main.url(forResource: modelName, 
                                              withExtension: "mlmodel") else {
            throw EmbedderError.modelLoadFailed
        }
        
        let config = MLModelConfiguration()
        config.computeUnits = .all  // CPU + Neural Engine
        
        do {
            self.model = try MLModel(contentsOf: modelURL, configuration: config)
        } catch {
            throw EmbedderError.modelLoadFailed
        }
        
        self.tokenizer = AuraWordPieceTokenizer(vocab: vocab)
    }
    
    // MARK: - Inference
    
    /// Compute embedding for text input (384-dim vector).
    public func embed(_ text: String) throws -> [Float] {
        // Tokenize
        let tokenResult = tokenizer.tokenize(text)
        
        // Prepare model input
        let inputIds = MLMultiArray(
            tokenResult.tokenIds.map(NSNumber.init),
            shape: [1, 64] as [NSNumber]
        )
        let attentionMask = MLMultiArray(
            tokenResult.attentionMask.map(NSNumber.init),
            shape: [1, 64] as [NSNumber]
        )
        
        // Run inference
        let input = MiniLMEmbedderInput(
            input_ids: inputIds,
            attention_mask: attentionMask
        )
        
        guard let output = try? model.prediction(input: input) as? MiniLMEmbedderOutput else {
            throw EmbedderError.inferenceFailed("Model prediction failed")
        }
        
        // Extract embedding: mean-pool over sequence length, excluding padding
        let embedding = try meanPoolEmbedding(
            output.embeddings,
            attentionMask: tokenResult.attentionMask
        )
        
        return embedding
    }
    
    // MARK: - Helper: Mean Pooling
    
    private func meanPoolEmbedding(
        _ hiddenStates: MLMultiArray,  // Shape: (1, 64, 384)
        attentionMask: [Int]
    ) throws -> [Float] {
        // Extract values
        let shape = hiddenStates.shape
        guard shape.count == 3,
              shape[0].intValue == 1,
              shape[1].intValue == 64,
              shape[2].intValue == 384 else {
            throw EmbedderError.invalidOutput
        }
        
        var pooledEmbedding = [Float](repeating: 0.0, count: 384)
        var mask_sum: Float = 0.0
        
        // Iterate over sequence positions
        for seqPos in 0..<64 {
            if attentionMask[seqPos] == 0 {
                continue  // Skip padding
            }
            
            // Add this token's embedding to the pool
            for dim in 0..<384 {
                let index = seqPos * 384 + dim
                let value = hiddenStates[index].floatValue
                pooledEmbedding[dim] += value
            }
            
            mask_sum += 1.0
        }
        
        // Average by number of real tokens
        if mask_sum > 0 {
            for dim in 0..<384 {
                pooledEmbedding[dim] /= mask_sum
            }
        }
        
        return pooledEmbedding
    }
}

// MARK: - Generated Core ML Interfaces (auto-generated by Xcode)

class MiniLMEmbedderInput: MLFeatureProvider {
    var input_ids: MLMultiArray
    var attention_mask: MLMultiArray
    
    init(input_ids: MLMultiArray, attention_mask: MLMultiArray) {
        self.input_ids = input_ids
        self.attention_mask = attention_mask
    }
    
    var featureNames: Set<String> { ["input_ids", "attention_mask"] }
    
    func featureValue(for featureName: String) -> MLFeatureValue? {
        switch featureName {
        case "input_ids": return MLFeatureValue(multiArray: input_ids)
        case "attention_mask": return MLFeatureValue(multiArray: attention_mask)
        default: return nil
        }
    }
}

class MiniLMEmbedderOutput: MLFeatureProvider {
    var embeddings: MLMultiArray  // Shape: (1, 64, 384)
    
    init(embeddings: MLMultiArray) {
        self.embeddings = embeddings
    }
    
    var featureNames: Set<String> { ["embeddings"] }
    
    func featureValue(for featureName: String) -> MLFeatureValue? {
        switch featureName {
        case "embeddings": return MLFeatureValue(multiArray: embeddings)
        default: return nil
        }
    }
}
```

---

## Part C: Hostility Classifier (Embedding-Based)

### File: `Shared/AuraClassifierKit/AuraEmbeddingClassifier.swift`

```swift
import Foundation

// MARK: - Embedding-Based Classifier

public class AuraEmbeddingClassifier {
    private let embedder: AuraEmbedder
    
    // Pre-computed anchor embeddings (computed from corpus during calibration)
    private let neutralAnchor: [Float]  // Mean embedding of neutral messages
    private let hostileAnchor: [Float]  // Mean embedding of hostile messages
    
    private let threshold: Float  // Decision boundary
    
    public enum ClassifierError: Error {
        case embeddingFailed
        case anchorsMissing
    }
    
    public init(embedder: AuraEmbedder, 
                neutralAnchor: [Float],
                hostileAnchor: [Float],
                threshold: Float = 0.5) {
        self.embedder = embedder
        self.neutralAnchor = neutralAnchor
        self.hostileAnchor = hostileAnchor
        self.threshold = threshold
    }
    
    /// Classify message as hostile (score > threshold) or neutral (score ≤ threshold).
    public func classify(_ text: String) throws -> (score: Float, isHostile: Bool) {
        // Compute embedding
        let embedding = try embedder.embed(text)
        
        // Compute similarity to both anchors (cosine similarity)
        let neutralSim = cosineSimilarity(embedding, neutralAnchor)
        let hostileSim = cosineSimilarity(embedding, hostileAnchor)
        
        // Score: normalized distance from neutral to hostile
        let score = sigmoid(hostileSim - neutralSim)
        let isHostile = score > threshold
        
        return (score: score, isHostile: isHostile)
    }
    
    // MARK: - Helpers
    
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
        return denom > 0.0 ? dotProduct / denom : 0.0
    }
    
    private func sigmoid(_ x: Float) -> Float {
        return 1.0 / (1.0 + exp(-x))
    }
}
```

---

## Part D: Anchor Embedding Calibration

**Purpose**: Compute `neutralAnchor` and `hostileAnchor` from a representative corpus.

### Calibration Script

```python
#!/usr/bin/env python3
"""Compute anchor embeddings from calibration corpus."""
import json
import numpy as np
from sentence_transformers import SentenceTransformer

# Load model
model = SentenceTransformer('all-MiniLM-L6-v2')

# Calibration corpus (examples of neutral vs. hostile messages)
NEUTRAL_MESSAGES = [
    "hey are we still on for friday?",
    "i'm thinking about grabbing coffee",
    "let me know what you think about this",
    "sounds good to me",
    "i'll be there in 10 minutes",
    # ... 50+ examples from warm-register data
]

HOSTILE_MESSAGES = [
    "i am honestly so tired of you doing this",
    "you be on the most disrespectful stuff fr",
    "istg if you cancel one more time",
    "seriously you're the worst",
    "why do you always have to ruin things",
    # ... 50+ examples from hostile/escalating corpus
]

# Compute embeddings
neutral_embeddings = model.encode(NEUTRAL_MESSAGES)  # Shape: (N, 384)
hostile_embeddings = model.encode(HOSTILE_MESSAGES)  # Shape: (M, 384)

# Compute means
neutral_anchor = neutral_embeddings.mean(axis=0).tolist()
hostile_anchor = hostile_embeddings.mean(axis=0).tolist()

# Export as Swift constants
output = {
    "neutral_anchor": neutral_anchor,
    "hostile_anchor": hostile_anchor,
    "description": "Computed from calibration corpus",
}

with open("anchor_embeddings.json", "w") as f:
    json.dump(output, f)

print("✅ Wrote anchor_embeddings.json")
print(f"   Neutral: computed from {len(NEUTRAL_MESSAGES)} messages")
print(f"   Hostile: computed from {len(HOSTILE_MESSAGES)} messages")
```

### Load Anchors into Swift

```swift
// In AuraEmbeddingClassifier or a config module
public static func loadAnchors() throws -> (neutral: [Float], hostile: [Float]) {
    guard let url = Bundle.main.url(forResource: "anchor_embeddings", 
                                     withExtension: "json") else {
        throw ClassifierError.anchorsMissing
    }
    
    let data = try Data(contentsOf: url)
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    
    guard let neutralData = json?["neutral_anchor"] as? [Float],
          let hostileData = json?["hostile_anchor"] as? [Float] else {
        throw ClassifierError.anchorsMissing
    }
    
    return (neutral: neutralData, hostile: hostileData)
}
```

---

## Part E: Integration into App

### Example Usage

```swift
// On app startup
let tokenizer = try AuraWordPieceTokenizer(vocabularyNamed: "hostility_vocab")
let embedder = try AuraEmbedder(vocab: tokenizer.vocab)
let (neutralAnchor, hostileAnchor) = try AuraEmbeddingClassifier.loadAnchors()

let embeddingClassifier = AuraEmbeddingClassifier(
    embedder: embedder,
    neutralAnchor: neutralAnchor,
    hostileAnchor: hostileAnchor,
    threshold: 0.5  // Adjust based on Phase 3 calibration
)

// On message input
let (score, isHostile) = try embeddingClassifier.classify(userMessage)
print("Hostility score: \(score) — \(isHostile ? "HOSTILE" : "NEUTRAL")")
```

---

## Part F: Testing Strategy

### Unit Tests

```swift
// AuraEmbeddingClassifierTests.swift

func testEmbeddingShape() {
    // Verify embedding is 384-dim
    let embedding = try embedder.embed("test message")
    XCTAssertEqual(embedding.count, 384)
}

func testEmbeddingConsistency() {
    // Same input → same embedding
    let emb1 = try embedder.embed("hello world")
    let emb2 = try embedder.embed("hello world")
    XCTAssertEqual(emb1, emb2)
}

func testAnchorEmbeddingDistances() {
    // Neutral messages should be closer to neutral anchor
    let neutralMsg = "hey are we still on?"
    let hostileMsg = "you're the worst"
    
    let (neutralScore, _) = try classifier.classify(neutralMsg)
    let (hostileScore, _) = try classifier.classify(hostileMsg)
    
    XCTAssertLessThan(neutralScore, hostileScore)
}

func testLatencyTarget() {
    // Embedding inference should be <20ms
    let startTime = Date()
    _ = try embedder.embed("test message")
    let elapsed = Date().timeIntervalSince(startTime)
    
    XCTAssertLessThan(elapsed, 0.020)  // 20ms
}

func testMemoryUsage() {
    // Model should not exceed 100MB resident
    // (Use Instruments to verify)
}
```

### Parity Testing (Phase 1 → Phase 2)

```swift
// Verify embeddings match Python reference
func testEmbeddingParity() {
    let text = "hello world"
    
    // Load reference embedding from fixture
    guard let fixture = loadEmbeddingFixture(forText: text) else { return }
    
    let embedding = try embedder.embed(text)
    
    // Compare with reference (allow small floating-point error)
    let maxError = zip(embedding, fixture.embedding)
        .map { abs($0 - $1) }
        .max() ?? 0
    
    XCTAssertLessThan(maxError, 0.001)  // L∞ norm < 0.001
}
```

---

## Implementation Checklist

- [ ] Export MiniLM-L6-v2 to Core ML (ONNX → mlmodel, INT8 quantized)
- [ ] Implement `AuraEmbedder.swift` (load model, tokenize, infer, mean-pool)
- [ ] Implement `AuraEmbeddingClassifier.swift` (cosine similarity, sigmoid threshold)
- [ ] Generate anchor embeddings from calibration corpus
- [ ] Add anchor_embeddings.json to app bundle
- [ ] Write unit tests (shape, consistency, latency, parity)
- [ ] Run on device (latency profile, memory check)
- [ ] Phase 3: Calibrate threshold and anchors on warm-register message corpus
- [ ] Phase 3: A/B test embedding classifier vs. Naive Bayes vs. ensemble

---

## Timeline

**Phase 2a (Model Export)**: 30 min
- ONNX export from HuggingFace
- Core ML conversion + INT8 quantization

**Phase 2b (Swift Implementation)**: 2–3 hours
- Embedder class (model load, tokenize, infer, mean-pool)
- Classifier class (similarity, threshold)
- Unit tests + device latency profile

**Phase 2c (Calibration)**: 1 hour
- Generate anchor embeddings from corpus
- Add to app bundle
- Verify load + consistency

**Total**: ~4–5 hours (1 half-day session)

---

## Known Risks

| Risk | Mitigation |
|---|---|
| **Core ML quantization loss** | Test embedding parity before/after INT8; if significant (>5% classification error), use FP32 |
| **Model size (100MB ONNX → 25MB mlmodel)** | Check app bundle size; MLModel lazy-loads weights, so no startup penalty beyond <100ms |
| **Anchor overfitting** | Use diverse calibration corpus; A/B test threshold during Phase 3 |
| **Latency regression** | Profile on-device (<20ms target); fall back to Naive Bayes if embedding inference is slow |

---

## References

- HuggingFace: [sentence-transformers/all-MiniLM-L6-v2](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2)
- Core ML conversion: [coremltools](https://github.com/apple/coremltools)
- MLModel docs: [Apple ML framework](https://developer.apple.com/documentation/coreml)

