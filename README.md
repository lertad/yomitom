<img src="assets/icon.svg" width="96" height="96" alt="Yomitom icon: a dog with a Y on its face">

# Yomitom

Hold <kbd>⌥ Option</kbd> and hover over Japanese text anywhere on your Mac to see its reading, pitch accent, frequency and definition.

<img src="assets/popup.png" width="420" alt="Illustrative popup for 食べる with its reading, pitch accent, frequency and a sample sentence">

- **Works across apps:** browsers, Finder, menus, Notes, chat apps and more.
- **Reads pictures too:** images, PDFs, subtitles and games, using the text recognition built into macOS.
- **Understands inflection:** 食べさせられたくなかった finds 食べる.
- **Uses [Yomitan format 3 dictionaries](#dictionaries).** Choose which ones to download or import your own.
- **Private:** what you read never leaves your Mac. The app goes online only when you ask it to download a dictionary.

## Why I made this

I was already using [Yomitan](https://github.com/yomidevs/yomitan) to read Japanese in my browser. To immerse myself more, I switched my Mac's interface to Japanese. Suddenly the words I wanted to look up were in menus, settings and apps, where a browser extension can't reach. I needed a Yomitan that worked across all of macOS, so I made Yomitom.

It exists thanks to Yomitan and the people behind it. They share their work as open source, which let me adapt its word inflection rules, build on its dictionary format and follow its way of looking up words. Yomitom is a separate Mac app written in Swift, not a fork, but the idea and the groundwork are theirs. If you read Japanese in a browser, use Yomitan.

## Install

There is no ready-made download yet, so you build it yourself. You need macOS 14 or later and Xcode (made with Xcode 27.3, Swift 6.4). Nothing else has to be installed.

1. In Xcode, open **Settings → Apple Accounts**, sign in with any Apple Account, then choose **Manage Certificates… → + → Apple Development**. This is free. It lets macOS remember the permissions you give Yomitom when you update it.
2. In Terminal:

   ```sh
   git clone https://github.com/lertad/yomitom.git
   cd yomitom
   scripts/install.sh --launch
   ```

3. Follow the setup window. It asks for two permissions and a dictionary.

Without a certificate, run `YOMITOM_SIGN_IDENTITY=- scripts/install.sh --launch`. You then have to grant the permissions again after every update.

### Permissions

| Permission | Why | Without it |
|---|---|---|
| Accessibility | Reads the text under the pointer and notices the trigger key | Nothing works |
| Screen Recording (optional) | Reads text in pictures, where apps don't expose it | Images, PDFs and similar can't be read |

If macOS shows access as granted but Yomitom disagrees, remove Yomitom from the list in System Settings and add it again.

### Dictionaries

Yomitom comes without dictionaries. Choose **Get Recommended Dictionaries…** in Setup or **Get Recommended…** in Settings. Each dictionary is maintained independently and has its own licence. Click **Download** to install one from its external source.

| Dictionary | What it adds |
|---|---|
| [Jitendex](https://jitendex.org) | Japanese–English definitions and examples. Start here. |
| [JMnedict](https://github.com/yomidevs/jmdict-yomitan#jmnedict-for-yomitan) | Names of people, places and organisations |
| [Kanjium Pitch Accents](https://github.com/mifunetoshiro/kanjium) | Pitch patterns alongside definitions |

Use **Get Latest** regularly for Jitendex and JMnedict. It replaces the installed edition and keeps its position and on/off setting. There are no automatic update checks.

For another dictionary, including a frequency list, choose **Import…** in Settings and select a Yomitan format 3 zip you have permission to use. Leave it zipped. Pitch accent and frequency lists need an enabled word dictionary. Kanji-only dictionaries such as KANJIDIC aren't supported yet.

Click the **ⓘ** beside an installed dictionary in Settings to see the credits its index supplies. If you installed it before credits were saved, download it again or re-import the original zip to recover them. Check the publisher's terms before sharing a file.

## Use

Yomitom lives in the menu bar as **¥**. Hold the trigger key and point at a word. Move into the popup to scroll it, and release the key or press <kbd>Esc</kbd> to close it. Settings has the trigger key, popup size, theme, dictionary order and launch at login.

If a word is read wrongly, **Debug Window… → Recent Hovers** shows how it was read. **Copy Log** is made for bug reports: it names the apps you used but leaves out the text you pointed at. **Copy With Text** includes it for the rows you select, so check that before sharing. [Known issues](docs/KNOWN-ISSUES.md) lists the limits, such as vertical text.

### Data, backup and restore

- Dictionaries: `~/Library/Application Support/Yomitom/`
- Settings: `defaults export me.lertad.yomitom settings.plist`

To back up, quit Yomitom and copy that folder. To restore, quit, put it back and reopen. Dictionaries can also be imported again from their zip files.

To uninstall, turn off launch at login, quit, and delete the app and that folder.

## Development

| Task | Command |
|---|---|
| Test | `swift test` |
| Format | `swift format -i -r Sources Tests` |
| Check format | `swift format lint -r Sources Tests` |
| Build `dist/Yomitom.app` | `scripts/package.sh` |
| Install or update in /Applications | `scripts/install.sh` (add `--launch` to start it) |
| Draw every window to `dist/snapshots`, off screen | `scripts/snapshots.sh <database>` |
| Create a test database | `swift run -c release yomitom-dev import /tmp/test.db <dictionary.zip>` |
| Look up text from the terminal | `echo 食べた \| swift run -c release yomitom-dev lookup /tmp/test.db` |

Test in the installed app, not with `swift run Yomitom`: macOS ties permissions to the signed bundle.

| Path | Contents |
|---|---|
| `Sources/YomitomCore` | Dictionary storage, import, word inflection and lookup |
| `Sources/YomitomCapture` | Trigger key, reading text under the pointer, popup placement |
| `Sources/Yomitom` | The menu bar app and its windows |
| `Sources/yomitom-dev` | Command line checks, not shipped |
| `Resources` | Icon, Info.plist, credits and the entry renderer |
| `Fixtures/capture-test.html` | Page for checking capture in real browsers |

[Current state](docs/PROJECT-CONTEXT.md) · [Decisions](docs/DECISIONS.md) · [Known issues](docs/KNOWN-ISSUES.md) · [How capture works](docs/CAPTURE.md)

## Credits and licence

Copyright © 2027 Lertad Supadhiloke. Yomitom is free software under the [GNU General Public License](LICENSE), version 3 or, at your option, any later version. It comes with no warranty.

- The word inflection rules are modelled on [Yomitan](https://github.com/yomidevs/yomitan)'s, © Yomitan Authors, GPL-3.0-or-later. Yomitan continues Yomichan, and its dictionary format is what Yomitom reads. Yomitom is a separate project and isn't affiliated with either.
- The popup above uses an original demonstration entry with an illustrative frequency rank.

### Dictionary credits

The recommended dictionaries are available under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), with separate terms for some underlying material. Other imports have their own terms.

- [Jitendex](https://jitendex.org/pages/legal.html) by Stephen Kraus uses JMdict. Its [Tatoeba](https://tatoeba.org/) examples are under [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/).
- Yomitom can use [JMdict](https://www.edrdg.org/wiki/JMdict-EDICT_Dictionary_Project.html) via Jitendex and [JMnedict](https://www.edrdg.org/enamdict/enamdict_doc.html) via [yomidevs](https://github.com/yomidevs/jmdict-yomitan#license). The files and documentation are © James William Breen and the Electronic Dictionary Research and Development Group. See the [EDRDG licence](https://www.edrdg.org/edrdg/licence.html). The app includes [plain-text copies of the licence and documentation](Resources/EDRDG) under **Get Recommended… → EDRDG Documents**.
- Uros Ozvatic provided the pitch accent notation through [Kanjium](https://github.com/mifunetoshiro/kanjium). [toasted-nutbread](https://github.com/toasted-nutbread/yomichan-pitch-accent-dictionary) converted it for Yomichan.
