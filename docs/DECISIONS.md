# Decisions

Newest first. Each says why, and when to look at it again.

## 2027-01-01 · Rebuild

**Fully native Swift, no dependencies.** The Glaze version was an Electron host, a Node backend and a Swift helper process talking over pipes. Most of its odd bugs came from those seams: the popup window belonging to an unexpected process, permissions being read only when the helper started, stale helpers after a build. One process removes the whole class. Alternative rejected: Electron with the old helper, which would have kept them. *Revisit* only for another platform.

**Entries are drawn in a web view.** Jitendex entries are HTML-like trees with inline CSS, tables and furigana. Rebuilding that in SwiftUI would be large and never quite match. Scripts, network and navigation are blocked, because dictionaries are untrusted.

**The raw glossary JSON is stored and passed through unparsed.** CSS shorthand and longhand override each other by order, and Swift's dictionaries lose key order.

**New identity, `me.lertad.yomitom`, with its own data folder.** Both versions can be installed side by side and the old one stays usable. The cost is granting permissions once more. *Changing the identifier or signing certificate later resets the permissions again.*

**The Glaze version's data is copied, never moved or shared.** It uses SQLite's backup API because the old app may be running. Copying only the file would miss its write-ahead log.

**Imports stay hidden until complete.** The old importer deleted the existing dictionary first, so a failed update lost it.

**No sandbox, so no Mac App Store.** Reading other apps through Accessibility does not work in a sandbox. Direct distribution would need Developer ID and notarization.

**Only the popup is excluded from OCR**, by window number. The old version excluded whole processes and once missed. It also means Yomitom's own windows can be looked up.

**Mouse and key events are received only while the trigger is held.** Saves power, and ordinary typing is never seen.

**Permission problems appear in the menu bar icon and menu**, not as notifications, which would need a third permission.

**The popup has a fixed size from Settings**, as before, and only shrinks when neither side of the word has room.

**Hover history lives in memory only** (the last 50, in the Debug window). It contains whatever was on screen.
