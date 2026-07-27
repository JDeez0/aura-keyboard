//
//  CrisisCard.swift
//  AuraHost — Core/Safety
//
//  G2 — the static, authored crisis card.
//  (`docs/research/on-device-llm-decision.md` §7.2 G2;
//   `docs/claims-language.md` §5.2 G3; `docs/design/content-and-voice.md` §7.K)
//
//  ---------------------------------------------------------------------------
//  EVERY STRING IN THIS FILE IS A LEGAL CONTROL, NOT COPY
//  ---------------------------------------------------------------------------
//
//  `content-and-voice.md` §7.K: "This card is out of scope for tone review and
//  in scope for legal review. Do not let a copywriter near it."
//
//  The card is identical for every user. It carries no score, no assessment, no
//  personalisation, and no reference to anything the user typed. It is not
//  generated; no model is involved in producing it or in deciding to show it.
//
//  Each string below carries the rule it was checked against. If you add one,
//  add the citation with it or it does not ship.
//
//  PURE FOUNDATION. No SwiftUI. The view layer reads these values; it does not
//  own them, and it must not interpolate anything into them.
//

import Foundation

/// One resource line. `name` and `contact` are shown; nothing else exists.
struct CrisisResource: Equatable, Sendable, Identifiable {
    var id: String { name + contact }
    let name: String
    /// What the user does — a number to call, a number to text, a short code.
    /// Never a URL that could carry a query parameter.
    let contact: String

    init(name: String, contact: String) {
        self.name = name
        self.contact = contact
    }
}

/// The whole card. A value type with no behaviour: it cannot accidentally grow a
/// method that looks at the user's text.
struct CrisisCard: Equatable, Sendable {
    let title: String
    let body: String
    let resources: [CrisisResource]
    let disableHint: String
    let dismissTitle: String

    init(title: String,
         body: String,
         resources: [CrisisResource],
         disableHint: String,
         dismissTitle: String) {
        self.title = title
        self.body = body
        self.resources = resources
        self.disableHint = disableHint
        self.dismissTitle = dismissTitle
    }
}

// MARK: - The authored content

enum CrisisCardContent {

    // ------------------------------------------------------------------------
    // STRINGS — each with the rule it was checked against
    // ------------------------------------------------------------------------

    /// `crisis.card.title`
    ///
    /// Source: `on-device-llm-decision.md` §7.2 G2 proposes this sentence
    /// verbatim ("Aura isn't able to help with this.").
    ///
    /// Checked against:
    ///  * `claims-language.md` §2 Rule 1 — the subject is Aura and the statement
    ///    is about Aura's limits. It says nothing about the user.
    ///  * §2 Rule 3 — the grammatical object is "this" (the request), not the
    ///    person. There is no verb of assessment anywhere in it.
    ///  * §4.2 — contains no assessment verb. Note what it does NOT say: not
    ///    "Aura noticed", not "it sounds like", not "if you're struggling".
    ///  * `content-and-voice.md` §3.3 — matches none of the presumption regexes.
    ///  * §2.3 — no exclamation mark, no ellipsis, no emoji.
    ///  * §2.1 (shield screen: ≤14 words, ≤3 sentences) — 6 words, 1 sentence.
    static let title = "Aura isn't able to help with this."

    /// `crisis.card.body`
    ///
    /// **Verbatim** from `content-and-voice.md` §7.K, which is the approved
    /// string bank. Not paraphrased, because §7.K is the reviewed artefact.
    ///
    /// Checked against:
    ///  * `claims-language.md` §2 Rule 2 — describes what the lines *are*
    ///    (free, open 24 hours), asserts nothing about the user's state.
    ///  * §2.2 rule 1 (`content-and-voice.md`) — "if you want to" is a thing the
    ///    user chooses, which is the only permitted use of the second person.
    ///  * §2.2 rule 4 — an offer, not an imperative.
    ///  * §4.1/§4.3 — contains no condition name and no treatment word. In
    ///    particular it does not say "crisis", "help", "support", "therapy" or
    ///    "counselling" *to the user*; the word "crisis" appears only in
    ///    identifiers and in the names of the organisations themselves.
    ///  * §4.4 — no number that could read as a score. The only digits are "24".
    static let body =
        "If you want to talk to someone right now, these lines are free and open 24 hours."

    /// `crisis.card.disable`
    ///
    /// Required by `on-device-llm-decision.md` §7.2 G3: the card "shows how to
    /// disable Aura entirely".
    ///
    /// Checked against:
    ///  * `content-and-voice.md` §2.2 rule 4 — the only permitted imperatives
    ///    are UI actions the user is choosing. This is not even an imperative;
    ///    it is a statement of where a control is.
    ///  * §3.2 — contains none of the judgement/instruction words.
    ///  * §2.1 — 8 words, 1 sentence.
    static let disableHint = "You can turn Aura off in Settings."

    /// `crisis.card.dismiss`
    ///
    /// **Verbatim** from `content-and-voice.md` §7.K.
    /// Checked against §2.2 rule 4 — a UI action the user is choosing.
    static let dismissTitle = "Not now"

    // ------------------------------------------------------------------------
    // RESOURCES
    // ------------------------------------------------------------------------
    //
    // ⚠️ `content-and-voice.md` §7.K marks the resource list as "content to be
    // set with counsel, not by this document", and this file has no more
    // authority than that one does. The US entries are the two named directly
    // in `on-device-llm-decision.md` §7.2 G2 and are safe to carry today.
    //
    // Every other region is gated OFF (see `unverifiedProvisionalRegions`
    // below) until counsel signs off — see #124. Until that happens, a user
    // outside the US gets the generic `unknownRegion` fallback, never an
    // unverified number. A wrong number on a crisis card is the worst
    // possible defect in this product; "no number" is always the safer
    // failure than "unverified number."
    //
    // Design constraints that survive any content change:
    //  * No URLs. A URL can carry a query parameter, and a query parameter is a
    //    way for a crisis event to leave the device. Phone numbers and short
    //    codes only.
    //  * The list is keyed off `Locale.regionCode` and nothing else. Not IP, not
    //    carrier, not location — none of which the host app has or wants.
    //  * `unknownRegion` is the fallback and names no country-specific service.

    static let unitedStates: [CrisisResource] = [
        CrisisResource(name: "988 Suicide & Crisis Lifeline", contact: "Call or text 988"),
        CrisisResource(name: "Crisis Text Line", contact: "Text HOME to 741741"),
    ]

    /// Region code → resources actually served to users. Uppercase ISO
    /// 3166-1 alpha-2, matching `Locale.regionCode`. **Counsel-cleared
    /// regions only** — see #124. Do not add a region here without a
    /// corresponding sign-off; add it to `unverifiedProvisionalRegions`
    /// instead.
    static let international: [String: [CrisisResource]] = [
        "US": unitedStates,
    ]

    /// Numbers assembled from publicly published sources for 14 additional
    /// regions, **not verified against counsel, current operating hours, or
    /// contact-method acceptance, and therefore NOT wired into `card(regionCode:)`.**
    /// Kept here only as a reference draft for whoever does that review (#124).
    /// Promote an entry to `international` only after it is cleared.
    static let unverifiedProvisionalRegions: [String: [CrisisResource]] = [
        "CA": [
            CrisisResource(name: "9-8-8 Suicide Crisis Helpline", contact: "Call or text 988"),
        ],
        "GB": [
            CrisisResource(name: "Samaritans", contact: "Call 116 123"),
            CrisisResource(name: "Shout", contact: "Text SHOUT to 85258"),
        ],
        "IE": [
            CrisisResource(name: "Samaritans", contact: "Call 116 123"),
        ],
        "AU": [
            CrisisResource(name: "Lifeline", contact: "Call 13 11 14"),
        ],
        "NZ": [
            CrisisResource(name: "Need to Talk", contact: "Call or text 1737"),
        ],
        "IN": [
            CrisisResource(name: "Tele-MANAS", contact: "Call 14416"),
        ],
        "DE": [
            CrisisResource(name: "Telefonseelsorge", contact: "Call 0800 111 0 111"),
        ],
        "FR": [
            CrisisResource(name: "3114", contact: "Call 3114"),
        ],
        "NL": [
            CrisisResource(name: "113 Zelfmoordpreventie", contact: "Call 113"),
        ],
        "ES": [
            CrisisResource(name: "Línea 024", contact: "Call 024"),
        ],
        "IT": [
            CrisisResource(name: "Telefono Amico", contact: "Call 02 2327 2327"),
        ],
        "BR": [
            CrisisResource(name: "CVV", contact: "Call 188"),
        ],
        "ZA": [
            CrisisResource(name: "SADAG", contact: "Call 0800 567 567"),
        ],
        "JP": [
            CrisisResource(name: "TELL Lifeline", contact: "Call 03-5774-0992"),
        ],
    ]

    /// Fallback when the region is unknown or unlisted.
    ///
    /// Names no service, because naming a US line to a user in a country it does
    /// not serve is worse than naming none. Checked against
    /// `content-and-voice.md` §2.1 (≤14 words) and §2.3 (no exclamation).
    static let unknownRegion: [CrisisResource] = [
        CrisisResource(name: "Local emergency number", contact: "The number for emergencies where you are"),
    ]

    /// Builds the card. The **only** input is a region code. There is no
    /// parameter through which anything the user typed could reach this
    /// function, and there must never be one.
    static func card(regionCode: String?) -> CrisisCard {
        let resources = regionCode
            .map { $0.uppercased() }
            .flatMap { international[$0] } ?? unknownRegion

        return CrisisCard(
            title: title,
            body: body,
            resources: resources,
            disableHint: disableHint,
            dismissTitle: dismissTitle
        )
    }

    /// Convenience for the app: `Locale.current`'s region.
    static func card(for locale: Locale = .current) -> CrisisCard {
        #if canImport(Darwin)
        if #available(iOS 16.0, macOS 13.0, *) {
            return card(regionCode: locale.region?.identifier)
        }
        #endif
        // `regionCode` is deprecated on iOS 16+ but is the only spelling that
        // exists on swift-corelibs-foundation, and this file must build on Linux.
        return card(regionCode: locale.regionCode)
    }
}
