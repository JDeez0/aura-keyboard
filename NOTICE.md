# Third-party notices

Aura bundles third-party **data** (word lists and frequency tables). No
third-party source code is compiled into the app. Every source below is
permissively licensed — nothing here is copyleft, and nothing here constrains
Aura's own code. Rationale and the licences that were rejected:
`docs/research/lexicon-licensing.md`.

**These notices must be reproduced in an in-app acknowledgements screen**, which
does not exist yet — see the open task. This file is the source of truth for
what that screen has to say.

---

## UCI SMS Spam Collection — `classifier/data/external_neutral.jsonl`, `real_message_holdout.jsonl`

Ham (non-spam) messages from the SMS Spam Collection v.1, used as real-world
ordinary text for training and evaluating the escalation classifier.
**Creative Commons Attribution 4.0 International (CC BY 4.0)**, which permits
commercial use and requires this attribution.

    Almeida, T.A., Gómez Hidalgo, J.M., Yamakami, A. "Contributions to the Study
    of SMS Spam Filtering: New Collection and Results." Proceedings of the 2011
    ACM Symposium on Document Engineering (DOCENG'11), Mountain View, CA, USA.

    Hosted by the UCI Machine Learning Repository.
    https://archive.ics.uci.edu/dataset/228/sms+spam+collection

Modified: ham-only, English-only, capped, and reformatted as JSONL with a
`dialect` of `unlabeled` — these messages carry no register annotation and
assigning one would be a fabricated label rather than a recovered one. Half are
held in `real_message_holdout.jsonl` and never trained on, so false alarms can
be measured against text the model has genuinely never seen.

## SymSpell — `app-host/keyboards/ios/lexicon-en.txt`, `unigram-en.txt`, `bigram-en.txt`

Frequency dictionary `frequency_dictionary_en_82_765.txt` from SymSpell by
Wolf Garbe (SeekStorm). MIT License.

    Copyright (c) 2022 Wolf Garbe

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in
    all copies or substantial portions of the Software.

Modified: pure-alpha words retained in descending frequency order, curated
contractions inserted, and the words below added.

## SCOWL — additions to `app-host/keyboards/ios/lexicon-en.txt`

SCOWL (Spell Checker Oriented Word Lists) by Kevin Atkinson, via the Debian
package `wamerican` (`/usr/share/dict/american-english`). Used on 2026-08-15 by
`scripts/extend_lexicon_american.py` as a MEMBERSHIP TEST — "is this string real
English" — to add 526 American spellings and common informal words the
British-leaning SymSpell list was missing. No SCOWL frequencies, ordering or
file content were copied.

    The collective work is Copyright 2000-2011 by Kevin Atkinson as well
    as any of the copyrights mentioned below:

      Copyright 2000-2011 by Kevin Atkinson

      Permission to use, copy, modify, distribute and sell these word
      lists, the associated scripts, the output created from the scripts,
      and its documentation for any purpose is hereby granted without fee,
      provided that the above copyright notice appears in all copies and
      that both that copyright notice and this permission notice appear in
      supporting documentation. Kevin Atkinson makes no representations
      about the suitability of this array for any purpose. It is provided
      "as is" without express or implied warranty.

Full SCOWL notice, including the sub-copyrights it references:
`/usr/share/doc/wamerican/copyright` and <http://wordlist.sourceforge.net/>.
