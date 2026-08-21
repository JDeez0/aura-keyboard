/// AuraWordPieceTokenizer.swift — ByteExact WordPiece tokenization for embedding models.
///
/// This tokenizer must reproduce HuggingFace `BertTokenizerFast` exactly for byte-exact parity
/// with the Python embedding model. Silent divergence is fatal: if Swift tokenizes differently
/// than Python, the model receives input it was never trained on, and scores drift silently (the
/// exact failure class of KNOWN-1).
///
/// Algorithm (per HuggingFace BertTokenizer):
/// 1. Clean: strip control characters, normalize whitespace to single spaces
/// 2. Strip accents: NFD decompose, drop combining marks (Unicode category Mn)
/// 3. Lowercase
/// 4. Split on punctuation & whitespace (CJK → per-char tokens, punctuation kept)
/// 5. WordPiece greedy longest-match (prefix until no match → [UNK] for whole word)
/// 6. Frame & pad: [CLS] token_ids... [SEP], truncate to 64, pad with [PAD]

import Foundation

public struct WordPieceVocab: Codable {
    public struct Meta: Codable {
        public var format: String
        public var lowercase: Bool
        public var strip_accents: Bool
        public var max_input_chars_per_word: Int
        public var max_sequence_length: Int
        public var unk_token: String
        public var cls_token: String
        public var sep_token: String
        public var pad_token: String
        public var vocab_size: Int
    }

    public var meta: Meta
    public var vocab: [String: Int]  // token → id

    /// Build reverse lookup (id → token) for decoding, used only in tests
    public var idToToken: [Int: String] {
        Dictionary(uniqueKeysWithValues: vocab.map { ($0.value, $0.key) })
    }
}

public struct TokenizationResult {
    public var tokenIds: [Int]
    public var attentionMask: [Int]  // 1 for real tokens, 0 for padding
}

public class AuraWordPieceTokenizer {
    private let vocab: WordPieceVocab

    // Special token IDs (cached after init for fast access)
    private let clsId: Int
    private let sepId: Int
    private let padId: Int
    private let unkId: Int

    public init(vocab: WordPieceVocab) throws {
        self.vocab = vocab

        // Verify special tokens exist
        guard let clsId = vocab.vocab[vocab.meta.cls_token] else {
            throw TokenizerError.missingSpecialToken("cls_token '\(vocab.meta.cls_token)'")
        }
        guard let sepId = vocab.vocab[vocab.meta.sep_token] else {
            throw TokenizerError.missingSpecialToken("sep_token '\(vocab.meta.sep_token)'")
        }
        guard let padId = vocab.vocab[vocab.meta.pad_token] else {
            throw TokenizerError.missingSpecialToken("pad_token '\(vocab.meta.pad_token)'")
        }
        guard let unkId = vocab.vocab[vocab.meta.unk_token] else {
            throw TokenizerError.missingSpecialToken("unk_token '\(vocab.meta.unk_token)'")
        }

        self.clsId = clsId
        self.sepId = sepId
        self.padId = padId
        self.unkId = unkId
    }

    /// Tokenize text to token IDs with attention mask.
    /// Output is [CLS] token_ids... [SEP] padded to 64 tokens.
    public func tokenize(_ text: String) -> TokenizationResult {
        let maxLen = vocab.meta.max_sequence_length  // 64

        // Step 1: clean and preprocess
        let cleaned = cleanText(text)

        // Step 2: strip accents
        let deaccented = stripAccents(cleaned)

        // Step 3: lowercase (if configured)
        let lowered = vocab.meta.lowercase ? deaccented.lowercased() : deaccented

        // Step 4: split on punctuation and whitespace
        let basicTokens = basicTokenize(lowered)

        // Step 5: wordpiece tokenization
        var tokenIds: [Int] = [clsId]  // Start with [CLS]
        for basicToken in basicTokens {
            let wordpieceIds = wordpieceTokenize(basicToken)
            tokenIds.append(contentsOf: wordpieceIds)

            // Leave room for [SEP] at the end
            if tokenIds.count >= maxLen - 1 {
                tokenIds = Array(tokenIds.prefix(maxLen - 1))
                break
            }
        }

        // Step 6: add [SEP] and pad
        tokenIds.append(sepId)

        // Build attention mask (1 for real tokens, 0 for padding)
        var attentionMask = Array(repeating: 1, count: tokenIds.count)

        // Pad to max length
        while tokenIds.count < maxLen {
            tokenIds.append(padId)
            attentionMask.append(0)
        }

        return TokenizationResult(tokenIds: tokenIds, attentionMask: attentionMask)
    }

    // MARK: - Private Helpers

    /// Clean text: strip control chars, normalize whitespace.
    private func cleanText(_ text: String) -> String {
        var result = ""
        var lastWasSpace = false

        for scalar in text.unicodeScalars {
            // Skip control characters (C* Unicode categories)
            // Control chars are U+0000..U+001F and U+007F..U+009F
            let val = scalar.value
            if (val >= 0x0000 && val <= 0x001F) || (val >= 0x007F && val <= 0x009F) {
                continue
            }

            // Treat all whitespace as normalized to single space
            let charSet = CharacterSet.whitespaces
            if charSet.contains(scalar) {
                if !lastWasSpace {
                    result.append(" ")
                    lastWasSpace = true
                }
            } else {
                result.append(Character(scalar))
                lastWasSpace = false
            }
        }

        return result.trimmingCharacters(in: .whitespaces)
    }

    /// Strip accents: NFD decompose, drop combining marks (Unicode category Mn).
    private func stripAccents(_ text: String) -> String {
        // NFD normalization decomposes accented chars into base + combining marks
        let nfd = text.decomposedWithCanonicalMapping
        var result = ""

        for scalar in nfd.unicodeScalars {
            // Skip combining marks (Unicode category Mn = Mark, nonspacing)
            // These are diacritical marks like accents
            let val = scalar.value
            // Mn (Mark, nonspacing) is approximately U+0300..U+036F and scattered elsewhere
            // Conservative approach: keep only if it's NOT in combining mark ranges
            if (val >= 0x0300 && val <= 0x036F) ||  // Combining Diacritical Marks
               (val >= 0x1AB0 && val <= 0x1AFF) ||  // Combining Diacritical Marks Extended
               (val >= 0x1DC0 && val <= 0x1DFF) ||  // Combining Diacritical Marks Supplement
               (val >= 0x20D0 && val <= 0x20FF) {   // Combining Diacritical Marks for Symbols
                continue
            }
            result.append(Character(scalar))
        }

        return result
    }

    /// Split text into basic tokens on whitespace and punctuation.
    /// CJK characters (U+4E00..U+9FFF, U+3040..U+309F, U+30A0..U+30FF, etc.) are isolated per character.
    /// Punctuation is kept as its own token.
    private func basicTokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var currentToken = ""
        let whitespaceSet = CharacterSet.whitespaces
        let punctuationSet = CharacterSet.punctuationCharacters

        for scalar in text.unicodeScalars {
            if whitespaceSet.contains(scalar) {
                if !currentToken.isEmpty {
                    tokens.append(currentToken)
                    currentToken = ""
                }
            } else if punctuationSet.contains(scalar) || isPunctuation(scalar) {
                if !currentToken.isEmpty {
                    tokens.append(currentToken)
                    currentToken = ""
                }
                tokens.append(String(Character(scalar)))
            } else if isCJK(scalar) {
                // CJK characters are their own tokens
                if !currentToken.isEmpty {
                    tokens.append(currentToken)
                    currentToken = ""
                }
                tokens.append(String(Character(scalar)))
            } else {
                currentToken.append(Character(scalar))
            }
        }

        if !currentToken.isEmpty {
            tokens.append(currentToken)
        }

        return tokens
    }

    /// Wordpiece tokenization: greedy longest-match-first.
    /// For each word: try longest prefix in vocab, prefix continuations with "##", repeat.
    /// If no match at any position, emit [UNK] for the whole word.
    private func wordpieceTokenize(_ word: String) -> [Int] {
        guard word.count <= vocab.meta.max_input_chars_per_word else {
            // Word too long → [UNK]
            return [unkId]
        }

        var tokenIds: [Int] = []
        var i = word.startIndex
        var isFirstSubword = true

        while i < word.endIndex {
            var found = false

            // Try longest match first (from current position to end)
            for j in (i...word.endIndex).reversed() {
                var subword = String(word[i..<j])

                // Add "##" prefix for non-first subwords
                if !isFirstSubword {
                    subword = "##" + subword
                }

                if let id = vocab.vocab[subword] {
                    tokenIds.append(id)
                    i = j
                    isFirstSubword = false
                    found = true
                    break
                }
            }

            if !found {
                // No match at any position → whole word becomes [UNK]
                return [unkId]
            }
        }

        return tokenIds.isEmpty ? [unkId] : tokenIds
    }

    /// Check if scalar is punctuation.
    /// Includes ASCII punctuation and extended punctuation ranges
    private func isPunctuation(_ scalar: UnicodeScalar) -> Bool {
        let val = scalar.value
        // ASCII punctuation (common cases)
        if (val >= 0x0021 && val <= 0x0023) ||  // ! " #
           (val >= 0x0025 && val <= 0x002A) ||  // % ' ( ) *
           (val >= 0x002C && val <= 0x002F) ||  // , - . /
           (val >= 0x003A && val <= 0x003B) ||  // : ;
           (val >= 0x003F && val <= 0x0040) ||  // ? @
           (val >= 0x005B && val <= 0x005D) ||  // [ \ ]
           (val >= 0x007B && val <= 0x007E) {   // { | } ~
            return true
        }
        // Extended punctuation ranges (catch most Unicode punctuation)
        let punctSet = CharacterSet.punctuationCharacters
        return punctSet.contains(scalar)
    }

    /// Check if scalar is CJK character.
    /// Ranges: CJK Unified Ideographs (U+4E00-U+9FFF),
    /// Hiragana (U+3040-U+309F), Katakana (U+30A0-U+30FF),
    /// CJK Unified Ideographs Extension A (U+3400-U+4DBF),
    /// Hangul Syllables (U+AC00-U+D7AF)
    private func isCJK(_ scalar: UnicodeScalar) -> Bool {
        let value = scalar.value
        return (value >= 0x4E00 && value <= 0x9FFF) ||  // CJK Unified Ideographs
               (value >= 0x3040 && value <= 0x309F) ||  // Hiragana
               (value >= 0x30A0 && value <= 0x30FF) ||  // Katakana
               (value >= 0x3400 && value <= 0x4DBF) ||  // CJK Unified Ideographs Extension A
               (value >= 0xAC00 && value <= 0xD7AF)     // Hangul Syllables
    }
}

public enum TokenizerError: Error {
    case missingSpecialToken(String)
    case invalidVocab
}
