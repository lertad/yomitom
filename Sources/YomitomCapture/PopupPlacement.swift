import CoreGraphics

/// Where the popup goes. Quartz coordinates (top-left origin) throughout.
public enum PopupPlacement {
  static let gap: CGFloat = 8
  static let margin: CGFloat = 4
  static let minimumHeight: CGFloat = 120

  /// Below the word, or above it when there is no room. When neither side fits, the
  /// popup shrinks to the roomier side rather than covering the word.
  public static func frame(size: CGSize, word: CGRect, workArea: CGRect) -> CGRect {
    let area = workArea.insetBy(dx: margin, dy: margin)
    let below = area.maxY - (word.maxY + gap)
    let above = word.minY - gap - area.minY
    let goesBelow = below >= size.height || (above < size.height && below >= above)
    let room = goesBelow ? below : above
    let height = min(size.height, max(room, minimumHeight), area.height)
    let width = min(size.width, area.width)
    let y = goesBelow ? word.maxY + gap : word.minY - gap - height
    return CGRect(
      x: min(max(word.minX, area.minX), area.maxX - width),
      y: min(max(y, area.minY), area.maxY - height), width: width, height: height
    ).integral
  }

  /// The matched word on screen, extrapolated from the one character that is known.
  /// `offset` is how many characters the match starts before the pointer.
  public static func wordBounds(
    character: CGRect?, pointer: CGPoint, offset: Int, length: Int
  ) -> CGRect {
    guard let character, !character.isEmpty else {
      return CGRect(x: pointer.x, y: pointer.y, width: 1, height: 18)
    }
    return CGRect(
      x: character.minX - character.width * CGFloat(offset), y: character.minY,
      width: character.width * CGFloat(max(length, 1)), height: character.height)
  }

  /// Converts between Quartz and AppKit global coordinates. Its own inverse.
  public static func flip(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
    CGRect(
      x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
  }
}
