# Decisions

Newest first. Each says why, and when to look at it again.

## 2027-01-01 · Dictionary sources and credits

**Review each recommended edition.** Offer Jitendex, JMnedict and Kanjium Pitch Accents on request. Keep the general format 3 importer and existing installs, including frequency lists. A listing by another project doesn't establish permission for a particular conversion. Revisit the two removed downloads if the rights holders clarify permission.

- BCCWJ's [manual, section 6](https://clrd.ninjal.ac.jp/bccwj/data-files/frequency-list/BCCWJ_frequencylist_manual_ver1_0b.pdf#page=7) disallows redistribution. The [short](https://repository.ninjal.ac.jp/records/3234) and [long](https://repository.ninjal.ac.jp/records/3228) word lists carry a noncommercial, no-derivatives licence. Permission for the combined edition is unclear.
- The JPDB list was described as scraped. [JPDB's terms](https://www.jpdb.io/terms-of-use) prohibit scraping. We couldn't verify separate permission.

**Keep credits with their edition.** A nullable JSON column extends schema 2 without breaking older readers or rewriting existing entries. A missing column is added in a transaction. Old imports have no saved notices until re-imported. The app records the requested URL for its own downloads. A title alone never confers a licence. Show zip metadata as plain text, and only use app-defined links. Keep the [EDRDG documents](../Resources/EDRDG) available offline and advise regular manual updates.

## 2027-01-01 · After an outside review

**Copy Log leaves out what was on screen.** Bug reports are public, and a warning in the README isn't enough. Text is only copied for rows someone selects. Alternative rejected: an extra warning dialog, as selecting rows is already deliberate.

**Setup needs an enabled dictionary with words.** Pitch accent and frequency lists show nothing on their own, yet counted as ready.

**An older release may replace a newer one without a warning.** Only importing a zip by hand can do it, and then it is probably meant. *Revisit* if it surprises someone.

**No automated checks on GitHub, security policy or changelog yet.** They pay off with contributors and releases. *Revisit* at the first pull request or packaged release.

## 2027-01-01 · Open source

**GPL-3.0-or-later for the whole app.** The inflection rules are modelled on Yomitan's, which has this licence, and there is no plan to sell Yomitom. Alternative rejected: rewriting the rules from a grammar reference to be free to choose another licence. *Revisit* only for a closed or App Store version.

**Source code first, no download.** Notarized downloads need a paid Apple developer membership and bring support and updates. *Revisit* if people ask for one.

**Downloads are opt-in.** A built-in list keeps startup offline. Only the selected file is fetched from its external host. The initial selection followed Yomitan's list. The dictionary source review above supersedes that selection.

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

**Mouse and key events are received only while the trigger is held**, also in the fallback without event taps. Saves power, and ordinary typing is never seen.

**Permission problems appear in the menu bar icon and menu**, not as notifications, which would need a third permission.

**The popup has a fixed size from Settings**, as before, and only shrinks when neither side of the word has room.

**Hover history lives in memory only** (the last 50, in the Debug window). It contains whatever was on screen.
