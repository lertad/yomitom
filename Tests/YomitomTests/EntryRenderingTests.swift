import Foundation
import Testing
import WebKit
import YomitomCapture
import YomitomCore

@testable import Yomitom

/// Draws entries in the real renderer and inspects the page.
@MainActor
struct EntryRenderingTests {
  private let entries = EntryWebView(isPopup: true)

  private func match(_ changes: String = "{}") throws -> LookupMatch {
    var json: [String: Any] = [
      "id": 1, "expression": "食べる", "reading": "たべる", "matchLength": 3, "matchedText": "食べた",
      "trace": ["past"], "dictionary": "Test", "score": 0, "rules": ["v1"], "defTags": ["n", "★"],
      "termTags": ["★"], "glossaryJSON": #"["to eat"]"#, "pitches": [], "frequencies": [],
    ]
    let extra = try JSONSerialization.jsonObject(with: Data(changes.utf8)) as? [String: Any]
    json.merge(extra ?? [:]) { $1 }
    return try JSONDecoder().decode(
      LookupMatch.self, from: JSONSerialization.data(withJSONObject: json))
  }

  private func glossary(_ content: String) throws -> LookupMatch {
    let quoted = String(decoding: try JSONEncoder().encode(content), as: UTF8.self)
    return try match(#"{"glossaryJSON": \#(quoted)}"#)
  }

  private func page(_ expression: String) async throws -> String {
    let value = try await entries.view.callAsyncJavaScript(
      "return String(\(expression))", contentWorld: .defaultClient)
    return value as? String ?? ""
  }

  @Test func showsEveryPartOfAnEntry() async throws {
    await entries.show([
      try match(
        #"{"pitches": [{"reading": "たべる", "positions": [2, 0, 2]}], "frequencies": [{"dictionary": "Corpus", "display": "72,949"}]}"#
      )
    ])
    let text = try await page("document.body.innerText")
    for part in ["食べる", "［2］", "［0］", "Freq: 72,949", "v1", "to eat", "Test · past · matched “食べた”"] {
      #expect(text.contains(part))
    }
    #expect(try await page("document.querySelectorAll('.pill.pitch').length") == "2")
    #expect(try await page("document.querySelectorAll('.pill.tag').length") == "2")
  }

  @Test(arguments: [
    ("にほんご", 0, "に ほ+ ん+ ご+"), ("あめ", 1, "あ+| め"), ("たべる", 2, "た べ+| る"),
    ("おとこ", 3, "お と+ こ+|"), ("きょうと", 1, "きょ+| う と"),
  ])
  func drawsPitchAccent(reading: String, position: Int, expected: String) async throws {
    await entries.show([
      try match(
        #"{"reading": "\#(reading)", "pitches": [{"reading": "\#(reading)", "positions": [\#(position)]}]}"#)
    ])
    let drawn = try await page(
      """
      [...document.querySelectorAll('.mora')].map((m) => m.textContent
        + (m.classList.contains('high') ? '+' : '') + (m.classList.contains('drop') ? '|' : '')).join(' ')
      """)
    #expect(drawn == expected)
  }

  @Test func structuredContentIsRestrictedToSafeElements() async throws {
    await entries.show([
      try glossary(
        #"""
        [{"type": "structured-content", "content": [
          {"tag": "script", "content": "document.body.innerHTML = 'hacked'"},
          {"tag": "iframe", "content": "frame"},
          {"tag": "a", "href": "https://example.com", "content": "link"},
          {"tag": "img", "path": "x.png", "title": "図"},
          {"tag": "span", "onclick": "x()", "title": "tip", "lang": "ja", "content": "<b>not html</b>"},
          {"tag": "ruby", "content": ["猫", {"tag": "rt", "content": "ねこ"}]},
          {"tag": "td", "colSpan": 2, "content": "cell"}]}]
        """#)
    ])
    #expect(
      try await page("document.querySelectorAll('.glossary :is(script, iframe, a, img, b)').length") == "0")
    #expect(try await page("document.querySelectorAll('.glossary [onclick]').length") == "0")
    #expect(try await page("document.querySelector('.glossary .image').textContent") == "[図]")
    #expect(try await page("document.querySelector('.glossary [lang=ja]').textContent") == "<b>not html</b>")
    #expect(try await page("document.querySelectorAll('ruby > rt').length") == "1")
    #expect(try await page("document.querySelector('td').colSpan") == "2")
  }

  @Test func stylesApplyInFileOrder() async throws {
    await entries.show([
      try glossary(
        #"""
        [{"tag": "div", "content": "x", "style":
          {"borderStyle": "solid", "borderWidth": "3px", "fontWeight": "bold", "marginLeft": 4, "lineHeight": 2,
           "background": "red", "backgroundColor": "rgb(0, 0, 255)"}}]
        """#)
    ])
    let style = "getComputedStyle(document.querySelector('.glossary > div > div'))"
    #expect(try await page("\(style).borderTopWidth") == "3px")
    #expect(try await page("\(style).fontWeight") == "700")
    #expect(try await page("\(style).marginLeft") == "4px")
    #expect(try await page("\(style).backgroundColor") == "rgb(0, 0, 255)")
  }

  @Test func oddGlossariesDoNotBreakTheList() async throws {
    let deep =
      String(repeating: #"{"tag":"div","content":"#, count: 60) + "1" + String(repeating: "}", count: 60)
    await entries.show([
      try glossary("[null, 5, [\"nested\"], {\"type\": \"text\", \"text\": \"typed\"}]"),
      try glossary("not json"), try glossary("[\(deep)]"),
    ])
    let text = try await page("document.body.innerText")
    for part in ["5", "nested", "typed", "not json", "…"] { #expect(text.contains(part)) }
    #expect(try await page("document.querySelectorAll('article').length") == "3")
  }
}

@MainActor
struct SettingsTests {
  @Test func readsTheGlazeVersionsSettings() {
    let settings = Settings(values: [
      "enabled": false, "triggerKey": "control", "scanLength": 12, "captureMode": "ocr",
      "popupWidth": 500, "popupHeight": 9000, "popupTextSize": "large", "onboardingCompleted": true,
    ])
    #expect(!settings.isEnabled && settings.onboardingCompleted)
    #expect((settings.triggerKey, settings.captureMode) == (.control, .ocr))
    #expect((settings.scanLength, settings.popupWidth, settings.popupHeight) == (12, 500, 600))
    #expect(settings.popupTextSize == .large)
  }

  @Test func badValuesFallBackOneByOne() {
    let settings = Settings(values: ["triggerKey": "hyper", "scanLength": "many", "popupWidth": 350])
    #expect(settings.triggerKey == .option)
    #expect(settings.scanLength == 20)
    #expect(settings.popupWidth == 350)
  }

  @Test func settingsAreSaved() throws {
    let suite = "me.lertad.yomitom.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = SettingsStore(defaults: defaults)
    store.current.triggerKey = .command
    store.current.popupTextSize = .small
    store.current.theme = .dark
    #expect(SettingsStore(defaults: defaults).current == store.current)
  }
}
