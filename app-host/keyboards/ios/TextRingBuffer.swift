//
//  TextRingBuffer.swift
//  AuraKeyboard
//
//  The ONLY structure in the keyboard process that holds typed text.
//  In RAM, bounded, never persisted, zeroised on clear.
//  (pre-flight/03-privacy-posture.md §1 — "no raw-text persistence, anywhere")
//
//  PURE FOUNDATION — no UIKit. Unit-testable on Linux CI.
//
//  ------------------------------------------------------------------------
//  WHY THIS IS NOT A DISPATCH QUEUE ANY MORE
//  ------------------------------------------------------------------------
//  The previous implementation used `queue.async` for writes and `queue.sync`
//  for reads on the *same serial queue*. Three problems:
//
//   1. `queue.sync` from inside a block already running on `queue` is an
//      immediate deadlock (serial queues are not re-entrant). Nothing did that
//      yet, but any future work inside `append`/`clear` would have.
//   2. `snapshot()` and `length()` were two separate `sync` hops, so the caller
//      could observe a text of one length and a count of another. `sampleOnce()`
//      did exactly that.
//   3. `clear()` was `async`. `clear()` is the privacy guarantee — it runs on
//      keyboard dismissal, right before the extension is likely to be suspended
//      or jetsammed. An async clear that never gets to run leaves typed text in
//      RAM. It must be synchronous.
//
//  Everything here now runs under one `NSLock`. All access in practice is on
//  the main thread (textDidChange, the sampling timer, view lifecycle), so the
//  lock is uncontended and costs a few nanoseconds. The lock exists so that
//  moving classification to a background queue later is safe by construction.
//
//  ------------------------------------------------------------------------
//  WHY `replace(with:)` IS THE PRIMARY API (see KNOWN-3)
//  ------------------------------------------------------------------------
//  The old controller appended the *last character* of
//  `documentContextBeforeInput` on every `textDidChange`. That is wrong for
//  paste, autocorrect replacement, cursor moves, selection, and deletion — the
//  buffer diverges from the document immediately and never recovers. It also
//  leaks the previous message into the next one, because sending a message
//  clears the field but not the buffer.
//
//  `documentContextBeforeInput` is itself the OS's own bounded window onto the
//  document (empirically ~a few hundred characters, truncated at paragraph
//  boundaries). Re-deriving the buffer from it on every change is:
//    * correct for every edit operation, with no diffing;
//    * self-clearing when the field empties;
//    * strictly less text held than the append-delta design.
//
//  The cost is that the buffer can never be longer than what the proxy returns.
//  That is a real ceiling on classifier context, and it is the honest one: text
//  the proxy will not surrender is text we are not entitled to reconstruct.
//
//  `append(_:)` is retained for the local-echo path and for tests.
//

import Foundation

/// `@unchecked Sendable`: every stored property is accessed only while `lock` is held
/// (see the note at the top of this file), so the type is thread-safe — but the compiler
/// cannot prove that, and `TextRingBufferTests.testConcurrentAccess` hands the buffer to
/// three `DispatchQueue` workers, which requires `Sendable`.
public final class TextRingBuffer: @unchecked Sendable {

    /// Maximum characters held. 512 comfortably exceeds what
    /// `documentContextBeforeInput` returns in practice, so the cap is a safety
    /// net rather than the operative limit.
    public static let defaultCapacity = 512

    public let capacity: Int

    /// Storage is `[Character]` rather than `String` for one reason: an array
    /// element can be overwritten in place before the array is released, so
    /// `clear()` can actually scrub the bytes. See `zeroiseUnlocked()`.
    ///
    /// Memory: 512 × 16 bytes = 8 KB, plus heap allocations only for grapheme
    /// clusters longer than 15 UTF-8 bytes (rare; emoji ZWJ sequences).
    private var storage: [Character] = []
    private let lock = NSLock()

    public init(capacity: Int = TextRingBuffer.defaultCapacity) {
        precondition(capacity > 0, "TextRingBuffer capacity must be positive")
        self.capacity = capacity
        storage.reserveCapacity(capacity)
    }

    deinit {
        // Best effort: do not leave the last message in a freed allocation.
        zeroiseUnlocked(releasingCapacity: true)
    }

    // MARK: - Writes

    /// Replace the whole buffer with `text`, keeping the trailing `capacity`
    /// characters. This is the primary write path (see the KNOWN-3 note above).
    public func replace(with text: String) {
        lock.lock()
        defer { lock.unlock() }
        let incoming = text.count > capacity ? Array(text.suffix(capacity)) : Array(text)
        zeroiseUnlocked(releasingCapacity: false)
        storage = incoming
    }

    /// Append text, trimming from the front on overflow.
    public func append(_ text: String) {
        guard !text.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        storage.append(contentsOf: text)
        trimUnlocked()
    }

    public func append(_ character: Character) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(character)
        trimUnlocked()
    }

    // MARK: - Reads

    /// Atomic snapshot of both the text and its length.
    ///
    /// Returning them together is deliberate: two separate accessors let the
    /// caller observe a length that does not match the text it just read, which
    /// is exactly the bug the old `snapshot()` + `length()` pair had.
    ///
    /// The returned `String` is a *copy we cannot scrub*. Hold it for the
    /// duration of one classification and let it go — do not stash it in a
    /// property, and never log it.
    public func snapshot() -> (text: String, count: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (String(storage), storage.count)
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.count
    }

    public var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.isEmpty
    }

    // MARK: - Clear

    /// Synchronously overwrite and release the buffer.
    ///
    /// Called on keyboard dismissal and whenever the host document empties.
    /// Synchronous by design — see the header note.
    ///
    /// Guarantee: every element of the backing array is overwritten with U+0000
    /// before the array is released. For the ASCII/short-grapheme text that
    /// makes up virtually all typed input, `Character`'s small-form
    /// representation is stored inline in the array, so this genuinely
    /// overwrites the characters.
    ///
    /// Non-guarantee: a grapheme cluster longer than 15 UTF-8 bytes is stored
    /// out-of-line; overwriting the element releases that allocation without
    /// scrubbing it. Swift gives us no way to scrub it. Documented, accepted.
    /// Likewise, any `String` handed out by `snapshot()` is beyond our reach.
    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        zeroiseUnlocked(releasingCapacity: true)
    }

    // MARK: - Private

    private func trimUnlocked() {
        guard storage.count > capacity else { return }
        let overflow = storage.count - capacity
        for index in 0..<overflow { storage[index] = "\0" }
        storage.removeFirst(overflow)
    }

    private func zeroiseUnlocked(releasingCapacity: Bool) {
        for index in storage.indices { storage[index] = "\0" }
        storage.removeAll(keepingCapacity: !releasingCapacity)
    }
}
