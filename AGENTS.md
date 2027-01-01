# Yomitom

System-wide Japanese popup dictionary for macOS: hold a key, hover a word, read its entry. Native Swift, licensed GPL-3.0-or-later.

Read [current context](docs/PROJECT-CONTEXT.md) first, then the [decisions](docs/DECISIONS.md) and [known issues](docs/KNOWN-ISSUES.md) for the area being changed. Keep them current after meaningful work.

- **Text capture is fragile and hard-won.** Read [docs/CAPTURE.md](docs/CAPTURE.md) before touching `Sources/YomitomCapture`. Every guard there answers a real failure. A new failure gets a simulated-app test first, then a fix. No popup is better than a wrong word.
- Never touch the live data in `~/Library/Application Support/Yomitom` for testing. Use a temporary database (see the README).
- No third-party dependencies. Ask before adding one. Anything added, code or artwork, must be compatible with the GPL and credited in the README and `Resources/Credits.html`.
- `YomitomCore` has no UI and needs no permissions. `YomitomCapture` knows nothing about dictionaries. The app connects them. Keep it that way so both stay testable.
- Keep the menu, Settings, Setup, Debug window, README and tests in step when a feature changes.
- Check UI work with `scripts/snapshots.sh`, which draws off screen. Never take over the screen, mouse or keyboard. Live hovering needs macOS permissions, so list it as a manual check.
- The app goes online only when someone asks to download a dictionary. Keep it that way.
- Use standard macOS design. The author chose not to use the lertad.me design system here.
- Dictionary files are untrusted input. The renderer builds elements from an allowlist. Never insert dictionary text as HTML.
- What people read is private. Never write captured text to disk or to the system log.
- Before committing, run `swift test` and `swift format lint -r Sources Tests`. Never commit dictionaries, databases or personal data.
- `lertad/yomitom` is **public**: everyone can read a push at once, and it can't be reliably taken back. Commit finished work locally, scan the outgoing commits for private data, and ask before pushing. Also ask before changing remotes or visibility, rewriting history, publishing a release or deploying.
