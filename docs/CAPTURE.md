# How text capture works

And why. This condenses a long debugging history, so that nothing here has to be learned twice.

## The order

1. **Accessibility.** Ask macOS for the element under the pointer. If it holds no usable text, search inside it, then inside up to two ancestors.
2. For that element, find the character. First success wins:

| Name in the log | How | Used by |
|---|---|---|
| `range` | The app names the character, confirmed against its bounds or a measurement | Native apps |
| `bsearch`, `scan` | Search the bounds the app reports per character | Native apps that answer 0 |
| `metrics-wrap` | Lay the text out again over several lines, web only | Wrapped headlines |
| `metrics` | Lay it out on one line | Chrome, Dia, Electron, menus |
| `estimate` | Add up typical character widths | Last resort for short labels |
| `label` | Start of a short label | Icons with titles |

3. **OCR** of 600×160 points around the pointer, if all of that fails.

`metrics`, `metrics-wrap`, `estimate` and `label` are marked approximate, and lookup then also tries starting up to three characters earlier.

## Rules, and the failure behind each

**Never trust a character count of 0.** Chromium reports 0 characters for text it does have. Trusting that broke Chrome, Electron and menus at once. Use the string's own length.

**Never trust position 0.** Many apps answer 0 for "don't know". Confirm that the character is near the pointer.

**Rectangles of 0×0 are not positions.** Chromium returns them for every character.

**Text may only come from an element whose frame contains the pointer.** Hovering 日本語 once returned 視聴 from an unrelated paragraph, through an element with no frame. The element macOS itself placed under the pointer is the only exception.

**Reject text drawn more than about 60×40 points from the pointer** (`bounds-mismatch`), and go to OCR.

**Climb at most two ancestors.** Higher ones span unrelated parts of the page.

**Filter children by position before limiting their number.** A limit of 40 made everything below the 40th paragraph of a page fall back to OCR.

**All positions are UTF-16 until the final slice**, then Unicode scalars for lookup. Mixing them shifted words left by one for every emoji before the pointer. Never cut a surrogate pair: 𠮟 and 𩸽 made whole captures fail.

**If the measured text doesn't fit the frame, give up.** Text wider than its frame has wrapped. A one-line model still gives an answer there, and it is confidently wrong. OCR then reads the real pixels.

**Web frames hug their text, native frames have padding.** Stretch the measurement to the frame only for web content.

**Compare only the four real modifiers.** Caps Lock and fn are flags too, and made the trigger look dead.

**Use event taps, not `NSEvent` monitors.** Monitors go silent while a menu is open. Taps can be switched off by macOS when slow, so re-enable them.

**Keep the popup at screen-saver level**, or it appears behind menus and the menu bar.

## Waking up Chromium and Electron

They build their accessibility tree only on request. After a failed capture, set `AXManualAccessibility`, and `AXEnhancedUserInterface` only if that is rejected. Wait half a second and retry once.

- At most once per 30 seconds per app, but not once ever: Chromium can switch its tree off again.
- Clear the flags on quit or when disabled, but only those Yomitom set. `AXEnhancedUserInterface` makes window moves janky, and assistive tools such as VoiceOver use it too.
- Real Chrome rejects both flags. It wakes up because it is being asked. This is best effort.

## Dead ends, don't retry

- **Text-marker APIs in Chrome and Dia.** Investigated in depth on 2026-08-30. Markers give correct text, but none can be obtained for a screen position, and single characters have no usable bounds. Only a whole element's range does, which its frame already tells us.
- **Reading the font from web text.** Chromium returns attributed strings with no attributes.
- **Exact positions in menu rows.** macOS publishes neither the gutter nor character bounds.

## Debugging a new failure

1. Hover it, then open **Debug Window… → Recent Hovers**. Logs from other people leave out the words. Keep it that way: text goes in `HoverRecord.word` and `text`, never in `detail` or a failure's reason. The result names the strategy or the reason, and the detail shows the element's role, size and character count.
2. Reproduce it in `Tests/YomitomCaptureTests` with a `FakeElement` that answers as the app did.
3. Fix it, and run `Fixtures/capture-test.html` in Chrome and Dia.
