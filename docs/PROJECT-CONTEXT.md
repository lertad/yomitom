# Project context

Updated 2027-01-01.

## State

Version 2.0.0, native Swift, in daily use by its author. The repository is private and being prepared for release as source code under GPL-3.0-or-later. Publishing needs the author's go-ahead. All automated checks pass, and the user confirmed on 2027-01-01 that it works live. Repeat the checklist below after changing capture, permissions or the popup.

## What was verified

- The new lookup engine gave the same results as the first version's for 5,178 lookups across 260 sentences, using the real dictionaries (4 dictionaries, about 1.1 million terms). Median 0.35 ms, slowest 4.9 ms.
- Importing Jitendex from its zip: 419,067 terms in 12 s with 61 MB of memory, matching the first version's data row for row. Importing it again replaces it, and the file returns to its original size.
- The four recommended dictionaries download and install through the app's own code (`YOMITOM_TEST_DOWNLOADS=1 swift test --filter realDownloads`).
- The packaged app starts, idles at 0% CPU and quits cleanly. It links only to macOS libraries.

## Before making the repository public

- Scan the whole history again for private data.
- Update the last rule in `AGENTS.md`, which expects a private repository.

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

Ideas. None is approved for building yet.

- A ready-made download: Developer ID signing, notarization and updates. Checking for dictionary updates.
- Search box for typed words, lookup history, lookups inside the popup, Anki export, audio.
