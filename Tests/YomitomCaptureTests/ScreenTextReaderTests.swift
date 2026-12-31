import AppKit
import Testing

@testable import YomitomCapture

/// Runs real Vision recognition on drawn images. No screen access is needed.
@Suite(.serialized)
struct ScreenTextReaderTests {
  private let region = CGRect(x: 1000, y: 500, width: 600, height: 160)

  /// Draws a line of text at 2x and returns where each character's centre is on screen.
  private func draw(_ text: String, size: CGFloat, dark: Bool) throws -> (CGImage, (Int) -> CGPoint) {
    let context = try #require(
      CGContext(
        data: nil, width: 1200, height: 320, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.scaleBy(x: 2, y: 2)
    context.setFillColor(gray: dark ? 0.12 : 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 600, height: 160))
    let font = try #require(NSFont(name: "HiraginoSans-W4", size: size))
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text, attributes: [.font: font, .foregroundColor: dark ? NSColor.white : .black]))
    context.textPosition = CGPoint(x: 20, y: 70)
    CTLineDraw(line, context)
    return (
      try #require(context.makeImage()),
      { index in
        let start = CTLineGetOffsetForStringIndex(line, index, nil)
        let end = CTLineGetOffsetForStringIndex(line, index + 1, nil)
        return CGPoint(x: 1000 + 20 + (start + end) / 2, y: 500 + 160 - 70 - size * 0.35)
      }
    )
  }

  @Test(arguments: [(28.0, false), (28, true), (16, false)])
  func readsTheCharacterUnderThePointer(size: CGFloat, dark: Bool) throws {
    let text = "明日の天気予報を確認してください"
    let (image, center) = try draw(text, size: size, dark: dark)
    for (index, character) in text.enumerated() {
      let result = try ScreenTextReader.recognize(image, region: region, point: center(index)).get()
      #expect(result.ahead.first == character, "at \(index)")
      #expect(result.strategy == .ocr)
    }
  }

  @Test func ignoresTextFarFromThePointer() throws {
    let (image, _) = try draw("明日の天気", size: 28, dark: false)
    #expect(throws: CaptureFailure.self) {
      try ScreenTextReader.recognize(image, region: region, point: CGPoint(x: 1580, y: 520)).get()
    }
  }
}
