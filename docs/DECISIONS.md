# Decisions

Newest first. Each says why, and when to look at it again.

## 2027-01-01 · Open source

**GPL-3.0-or-later for the whole app.** The inflection rules are modelled on Yomitan's, which has this licence, and there is no plan to sell Yomitom. Alternative rejected: rewriting the rules from a grammar reference to be free to choose another licence. *Revisit* only for a closed or App Store version.

**Source code first, no download.** Notarized downloads need a paid Apple developer membership and bring support and updates. *Revisit* if people ask for one.

**Dictionaries are downloaded on request, as in Yomitan.** The list is Yomitan's Japanese recommendations, built into the app rather than fetched, so the app goes online only when someone clicks Download. Requests go straight to the publishers' addresses, without cookies. Left out: KANJIDIC (not supported) and Jiten (its server refuses downloads from apps). *Revisit* when Yomitan's list changes.

**A dictionary whose title differs only by its date replaces the older release**, also when imported by hand. Jitendex and JMnedict put the date in the title, so updates would otherwise pile up.

**The icon is a dog whose markings form a Y**, chosen by the author from four directions. It is original artwork in Apple's layered format. The menu bar keeps a plain ¥, because a one-colour shape works better there.

**No lertad.me design system.** The author chose a standard Mac look.

**Dictionaries are never bundled.** They have their own licences, and some don't allow it.

**The import of data from the first version was removed** once the only person who had it had moved.

## 2027-01-01 · Rebuild

Yomitom was first an Electron app, called the first version here.

**Fully native Swift, no dependencies.** The first version was an Electron host, a Node backend and a Swift helper process talking over pipes. Most of its odd bugs came from those seams: the popup window belonging to an unexpected process, permissions being read only when the helper started, stale helpers after a build. One process removes the whole class. Alternative rejected: Electron with the old helper, which would have kept them. *Revisit* only for another platform.

**Entries are drawn in a web view.** Jitendex entries are HTML-like trees with inline CSS, tables and furigana. Rebuilding that in SwiftUI would be large and never quite match. Scripts, network and navigation are blocked, because dictionaries are untrusted.

**The raw glossary JSON is stored and passed through unparsed.** CSS shorthand and longhand override each other by order, and Swift's dictionaries lose key order.

**New identity, `me.lertad.yomitom`, with its own data folder.** *Changing the identifier or signing certificate resets the permissions.*

**Imports stay hidden until complete.** The first importer deleted the existing dictionary first, so a failed update lost it.

**No sandbox, so no Mac App Store.** Reading other apps through Accessibility does not work in a sandbox. Direct distribution would need Developer ID and notarization.

**Only the popup is excluded from OCR**, by window number. The first version excluded whole processes and once missed. It also means Yomitom's own windows can be looked up.

**Mouse and key events are received only while the trigger is held.** Saves power, and ordinary typing is never seen.

**Permission problems appear in the menu bar icon and menu**, not as notifications, which would need a third permission.

**The popup has a fixed size from Settings**, as before, and only shrinks when neither side of the word has room.

**Hover history lives in memory only** (the last 50, in the Debug window). It contains whatever was on screen.
