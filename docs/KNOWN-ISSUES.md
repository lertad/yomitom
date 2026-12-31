# Known issues

## Settle before sharing the app with anyone

- **Inflection rules may be covered by GPL-3.0.** The Glaze version's rule table was "modeled on" Yomitan's, and its comment called Yomitan MIT licensed. Yomitan is GPL-3.0. Private use is fine. Before distributing, either license the app compatibly or replace `Deinflector.swift` with rules written from a grammar reference. Not legal advice.
- **Dictionaries have their own licences.** Jitendex and JMnedict need attribution. Innocent Corpus must not be bundled.

## Limits

- **Vertical text** is not supported by either capture method.
- **Images inside entries** show as `[title]`. It affects 597 Jitendex entries. The importer would have to keep the image files.
- **Menu items** publish no character positions, so the word is estimated and lookup widens by three characters. Dense menus can still pick a neighbour.
- **Browser address bars and tab strips** publish no text and always use OCR.
- **An app that reports a wrong position and exposes neither text bounds nor a measurable frame** is trusted, because there is nothing to compare with. Not seen in practice.
- **Digits don't start a lookup**, as in the Glaze version.
- **Screen Recording needs a relaunch** after it is granted. Setup offers a button. macOS may also ask again after system updates.

## Fixed in the rebuild, watch for returns

Each has a test unless noted.

| Glaze version's problem | Fix |
|---|---|
| Popup stuck when the key was released during a slow capture | Each hover is one cancellable task |
| Trigger stuck after a missed key-up | Every mouse event also carries the key state |
| A failed re-import deleted the dictionary | Hidden until complete, then swapped |
| Half-width katakana and Finder file names never matched | Composed before lookup, with source lengths kept |
| The right half of a character found the next one | Hit testing by character box, not nearest caret |
| Popup appeared at the start of the line, not the word | Character position measured from the layout |
| Database doubled in size after an update | Compacted after large deletes |
| Shift as trigger opened popups while typing capitals | Longer hold, and typing cancels it |
| Clearing `AXEnhancedUserInterface` could affect VoiceOver | Only flags that Yomitom set are cleared (no automated test) |
