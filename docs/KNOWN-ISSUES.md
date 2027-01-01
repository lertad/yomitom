# Known issues

## Limits

- **Older installs lack saved credits.** Download the dictionary again or re-import its zip. Some publishers supply no licence or attribution in the index.
- **Vertical text** is not supported by either capture method.
- **Images inside entries** show as `[title]`. It affects 597 Jitendex entries. The importer would have to keep the image files.
- **Kanji-only dictionaries** such as KANJIDIC can't be imported.
- **Dictionaries don't say when an update exists.** Get Latest always downloads the newest release, even if it is already installed.
- **Menu items** publish no character positions, so the word is estimated and lookup widens by three characters. Dense menus can still pick a neighbour.
- **Browser address bars and tab strips** publish no text and always use OCR.
- **An app that reports a wrong position and exposes neither text bounds nor a measurable frame** is trusted, because there is nothing to compare with. Not seen in practice.
- **Digits don't start a lookup.**
- **Screen Recording needs a relaunch** after it is granted. Setup offers a button. macOS may also ask again after system updates.

## Fixed in the rebuild, watch for returns

Each has a test unless noted.

| Problem in the first version | Fix |
|---|---|
| Popup stuck when the key was released during a slow capture | Each hover is one cancellable task |
| Trigger stuck after a missed key-up | Every mouse event also carries the key state |
| A failed re-import deleted the dictionary | Hidden until complete, then swapped |
| An update without entries replaced a working dictionary (found in 2.0.0) | Refused before the swap |
| Escape during the short wait didn't stop the popup (found in 2.0.0) | Escape drops the waiting lookup |
| Half-width katakana and Finder file names never matched | Composed before lookup, with source lengths kept |
| The right half of a character found the next one | Hit testing by character box, not nearest caret |
| Popup appeared at the start of the line, not the word | Character position measured from the layout |
| Database doubled in size after an update | Compacted after large deletes |
| Shift as trigger opened popups while typing capitals | Longer hold, and typing cancels it |
| Clearing `AXEnhancedUserInterface` could affect VoiceOver | Only flags that Yomitom set are cleared (no automated test) |
