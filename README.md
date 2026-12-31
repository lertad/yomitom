<img src="assets/icon.svg" width="64" height="64" alt="">

# Yomitom

Hold <kbd>⌥ Option</kbd> and hover over Japanese text anywhere on your Mac to see its reading, pitch accent, frequency and definition.

Reads text through Accessibility, and falls back to on-device OCR for images, PDFs, subtitles and games. Uses [Yomitan](https://yomitan.wiki/dictionaries/) format 3 dictionaries. Nothing leaves your Mac: the app makes no network requests.

## Requirements

- macOS 14 or later
- To build: Xcode 27.3 (Swift 6.4), and an Apple signing certificate in your keychain
- No third-party dependencies. SQLite, Vision, ScreenCaptureKit and WebKit come with macOS.

## Commands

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

## Permissions

| Permission | Why | Without it |
|---|---|---|
| Accessibility | Reads the text under the pointer and notices the trigger key | Nothing works |
| Screen Recording | OCR where apps don't expose their text | Images, PDFs and similar can't be read |

Both survive updates as long as builds are signed with the same certificate. If macOS shows access as granted but Yomitom disagrees, remove Yomitom from the list in System Settings and add it again.

## Data, backup and restore

- Dictionaries: `~/Library/Application Support/Yomitom/`
- Settings: `defaults export me.lertad.yomitom settings.plist`

To back up, quit Yomitom and copy that folder. To restore, quit, put it back and reopen. Dictionaries can also be imported again from their zip files.

**Moving from the Glaze version:** choose **Copy from Glaze Version** in the setup window. It copies dictionaries and settings and changes nothing in the original. Quit the Glaze version afterwards, and turn off its launch at login, so two popups don't appear.

## Layout

| Path | Contents |
|---|---|
| `Sources/YomitomCore` | Dictionary storage, import, word inflection and lookup |
| `Sources/YomitomCapture` | Trigger key, reading text under the pointer, popup placement |
| `Sources/Yomitom` | The menu bar app and its windows |
| `Sources/yomitom-dev` | Command line checks, not shipped |
| `Resources` | Icon, Info.plist and the entry renderer |
| `Fixtures/capture-test.html` | Page for checking capture in real browsers |

[Current state](docs/PROJECT-CONTEXT.md) · [Decisions](docs/DECISIONS.md) · [Known issues](docs/KNOWN-ISSUES.md) · [How capture works](docs/CAPTURE.md)
