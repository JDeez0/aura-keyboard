//
//  KeyboardTheme.swift
//  AuraKeyboard
//
//  Light/dark colours for the keyboard.
//
//  Two independent inputs decide the appearance:
//    1. `UITraitCollection.userInterfaceStyle` — the system light/dark setting.
//    2. `UIKeyboardAppearance` from the host text field — an app can force a
//       dark keyboard in a light system (`.dark`) or vice versa.
//  (2) wins when it is not `.default`.
//
//  ⚠️ `textDocumentProxy.keyboardAppearance` is a live crash source. Apple
//  Developer Forums thread 804509 (Oct 2025, iOS 26, still unanswered) shows
//  third-party keyboards crashing in `objc_msgSend` →
//  `-[_UITextDocumentInterface _controllerState]` on exactly this property.
//  `ProxyTraits` therefore reads it through `responds(to:)` and can be disabled
//  wholesale with one constant. Default behaviour: read it, but never trust it
//  to exist.
//
//  Memory: a KeyboardTheme is ~14 UIColor references (~1 KB). One instance is
//  held by the controller and handed to the views; keys do not each own one.
//

#if canImport(UIKit)
import UIKit

// MARK: - Resolved style

public enum KeyboardStyle: String, Equatable, Sendable {
    case light
    case dark
}

// MARK: - Theme

public struct KeyboardTheme {

    public let style: KeyboardStyle

    public let keyboardBackground: UIColor
    public let primaryKeyBackground: UIColor
    public let primaryKeyHighlight: UIColor
    public let secondaryKeyBackground: UIColor
    public let secondaryKeyHighlight: UIColor
    public let accentKeyBackground: UIColor
    public let accentKeyHighlight: UIColor

    public let primaryKeyForeground: UIColor
    public let secondaryKeyForeground: UIColor
    public let accentKeyForeground: UIColor

    public let keyShadow: UIColor
    public let separator: UIColor
    public let suggestionForeground: UIColor
    public let subduedForeground: UIColor

    /// Reflect card. Deliberately low-chroma — this surface appears at the
    /// user's worst moment and must not read as an alarm.
    public let cardBackground: UIColor
    public let cardForeground: UIColor
    public let cardAccent: UIColor

    // MARK: Resolution

    /// Pure decision function: system style + field appearance → keyboard style.
    /// Testable without instantiating UIKit views.
    public static func resolveStyle(userInterfaceStyle: UIUserInterfaceStyle,
                                    keyboardAppearance: UIKeyboardAppearance) -> KeyboardStyle {
        switch keyboardAppearance {
        case .dark:
            return .dark
        case .light:
            return .light
        default:
            return userInterfaceStyle == .dark ? .dark : .light
        }
    }

    public static func theme(for style: KeyboardStyle) -> KeyboardTheme {
        style == KeyboardStyle.dark ? KeyboardTheme.dark : KeyboardTheme.light
    }

    // MARK: Palettes

    /// Values approximate the system keyboard. They are constants rather than
    /// semantic system colours because `UIColor.systemGray*` does not follow a
    /// forced `.dark` keyboardAppearance inside a light app.
    ///
    /// `keyboardBackground` is only ever painted when Reduce Transparency is ON
    /// (see `KeyboardView.resolvedChromeBackground`); with it off the grid is
    /// `.clear` and the system's own surface shows through. So these two values
    /// are the *opaque* fallback and must equal the system keyboard's opaque
    /// reduce-transparency backing — which is the same gray as the rounded top
    /// bar and the globe/mic bottom bar the system draws around the extension.
    /// Calibrated 2026-08-12 from device screenshots with Reduce Transparency on:
    /// dark system chrome measured (43,43,43) ≈ white 0.17 (Aura was 0.13/#212121,
    /// visibly darker than the bars); light ≈ neutral #D1D1D6 (systemGray4). A
    /// fixed value can only match a *neutral* host — a host that tints its glass
    /// (e.g. Gemini's blue) tints the system bars too, which only a real
    /// `UIInputView(inputViewStyle:.keyboard)` can track. See
    /// docs/research/keyboard-background-architecture.md.
    public static let light = KeyboardTheme(
        style: .light,
        keyboardBackground:     UIColor(red: 0.82, green: 0.82, blue: 0.84, alpha: 1.00),
        primaryKeyBackground:   UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1.00),
        primaryKeyHighlight:    UIColor(red: 0.72, green: 0.73, blue: 0.76, alpha: 1.00),
        secondaryKeyBackground: UIColor(red: 0.67, green: 0.69, blue: 0.73, alpha: 1.00),
        secondaryKeyHighlight:  UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1.00),
        accentKeyBackground:    UIColor(red: 0.00, green: 0.48, blue: 1.00, alpha: 1.00),
        accentKeyHighlight:     UIColor(red: 0.20, green: 0.58, blue: 1.00, alpha: 1.00),
        primaryKeyForeground:   UIColor(white: 0.00, alpha: 1.00),
        secondaryKeyForeground: UIColor(white: 0.00, alpha: 1.00),
        accentKeyForeground:    UIColor(white: 1.00, alpha: 1.00),
        keyShadow:              UIColor(red: 0.53, green: 0.55, blue: 0.58, alpha: 1.00),
        separator:              UIColor(white: 0.00, alpha: 0.12),
        suggestionForeground:   UIColor(white: 0.00, alpha: 1.00),
        subduedForeground:      UIColor(white: 0.00, alpha: 0.45),
        cardBackground:         UIColor(red: 0.95, green: 0.96, blue: 0.97, alpha: 1.00),
        cardForeground:         UIColor(white: 0.10, alpha: 1.00),
        // #1F6B7A — design-system.md §4.2's `accent` token, exactly. Was
        // #297380: close but not equal, flagged in §4.4 and §11 as a
        // divergence to converge so the breath ring reads as the same
        // colour in the keyboard and in the host app.
        cardAccent:             UIColor(red: 0.12, green: 0.42, blue: 0.48, alpha: 1.00)
    )

    public static let dark = KeyboardTheme(
        style: .dark,
        keyboardBackground:     UIColor(white: 0.17, alpha: 1.00),
        primaryKeyBackground:   UIColor(white: 0.42, alpha: 1.00),
        primaryKeyHighlight:    UIColor(white: 0.28, alpha: 1.00),
        secondaryKeyBackground: UIColor(white: 0.26, alpha: 1.00),
        secondaryKeyHighlight:  UIColor(white: 0.42, alpha: 1.00),
        accentKeyBackground:    UIColor(red: 0.04, green: 0.52, blue: 1.00, alpha: 1.00),
        accentKeyHighlight:     UIColor(red: 0.24, green: 0.62, blue: 1.00, alpha: 1.00),
        primaryKeyForeground:   UIColor(white: 1.00, alpha: 1.00),
        secondaryKeyForeground: UIColor(white: 1.00, alpha: 1.00),
        accentKeyForeground:    UIColor(white: 1.00, alpha: 1.00),
        keyShadow:              UIColor(white: 0.04, alpha: 1.00),
        separator:              UIColor(white: 1.00, alpha: 0.14),
        suggestionForeground:   UIColor(white: 1.00, alpha: 1.00),
        subduedForeground:      UIColor(white: 1.00, alpha: 0.55),
        cardBackground:         UIColor(white: 0.20, alpha: 1.00),
        cardForeground:         UIColor(white: 0.96, alpha: 1.00),
        // #6FC3D2 — design-system.md §4.2's `accent` token (dark), exactly.
        // Was #73CCDB. See the light palette's cardAccent comment.
        cardAccent:             UIColor(red: 0.44, green: 0.76, blue: 0.82, alpha: 1.00)
    )

    // MARK: Per-style lookups

    public func background(for keyStyle: KeyStyle, highlighted: Bool) -> UIColor {
        switch keyStyle {
        case .primary:   return highlighted ? primaryKeyHighlight : primaryKeyBackground
        case .secondary: return highlighted ? secondaryKeyHighlight : secondaryKeyBackground
        case .accent:    return highlighted ? accentKeyHighlight : accentKeyBackground
        }
    }

    public func foreground(for keyStyle: KeyStyle) -> UIColor {
        switch keyStyle {
        case .primary:   return primaryKeyForeground
        case .secondary: return secondaryKeyForeground
        case .accent:    return accentKeyForeground
        }
    }
}

// MARK: - Defensive proxy trait reads

/// Every read of a `UITextInputTraits` property on `UITextDocumentProxy` goes
/// through here.
///
/// Those properties are `@objc optional` protocol requirements. If the host's
/// proxy does not implement one, calling it is an unrecognised selector — the
/// crash reported in Apple Forums 804509. `responds(to:)` is checked first, and
/// selectors are built with `NSSelectorFromString` rather than `#selector` so
/// nothing here depends on a protocol requirement being visible to Swift.
public enum ProxyTraits {

    /// Emergency switch. Set to false to stop reading host traits entirely; the
    /// keyboard then uses system defaults everywhere. Ship as `true`, flip if
    /// crash reports point here.
    public static let readsHostTraits = true

    public static func keyboardAppearance(of proxy: UITextDocumentProxy) -> UIKeyboardAppearance {
        guard readsHostTraits,
              let raw = integerTrait(named: "keyboardAppearance", of: proxy),
              let value = UIKeyboardAppearance(rawValue: raw)
        else { return .default }
        return value
    }

    public static func returnKeyType(of proxy: UITextDocumentProxy) -> UIReturnKeyType {
        guard readsHostTraits,
              let raw = integerTrait(named: "returnKeyType", of: proxy),
              let value = UIReturnKeyType(rawValue: raw)
        else { return .default }
        return value
    }

    public static func keyboardType(of proxy: UITextDocumentProxy) -> UIKeyboardType {
        guard readsHostTraits,
              let raw = integerTrait(named: "keyboardType", of: proxy),
              let value = UIKeyboardType(rawValue: raw)
        else { return .default }
        return value
    }

    public static func autocapitalizationType(of proxy: UITextDocumentProxy) -> UITextAutocapitalizationType {
        guard readsHostTraits,
              let raw = integerTrait(named: "autocapitalizationType", of: proxy),
              let value = UITextAutocapitalizationType(rawValue: raw)
        else { return .sentences }
        return value
    }

    public static func autocorrectionType(of proxy: UITextDocumentProxy) -> UITextAutocorrectionType {
        guard readsHostTraits,
              let raw = integerTrait(named: "autocorrectionType", of: proxy),
              let value = UITextAutocorrectionType(rawValue: raw)
        else { return .default }
        return value
    }

    /// The host's declared `textContentType`, as its raw string, or nil when the
    /// field declares none. Diagnostics only — `FieldTraits.snapshot(of:)` does
    /// its own read for the decision, so this cannot drift into being load-
    /// bearing. The value is a UIKit constant naming the KIND of field
    /// ("UITextContentTypeUsername"), never anything the user typed.
    public static func textContentTypeName(of proxy: UITextDocumentProxy) -> String? {
        guard readsHostTraits, let object = proxy as? NSObject else { return nil }
        guard object.responds(to: NSSelectorFromString("textContentType")) else { return nil }
        return object.value(forKey: "textContentType") as? String
    }

    private static func integerTrait(named name: String, of proxy: UITextDocumentProxy) -> Int? {
        guard let object = proxy as? NSObject else { return nil }
        guard object.responds(to: NSSelectorFromString(name)) else { return nil }
        guard let value = object.value(forKey: name) as? NSNumber else { return nil }
        return value.intValue
    }
}

// MARK: - UIKit → pure-model bridges

public extension AutocapitalizationStyle {
    init(_ uikit: UITextAutocapitalizationType) {
        switch uikit {
        case .none:          self = .none
        case .words:         self = .words
        case .sentences:     self = .sentences
        case .allCharacters: self = .allCharacters
        @unknown default:    self = .sentences
        }
    }
}

public extension DeviceIdiom {
    init(_ uikit: UIUserInterfaceIdiom) {
        self = (uikit == .pad) ? .pad : .phone
    }
}

public extension KeyboardLayoutProvider.Context {

    /// Title and tint for the return key, from `UIReturnKeyType`.
    static func returnKeyPresentation(for type: UIReturnKeyType) -> (title: String, isAccent: Bool) {
        switch type {
        case .go:             return ("Go", true)
        case .join:           return ("Join", true)
        case .next:           return ("Next", true)
        case .route:          return ("Route", true)
        case .search:         return ("Search", true)
        case .send:           return ("Send", true)
        case .done:           return ("Done", true)
        case .continue:       return ("Continue", true)
        case .emergencyCall:  return ("Emergency call", true)
        case .google, .yahoo: return ("Search", true)
        default:              return ("return", false)
        }
    }
}
#endif
