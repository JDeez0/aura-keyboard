//
//  KaomojiCatalog.swift
//  AuraKeyboard
//
//  The kaomoji the panel shows, grouped by the feeling you are reaching for.
//
//  PURE SWIFT — no UIKit, so the contents are checked on Linux. That matters
//  more than it looks: these are dense sequences of combining marks, brackets
//  and CJK punctuation, and a single stray character turns a face into
//  gibberish that only shows up on a device. The tests assert every entry is
//  non-empty, unique, and free of the characters that break rendering or the
//  text proxy (newlines, tabs, unpaired escapes).
//
//  Ordering inside a group is deliberate: the most-used, most legible faces
//  come first, because the panel scrolls horizontally and the first few are
//  the only ones visible without a swipe.
//

import Foundation

public enum KaomojiCatalog {

    public struct Group: Equatable, Sendable {
        public let name: String
        public let entries: [String]

        public init(name: String, entries: [String]) {
            self.name = name
            self.entries = entries
        }
    }

    public static let groups: [Group] = [
        Group(name: "Joy", entries: [
            "(◕‿◕)", "(✿◠‿◠)", "(◠‿◠)", "＼(^o^)／", "(≧▽≦)", "(*^▽^*)",
            "(＾▽＾)", "(⌒‿⌒)", "(*≧ω≦*)", "ヽ(・∀・)ﾉ", "(´∀｀)", "(◔◡◔)",
            "(*・∀・*)", "(＾ω＾)", "\\(≧▽≦)/", "(o^▽^o)", "(´｡• ᵕ •｡`)",
            "( ˆ▿ˆ )", "(๑˃ᴗ˂)ﻭ", "(灬º‿º灬)",
        ]),
        Group(name: "Love", entries: [
            "(♡°▽°♡)", "(´｡• ω •｡`) ♡", "(*♡∀♡)", "(◍•ᴗ•◍)❤", "♡(˃͈ દ ˂͈ ༶ )",
            "(っ˘♡˘ς)", "(*˘︶˘*).｡.:*♡", "( ˘ ³˘)♥", "(♡μ_μ)", "(≧◡≦) ♡",
            "♡( ◡‿◡ )", "(´ε｀ )♡", "( ͡° ᴥ ͡°)♡", "ヽ(o♡o)/", "(♡‿♡)",
        ]),
        Group(name: "Sad", entries: [
            "(╥﹏╥)", "( ╥ω╥ )", "(っ˘̩╭╮˘̩)っ", "(｡•́︿•̀｡)", "(ಥ﹏ಥ)",
            "(´；ω；`)", "(T_T)", "(ㄒoㄒ)", "( ˃̣̣̥᷄⌓˂̣̣̥᷅ )", "(っ- ‸ - ς)",
            "(◞‸◟)", "( ｡ᵕ ᵕ ｡)", "｡ﾟ(ﾟ´Д｀ﾟ)ﾟ｡", "(´-ω-`)", "(⌣_⌣”)",
        ]),
        Group(name: "Angry", entries: [
            "(╯°□°）╯︵ ┻━┻", "(ノಠ益ಠ)ノ彡┻━┻", "ヽ(`Д´)ﾉ", "(¬_¬)", "(╬ Ò﹏Ó)",
            "(°ㅂ°╬)", "ಠ_ಠ", "(¬､¬)", "(＃`Д´)", "(-_-メ)", "٩(╬ʘ益ʘ╬)۶",
            "(ﾒ` ﾛ ´)", "(╯‵□′)╯", "(¬▂¬)", "(≖_≖ )",
        ]),
        Group(name: "Surprised", entries: [
            "(⊙_⊙)", "Σ(°ロ°)", "(ﾟoﾟ)", "(⊙_◎)", "(°o°)", "Σ(っ °Д °;)っ",
            "(*ﾟoﾟ*)", "(⊙ω⊙)", "(◎_◎;)", "(ʘ言ʘ╬)", "(・_・;)", "(°ロ°) !",
        ]),
        Group(name: "Confused", entries: [
            "¯\\_(ツ)_/¯", "(・_・?)", "(⊙_⊙)?", "(°ㅅ°)", "(￣～￣;)", "(・・;)",
            "( ˘･з･)", "(°ー°〃)", "(~_~;)", "(・∧‐)ゞ", "(-_-;)・・・", "(・_・ヾ",
        ]),
        Group(name: "Cool", entries: [
            "( ͡° ͜ʖ ͡°)", "(⌐■_■)", "(•_•)", "( •_•)>⌐■-■", "(¬‿¬)", "(￣ー￣)",
            "ᕕ( ᐛ )ᕗ", "(☞ﾟヮﾟ)☞", "☜(ﾟヮﾟ☜)", "(•̀ᴗ•́)و", "( ˙▿˙ )", "(⌐▨_▨)",
        ]),
        Group(name: "Silly", entries: [
            "(๑˃̵ᴗ˂̵)و", "(・ω<)☆", "(>‿◠)✌", "(^_~)", "(๑>؂•̀๑)", "(=^･ω･^=)",
            "(≧艸≦)", "(*≧艸≦)", "( ˘⌣˘)♡", "(๑•̀ㅂ•́)و✧", "ヽ(๏∀๏ )ﾉ", "(・∀・)",
        ]),
        Group(name: "Shy", entries: [
            "(*/ω＼*)", "(//▽//)", "(⁄ ⁄•⁄ω⁄•⁄ ⁄)", "(*ﾉ▽ﾉ)", "(〃▽〃)",
            "(„ಡωಡ„)", "(*ﾉωﾉ)", "( ˘•ω•˘ )", "(´,,•ω•,,)", "(*ᴗ͈ˬᴗ͈)ꕤ",
        ]),
        Group(name: "Sleepy", entries: [
            "(-_-) zzZ", "(￣o￣) zzZ", "(∪｡∪)｡｡｡zzz", "(_ _*) Z z z", "(－ω－) zzZ",
            "( ˘ω˘ ) zzz", "(ᴗ_ᴗ)", "(´～`)", "(๑ᵕ⌓ᵕ̤)", "( ｰ̀εｰ́ )",
        ]),
        Group(name: "Animals", entries: [
            "(=^･ｪ･^=)", "ʕ•ᴥ•ʔ", "(・(ｴ)・)", "/ᐠ｡ꞈ｡ᐟ\\", "( ˆ⌄ˆ )ﾉ", "ʕ￫ᴥ￩ʔ",
            "(=✧ω✧=)", "ヽ(=^･ω･^=)丿", "(､ ˘ ‿ ˘ ､)", "ʕ ꈍᴥꈍʔ", "(^･o･^)ﾉ",
            "(＾• ω •＾)", "ฅ^•ﻌ•^ฅ",
        ]),
        Group(name: "Hello", entries: [
            "(・ω・)ノ", "ヾ(＾-＾)ノ", "(=^-ω-^=)ﾉ", "( ´ ▽ ` )ﾉ", "ヾ(・ω・*)",
            "ヽ(・ω・)/", "(*・ω・)ﾉ", "(´• ω •`)ﾉ", "ノ( ゜-゜ノ)", "(*ﾟ▽ﾟ)ﾉ",
        ]),
        Group(name: "Sorry", entries: [
            "m(_ _)m", "(_ _;)", "orz", "(シ_ _)シ", "(´･_･`)", "(⌒_⌒;)",
            "(´。＿。｀)", "(・_・;)ゞ", "( ._.)", "(◞‸◟；)",
        ]),
        Group(name: "Strong", entries: [
            "ᕦ(ò_óˇ)ᕤ", "ᕙ(⇀‸↼‶)ᕗ", "(ง'̀-'́)ง", "٩(◕‿◕)۶", "(๑•̀ㅁ•́๑)✧",
            "ᕦ(ㆆ ᴗ ㆆ)ᕤ", "(•̀o•́)ง", "ᕙ(`▿´)ᕗ", "٩(ˊᗜˋ*)و", "(๑˃ᴗ˂)ﻭ✧",
        ]),
        Group(name: "Chaos", entries: [
            "(╯°□°）╯︵ ʞooqǝɔɐɟ", "┬─┬ノ( º _ ºノ)", "(ノ°益°)ノ", "┻━┻ ︵ヽ(`Д´)ﾉ︵ ┻━┻",
            "(∩｀-´)⊃━☆ﾟ.*･｡ﾟ", "ε=ε=ε=┌(;*´Д`)ﾉ", "＿|￣|○", "(╯⊙ ⊱ ⊙╰ )",
            "☆*:.｡.o(≧▽≦)o.｡.:*☆", "(ﾉ◕ヮ◕)ﾉ*:･ﾟ✧",
        ]),
    ]

    /// Every entry, in group order — the flat list the tests sweep.
    public static var allEntries: [String] { groups.flatMap(\.entries) }
}
