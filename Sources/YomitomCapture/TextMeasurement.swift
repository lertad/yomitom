import AppKit
import CoreText

/// Works out which character is under a point by laying the text out again, for apps
/// that publish an element's text and frame but not where each character sits.
///
/// One rule runs through this file: when the model does not fit the frame, answer nil.
/// OCR then reads the real pixels. A confident wrong word is the worst outcome.
enum TextMeasurement {
  struct Hit: Equatable {
    /// UTF-16 offset, the same unit Accessibility uses.
    let index: Int
    /// Estimated position of the character on screen, for placing the popup.
    let bounds: CGRect
  }

  struct Layout {
    enum Alignment {
      case leading(CGFloat)
      case centered
    }
    var font: NSFont
    var alignment: Alignment
  }

  /// Text much wider than its frame must be wrapping.
  private static let widthTolerance: CGFloat = 1.15
  /// Outside this range a font guess is wrong, not merely mis-scaled.
  private static let plausibleScale: ClosedRange<CGFloat> = 0.6...1.6

  /// Menus and controls draw with known system fonts and insets.
  static func layout(role: String, frame: CGRect, isTitleOnly: Bool) -> Layout {
    switch role {
    case "AXMenuBarItem":
      return Layout(font: .menuBarFont(ofSize: 0), alignment: .centered)
    case "AXMenuItem":
      // Rows reserve a checkmark gutter, and menus with icons inset further. macOS
      // exposes neither, so this is a midpoint and lookup widens around the result.
      return Layout(font: .menuFont(ofSize: 0), alignment: .leading(28))
    case _ where isTitleOnly:
      return Layout(font: .systemFont(ofSize: NSFont.systemFontSize), alignment: .leading(4))
    default:
      let size = max(9, min(frame.height / 1.35, 40))
      return Layout(font: .systemFont(ofSize: size), alignment: .leading(0))
    }
  }

  /// Hit-tests one line of text. `stretch` scales the line to the frame width: web
  /// frames hug their text, so this corrects any font-size guess. AppKit frames have
  /// padding, where stretching would be wrong.
  static func singleLine(
    _ text: String, frame: CGRect, point: CGPoint, layout: Layout, startX: CGFloat? = nil,
    stretch: Bool = false
  ) -> Hit? {
    let line = CTLineCreateWithAttributedString(attributed(text, layout.font))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    guard width > 0, frame.width > 0, width <= frame.width * widthTolerance else { return nil }

    var scale: CGFloat = 1
    if stretch {
      scale = frame.width / width
      guard plausibleScale.contains(scale) else { return nil }
    }
    let origin =
      startX
      ?? {
        switch layout.alignment {
        case .centered: frame.minX + max(0, (frame.width - width) / 2)
        case .leading(let inset): frame.minX + inset
        }
      }()

    let x = max(0, (point.x - origin) / scale)
    // About one character of slack past the end before giving up.
    guard x <= width + layout.font.pointSize else { return nil }
    guard let index = character(in: line, at: min(x, width - 0.5)) else { return nil }
    let (start, edges) = cluster(at: index, in: line, text: text)
    return Hit(
      index: start,
      bounds: CGRect(
        x: origin + edges.lowerBound * scale, y: frame.minY,
        width: (edges.upperBound - edges.lowerBound) * scale, height: frame.height))
  }

  /// Hit-tests wrapped web text. Tries font sizes until the line count and height
  /// explain the frame, then picks the line under the point. Nil for one-line text.
  static func wrapped(_ text: String, frame: CGRect, point: CGPoint) -> Hit? {
    guard frame.width > 4, frame.height > 4, !text.isEmpty else { return nil }
    var best: (lines: [CTLine], size: CGFloat, error: CGFloat)?
    for lineCount in 1...4 {
      let size = frame.height / CGFloat(lineCount) / 1.25
      guard (8...60).contains(size) else { continue }
      let string = attributed(text, .systemFont(ofSize: size))
      let path = CGPath(
        rect: CGRect(x: 0, y: 0, width: frame.width, height: frame.height * 4), transform: nil)
      let layout = CTFramesetterCreateFrame(
        CTFramesetterCreateWithAttributedString(string), CFRange(), path, nil)
      guard let lines = CTFrameGetLines(layout) as? [CTLine], !lines.isEmpty,
        CTFrameGetVisibleStringRange(layout).length >= string.length
      else { continue }
      let error = abs(CGFloat(lines.count) * size * 1.25 - frame.height)
      if error < best?.error ?? .infinity { best = (lines, size, error) }
    }
    guard let best, best.lines.count > 1, best.error <= max(8, best.size * 0.6) else { return nil }

    let lineHeight = frame.height / CGFloat(best.lines.count)
    let row = min(max(Int((point.y - frame.minY) / lineHeight), 0), best.lines.count - 1)
    let line = best.lines[row]
    let x = point.x - frame.minX
    guard x >= -4, let index = character(in: line, at: max(x, 0)) else { return nil }
    let (start, edges) = cluster(at: index, in: line, text: text)
    return Hit(
      index: start,
      bounds: CGRect(
        x: frame.minX + edges.lowerBound, y: frame.minY + CGFloat(row) * lineHeight,
        width: edges.upperBound - edges.lowerBound, height: lineHeight))
  }

  /// Last resort for one line: full-width characters are one em, others about half.
  static func estimate(_ text: String, frame: CGRect, point: CGPoint, stretch: Bool) -> Hit? {
    guard !text.isEmpty, frame.width > 0, frame.height > 0 else { return nil }
    let em = frame.height / 1.35
    let advances = text.unicodeScalars.map { isWide($0) ? em : em * 0.52 }
    let width = advances.reduce(0, +)
    guard width <= frame.width * widthTolerance else { return nil }
    var scale: CGFloat = 1
    if stretch {
      scale = frame.width / width
      guard plausibleScale.contains(scale) else { return nil }
    }
    var x = frame.minX
    var offset = 0
    var hit: Hit?
    for (scalar, advance) in zip(text.unicodeScalars, advances) {
      let bounds = CGRect(x: x, y: frame.minY, width: advance * scale, height: frame.height)
      hit = Hit(index: offset, bounds: bounds)
      if point.x < bounds.maxX { break }
      x = bounds.maxX
      offset += UTF16.width(scalar)
    }
    return hit
  }

  // MARK: Helpers

  private static func attributed(_ text: String, _ font: NSFont) -> NSAttributedString {
    NSAttributedString(string: text, attributes: [.font: font])
  }

  /// The character drawn at `x`. `CTLineGetStringIndexForPosition` returns the nearest
  /// caret position instead, which is the *next* character over a glyph's right half.
  /// For framesetter lines the index is already absolute within the whole string.
  private static func character(in line: CTLine, at x: CGFloat) -> Int? {
    let range = CTLineGetStringRange(line)
    var index = CTLineGetStringIndexForPosition(line, CGPoint(x: x, y: 0))
    guard index != kCFNotFound else { return nil }
    if index > range.location, CTLineGetOffsetForStringIndex(line, index, nil) > x { index -= 1 }
    return min(max(index, range.location), max(range.location, range.location + range.length - 1))
  }

  /// Snaps to a whole user-visible character, so an index never lands inside an emoji
  /// or a surrogate-pair kanji such as 𠮟.
  private static func cluster(
    at index: Int, in line: CTLine, text: String
  ) -> (start: Int, edges: Range<CGFloat>) {
    let string = text as NSString
    let range = string.rangeOfComposedCharacterSequence(at: min(index, string.length - 1))
    let start = CTLineGetOffsetForStringIndex(line, range.location, nil)
    let end = CTLineGetOffsetForStringIndex(line, NSMaxRange(range), nil)
    return (range.location, start..<max(start + 1, end))
  }

  static func isWide(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F,
      0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x3FFFD:
      true
    default: false
    }
  }
}
