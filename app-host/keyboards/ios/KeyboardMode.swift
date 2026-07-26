//
//  KeyboardMode.swift
//  AuraKeyboard
//
//  The letters / shifted / caps-lock / numbers / symbols state machine.
//
//  PURE SWIFT — no UIKit, no Foundation. Everything here is a value type with
//  deterministic transitions so it can be unit-tested on Linux CI without a
//  simulator (see KeyboardTests/KeyboardModeMachineTests.swift).
//
//  Memory: a KeyboardModeMachine is < 64 bytes. It is stored by value on the
//  controller; there is no allocation on the typing path.
//

// MARK: - Page

/// Which character page the keyboard is showing.
public enum KeyboardPage: String, Equatable, CaseIterable, Sendable {
    case letters
    case numbers
    case symbols
}

// MARK: - Shift

/// Shift state. `.uppercased` is *one-shot* (consumed by the next inserted
/// character); `.capsLocked` is sticky until the user taps shift again.
public enum ShiftState: String, Equatable, CaseIterable, Sendable {
    case lowercased
    case uppercased
    case capsLocked

    /// True when the next character should be produced in upper case.
    public var producesUppercase: Bool { self != .lowercased }
}

// MARK: - Mode

public struct KeyboardMode: Equatable, Sendable {
    public var page: KeyboardPage
    public var shift: ShiftState

    public init(page: KeyboardPage = .letters, shift: ShiftState = .lowercased) {
        self.page = page
        self.shift = shift
    }
}

// MARK: - Autocapitalization

/// Mirrors `UITextAutocapitalizationType` without importing UIKit, so the
/// state machine stays testable off-device. The controller maps the UIKit
/// enum onto this one.
public enum AutocapitalizationStyle: String, Equatable, CaseIterable, Sendable {
    case none
    case words
    case sentences
    case allCharacters
}

// MARK: - The machine

/// Deterministic mode state machine.
///
/// Design notes:
///  * Every transition is driven by an explicit `Event`. There is no hidden
///    time-based state other than the double-tap timestamp, which is passed in
///    rather than read from a clock — that keeps the machine testable.
///  * `contextChanged` (autocapitalization) deliberately does **not** override a
///    shift the user set by hand. Without that guard, the `textDidChange`
///    callback that fires right after a manual shift tap would immediately undo
///    it.
public struct KeyboardModeMachine: Equatable, Sendable {

    /// Two shift taps closer together than this are a double-tap → caps lock.
    /// iOS uses ~0.3 s; matched here.
    public static let doubleTapInterval: Double = 0.30

    public private(set) var mode: KeyboardMode
    public var autocapitalization: AutocapitalizationStyle

    /// Timestamp of the previous shift tap, in seconds on an arbitrary
    /// monotonic clock. `nil` means "no pending single tap".
    private var lastShiftTapTime: Double?

    /// Set when the user taps shift; cleared when a character is inserted.
    /// While set, autocapitalization will not touch the shift state.
    private var shiftIsUserSet: Bool = false

    public init(mode: KeyboardMode = KeyboardMode(),
                autocapitalization: AutocapitalizationStyle = .sentences) {
        self.mode = mode
        self.autocapitalization = autocapitalization
        if autocapitalization == .allCharacters {
            self.mode.shift = .capsLocked
        }
    }

    public enum Event: Equatable, Sendable {
        /// Shift key tapped. `time` is a monotonic seconds value.
        case shiftTapped(at: Double)
        /// A character key produced text.
        case characterInserted(String)
        /// The space key produced text.
        case spaceInserted
        /// Backspace fired.
        case backspaced
        /// A page-switch key was tapped.
        case pageRequested(KeyboardPage)
        /// The document changed (typing, paste, cursor move). `precedingText` is
        /// `documentContextBeforeInput`.
        case contextChanged(precedingText: String)
        /// The keyboard became visible over a (possibly non-empty) field.
        case keyboardWillAppear(precedingText: String)
    }

    public mutating func handle(_ event: Event) {
        switch event {

        case let .shiftTapped(time):
            shiftIsUserSet = true
            if let last = lastShiftTapTime, time - last <= Self.doubleTapInterval {
                mode.shift = .capsLocked
                lastShiftTapTime = nil          // a third fast tap starts a new pair
            } else {
                switch mode.shift {
                case .lowercased: mode.shift = .uppercased
                case .uppercased: mode.shift = .lowercased
                case .capsLocked: mode.shift = .lowercased
                }
                lastShiftTapTime = time
            }

        case .characterInserted:
            shiftIsUserSet = false
            lastShiftTapTime = nil
            if mode.shift == .uppercased { mode.shift = .lowercased }

        case .spaceInserted:
            shiftIsUserSet = false
            lastShiftTapTime = nil
            if mode.shift == .uppercased { mode.shift = .lowercased }
            // iOS returns to the letters page when you type a space from the
            // numbers/symbols page. Matched here.
            if mode.page != .letters { mode.page = .letters }

        case .backspaced:
            lastShiftTapTime = nil
            // Shift is left alone; the following `contextChanged` re-derives
            // autocapitalization from the (now shorter) document.

        case let .pageRequested(page):
            lastShiftTapTime = nil
            mode.page = page
            // Returning to letters after a punctuation excursion should not
            // resurrect a stale one-shot shift.
            if page != .letters, mode.shift == .uppercased {
                mode.shift = .lowercased
                shiftIsUserSet = false
            }

        case let .contextChanged(preceding):
            applyAutocapitalization(precedingText: preceding, force: false)

        case let .keyboardWillAppear(preceding):
            shiftIsUserSet = false
            lastShiftTapTime = nil
            applyAutocapitalization(precedingText: preceding, force: true)
        }
    }

    private mutating func applyAutocapitalization(precedingText: String, force: Bool) {
        guard autocapitalization != .none else { return }
        if autocapitalization == .allCharacters {
            mode.shift = .capsLocked
            return
        }
        guard mode.shift != .capsLocked else { return }
        guard force || !shiftIsUserSet else { return }
        mode.shift = Self.shouldAutocapitalize(precedingText: precedingText,
                                               style: autocapitalization)
            ? .uppercased : .lowercased
    }

    // MARK: Pure helpers (unit-tested directly)

    /// Should the next character be capitalised, given the text before the cursor?
    public static func shouldAutocapitalize(precedingText: String,
                                            style: AutocapitalizationStyle) -> Bool {
        switch style {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            guard let last = precedingText.last else { return true }
            return last == " " || last == "\n" || last == "\t"
        case .sentences:
            return isAtSentenceStart(precedingText)
        }
    }

    /// True when the cursor sits at the start of a new sentence.
    ///
    /// Rules (matching the system keyboard closely enough to feel native):
    ///  * empty / whitespace-only document → sentence start
    ///  * document ends with a newline → sentence start
    ///  * document ends with `.`/`!`/`?` followed by at least one space → sentence start
    ///  * anything else → not a sentence start
    public static func isAtSentenceStart(_ text: String) -> Bool {
        if text.isEmpty { return true }

        var sawTrailingSpace = false
        var index = text.endIndex
        while index > text.startIndex {
            index = text.index(before: index)
            let ch = text[index]
            if ch == "\n" || ch == "\r" { return true }
            if ch == " " || ch == "\t" {
                sawTrailingSpace = true
                continue
            }
            if !sawTrailingSpace { return false }
            return ch == "." || ch == "!" || ch == "?"
        }
        // Whitespace all the way down.
        return true
    }
}
