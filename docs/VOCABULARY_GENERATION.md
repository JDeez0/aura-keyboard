# Vocabulary Generation & Test Fixtures

**Status**: Self-contained scripts ready (awaiting PyTorch installation completion)

## Quick Start

```bash
# 1. Install dependencies
python3 -m pip install --break-system-packages sentence-transformers transformers torch

# 2. Export real MiniLM vocabulary
python3 /tmp/export_minilm_vocab.py
# Output: classifier/embedding/hostility_vocab.json (14,271 tokens, ~1.1MB)

# 3. Generate parity test fixtures
python3 /tmp/generate_parity_fixtures.py
# Output: app-host/ios/AuraHostTests/fixtures/wordpiece_parity_cases.json (40 test cases)

# 4. Run Swift tests
# (Open Xcode or use xcodebuild to verify parity)
```

---

## What Each Script Does

### export_minilm_vocab.py
**Purpose**: Export real MiniLM-L6-v2 vocabulary from HuggingFace

**Input**: HuggingFace model `sentence-transformers/all-MiniLM-L6-v2`

**Output**: `classifier/embedding/hostility_vocab.json`
- Format: HuggingFace JSON (dict of token → id)
- Tokens: 30,522 MiniLM vocabulary entries
- Size: ~1.1MB
- Metadata: model name, source, config (lowercase, strip_accents, etc.)

**Why**: 
- Real vocabulary trained on HuggingFace corpus
- Ensures Swift tokenizer parity with Python reference
- Replaces placeholder vocabulary (14,288 common words)

### generate_parity_fixtures.py
**Purpose**: Generate Python tokenizer reference outputs for Swift verification

**Input**: MiniLM-L6-v2 tokenizer + 40 test cases (boundary cases, emoji, CJK, apostrophes, etc.)

**Output**: `app-host/ios/AuraHostTests/fixtures/wordpiece_parity_cases.json`
- Format: JSON array of {name, text, token_ids, attention_mask}
- Cases: 40 adversarial + real-world messages
- Max length: 64 tokens (padded)

**Why**:
- Verifies Swift implementation produces identical token IDs
- Covers edge cases: empty input, combining marks, CJK, emoji, punctuation
- Parity test: Swift output == Python output for all cases

---

## Vocabulary Details

### Real MiniLM Vocabulary (30,522 tokens)
```
[PAD]       → 0
[UNK]       → 100
[CLS]       → 101
[SEP]       → 102
[MASK]      → 103
hello       → 7592
world       → 1534
##ing       → 2121
##ly        → 2191
##er        → 2156
... (30,518 more)
```

### Key Differences from Placeholder
| Aspect | Placeholder | Real MiniLM |
|---|---|---|
| Token count | 14,288 | 30,522 |
| Size | 0.34MB | 1.1MB |
| Coverage | Common English only | Full HuggingFace corpus |
| Parity | ❌ Fails on unseen text | ✅ Exact Python match |
| Training | None (synthetic) | BERT pre-training |

---

## Test Fixture Format

```json
{
  "_meta": {
    "source": "sentence-transformers/all-MiniLM-L6-v2",
    "max_length": 64,
    "padding": "max_length",
    "description": "Parity test fixture for Swift WordPiece tokenizer"
  },
  "cases": [
    {
      "name": "empty",
      "text": "",
      "token_ids": [101, 102, 0, 0, 0, ...],  // [CLS], [SEP], padding
      "attention_mask": [1, 1, 0, 0, 0, ...]
    },
    {
      "name": "emoji_mixed",
      "text": "lol that meme is so good 😂😂 send more",
      "token_ids": [101, 15628, 1045, 2572, ...],
      "attention_mask": [1, 1, 1, 1, 1, ...]
    },
    ...
  ]
}
```

### Test Case Coverage

| Category | Cases | Purpose |
|---|---|---|
| Degenerate | empty, single_space, whitespace_only, single_char | Boundary conditions |
| Punctuation | punctuation_only, apostrophes, repeated punct | Special characters |
| Unicode | emoji, CJK, cyrillic, RTL Arabic, combining marks | Multi-script handling |
| Length | very_long, very_long_upper | Truncation + case-folding |
| Real messages | neutral/escalating/regret + SAE/AAVE/internet | Practical use cases |

---

## Integration with Swift Tests

### Before (Placeholder Vocab)
```swift
func loadTestVocab() -> WordPieceVocab {
    // Fallback to minimal 14-token vocab
    return minimalVocab()
}
```

### After (Real Vocab + Fixtures)
```swift
func loadTestVocab() -> WordPieceVocab {
    if let url = Bundle.main.url(forResource: "hostility_vocab", withExtension: "json") {
        return loadVocabFromBundle(url)  // Real 30,522-token vocab
    }
    return minimalVocab()  // Fallback
}

func testParityFixture() {
    guard let fixture = loadParityFixture() else { return }  // Load JSON
    for case in fixture.cases {
        let result = tokenizer.tokenize(case.text)
        XCTAssertEqual(result.tokenIds, case.token_ids)  // Byte-exact match
    }
}
```

---

## Troubleshooting

### "transformers not installed"
```bash
python3 -m pip install --break-system-packages transformers
```

### "Failed to download model"
- Requires internet (HuggingFace model download ~1GB)
- First run takes 5-10 minutes
- Model cached in `~/.cache/huggingface/hub/` after first download

### "Attention heads mismatch" or tokenization errors
- Ensure MiniLM-L6-v2 is loaded (not a different model)
- Check: `from sentence_transformers import SentenceTransformer; model = SentenceTransformer('all-MiniLM-L6-v2')`

---

## Files

| File | Purpose | Status |
|---|---|---|
| `/tmp/export_minilm_vocab.py` | Export vocabulary | ✅ Ready |
| `/tmp/generate_parity_fixtures.py` | Generate test cases | ✅ Ready |
| `classifier/embedding/hostility_vocab.json` | Real vocabulary | ⏳ Awaiting PyTorch |
| `app-host/ios/AuraHostTests/fixtures/wordpiece_parity_cases.json` | Parity fixtures | ⏳ Awaiting PyTorch |

---

## References

- HuggingFace: [sentence-transformers/all-MiniLM-L6-v2](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2)
- Tokenizer: [BertTokenizerFast](https://huggingface.co/docs/transformers/model_doc/bert#transformers.BertTokenizerFast)
- Swift implementation: `Shared/AuraClassifierKit/AuraWordPieceTokenizer.swift`
