import AppKit

@testable import YomitomCapture

/// An on-screen element that can misbehave the way real apps do.
final class FakeElement: ElementNode {
  var role = "AXStaticText"
  var value: String?
  var title: String?
  var reportedCharacterCount: Int?
  var frame: CGRect?
  var children: [FakeElement] = [] { didSet { children.forEach { $0.parent = self } } }
  weak var parent: FakeElement?
  var isWebContent = false

  var indexAnswer: (CGPoint) -> Int? = { _ in nil }
  var boundsAnswer: (Int) -> CGRect? = { _ in nil }
  var answersStrings = false

  init(_ value: String? = nil, frame: CGRect? = nil) {
    self.value = value
    self.frame = frame
  }

  func reportedIndex(at point: CGPoint) -> Int? { indexAnswer(point) }
  func reportedBounds(location: Int, length: Int) -> CGRect? { boundsAnswer(location) }
  func string(location: Int, length: Int) -> String? {
    answersStrings ? value?.utf16Slice(start: location, length: length) : nil
  }

  /// Browser text as Chromium publishes it: real text and frame, 0 characters, 0x0
  /// rectangles, and position 0 for everything.
  static func chromium(_ text: String, frame: CGRect) -> FakeElement {
    let element = FakeElement(text, frame: frame)
    element.isWebContent = true
    element.reportedCharacterCount = 0
    element.boundsAnswer = { _ in CGRect(x: 491, y: 78, width: 0, height: 0) }
    element.indexAnswer = { _ in 0 }
    return element
  }

  /// One line whose frame hugs the text exactly, and the centre of each character.
  static func chromiumLine(
    _ text: String, fontSize: CGFloat, at origin: CGPoint = CGPoint(x: 100, y: 200)
  ) -> (element: FakeElement, center: (String) -> CGPoint) {
    let font = NSFont.systemFont(ofSize: fontSize)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    // Chromium's frames are about as tall as the font, not the line height.
    let frame = CGRect(x: origin.x, y: origin.y, width: width, height: fontSize)
    return (
      .chromium(text, frame: frame),
      { word in
        let range = (text as NSString).range(of: word)
        let start = CTLineGetOffsetForStringIndex(line, range.location, nil)
        let first = (text as NSString).rangeOfComposedCharacterSequence(at: range.location)
        let end = CTLineGetOffsetForStringIndex(line, NSMaxRange(first), nil)
        return CGPoint(x: origin.x + (start + end) / 2, y: frame.midY)
      }
    )
  }
}

extension Capture {
  /// The text from the pointer onwards.
  var ahead: String { String(String.UnicodeScalarView(text.unicodeScalars.dropFirst(cursorIndex))) }
}
