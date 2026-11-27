//
//  MidWordCaretTests.swift
//  AuraKeyboardTests
//
//  Regression tests for gh#257 — founder report: "finish typing a word,
//  autocorrect works, continue typing, then I go back to change the word I had
//  typed and the keyboard adds characters that shouldn't be there in that word."
//
//  Cause: every commit path derived its delete count from the text BEFORE the
//  cursor only, so with the cursor inside a word the "word" was a prefix of the
//  real one and a length-changing replacement stranded the rest of it after the
//  insertion. Fix: `TextEditing.isCaretInsideWord(after:)`, folded into
//  `replacementPlan`, which answers a mid-word cursor with an empty plan so the
//  caller refuses the edit instead of performing a partial one.
//
//  These tests are pure — no UIKit, no proxy — because that is where the
//  arithmetic lives and the only place Linux CI can reach.
//

import XCTest
@testable import AuraKeyboard

final class MidWordCaretTests: XCTestCase {

    // MARK: - The guard itself

    func testCaretIsInsideWordForWordContinuations() {
        for after in ["rld here", "e", "y", "s", "0", "1", "'s", "-day"] {
            XCTAssertTrue(TextEditing.isCaretInsideWord(after: after),
                          "expected mid-word for following text \(after.debugDescription)")
        }
    }

    func testCaretIsNotInsideWordAtAndAfterABoundary() {
        for after in ["", " rest", ".", ",", "!", "?", ";", ":", "\n", " ", "\t", "("] {
            XCTAssertFalse(TextEditing.isCaretInsideWord(after: after),
                           "expected boundary for following text \(after.debugDescription)")
        }
    }

    /// An empty after-context means "we cannot see the rest of the line", which
    /// is indistinguishable from "there is nothing after the cursor". It must be
    /// treated as NOT mid-word so a host or proxy that reports nothing degrades
    /// to the pre-fix behaviour rather than silently disabling every correction.
    func testEmptyFollowingTextKeepsTheOldBehaviour() {
        let plan = TextEditing.replacementPlan(precedingText: "say helo",
                                               followingText: "",
                                               replacement: "hello")
        XCTAssertEqual(plan.deleteCount, 4)
        XCTAssertEqual(plan.insert, "hello")
    }

    // MARK: - The plan

    func testPlanIsEmptyWhenTheWordContinuesAfterTheCaret() {
        let plan = TextEditing.replacementPlan(precedingText: "i will definitel",
                                               followingText: "y and then",
                                               replacement: "definitely")
        XCTAssertEqual(plan.deleteCount, 0,
                       "a mid-word replacement must be refused, never shortened")
    }

    func testPlanIsUnaffectedAtTheEndOfAWord() {
        let plan = TextEditing.replacementPlan(precedingText: "i will definately",
                                               followingText: " ",
                                               replacement: "definitely")
        XCTAssertEqual(plan.deleteCount, 10)
        XCTAssertEqual(plan.insert, "definitely")
    }

    /// A cursor on a word boundary deletes nothing, mid-word or not — the two
    /// refusals are different reasons for the same empty plan and both are safe.
    func testPlanIsEmptyOnABoundary() {
        XCTAssertEqual(
            TextEditing.replacementPlan(precedingText: "say ", followingText: "hello", replacement: "x").deleteCount,
            0)
        XCTAssertEqual(
            TextEditing.replacementPlan(precedingText: "say ", followingText: "", replacement: "x").deleteCount,
            0)
    }

    // MARK: - The founder's sequence, end to end

    /// Exactly the reported sequence: corrected word left in the document, user
    /// keeps typing, comes back and edits inside the word, then hits space.
    /// Pre-fix this produced "i will definitelyy"; it must now produce no edit
    /// at all, leaving the user's own text untouched.
    func testGoingBackIntoACorrectedWordLeavesItAlone() {
        let document = "i will definitely and then"     // as committed
        let caret = document.index(document.startIndex, offsetBy: 16)  // "…definitel|y"
        let before = String(document[document.startIndex..<caret])
        let after = String(document[caret...])

        XCTAssertEqual(TextEditing.currentWord(before: before), "definitel")

        let plan = TextEditing.replacementPlan(precedingText: before,
                                               followingText: after,
                                               replacement: "definitely")
        XCTAssertEqual(plan.deleteCount, 0)
        XCTAssertEqual(applyPlan(plan, to: document, caretAt: caret), document)
    }

    // MARK: - Measured sweep over the real lexicon and language model

    /// The measurement that made gh#257 undeniable: over every truncation of
    /// fifteen ordinary words, the pre-fix arithmetic produced a length-changing
    /// rewrite at 43 of 81 mid-word positions and **every one of them** stranded
    /// characters. This asserts the number is now zero.
    func testNoMidWordCommitStrandsCharactersAcrossTheRealLexicon() throws {
        let (lexicon, lm) = try loadRealCorrector()

        let corpora: [(word: String, context: String?)] = [
            ("definitely", "i will"), ("receive", "i"), ("because", "i"),
            ("something", "do"), ("tomorrow", "see you"), ("message", "the"),
            ("people", "all the"), ("really", "i"), ("going", "were"),
            ("what", "asked"), ("you're", "know"), ("would", "i"),
            ("about", "think"), ("without", "i"), ("already", "had"),
        ]

        var examined = 0
        var stranded = 0
        for (word, context) in corpora {
            let previous = context.flatMap { ctx in ctx.split(separator: " ").last.map(String.init) }
            for k in 1..<word.count {
                let partial = String(word.prefix(k))
                let before = ((context.map { $0 + " " }) ?? "") + partial
                let decision = TapAwareCorrector.decide(
                    literal: partial, taps: nil, keyboard: nil,
                    previousWord: previous, lexicon: lexicon, languageModel: lm)
                let target = TapAwareCorrector.barCommitTarget(
                    literal: partial, decision: decision,
                    literalIsKnownWord: lexicon.rank(of: partial.lowercased()) != nil)
                guard let target else { continue }
                examined += 1

                // The real document: the FULL word, cursor sitting after `partial`.
                let document = ((context.map { $0 + " " }) ?? "") + word
                let caret = document.index(document.startIndex, offsetBy: before.count)
                let after = String(document[caret...])
                let plan = TextEditing.replacementPlan(precedingText: before,
                                                       followingText: after,
                                                       replacement: target)
                let committed = applyPlan(plan, to: document, caretAt: caret)
                let spelled = ((context.map { $0 + " " }) ?? "") + target
                // Two acceptable outcomes: the edit was refused (the document is
                // byte-identical to what the user had) or the whole word was
                // swapped for the chosen spelling. Anything else means the word
                // grew a tail.
                if committed != document && committed != spelled { stranded += 1 }
            }
        }

        XCTAssertGreaterThan(examined, 0, "if 0, the sweep is not exercising the commit path")
        XCTAssertEqual(stranded, 0,
                       "a mid-word commit must never change the length of the word it sits inside")
    }

    // MARK: - Helpers

    private func dataDir() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func loadRealCorrector() throws -> (lexicon: Lexicon, lm: ContextLanguageModel) {
        let dir = dataDir()
        let lexText = try String(contentsOf: dir.appendingPathComponent("lexicon-en.txt"), encoding: .utf8)
        let uniText = try String(contentsOf: dir.appendingPathComponent("unigram-en.txt"), encoding: .utf8)
        let biText = try String(contentsOf: dir.appendingPathComponent("bigram-en.txt"), encoding: .utf8)
        return (LexiconLoader.parse(lexText), LanguageModelLoader.parse(unigram: uniText, bigram: biText))
    }

    /// The controller's own commit arithmetic: `deleteCount` calls to
    /// `deleteBackward()` remove that many Characters before the cursor, then
    /// `insert` goes in at the cursor. An empty plan is a refusal — the caller
    /// returns before touching the proxy — so the document comes back untouched.
    private func applyPlan(_ plan: (deleteCount: Int, insert: String),
                           to document: String,
                           caretAt index: String.Index) -> String {
        guard plan.deleteCount > 0 else { return document }
        var doc = document
        var caret = index
        for _ in 0..<plan.deleteCount {
            guard caret > doc.startIndex else { break }
            let previous = doc.index(before: caret)
            doc.removeSubrange(previous..<caret)
            caret = previous
        }
        doc.insert(contentsOf: plan.insert, at: caret)
        return doc
    }
}
