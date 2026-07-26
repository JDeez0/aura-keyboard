//
//  AuraClock.swift
//  AuraHost — Support
//
//  Named `AuraClock` rather than `Clock` deliberately: the standard library has had a
//  `Clock` protocol since Swift 5.7 and shadowing it makes every use site ambiguous.
//
//  Every date-dependent decision in Core goes through this so tests can be
//  deterministic without sleeping: cooldowns, sustain windows, lockout expiry,
//  time-of-day rules, and the insights week boundaries.
//

import Foundation

protocol AuraClock: Sendable {
    var now: Date { get }
    /// Used for hour-of-day and week-boundary arithmetic. Injectable so tests can pin
    /// a timezone and avoid the "passes everywhere except in Auckland" class of bug.
    var calendar: Calendar { get }
}

struct SystemClock: AuraClock {
    var now: Date { Date() }
    var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        cal.firstWeekday = 2   // Monday, so "this week" matches the user's week
        return cal
    }

    init() {}
}

/// Test clock. Mutable, non-`Sendable`-safe by design — tests are single-threaded.
final class FixedClock: AuraClock, @unchecked Sendable {
    var now: Date
    var calendar: Calendar

    init(now: Date, calendar: Calendar = FixedClock.utcCalendar) {
        self.now = now
        self.calendar = calendar
    }

    static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        cal.firstWeekday = 2
        return cal
    }

    func advance(by interval: TimeInterval) { now = now.addingTimeInterval(interval) }
}
