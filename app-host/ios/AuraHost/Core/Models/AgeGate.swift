//
//  AgeGate.swift
//  AuraHost — Core/Models
//
//  The v1 legal boundary: Aura is 18+.
//
//  This is pure date arithmetic and it used to live inside
//  `Onboarding/OnboardingView.swift`, a SwiftUI file. That placement made it invisible to
//  every build that cannot import SwiftUI, which meant the one rule with legal consequences
//  had no compiler-verified coverage at all. It is a model, not a view; it belongs here.
//
//  WHY 18 AND NOT 13
//  `planning/00-v1-scope.md` §B-2 defers minors permanently for v1: Aura reads what the
//  user types, and a product that does that for under-18s is a different regulatory
//  animal (COPPA for under-13s in the US, the UK Age Appropriate Design Code, and the
//  Illinois/California minors provisions that attach to anything adjacent to mental
//  state). The gate is self-declared — Aura asks and believes the answer — which is the
//  weakest possible mechanism, and deliberately so: the alternative is collecting
//  identity documents, which is a far larger privacy liability than the one it solves.
//
//  WHAT IS RECORDED: only the *instant of confirmation*. `dateOfBirth` stays in the
//  onboarding view's `@State` and dies with the view. Nothing about the user's age is
//  written to disk beyond the boolean "confirmed adult, at this timestamp".
//
//  PURE FOUNDATION. No UIKit, no SwiftUI.
//

import Foundation

/// Pure, so the boundary condition is unit-tested rather than eyeballed.
enum AgeGate {

    /// `planning/00-v1-scope.md` §B-2. Not a tuneable.
    static let minimumAge = 18

    /// True when `dateOfBirth` is at least `minimumAge` whole years before `now`.
    ///
    /// Whole *elapsed years*, per `Calendar`, not `now - dob >= 18 * 365.25 days` — so
    /// leap years and the user's own timezone are handled by the calendar rather than by
    /// arithmetic that is wrong one day in four. A user whose 18th birthday is today
    /// passes; a user whose 18th birthday is tomorrow does not.
    ///
    /// Fails closed: if the calendar cannot produce a year component at all, the answer
    /// is "not an adult".
    static func isAdult(dateOfBirth: Date, now: Date, calendar: Calendar = .current) -> Bool {
        guard let years = calendar.dateComponents([.year], from: dateOfBirth, to: now).year else {
            return false
        }
        return years >= minimumAge
    }
}
