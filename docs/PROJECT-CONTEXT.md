# Project context

Updated 2027-01-01.

## State

Version 2.0.1, native Swift, in daily use by its author. The source code is public under GPL-3.0-or-later since 2027-01-01, after a scan of the whole history for private data. There is no ready-made download yet. All automated checks pass, and the user confirmed on 2027-01-01 that it works live. Repeat the checklist below after changing capture, permissions or the popup.

## Dictionary changes since 2.0.1

Recommendations now cover Jitendex, JMnedict and Kanjium Pitch Accents. Frequency lists remain available through manual import. Settings shows credits saved on new imports. The package includes EDRDG documentation. See [dictionary sources and credits](DECISIONS.md#2027-01-01--dictionary-sources-and-credits) and the [README](../README.md#dictionaries).

## What was verified

- The new lookup engine gave the same results as the first version's for 5,178 lookups across 260 sentences, using the real dictionaries (4 dictionaries, about 1.1 million terms). Median 0.35 ms, slowest 4.9 ms.
- Importing Jitendex from its zip: 419,067 terms in 12 s with 61 MB of memory, matching the first version's data row for row. Importing it again replaces it, and the file returns to its original size.
- The three recommended dictionaries download and install through the app's own code (`YOMITOM_TEST_DOWNLOADS=1 swift test --filter realDownloads`).
- The packaged app starts, idles at 0% CPU and quits cleanly. It links only to macOS libraries.

## Live checklist

1. Finish Setup: grant both permissions and import a dictionary.
2. Open `Fixtures/capture-test.html` in Chrome, then Dia, then Safari, and follow each card.
3. Hover a menu item, a Finder file name and a Notes paragraph.
4. In a full-screen app and on a second display, check that the popup appears beside the word.
5. Release the key quickly while moving. No popup should stay behind.
6. Hover text that opens a long entry, then move into the popup and scroll.

If something is wrong, **Debug Window… → Recent Hovers → Copy Log** says how each word was read.

## Saved for a later build: kanji details

The proposed design, which the author asked to save for later. Start only when asked.

- Below the word's entry, one compact line for each kanji in it: meanings, on readings and kun readings. No stroke counts, grades or index numbers.
- Always shown, not opened by a click as in Yomitan, because the popup closes when the trigger key is released. It goes last so the definition stays first, and Settings gets a switch to hide it.
- KANJIDIC joins **Get Recommended…**. Import its `kanji_bank` files into a new table, which needs a schema upgrade: back up the live database first and test on a copy.
- Then remove the "not supported" notes in the README, `DECISIONS.md`, `KNOWN-ISSUES.md` and `RecommendedDictionaries.swift`.

## Roadmap, not started

Ideas, partly from an outside review. None is approved for building yet. On 2027-01-01 the author said no new features are needed for now.

- **Pin the popup** with a shortcut, so the trigger can be released. Probably first, because copying, lookups inside the popup and longer reading all depend on it.
- Copy the word, reading or definition.
- **Look Up…** in the menu for typed words. The Debug window already does most of it.
- Leave chosen apps alone.
- Anki export, audio, images in entries, vertical text, the app in other languages.
- Saved words or lookup history, only if switched on by the user, because nothing read is kept today.
- A ready-made download: Developer ID signing, notarization and updates. Checking for dictionary updates.
- A picture in the README of Yomitom working on a Japanese menu or in Finder, which shows its point better than an entry alone.

Not planned: AI definitions, accounts, analytics, a flashcard system or general translation.
