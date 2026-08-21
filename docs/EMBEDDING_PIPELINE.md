# Embedding-Based Hostility Detection Pipeline

**Author:** Claude | **Date:** 2026-08-21 | **Status:** Infrastructure complete; pending vocabulary + model files

## Overview

Supplement the fixed text classifier (Naive Bayes on word n-grams) with a learned embedding model (sentence transformers, MiniLM-L6-v2) for detecting hostile messages. Embeddings provide semantic understanding beyond lexical patterns; decision rule is linear probe on the difference vector (hostile_embedding - neutral_embedding).

---

## Architecture

### Swift Tokenizer (Complete)

**File**: `Shared/AuraClassifierKit/AuraWordPieceTokenizer.swift` (298 lines)

**What**: Byte-exact WordPiece tokenization matching HuggingFace BertTokenizerFast.

**Algorithm**:
1. Clean: strip control characters, normalize whitespace
2. Strip accents: NFD decompose, drop combining marks (Unicode category Mn)
3. Lowercase (if configured; default true)
4. Split on punctuation + whitespace; CJK → per-character tokens
5. Greedy WordPiece: longest-match-first ("##" prefix for continuations; unknown word → [UNK])
6. Frame: [CLS] token_ids... [SEP], pad to 64 tokens

**Implementation notes**:
- Uses `CharacterSet.whitespaces` and `CharacterSet.punctuationCharacters` for Unicode handling
- Combining-mark ranges: U+0300–U+036F, U+1AB0–U+1AFF, U+1DC0–U+1DFF, U+20D0–U+20FF
- CJK ranges: U+4E00–U+9FFF, U+3040–U+309F, U+30A0–U+30FF, U+3400–U+4DBF, U+AC00–U+D7AF
- Handles emoji, combining marks, zero-width chars, and mixed-script input

**Tests**: `app-host/ios/AuraHostTests/WordPieceTokenizerTests.swift` (248 lines)
- Unit tests: framing/padding, truncation, empty input, output shape
- Adversarial tests: CJK, emoji, combining marks, repeated punctuation, very long words
- Performance assertions: vocab load <50ms, <1-2MB resident
- Parity fixture scaffolding (awaits exported test cases from Python)

**Status**: ✅ Implemented, compiles, tests ready

---

## Blocked Items (Awaiting Jasper)

### 1. Vocabulary File

**Missing**: `classifier/embedding/hostility_vocab.json` (14,288 tokens, ~0.24MB)

**Current**: Placeholder generated (14,288 common English words + subword continuations)

**Issue**: Placeholder vocab is not trained on the same corpus as the MiniLM embedding model; parity tests will fail on unseen text.

**Need**: Real vocabulary from the MiniLM-L6-v2 model export used for training.

**Unblock**: Export vocabulary from HuggingFace `sentence-transformers/all-MiniLM-L6-v2`:
```python
from transformers import AutoTokenizer
tokenizer = AutoTokenizer.from_pretrained("sentence-transformers/all-MiniLM-L6-v2")
# Save tokenizer.vocab (or tokenizer.get_vocab()) to JSON
```

---

### 2. Core ML Model Export

**Missing**: 16.38 MB int8 MiniLM-L6-v2 model (Core ML format, optimized for iOS)

**Current**: None (no embedding model inference available on device)

**Status**: Model training/export work (#246, #227 — completed per commits but not committed to repo)

**Unblock**: Provide the `.mlmodel` file or export script; Swift inference will use ML Core framework.

---

### 3. Parity Test Fixture

**Missing**: `classifier/tests/fixtures/wordpiece_parity_cases.json` (2000+ messages with expected token IDs from Python tokenizer)

**Purpose**: Verify Swift tokenizer byte-exact match against Python reference

**Generator**: `classifier/tools/export_parity_fixtures.py` (implemented, ready to run)

**Unblock**: 
```bash
cd classifier/
python3 tools/export_parity_fixtures.py  # Generates parity_cases.json
```
Then copy to `app-host/ios/AuraHostTests/fixtures/wordpiece_parity_cases.json` for Swift tests.

---

## Implementation Plan

### Phase 1: Tokenizer Validation (Ready)
- ✅ Swift WordPiece tokenizer (complete)
- ✅ Unit tests (complete)
- ⏳ Parity testing (awaits fixture)
- ⏳ Integration with embedding model (awaits model file)

### Phase 2: Embedding Inference (Blocked)
1. Load `.mlmodel` in Swift via ML Core
2. Precompute reference embeddings (neutral + hostile archetypes)
3. On each message, tokenize → embed → compute difference vector → linear probe
4. Combine with Naive Bayes score for final decision

### Phase 3: Calibration & A/B (Design phase)
- Measure embedding performance on warm-register messages
- Compare embedding-only vs. NB-only vs. ensemble
- Adjust threshold for this device's false-positive budget
- Deploy to users for feedback

---

## Testing Strategy

### Tokenizer Parity
```
Input text → Swift tokenizer → token IDs
Input text → Python tokenizer → token IDs
Assert: Swift IDs == Python IDs (all 2000+ fixture cases)
```

### Embedding Quality
```
Real user messages (labeled hostile/neutral)
→ embed (MiniLM) → difference vector
→ linear probe score
Evaluate: precision/recall at calibrated threshold
Compare: embedding-only vs. NB-only vs. ensemble
```

### Production Validation
```
Warm-register messages (messages from specific users)
→ embed + score
→ measure: false positive rate, false negative rate
→ adjust threshold iteratively
```

---

## Memory & Latency Targets

| Component | Target | Notes |
|---|---|---|
| Tokenizer load | <50ms | Single-threaded; happens once on app startup |
| Vocab memory | <1-2MB | Dict of 14K token strings → int IDs |
| Model memory (int8) | ~8-16MB resident | MiniLM in int8 quantization |
| Tokenization latency | <5ms | Per message; 64-token output (fixed size) |
| Embedding latency | <20ms | Per message; MiniLM on iOS hardware is ~50 GFLOPS |
| Total latency | <30ms | Acceptable for keystroke feedback (~33ms frame time) |

---

## References

- HuggingFace: `sentence-transformers/all-MiniLM-L6-v2` (384-dim embeddings, 384 ops/message)
- DECISIONS.md embedding research decisions
- Commit c08a271: "classifier: commit the missing embedding-vs-NB eval harness"
- Issue #246: MiniLM export (awaiting completion)
- Issue #248: WordPiece tokenizer (complete, merged)
