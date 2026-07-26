//
//  TextRingBufferTests.swift
//  KeyboardTests
//
//  NOT RUN IN THIS REPO — there is no Swift toolchain on the dev box. These
//  are written to be run by Xcode on a Mac, and to be runnable by
//  swift-corelibs-XCTest on Linux CI once a Package.swift exists (see
//  README.md → "Getting these tests onto CI"). No UIKit.
//

import XCTest
// The module name must match the Xcode target that compiles the keyboard
// sources. See README.md → "Adding the targets in Xcode".
@testable import AuraKeyboard

final class TextRingBufferTests: XCTestCase {

    // MARK: Basics

    func testStartsEmpty() {
        let buffer = TextRingBuffer(capacity: 16)
        XCTAssertTrue(buffer.isEmpty)
        XCTAssertEqual(buffer.count, 0)
        XCTAssertEqual(buffer.snapshot().text, "")
    }

    func testAppendAccumulates() {
        let buffer = TextRingBuffer(capacity: 16)
        buffer.append("ab")
        buffer.append("c")
        buffer.append(Character("d"))
        XCTAssertEqual(buffer.snapshot().text, "abcd")
        XCTAssertEqual(buffer.count, 4)
    }

    func testAppendDropsOldestOnOverflow() {
        let buffer = TextRingBuffer(capacity: 4)
        buffer.append("abcdef")
        XCTAssertEqual(buffer.snapshot().text, "cdef")
        XCTAssertEqual(buffer.count, 4)
    }

    // MARK: replace(with:) — the KNOWN-3 fix

    func testReplaceKeepsTrailingWindow() {
        let buffer = TextRingBuffer(capacity: 5)
        buffer.replace(with: "abcdefgh")
        XCTAssertEqual(buffer.snapshot().text, "defgh")
    }

    func testReplaceShrinksWhenDocumentShrinks() {
        // The exact case append-delta gets wrong: the user deletes text, so the
        // document is shorter than what we already hold.
        let buffer = TextRingBuffer(capacity: 64)
        buffer.replace(with: "you never listen to me")
        buffer.replace(with: "you never")
        XCTAssertEqual(buffer.snapshot().text, "you never")
    }

    func testReplaceHandlesPaste() {
        let buffer = TextRingBuffer(capacity: 64)
        buffer.replace(with: "hi")
        buffer.replace(with: "hi and here is a whole pasted paragraph")
        XCTAssertEqual(buffer.snapshot().text, "hi and here is a whole pasted paragraph")
    }

    func testReplaceWithEmptyEmptiesBuffer() {
        let buffer = TextRingBuffer(capacity: 64)
        buffer.replace(with: "something")
        buffer.replace(with: "")
        XCTAssertTrue(buffer.isEmpty)
    }

    // MARK: Atomic snapshot

    func testSnapshotTextAndCountAlwaysAgree() {
        let buffer = TextRingBuffer(capacity: 32)
        buffer.replace(with: "hello there")
        let sample = buffer.snapshot()
        XCTAssertEqual(sample.count, sample.text.count)
    }

    // MARK: Clear

    func testClearEmpties() {
        let buffer = TextRingBuffer(capacity: 32)
        buffer.append("private words")
        buffer.clear()
        XCTAssertTrue(buffer.isEmpty)
        XCTAssertEqual(buffer.snapshot().text, "")
    }

    func testClearIsSynchronous() {
        // The old implementation cleared on a background queue, so this
        // assertion could observe stale text. It must be true the instant
        // clear() returns.
        let buffer = TextRingBuffer(capacity: 32)
        buffer.append("private words")
        buffer.clear()
        XCTAssertEqual(buffer.count, 0, "clear() must complete before it returns")
    }

    // MARK: Unicode

    func testGraphemeClustersCountAsOneCharacter() {
        let buffer = TextRingBuffer(capacity: 4)
        buffer.replace(with: "a👍🏽b")
        XCTAssertEqual(buffer.count, 3)
        XCTAssertEqual(buffer.snapshot().text, "a👍🏽b")
    }

    func testCapacityTrimDoesNotSplitGraphemes() {
        let buffer = TextRingBuffer(capacity: 2)
        buffer.replace(with: "xy👍🏽")
        let text = buffer.snapshot().text
        XCTAssertEqual(buffer.count, 2)
        XCTAssertEqual(text, "y👍🏽")
    }

    // MARK: Concurrency

    func testConcurrentAccessDoesNotDeadlockOrCrash() {
        // The old serial-queue design deadlocked if snapshot() was ever called
        // from the buffer's own queue. With a plain lock there is no queue to
        // be on, so hammering it from several threads is safe.
        let buffer = TextRingBuffer(capacity: 128)
        let expectation = expectation(description: "concurrent access finished")
        expectation.expectedFulfillmentCount = 3

        let queue = DispatchQueue.global(qos: .userInitiated)
        for worker in 0..<3 {
            queue.async {
                for iteration in 0..<200 {
                    if iteration % 3 == 0 {
                        buffer.replace(with: String(repeating: "\(worker)", count: 50))
                    } else if iteration % 3 == 1 {
                        buffer.append("x")
                    } else {
                        _ = buffer.snapshot()
                    }
                }
                expectation.fulfill()
            }
        }
        wait(for: [expectation], timeout: 10)
        XCTAssertLessThanOrEqual(buffer.count, 128)
    }
}
