import AppKit
import Testing

@testable import YomitomCapture

/// Each test is a failure that really happened. See docs/CAPTURE.md.
struct CaptureResolverTests {
  private func capture(_ element: FakeElement, _ point: CGPoint) throws -> Capture {
    try CaptureResolver.capture(from: element, at: point).get()
  }

  // MARK: Apps that behave

  /// A native text view: 20 pt per character, one line.
  private func native(_ text: String) -> FakeElement {
    let element = FakeElement(text, frame: CGRect(x: 0, y: 0, width: 800, height: 400))
    element.role = "AXTextArea"
    element.boundsAnswer = { CGRect(x: CGFloat($0) * 20, y: 0, width: 20, height: 24) }
    return element
  }

  @Test func usesTheReportedCharacterWhenItsBoundsAgree() throws {
    let element = native("今日は天気がいいので散歩します")
    element.indexAnswer = { Int($0.x / 20) }
    let result = try capture(element, CGPoint(x: 3 * 20 + 5, y: 10))
    #expect(result.strategy == .range)
    #expect(result.ahead.hasPrefix("天気"))
    #expect(result.characterBounds == CGRect(x: 60, y: 0, width: 20, height: 24))
    #expect(!result.isApproximate)
  }

  @Test func searchesBoundsWhenTheAppAnswersZeroForEverything() throws {
    let element = native("今日は天気がいいので散歩します")
    element.indexAnswer = { _ in 0 }
    let result = try capture(element, CGPoint(x: 10 * 20 + 5, y: 10))
    #expect(result.strategy == .boundsSearch)
    #expect(result.ahead.hasPrefix("散歩"))
  }

  @Test func boundsSearchStepsOverLineBreaks() throws {
    let text = "一二三\n四五六"
    let element = native(text)
    element.boundsAnswer = { index in
      if index == 3 { return .zero }
      return CGRect(x: CGFloat(index % 4) * 20, y: index < 3 ? 0 : 30, width: 20, height: 24)
    }
    #expect(try capture(element, CGPoint(x: 25, y: 35)).ahead == "五六")
  }

  // MARK: Chromium and Electron

  @Test func readsTextEvenWhenTheAppReportsZeroCharacters() throws {
    let (element, center) = FakeElement.chromiumLine("図書館の新しい本", fontSize: 26)
    let result = try capture(element, center("新しい"))
    #expect(result.ahead.hasPrefix("新しい本"))
    #expect(result.strategy == .metrics)
  }

  @Test(arguments: [11.0, 16, 20, 26, 40])
  func correctsTheFontGuessForEveryCharacter(size: CGFloat) throws {
    let text = "日本の文化と歴史について"
    let (element, center) = FakeElement.chromiumLine(text, fontSize: size)
    for character in Set(text) {
      let result = try capture(element, center(String(character)))
      #expect(result.ahead.first == character)
    }
  }

  /// The nearest caret to a character's right half is the *next* character.
  @Test func bothHalvesOfACharacterMeanThatCharacter() throws {
    let (element, center) = FakeElement.chromiumLine("一二三四五", fontSize: 20)
    for offset in [-8.0, -4, 4, 8] {
      var point = center("三")
      point.x += offset
      #expect(try capture(element, point).ahead == "三四五")
    }
  }

  @Test func placesThePopupAtTheWordNotTheStartOfTheLine() throws {
    let (element, center) = FakeElement.chromiumLine("今日は天気がいいので散歩します", fontSize: 20)
    let point = center("散歩")
    let bounds = try #require(try capture(element, point).characterBounds)
    #expect(bounds.contains(point))
    #expect(abs(bounds.width - 20) < 2)
  }

  @Test(arguments: [
    ("😂😂😂今日は天気がいいので散歩します", "散歩"),
    ("レビュー👍👍とても美味しい料理でした", "美味しい"),
    ("先生が生徒を𠮟るのは良くない", "良くない"),
    ("先生が生徒を𠮟るのは良くない", "𠮟る"),
    ("𩸽を食べた後で図書館に行って勉強しました", "図書館"),
    ("👨‍👩‍👧‍👦家族と新幹線に乗って旅行に行きます", "新幹線"),
  ])
  func emojiAndRareKanjiDoNotShiftTheWord(text: String, word: String) throws {
    let (element, center) = FakeElement.chromiumLine(text, fontSize: 20)
    #expect(try capture(element, center(word)).ahead.hasPrefix(word))
  }

  @Test func contextBeforeThePointerNeverSplitsASurrogatePair() throws {
    // Eight UTF-16 units back from 図 lands in the middle of 𩸽.
    let element = native("あ𩸽を食べた後で図書館")
    element.indexAnswer = { Int($0.x / 20) }
    let result = try capture(element, CGPoint(x: 9 * 20 + 5, y: 10))
    #expect(result.text == "𩸽を食べた後で図書館")
    #expect(result.ahead == "図書館")
  }

  // MARK: Wrapped text

  private func headline(_ text: String, width: CGFloat, lines: Int) -> FakeElement {
    .chromium(text, frame: CGRect(x: 100, y: 200, width: width, height: CGFloat(lines) * 20))
  }

  @Test func wrappedHeadlinesUseTheLineUnderThePointer() throws {
    let element = headline("福井県三市大雨危険警報に土砂災害など引き続き厳重に警戒を", width: 224, lines: 2)
    let first = try capture(element, CGPoint(x: 108, y: 210))
    #expect(first.strategy == .wrappedMetrics)
    #expect(first.ahead.hasPrefix("福井県"))
    let second = try capture(element, CGPoint(x: 108, y: 230))
    #expect(second.strategy == .wrappedMetrics)
    #expect(second.cursorIndex > 0)
    #expect(!second.ahead.hasPrefix("福井県"))
    #expect(try #require(second.characterBounds).minY == 220)
  }

  /// The one outcome that must never happen: a confident answer from a wrong model.
  @Test func aSingleLineModelRefusesTextThatCannotFit() {
    let text = "福井県三市大雨危険警報に土砂災害など引き続き厳重に警戒を"
    let frame = CGRect(x: 0, y: 0, width: 200, height: 40)
    let layout = TextMeasurement.layout(role: "AXStaticText", frame: frame, isTitleOnly: false)
    let point = CGPoint(x: 100, y: 30)
    #expect(TextMeasurement.singleLine(text, frame: frame, point: point, layout: layout) == nil)
    #expect(TextMeasurement.estimate(text, frame: frame, point: point, stretch: false) == nil)
    #expect(TextMeasurement.estimate(text, frame: frame, point: point, stretch: true) == nil)
  }

  @Test func tallParagraphsWithoutBoundsFallThroughToOCR() {
    let element = headline(String(repeating: "日本語の勉強を始めてから三年になります。", count: 8), width: 500, lines: 6)
    #expect(throws: CaptureFailure.self) { try capture(element, CGPoint(x: 300, y: 260)) }
  }

  // MARK: Unverifiable answers

  @Test func anUnverifiedPositionHasToAgreeWithTheMeasurement() throws {
    let (element, center) = FakeElement.chromiumLine("今日は天気がいいので散歩します", fontSize: 20)
    element.indexAnswer = { _ in 14 }  // A placeholder: the text's length, say.
    let wrong = try capture(element, center("天気"))
    #expect(wrong.strategy == .metrics)
    #expect(wrong.ahead.hasPrefix("天気"))

    element.indexAnswer = { _ in 4 }
    #expect(try capture(element, center("天気")).strategy == .range)
  }

  // MARK: Finding the right element

  @Test func looksInsideWrappers() throws {
    let (text, center) = FakeElement.chromiumLine("よくある質問", fontSize: 20)
    let link = FakeElement(nil, frame: text.frame?.insetBy(dx: -10, dy: -10))
    link.role = "AXLink"
    link.children = [text]
    #expect(try capture(link, center("質問")).ahead == "質問")
  }

  /// Hovering 日本語 once returned 視聴, from an element with no frame.
  @Test func ignoresElementsWithoutAFrame() {
    let stray = FakeElement("視聴についてのお知らせ")
    let page = FakeElement(nil, frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))
    page.role = "AXWebArea"
    page.children = [stray]
    #expect(throws: CaptureFailure.self) { try capture(page, CGPoint(x: 500, y: 500)) }
  }

  @Test func rejectsTextDrawnAwayFromThePointer() {
    let element = native("視聴についてのお知らせ")
    element.boundsAnswer = { CGRect(x: 2000 + CGFloat($0) * 20, y: 0, width: 20, height: 24) }
    element.indexAnswer = { _ in 0 }
    #expect(throws: CaptureFailure(reason: "bounds-mismatch", detail: CaptureResolver.describe(element))) {
      try capture(element, CGPoint(x: 100, y: 10))
    }
  }

  @Test func findsTheParagraphFarDownALongPage() throws {
    let page = FakeElement(nil, frame: CGRect(x: 0, y: -8000, width: 1000, height: 10000))
    page.role = "AXWebArea"
    var target: (element: FakeElement, center: (String) -> CGPoint)?
    page.children = (0..<400).map { index in
      let line = FakeElement.chromiumLine(
        "今日は散歩について書きます", fontSize: 16, at: CGPoint(x: 10, y: -8000 + CGFloat(index) * 25))
      if index == 390 { target = line }
      return line.element
    }
    #expect(try capture(page, #require(target).center("散歩")).ahead.hasPrefix("散歩"))
  }

  @Test func windowTitlesAreNotContent() {
    let window = FakeElement(nil, frame: CGRect(x: 0, y: 0, width: 1400, height: 900))
    window.children = [FakeElement(nil, frame: CGRect(x: 0, y: 0, width: 1400, height: 900))]
    window.children[0].title = "日本語の書類"
    #expect(CaptureResolver.textCandidates(in: window, at: CGPoint(x: 500, y: 500)).isEmpty)
  }

  // MARK: Menus

  @Test func menuBarTitlesAreCentred() throws {
    let item = FakeElement(nil, frame: CGRect(x: 200, y: 0, width: 60, height: 33))
    item.role = "AXMenuBarItem"
    item.title = "表示"
    let result = try capture(item, CGPoint(x: 237, y: 15))
    #expect(result.ahead == "示")
    #expect(result.isApproximate)
  }

  @Test func menuRowsStartAfterAnExposedIcon() throws {
    let item = FakeElement(nil, frame: CGRect(x: 0, y: 100, width: 300, height: 24))
    item.role = "AXMenuItem"
    item.title = "新規フォルダ"
    item.children = [FakeElement(nil, frame: CGRect(x: 24, y: 104, width: 19, height: 16))]
    // The text begins at 48, so this is the second character.
    #expect(try capture(item, CGPoint(x: 48 + 20, y: 112)).ahead == "規フォルダ")
  }
}
