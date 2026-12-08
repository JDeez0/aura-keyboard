//
//  KeyboardLayout.swift
//  AuraKeyboard
//
//  The QWERTY layout *model* and the layout *solver*.
//
//  PURE SWIFT — no UIKit, no CoreGraphics. Geometry uses `LayoutRect` (plain
//  Doubles) instead of CGRect so the solver can be unit-tested on Linux CI.
//  `KeyboardView` converts LayoutRect → CGRect at the view boundary.
//
//  Sizing is driven entirely by the container's width and the device idiom —
//  there are no hardcoded frames. The only hardcoded numbers are the *base
//  metrics* (row height, spacing) which are scaled against a reference width.
//
//  Memory: one KeyboardLayout for the visible page is ~3 KB of value types
//  (33–36 KeySpecs, each holding two short Strings). Layouts are rebuilt on
//  page/shift change and discarded; they are never cached per page.
//

// MARK: - Actions

public enum KeyAction: Equatable, Sendable {
    /// Insert literal text. Case is already resolved by the layout provider.
    case insert(String)
    case space
    case backspace
    case newline
    case shift
    case switchPage(KeyboardPage)
    /// Globe. Tap advances; long-press shows the input-mode list.
    case nextInputMode
    case dismissKeyboard
    /// Open (or close) the kaomoji panel. Lives on the symbols page.
    case kaomoji
}

public extension KeyAction {
    /// Character-ish keys fire on touch-*down* (matching the system keyboard,
    /// which is what makes it feel fast). Mode/destructive keys fire on
    /// touch-*up* so a mistaken press can be slid off and cancelled.
    var firesOnTouchDown: Bool {
        switch self {
        case .insert, .space, .backspace: return true
        case .newline, .shift, .switchPage, .nextInputMode, .dismissKeyboard, .kaomoji:
            return false
        }
    }

    /// Only backspace auto-repeats while held.
    var repeatsWhenHeld: Bool {
        if case .backspace = self { return true }
        return false
    }
}

// MARK: - Key appearance

public enum KeyStyle: Equatable, Sendable {
    /// Light key: letters, digits, punctuation.
    case primary
    /// Dark key: shift, backspace, page switch, globe.
    case secondary
    /// Tinted key: return, when the field asks for Send/Go/Search.
    case accent
}

/// SF Symbol names used by the keyboard. Kept as an enum so the pure layer
/// never touches UIImage.
public enum KeySymbol: String, Equatable, Sendable {
    case shift             = "shift"
    case shiftFilled       = "shift.fill"
    case capsLock          = "capslock.fill"
    case backspace         = "delete.left"
    case globe             = "globe"
    case returnKey         = "return"
    case dismissKeyboard   = "keyboard.chevron.compact.down"
}

public enum KeyLabelContent: Equatable, Sendable {
    case text(String)
    case symbol(KeySymbol)
}

// MARK: - Key spec

public struct KeySpec: Equatable, Sendable {
    /// Stable identity used for view reuse across shift toggles.
    public let id: String
    public let action: KeyAction
    public let label: KeyLabelContent
    /// Width in "key units". A standard letter is 1.0.
    public let weight: Double
    public let style: KeyStyle
    /// VoiceOver label. Never nil — every key is announced.
    public let accessibilityLabel: String
    /// VoiceOver hint, for keys whose effect is not obvious from the label.
    public let accessibilityHint: String?
    /// True when the label should render at the smaller "word key" size
    /// (`123`, `#+=`, `return`, `space`) rather than the large glyph size.
    public let usesCompactLabel: Bool

    public init(id: String,
                action: KeyAction,
                label: KeyLabelContent,
                weight: Double = 1.0,
                style: KeyStyle = .primary,
                accessibilityLabel: String,
                accessibilityHint: String? = nil,
                usesCompactLabel: Bool = false) {
        self.id = id
        self.action = action
        self.label = label
        self.weight = weight
        self.style = style
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityHint = accessibilityHint
        self.usesCompactLabel = usesCompactLabel
    }
}

// MARK: - Rows / layout

public struct KeyboardRow: Equatable, Sendable {
    /// Empty space (in key units) before the first key. QWERTY's home row uses 0.5.
    public let leadingPadWeight: Double
    public let trailingPadWeight: Double
    public let keys: [KeySpec]

    public init(leadingPadWeight: Double = 0, trailingPadWeight: Double = 0, keys: [KeySpec]) {
        self.leadingPadWeight = leadingPadWeight
        self.trailingPadWeight = trailingPadWeight
        self.keys = keys
    }
}

public struct KeyboardLayout: Equatable, Sendable {
    public let page: KeyboardPage
    public let rows: [KeyboardRow]

    public init(page: KeyboardPage, rows: [KeyboardRow]) {
        self.page = page
        self.rows = rows
    }

    /// Two layouts with the same signature can reuse the same KeyView objects;
    /// only each view's spec needs re-applying. This is what makes a shift
    /// toggle allocation-free.
    public var structureSignature: [Int] { rows.map { $0.keys.count } }
}

// MARK: - Layout provider

public enum KeyboardLayoutProvider {

    /// Everything the layout needs to know about the host text field and device.
    public struct Context: Equatable, Sendable {
        /// `UIInputViewController.needsInputModeSwitchKey`. When false the globe
        /// key is omitted and space grows to fill the gap.
        public var needsInputModeSwitchKey: Bool
        /// Localised title for the return key, derived from `returnKeyType`.
        public var returnKeyTitle: String
        /// True when the return key should be tinted (Send / Go / Search / Done).
        public var returnKeyIsAccent: Bool
        /// iPad shows an explicit "hide keyboard" key.
        public var showsDismissKey: Bool
        /// Adds `@` and `.` to the bottom row for email fields.
        public var isEmailField: Bool
        /// Adds `.` `/` `.com` affordances for URL fields (we use `.` + `/`).
        public var isURLField: Bool

        public init(needsInputModeSwitchKey: Bool = true,
                    returnKeyTitle: String = "return",
                    returnKeyIsAccent: Bool = false,
                    showsDismissKey: Bool = false,
                    isEmailField: Bool = false,
                    isURLField: Bool = false) {
            self.needsInputModeSwitchKey = needsInputModeSwitchKey
            self.returnKeyTitle = returnKeyTitle
            self.returnKeyIsAccent = returnKeyIsAccent
            self.showsDismissKey = showsDismissKey
            self.isEmailField = isEmailField
            self.isURLField = isURLField
        }
    }

    // Row content. Each string is one row of the page.
    private static let lettersRow0 = "qwertyuiop"
    private static let lettersRow1 = "asdfghjkl"
    private static let lettersRow2 = "zxcvbnm"

    private static let numbersRow0 = "1234567890"
    private static let numbersRow1 = "-/:;()$&@\""
    private static let punctuationRow = ".,?!'"

    private static let symbolsRow0 = "[]{}#%^*+="
    private static let symbolsRow1 = "_\\|~<>€£¥•"

    public static func layout(for mode: KeyboardMode, context: Context) -> KeyboardLayout {
        switch mode.page {
        case .letters: return lettersLayout(shift: mode.shift, context: context)
        case .numbers: return numbersLayout(context: context)
        case .symbols: return symbolsLayout(context: context)
        }
    }

    // MARK: Letters

    private static func lettersLayout(shift: ShiftState, context: Context) -> KeyboardLayout {
        let upper = shift.producesUppercase

        let row0 = KeyboardRow(keys: characterKeys(lettersRow0, page: "L", row: 0, uppercase: upper))
        let row1 = KeyboardRow(leadingPadWeight: 0.5,
                               trailingPadWeight: 0.5,
                               keys: characterKeys(lettersRow1, page: "L", row: 1, uppercase: upper))

        var row2Keys: [KeySpec] = [shiftKey(shift)]
        row2Keys.append(contentsOf: characterKeys(lettersRow2, page: "L", row: 2, uppercase: upper))
        row2Keys.append(backspaceKey())
        let row2 = KeyboardRow(keys: row2Keys)

        return KeyboardLayout(page: .letters,
                              rows: [row0, row1, row2, bottomRow(pageSwitchTo: .numbers, context: context)])
    }

    // MARK: Numbers / symbols

    private static func numbersLayout(context: Context) -> KeyboardLayout {
        let row0 = KeyboardRow(keys: characterKeys(numbersRow0, page: "N", row: 0, uppercase: false))
        let row1 = KeyboardRow(keys: characterKeys(numbersRow1, page: "N", row: 1, uppercase: false))
        let row2 = punctuationRowLayout(pageSwitchTo: .symbols, pageTag: "N")
        return KeyboardLayout(page: .numbers,
                              rows: [row0, row1, row2, bottomRow(pageSwitchTo: .letters, context: context)])
    }

    private static func symbolsLayout(context: Context) -> KeyboardLayout {
        let row0 = KeyboardRow(keys: characterKeys(symbolsRow0, page: "S", row: 0, uppercase: false))
        let row1 = KeyboardRow(keys: characterKeys(symbolsRow1, page: "S", row: 1, uppercase: false))
        let row2 = punctuationRowLayout(pageSwitchTo: .numbers, pageTag: "S", includingKaomoji: true)
        return KeyboardLayout(page: .symbols,
                              rows: [row0, row1, row2, bottomRow(pageSwitchTo: .letters, context: context)])
    }

    /// The kaomoji key. Weight 1.0 — the same as every character key beside it,
    /// which is the point: it is a key, not a bar.
    private static func kaomojiKey(id: String) -> KeySpec {
        KeySpec(id: id,
                action: .kaomoji,
                label: .text("^_^"),
                weight: 1.0,
                style: .secondary,
                accessibilityLabel: "Kaomoji",
                accessibilityHint: "Double tap to browse text faces.",
                usesCompactLabel: true)
    }

    /// `[#+= or 123]  .  ,  ?  !  '  [⌫]` — padded so it lines up under the
    /// 10-key rows above it.
    private static func punctuationRowLayout(pageSwitchTo target: KeyboardPage,
                                             pageTag: String,
                                             includingKaomoji: Bool = false) -> KeyboardRow {
        var keys: [KeySpec] = [pageSwitchKey(to: target, id: "\(pageTag)-2-0")]
        if includingKaomoji { keys.append(kaomojiKey(id: "\(pageTag)-2-kaomoji")) }
        keys.append(contentsOf: characterKeys(punctuationRow, page: pageTag, row: 2, uppercase: false, indexOffset: 1))
        keys.append(backspaceKey(id: "\(pageTag)-2-\(punctuationRow.count + 1)"))
        // The kaomoji key's 1.0 comes out of the side padding rather than out of
        // the other keys: 1.0 + 1.0 of pad becomes 0.5 + 0.5, so the row's total
        // weight is unchanged and every existing key keeps the exact width it
        // had. "Same size as the others" is then literally true.
        let pad = includingKaomoji ? 0.5 : 1.0
        return KeyboardRow(leadingPadWeight: pad, trailingPadWeight: pad, keys: keys)
    }

    // MARK: Bottom row

    private static func bottomRow(pageSwitchTo target: KeyboardPage, context: Context) -> KeyboardRow {
        var keys: [KeySpec] = [pageSwitchKey(to: target, id: "B-0")]

        if context.needsInputModeSwitchKey {
            keys.append(KeySpec(id: "B-globe",
                                action: .nextInputMode,
                                label: .symbol(.globe),
                                weight: 1.0,
                                style: .secondary,
                                accessibilityLabel: "Next keyboard",
                                accessibilityHint: "Double tap to switch keyboards. Touch and hold to choose one."))
        }

        if context.isEmailField {
            keys.append(KeySpec(id: "B-at", action: .insert("@"), label: .text("@"),
                                weight: 1.0, style: .primary, accessibilityLabel: "At sign"))
        }
        if context.isURLField {
            keys.append(KeySpec(id: "B-slash", action: .insert("/"), label: .text("/"),
                                weight: 1.0, style: .primary, accessibilityLabel: "Slash"))
        }

        keys.append(KeySpec(id: "B-space",
                            action: .space,
                            label: .text("space"),
                            weight: spaceWeight(context: context),
                            style: .primary,
                            accessibilityLabel: "Space",
                            usesCompactLabel: true))

        if context.isEmailField || context.isURLField {
            keys.append(KeySpec(id: "B-dot", action: .insert("."), label: .text("."),
                                weight: 1.0, style: .primary, accessibilityLabel: "Period"))
        }

        keys.append(KeySpec(id: "B-return",
                            action: .newline,
                            label: .text(context.returnKeyTitle),
                            // 2026-08-11 (founder): the action ("Go"/"Search"/
                            // "Send"/"Done") return key is square, matching the
                            // 1.5-weight backspace, instead of the wide 2.0.
                            // The freed width flows into the space bar (which is
                            // the row's remainder — see `spaceWeight`), pushing
                            // the trailing period rightward. Plain "return"
                            // stays the conventional wide key.
                            weight: context.returnKeyIsAccent ? 1.5 : 2.0,
                            style: context.returnKeyIsAccent ? .accent : .secondary,
                            accessibilityLabel: context.returnKeyTitle,
                            usesCompactLabel: true))

        if context.showsDismissKey {
            keys.append(KeySpec(id: "B-dismiss",
                                action: .dismissKeyboard,
                                label: .symbol(.dismissKeyboard),
                                weight: 1.25,
                                style: .secondary,
                                accessibilityLabel: "Hide keyboard"))
        }

        return KeyboardRow(keys: keys)
    }

    /// Space soaks up whatever is left of the row's 10 key-units.
    static func spaceWeight(context: Context) -> Double {
        var used = 1.25            // page switch
        if context.needsInputModeSwitchKey { used += 1.0 }
        if context.isEmailField { used += 1.0 }
        if context.isURLField { used += 1.0 }
        // Must match the return key's own weight above: 1.5 (square) for the
        // action return, 2.0 for a plain "return", so space claims the rest.
        used += context.returnKeyIsAccent ? 1.5 : 2.0
        if context.isEmailField || context.isURLField { used += 1.0 }   // trailing "."
        if context.showsDismissKey { used += 1.25 }
        return max(2.0, 10.0 - used)
    }

    // MARK: Key factories

    private static func characterKeys(_ characters: String,
                                      page: String,
                                      row: Int,
                                      uppercase: Bool,
                                      indexOffset: Int = 0) -> [KeySpec] {
        characters.enumerated().map { offset, character in
            let text = uppercase ? String(character).uppercased() : String(character)
            return KeySpec(id: "\(page)-\(row)-\(offset + indexOffset)",
                           action: .insert(text),
                           label: .text(text),
                           weight: 1.0,
                           style: .primary,
                           accessibilityLabel: accessibilityName(for: text))
        }
    }

    private static func shiftKey(_ state: ShiftState) -> KeySpec {
        let symbol: KeySymbol
        let label: String
        switch state {
        case .lowercased: symbol = .shift;       label = "Shift"
        case .uppercased: symbol = .shiftFilled; label = "Shift, on"
        case .capsLocked: symbol = .capsLock;    label = "Caps lock, on"
        }
        return KeySpec(id: "L-2-shift",
                       action: .shift,
                       label: .symbol(symbol),
                       weight: 1.5,
                       style: .secondary,
                       accessibilityLabel: label,
                       accessibilityHint: "Double tap twice quickly for caps lock.")
    }

    private static func backspaceKey(id: String = "L-2-backspace") -> KeySpec {
        KeySpec(id: id,
                action: .backspace,
                label: .symbol(.backspace),
                weight: 1.5,
                style: .secondary,
                accessibilityLabel: "Delete",
                accessibilityHint: "Touch and hold to delete continuously.")
    }

    private static func pageSwitchKey(to target: KeyboardPage, id: String) -> KeySpec {
        let title: String
        let voiceOver: String
        switch target {
        case .letters: title = "ABC";  voiceOver = "Letters"
        case .numbers: title = "123";  voiceOver = "Numbers"
        case .symbols: title = "#+=";  voiceOver = "Symbols"
        }
        return KeySpec(id: id,
                       action: .switchPage(target),
                       label: .text(title),
                       weight: 1.25,
                       style: .secondary,
                       accessibilityLabel: voiceOver,
                       usesCompactLabel: true)
    }

    /// VoiceOver reads punctuation badly if you hand it the raw glyph.
    static func accessibilityName(for text: String) -> String {
        switch text {
        case ".":  return "Period"
        case ",":  return "Comma"
        case "?":  return "Question mark"
        case "!":  return "Exclamation mark"
        case "'":  return "Apostrophe"
        case "\"": return "Quotation mark"
        case "-":  return "Hyphen"
        case "/":  return "Slash"
        case ":":  return "Colon"
        case ";":  return "Semicolon"
        case "(":  return "Left parenthesis"
        case ")":  return "Right parenthesis"
        case "[":  return "Left bracket"
        case "]":  return "Right bracket"
        case "{":  return "Left brace"
        case "}":  return "Right brace"
        case "$":  return "Dollar sign"
        case "&":  return "Ampersand"
        case "@":  return "At sign"
        case "#":  return "Number sign"
        case "%":  return "Percent"
        case "^":  return "Caret"
        case "*":  return "Asterisk"
        case "+":  return "Plus"
        case "=":  return "Equals"
        case "_":  return "Underscore"
        case "\\": return "Backslash"
        case "|":  return "Vertical bar"
        case "~":  return "Tilde"
        case "<":  return "Less than"
        case ">":  return "Greater than"
        case "€":  return "Euro sign"
        case "£":  return "Pound sign"
        case "¥":  return "Yen sign"
        case "•":  return "Bullet"
        default:   return text
        }
    }
}

// MARK: - Geometry (UIKit-free)

public struct LayoutRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

public enum DeviceIdiom: String, Equatable, Sendable {
    case phone
    case pad
}

/// `UIEdgeInsets` without UIKit, so the metrics arithmetic stays testable on
/// Linux. Only the three edges the keyboard can be obstructed on are modelled;
/// there is nothing above a keyboard.
public struct LayoutEdgeInsets: Equatable, Sendable {
    public var left: Double
    public var right: Double
    public var bottom: Double

    public static let zero = LayoutEdgeInsets(left: 0, right: 0, bottom: 0)

    public init(left: Double = 0, right: Double = 0, bottom: Double = 0) {
        self.left = max(0, left)
        self.right = max(0, right)
        self.bottom = max(0, bottom)
    }

    /// The wider of the two sides. Applied symmetrically for the same reason
    /// Android's `AuraKeyboardView` takes `maxOf(bars.left, bars.right)`: a
    /// keyboard whose left and right margins differ by 44 pt reads as broken
    /// even when the narrow side is technically usable.
    public var horizontal: Double { max(left, right) }
}

/// Spacing/size values for one layout pass. All values are in points.
public struct KeyboardMetrics: Equatable, Sendable {
    public var horizontalInset: Double
    public var topInset: Double
    public var bottomInset: Double
    public var rowSpacing: Double
    public var keySpacing: Double
    public var rowHeight: Double

    public init(horizontalInset: Double, topInset: Double, bottomInset: Double,
                rowSpacing: Double, keySpacing: Double, rowHeight: Double) {
        self.horizontalInset = horizontalInset
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.rowSpacing = rowSpacing
        self.keySpacing = keySpacing
        self.rowHeight = rowHeight
    }

    public func totalHeight(rowCount: Int) -> Double {
        guard rowCount > 0 else { return topInset + bottomInset }
        return topInset + bottomInset
            + Double(rowCount) * rowHeight
            + Double(rowCount - 1) * rowSpacing
    }

    /// The same metrics fitted into `height`, **without ever shrinking a cap**.
    ///
    /// The host sometimes gives the keyboard a container shorter than its
    /// content (gh#276: 216 pt on the first appearance after a cold app launch,
    /// 242 afterwards). Something has to give, and the caps are the one thing
    /// that must not: their frames must stay stock-coincident because the
    /// hosting layer forwards touches by the stock layout (#219). So the grid
    /// gives up its padding first, then tightens the space between rows, and
    /// only reports a shortfall if even that cannot fit.
    ///
    /// The result's total height is exactly `min(height, natural)` whenever the
    /// caps alone fit, with any leftover handed to `topInset` — so a caller that
    /// sizes the root view to the container has no unexplained gap to distribute.
    /// `shortfall` is the amount that still does not fit (0 in the normal case);
    /// a positive value means the caller must decide, and this is where it is
    /// measured rather than guessed.
    ///
    /// - Parameter rowSpacingFloor: the tightest pitch allowed between rows.
    public func fittedToHeight(_ height: Double, rowCount: Int,
                               rowSpacingFloor: Double = 3.0)
        -> (metrics: KeyboardMetrics, shortfall: Double) {
        let natural = totalHeight(rowCount: rowCount)
        guard height < natural else {
            var filled = self
            filled.topInset += (height - natural)
            return (filled, 0)
        }

        var fitted = self
        var deficit = natural - height

        // Give up padding first: bottom before top (the top edge is where the
        // suggestion band sits, and keeping a little there matters more than
        // keeping space under the last row).
        let bottomRoom = max(0, fitted.bottomInset)
        let takeBottom = min(bottomRoom, deficit)
        fitted.bottomInset -= takeBottom
        deficit -= takeBottom

        let topRoom = max(0, fitted.topInset)
        let takeTop = min(topRoom, deficit)
        fitted.topInset -= takeTop
        deficit -= takeTop

        if deficit > 0, rowCount > 1 {
            let pitches = Double(rowCount - 1)
            let room = max(0, fitted.rowSpacing - rowSpacingFloor) * pitches
            let take = min(room, deficit)
            fitted.rowSpacing -= take / pitches
            deficit -= take
        }

        // Hand any remainder back to the top inset so the total is exact.
        let total = fitted.totalHeight(rowCount: rowCount)
        if deficit <= 0, total < height {
            fitted.topInset += (height - total)
        }
        let shortfall = max(0, fitted.totalHeight(rowCount: rowCount) - height)
        return (fitted, shortfall)
    }

    /// Reference widths the base metrics were tuned against.
    static func referenceWidth(for idiom: DeviceIdiom) -> Double {
        switch idiom {
        case .phone: return 390   // iPhone 14/15/16 portrait
        case .pad:   return 820   // iPad 10.9" portrait
        }
    }

    /// Width below which an iPad keyboard is not really an iPad keyboard.
    ///
    /// A floating keyboard, a Slide Over pane and a narrow split view all hand
    /// the extension a container in the 300–400 pt range while
    /// `userInterfaceIdiom` still says `.pad` and the *window* still looks
    /// landscape. Sized with the docked-iPad-landscape numbers, that container
    /// gets 68 pt rows — keys taller than they are wide, and a total height
    /// larger than the floating keyboard the system will actually draw. Below
    /// this width the phone profile is the honest description of the space.
    static let compactContainerWidth: Double = 500

    /// Derive metrics from the container width. Nothing here is a fixed frame:
    /// spacing and insets scale linearly with width (clamped), and row height
    /// comes from an idiom/orientation base with a mild width adjustment.
    ///
    /// The base numbers are eyeballed against the system keyboard and are the
    /// one part of this file that genuinely needs on-device verification.
    ///
    /// `safeArea` is the container's own unobstructed-area inset. **RESOLVED ON
    /// DEVICE, 2026-08-06:** the bottom case honoured it as an internal floor —
    /// `max(base, safeArea.bottom)` — on the theory that the view might extend
    /// under the home indicator / system dock row and need to pad itself away
    /// from it. On a physical device this produced a large, visibly wrong gap
    /// between the last key row and the system row below it: `view.safeAreaInsets
    /// .bottom` reports the real ~34pt home-indicator height even though iOS
    /// already positions and sizes the extension's view to sit above that row on
    /// its own — so honouring it *inside* the view's own content reserved that
    /// space twice. Bottom no longer reads `safeArea` at all; the inset here is
    /// ordinary row-spacing padding, same shape as `topInset`.
    ///
    /// `horizontalInset` still reads `safeArea.horizontal` (the sensor-housing /
    /// Dynamic-Island case in landscape) and has NOT been confirmed either way —
    /// only the bottom case has been exercised on real hardware so far. Treat it
    /// as carrying the same open question until landscape is actually tested.
    public static func metrics(containerWidth: Double,
                               idiom: DeviceIdiom,
                               isLandscape: Bool,
                               safeArea: LayoutEdgeInsets = .zero) -> KeyboardMetrics {
        let isCompactContainer = idiom == .pad
            && containerWidth > 0
            && containerWidth < compactContainerWidth
        let resolvedIdiom: DeviceIdiom = isCompactContainer ? .phone : idiom
        // A floating or Slide Over keyboard is portrait-shaped whatever the
        // device is doing, so the landscape (short-row) profile must not follow
        // the window into it.
        let resolvedLandscape = isCompactContainer ? false : isLandscape

        let reference = referenceWidth(for: resolvedIdiom)
        let rawScale = containerWidth > 0 ? containerWidth / reference : 1.0
        let scale = min(max(rawScale, 0.80), 1.45)

        let baseRowHeight: Double
        let baseRowSpacing: Double
        let baseKeySpacing: Double
        let baseHorizontalInset: Double

        switch (resolvedIdiom, resolvedLandscape) {
        case (.phone, false):
            // MEASURED from the founder's stock-keyboard screenshot (iOS 26,
            // 393 pt iPhone, 2026-08-13): cap height 43.2, row gap 10.8 (row
            // pitch 54.0), key pitch 38.66 (cap ~31, gap ~7.4), first cap edge
            // 7.5 from the screen edge. Matching stock's frames EXACTLY is a
            // TOUCH-DELIVERY requirement, not aesthetics: the hosting layer's
            // forwarding map is stock-shaped, and our previous grid sat ~20 pt
            // low with different pitches — every row boundary misaligned.
            baseRowHeight = 43.2; baseRowSpacing = 10.8; baseKeySpacing = 7.4; baseHorizontalInset = 4.0
        case (.phone, true):
            baseRowHeight = 34; baseRowSpacing = 6;  baseKeySpacing = 5; baseHorizontalInset = 3
        case (.pad, false):
            baseRowHeight = 58; baseRowSpacing = 12; baseKeySpacing = 10; baseHorizontalInset = 6
        case (.pad, true):
            baseRowHeight = 68; baseRowSpacing = 14; baseKeySpacing = 12; baseHorizontalInset = 6
        }

        // Row height tracks width only weakly — a wide phone does not want
        // dramatically taller keys, but a 320 pt SE does want shorter ones.
        let heightScale = min(max(0.5 + 0.5 * scale, 0.86), 1.20)

        // Phone-portrait insets are MEASURED, not derived: stock's top row of
        // caps sits 10.8 below its container top, and its bottom row ends
        // 24.5 ABOVE the container bottom — that strip belongs to the system
        // globe/mic dock, and a grid anchored below it (as ours was) puts the
        // whole keyboard ~20 pt below the hosting layer's stock-shaped
        // forwarding map. Grid total: 10.8 + 4×43.2 + 3×10.8 + 3.7 = 219.7.
        // Stock's container is 240.5 = that grid PLUS the 24.5 pt system
        // dock strip below it, which is drawn outside this view and must not
        // be claimed here — the previous comment said 240.5 and described the
        // system's whole container as if it were our grid (gh#261).
        let topInset: Double
        let bottomInset: Double
        if resolvedIdiom == .phone && !resolvedLandscape {
            topInset = 10.8 * scale
            bottomInset = 3.7 * scale
        } else {
            topInset = baseRowSpacing * 0.5 * scale
            bottomInset = baseRowSpacing * 0.5 * scale
        }
        return KeyboardMetrics(
            horizontalInset: max(baseHorizontalInset * scale, safeArea.horizontal),
            topInset: topInset,
            bottomInset: bottomInset,
            rowSpacing: baseRowSpacing * scale,
            keySpacing: baseKeySpacing * scale,
            rowHeight: baseRowHeight * heightScale
        )
    }
}

/// Turns a `KeyboardLayout` + `KeyboardMetrics` into one frame per key.
///
/// The returned frames are *slot* rects: the full touch target. `KeyView`
/// insets its visual cap inside the slot so the tappable area stays larger
/// than the drawn key (this is how the system keyboard gets its hit accuracy).
public enum KeyboardLayoutSolver {

    public static func solve(layout: KeyboardLayout,
                             in bounds: LayoutRect,
                             metrics: KeyboardMetrics) -> [[LayoutRect]] {
        let contentWidth = max(0, bounds.width - 2 * metrics.horizontalInset)
        var y = bounds.y + metrics.topInset
        var result: [[LayoutRect]] = []
        result.reserveCapacity(layout.rows.count)

        for row in layout.rows {
            // Slots = optional leading pad, the keys, optional trailing pad.
            var weights: [Double] = []
            if row.leadingPadWeight > 0 { weights.append(row.leadingPadWeight) }
            let firstKeySlot = weights.count
            weights.append(contentsOf: row.keys.map { $0.weight })
            if row.trailingPadWeight > 0 { weights.append(row.trailingPadWeight) }

            let totalWeight = weights.reduce(0, +)
            let gapCount = max(0, weights.count - 1)
            let usableWidth = max(0, contentWidth - Double(gapCount) * metrics.keySpacing)
            let unit = totalWeight > 0 ? usableWidth / totalWeight : 0

            var x = bounds.x + metrics.horizontalInset
            var rects: [LayoutRect] = []
            rects.reserveCapacity(row.keys.count)

            for (index, weight) in weights.enumerated() {
                let width = unit * weight
                let isKey = index >= firstKeySlot && index < firstKeySlot + row.keys.count
                if isKey {
                    rects.append(LayoutRect(x: x, y: y, width: width, height: metrics.rowHeight))
                }
                x += width + metrics.keySpacing
            }

            result.append(rects)
            y += metrics.rowHeight + metrics.rowSpacing
        }

        return result
    }

    /// Expand the solved slot rects so they TILE the container with no
    /// uncovered gutters: each key's touch rect extends to the midpoint of the
    /// gap toward its neighbour, and edge keys extend to the container edges.
    /// The founder's requirement, verbatim: "absolutely no room to ever press
    /// the keyboard without a key being activated" — and the measured iOS 26
    /// reality that taps landing on view-less gutter pixels were never even
    /// delivered to the extension process (2026-08-12; the ~6pt column gutters,
    /// ~9pt row gutters and edge insets summed to ~25% of the surface). Visual
    /// gaps stay identical: the caller grows each key's cap inset by exactly
    /// the amount its slot grew, so gaps become paint inside the key — the
    /// AOSP model ("hitboxes tile the full key pitch; gaps are paint").
    public static func tile(_ frames: [[LayoutRect]], in bounds: LayoutRect) -> [[LayoutRect]] {
        guard !frames.isEmpty else { return frames }
        var tiled: [[LayoutRect]] = []
        tiled.reserveCapacity(frames.count)

        for (rowIndex, row) in frames.enumerated() {
            guard !row.isEmpty else { tiled.append(row); continue }

            let top: Double
            if rowIndex == 0 {
                top = bounds.y
            } else if let previousRow = frames[rowIndex - 1].first {
                top = (previousRow.maxY + row[0].y) / 2
            } else {
                top = row[0].y
            }
            let bottom: Double
            if rowIndex == frames.count - 1 {
                bottom = bounds.maxY
            } else if let nextRow = frames[rowIndex + 1].first {
                bottom = (row[0].maxY + nextRow.y) / 2
            } else {
                bottom = row[0].maxY
            }

            var tiledRow: [LayoutRect] = []
            tiledRow.reserveCapacity(row.count)
            for (keyIndex, rect) in row.enumerated() {
                let left = keyIndex == 0
                    ? bounds.x
                    : (row[keyIndex - 1].maxX + rect.x) / 2
                let right = keyIndex == row.count - 1
                    ? bounds.maxX
                    : (rect.maxX + row[keyIndex + 1].x) / 2
                tiledRow.append(LayoutRect(x: left, y: top,
                                           width: right - left, height: bottom - top))
            }
            tiled.append(tiledRow)
        }
        return tiled
    }
}
