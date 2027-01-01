# Project context

Updated 2027-01-01.

## State

Version 2.0.0, a native rebuild with every feature of the Glaze version. Built for one person's daily use. All automated checks pass, and the user confirmed on 2027-01-01 that it works live. Repeat the checklist below after changing capture, permissions or the popup.

## What was verified

- The new lookup engine gave the same results as the Glaze version's for 5,178 lookups across 260 sentences, using the real dictionaries (4 dictionaries, about 1.1 million terms). Median 0.35 ms, slowest 4.9 ms.
- Importing Jitendex from its zip: 419,067 terms in 12 s with 61 MB of memory, matching the Glaze version's data row for row. Importing it again replaces it, and the file returns to its original size.
- Copying dictionaries from the Glaze version while it was running: 2 s.
- The packaged app starts, idles at 0% CPU and quits cleanly. It links only to macOS libraries.

## Live checklist

1. Finish Setup: grant both permissions, copy dictionaries, quit the Glaze version.
2. Open `Fixtures/capture-test.html` in Chrome, then Dia, then Safari, and follow each card.
3. Hover a menu item, a Finder file name and a Notes paragraph.
4. In a full-screen app and on a second display, check that the popup appears beside the word.
5. Release the key quickly while moving. No popup should stay behind.
6. Hover text that opens a long entry, then move into the popup and scroll.

If something is wrong, **Debug Window… → Recent Hovers → Copy Log** says how each word was read.

## Roadmap, not started

Ideas from the Glaze version's plan. None is approved for building yet.

- Public release: Developer ID signing and notarization, updates, a dictionary downloader, an FAQ and attributions. Blocked by the licence question in [known issues](KNOWN-ISSUES.md).
- Search box for typed words, lookup history, lookups inside the popup, Anki export, audio.
- A dog mascot icon. The current app icon came from the Glaze version. The menu bar icon is a plain ¥, chosen by the user.
