//
//  AcknowledgementsView.swift
//  AuraHost — Settings
//
//  The notices Aura is obliged to reproduce.
//
//  Two word lists ship inside the keyboard, and both licences ask for the same
//  small thing in return: that their copyright and permission notice travels
//  with the copies. SymSpell (MIT) has been in the app since the lexicon
//  existed and was never attributed anywhere; SCOWL joined it on 2026-08-15.
//  Neither is copyleft and neither constrains Aura's own code — the entire
//  obligation is this screen.
//
//  NOTICE.md at the repo root is the source of truth. If the text here and the
//  text there ever disagree, the file is right and this is stale.
//
//  Deliberately plain: monospaced licence text, no styling, nothing to read
//  unless you came looking. It is a legal notice, not a page about the company.
//

import SwiftUI

struct AcknowledgementsView: View {

    var body: some View {
        List {
            Section {
                Text("Aura's keyboard ships two English word lists. Neither is used for anything except deciding whether a word is spelled correctly, and neither leaves your phone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("SymSpell") {
                Text("Frequency dictionary by Wolf Garbe (SeekStorm), MIT License.")
                    .font(.footnote)
                Text(Self.symSpell)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Section("SCOWL") {
                Text("Spell Checker Oriented Word Lists by Kevin Atkinson.")
                    .font(.footnote)
                Text(Self.scowl)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            // CC BY 4.0 requires attribution wherever the work is used, and the
            // work here is training data rather than a word list — so the
            // section says what it was used FOR. Nothing from this corpus ships
            // on the phone: it shaped the model during training and stayed
            // behind.
            Section("SMS Spam Collection") {
                Text("Ordinary text messages used to teach Aura what an ordinary message looks like, so it interrupts you less. Released under CC BY 4.0. None of it is on your phone.")
                    .font(.footnote)
                Text(Self.smsCorpus)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static let symSpell = """
    Copyright (c) 2022 Wolf Garbe

    Permission is hereby granted, free of charge, to any person obtaining a \
    copy of this software and associated documentation files (the "Software"), \
    to deal in the Software without restriction, including without limitation \
    the rights to use, copy, modify, merge, publish, distribute, sublicense, \
    and/or sell copies of the Software, and to permit persons to whom the \
    Software is furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in \
    all copies or substantial portions of the Software.
    """

    private static let smsCorpus = """
        Almeida, T.A., Gomez Hidalgo, J.M., Yamakami, A. \
        "Contributions to the Study of SMS Spam Filtering: New Collection \
        and Results." Proc. 2011 ACM Symposium on Document Engineering.

        UCI Machine Learning Repository. CC BY 4.0.
        """

    private static let scowl = """
    Copyright 2000-2011 by Kevin Atkinson

    Permission to use, copy, modify, distribute and sell these word lists, the \
    associated scripts, the output created from the scripts, and its \
    documentation for any purpose is hereby granted without fee, provided that \
    the above copyright notice appears in all copies and that both that \
    copyright notice and this permission notice appear in supporting \
    documentation. Kevin Atkinson makes no representations about the \
    suitability of this array for any purpose. It is provided "as is" without \
    express or implied warranty.
    """
}
