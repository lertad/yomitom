# Yomitom

System-wide Japanese popup dictionary for macOS: hold a key, hover a word, read its entry. A native Swift rebuild of an app first made in Glaze.

Read [current context](docs/PROJECT-CONTEXT.md) first, then the [decisions](docs/DECISIONS.md) and [known issues](docs/KNOWN-ISSUES.md) for the area being changed. Keep them current after meaningful work.

- **Text capture is fragile and hard-won.** Read [docs/CAPTURE.md](docs/CAPTURE.md) before touching `Sources/YomitomCapture`. Every guard there answers a real failure. A new failure gets a simulated-app test first, then a fix. No popup is better than a wrong word.
- The Glaze version (`~/Glaze/Yomitom`, and its folder in Application Support) is a read-only reference. Never change its files, data or bundle.
- Never touch the live data in `~/Library/Application Support/Yomitom` for testing. Use a temporary database (see the README).
- No third-party dependencies. Ask before adding one.
- `YomitomCore` has no UI and needs no permissions. `YomitomCapture` knows nothing about dictionaries. The app connects them. Keep it that way so both stay testable.
- Keep the menu, Settings, Setup, Debug window, README and tests in step when a feature changes.
- Check UI work with `scripts/snapshots.sh`, which draws off screen. Never take over the screen, mouse or keyboard. Live hovering needs macOS permissions, so list it as a manual check.
- Dictionary files are untrusted input. The renderer builds elements from an allowlist. Never insert dictionary text as HTML.
- What people read is private. Never write captured text to disk or to the system log.
- Before committing, run `swift test` and `swift format lint -r Sources Tests`. Never commit dictionaries, databases or personal data.
- After verifying outgoing commits and that origin is the **private** repository `lertad/yomitom`, push completed work on the working branch. Ask before changing remotes, rewriting history, making it public, publishing a release or deploying.
