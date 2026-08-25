//
//  OnboardingCopy.swift
//  AuraHost — Onboarding
//
//  All onboarding copy in one file, so it can be reviewed as prose against
//  `docs/claims-language.md` and `pre-flight/03-privacy-posture.md` without reading
//  SwiftUI.
//
//  THE FULL ACCESS SCREEN IS THE PRODUCT'S BIGGEST FUNNEL RISK (R4/R5 in
//  `planning/04-risk-register.md`): "Apple's Full Access warning reads as 'this may be a
//  keylogger'. For a trust-first mental-health brand, this is the single biggest funnel
//  risk." It is treated here as load-bearing copy, not as a permission prompt.
//
//  The strategy, and why:
//
//  1. **Name the fear before Apple does.** The user is about to see a system alert
//     saying Aura can access everything they type, including credit cards. Reading that
//     cold, after a screen full of reassurance, feels like being caught out. Reading it
//     after Aura has already said it feels like Aura was straight with them. So the
//     screen quotes the warning first.
//
//  2. **Concede what is actually true.** Full Access does technically permit a keyboard
//     to read what is typed. Denying that is both false and detectable. The honest move
//     is to concede the capability and then be specific about the constraint.
//
//  3. **Structural claims, not promises.** "We would never" is worth nothing. "The type
//     that carries data out of the keyboard has no text field, and the app rejects any
//     message that contains one" is a claim about the code, and it is true — see
//     `Shared/AuraSignalKit/Identifiers.swift`.
//
//  4. **A real way out.** The offline keyboard is genuinely useful without Full Access
//     (`00-v1-scope.md` §A-0, and Apple requires it). "Not now" is a first-class button,
//     not greyed-out text. Users who feel cornered do not grant permissions; they delete
//     apps.
//
//  5. **No dark patterns.** One primary action per screen, no alert-mirroring, no fake
//     system chrome — Apple HIG Privacy, and hurdle H1.
//
//  Claims-language check: nothing here diagnoses, names a condition, or describes a
//  psychological state. Every sentence is about typing behaviour or the user's choices.
//

import Foundation

enum OnboardingCopy {

    // MARK: Welcome

    static let welcomeTitle = "Everyone sends things they regret"
    static let welcomeBody = """
    Aura is a keyboard. When you're typing something long and heated, it offers you a \
    pause — and, if you want, it locks the apps you chose for as long as you chose.

    You decide what counts as heated. You decide which apps. You decide for how long. \
    You decide what Aura says when it steps in.

    Everything happens on this phone. Nothing you type is stored or sent anywhere.
    """
    static let welcomeAction = "Get started"

    // MARK: Age gate

    static let ageGateTitle = "Aura is for adults"
    static let ageGateBody = """
    Aura is 18+. It's a self-regulation tool for the person holding the phone — not a \
    parental control, and not built for teenagers.
    """
    static let ageGateFieldLabel = "Your date of birth"
    static let ageGateFootnote = """
    Aura works out whether you're 18 and then forgets the date. Your birthday is never \
    saved, never sent, and never appears in the file Aura keeps.
    """
    static let ageGateAction = "Continue"
    static let ageGateFailure = """
    Aura is 18+ only, so this is where it stops. Nothing has been saved.
    """

    // MARK: Privacy

    static let privacyTitle = "What Aura keeps"
    static let privacyBody = """
    This is the whole list. You can see the actual file any time in Settings → \
    Export my data, and delete all of it with one button.
    """

    struct PrivacyRow: Identifiable {
        let id = UUID()
        let kept: Bool
        let item: String
        let detail: String
    }

    static let privacyInventory: [PrivacyRow] = [
        PrivacyRow(kept: true,  item: "A score and a timestamp",
                   detail: "A number from 0 to 1 and the moment it happened. Nothing else about the message."),
        PrivacyRow(kept: true,  item: "How long the message was",
                   detail: "A character count. Not the characters."),
        PrivacyRow(kept: true,  item: "Your rules and your words",
                   detail: "What you typed into Aura: rule names, what you asked Aura to say, your notes."),
        PrivacyRow(kept: true,  item: "Words you type often",
                   detail: "Single words, so autocorrect learns your vocabulary. They stay in the keyboard, on this phone, and clear from Settings."),
        PrivacyRow(kept: false, item: "What you type in other apps",
                   detail: "Your sentences are never written down or sent anywhere — held in memory a few seconds and overwritten. Single frequent words, above, are the one exception."),
        PrivacyRow(kept: false, item: "Who you were messaging",
                   detail: "Aura never sees contacts, names, or conversations."),
        PrivacyRow(kept: false, item: "Anything on a server",
                   detail: "Aura has no account and no backend. There is nowhere for it to go.")
    ]

    static let privacyAction = "Makes sense"

    // MARK: Install keyboard

    static let installTitle = "Add the Aura keyboard"
    static let installBody = """
    Aura only works when it's the keyboard you're typing on. Adding it takes four taps.
    """
    static let installSteps = [
        "Open Settings",
        "General → Keyboard → Keyboards",
        "Add New Keyboard…",
        "Choose Aura"
    ]
    static let installFootnote = """
    Then tap and hold the 🌐 globe key in any app to switch to Aura. You can switch back \
    to your usual keyboard the same way, whenever you like.
    """
    static let installAction = "Open Settings"
    static let installSkip = "I've done this"

    // MARK: Full Access — R5

    static let fullAccessTitle = "The scary switch"

    /// Quoted first, deliberately. See the note at the top of this file.
    static let fullAccessAppleWarning = """
    When you turn on Full Access, iOS will warn you that the keyboard can access \
    everything you type, "including credit card numbers and street addresses".
    """

    static let fullAccessConcession = """
    That warning is accurate. It applies to every third-party keyboard, including Aura. \
    Without Full Access, Aura cannot read what you're typing, which means it cannot \
    notice when something is escalating.
    """

    static let fullAccessStructure = """
    Here is what Aura does with it, specifically:

    • What you type goes into a small buffer in memory — the last few hundred \
    characters. It is never written to disk.
    • A model on this phone reads that buffer and produces one number.
    • The buffer is overwritten. The number is all that leaves the keyboard.

    The message Aura's keyboard sends to Aura's app has no field for text. It carries a \
    number, a timestamp, and a length. If a future version of the keyboard ever tried to \
    send words, the app would reject the message and tell you it had — that check is in \
    the code, and you can see the rejections in Settings → Diagnostics.
    """

    static let fullAccessChoice = """
    You don't have to turn this on. Aura works as an ordinary keyboard without it, and \
    you can turn it on later once you've used it for a while. Plenty of people should \
    wait.
    """

    static let fullAccessSteps = [
        "Settings → General → Keyboard → Keyboards",
        "Tap Aura",
        "Turn on Allow Full Access"
    ]
    static let fullAccessAction = "Open Settings"
    static let fullAccessDone = "I've turned on Full Access"
    static let fullAccessSkip = "Not now — use Aura without it"

    // MARK: Screen Time

    static let screenTimeTitle = "Locking apps (optional)"
    static let screenTimeBody = """
    If you want Aura to actually put an app out of reach for a while, it needs Screen \
    Time access. iOS will ask you to confirm with Face ID.

    Aura uses it for one thing: shielding the apps you pick, for the length you pick, \
    and then clearing the shield. It cannot see your usage history and it never picks \
    apps for you.
    """
    static let screenTimeUnavailableBody = """
    App locking isn't available in this build of Aura yet — it needs a permission from \
    Apple that's still being reviewed.

    Everything else works. When something crosses one of your rules, Aura will nudge you \
    in the keyboard and send you a notification instead of locking anything.
    """
    static let screenTimeAction = "Allow Screen Time access"
    static let screenTimeSkip = "Skip — just nudge me"

    // MARK: First rule

    static let firstRuleTitle = "What should Aura watch for?"
    static let firstRuleBody = """
    A few questions about the messages you'd rather not send. Aura only ever \
    watches for what you describe here.

    Start rough. You can change any of it later.
    """
    static let firstRuleAction = "Answer a few questions"
    static let firstRuleSkip = "Later"
    static let firstRuleSkipConsequence =
        "Until you do, Aura types normally and watches for nothing."

    // MARK: Done

    static let doneTitle = "That's it"
    static let doneBody = """
    Switch to the Aura keyboard with the 🌐 globe key and use it like any other keyboard. \
    Aura will step in when one of your rules says to.

    If it gets one wrong, tell it — there's a button on every reflection. That's how you \
    tune it.
    """
    static let doneAction = "Start using Aura"
}
