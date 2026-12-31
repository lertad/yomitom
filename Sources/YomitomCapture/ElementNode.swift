import CoreGraphics
import Foundation

/// What the capture logic needs from an on-screen element. The live version wraps
/// `AXUIElement`; tests use fakes that reproduce how real apps misbehave.
///
/// All ranges are UTF-16. All coordinates are Quartz global points (top-left origin).
public protocol ElementNode {
  var role: String { get }
  var value: String? { get }
  var title: String? { get }
  /// What the app claims. Chromium, Electron and menus report 0 for text they do have.
  var reportedCharacterCount: Int? { get }
  var frame: CGRect? { get }
  var children: [Self] { get }
  var parent: Self? { get }
  /// True for content drawn by a browser engine.
  var isWebContent: Bool { get }

  func reportedIndex(at point: CGPoint) -> Int?
  func string(location: Int, length: Int) -> String?
  func reportedBounds(location: Int, length: Int) -> CGRect?
}

struct ElementText {
  let value: String
  /// Menu items, tabs, buttons and links expose a title, with no per-character support.
  let isTitleOnly: Bool
}

extension ElementNode {
  var text: ElementText? {
    if let value, !value.isEmpty { return ElementText(value: value, isTitleOnly: false) }
    if let title, !title.isEmpty { return ElementText(value: title, isTitleOnly: true) }
    return nil
  }

  /// The real string always wins over the reported count. Trusting a reported 0 once
  /// broke Chrome, Electron apps and menus all at the same time.
  var characterCount: Int? {
    if let text { return text.value.utf16.count }
    return reportedCharacterCount.flatMap { $0 > 0 ? $0 : nil }
  }

  /// Chromium answers every query with a zero-size rectangle. That is no answer.
  func characterBounds(_ index: Int) -> CGRect? {
    guard index >= 0, let rect = reportedBounds(location: index, length: 1),
      rect.width >= 0.5, rect.height >= 0.5
    else { return nil }
    return rect
  }

  /// Whether the element is known to be drawn under the point.
  func covers(_ point: CGPoint) -> Bool {
    guard let frame, !frame.isEmpty else { return false }
    return frame.insetBy(dx: -2, dy: -2).contains(point)
  }

  /// Whether the element is known to be somewhere else. Unknown counts as "maybe here".
  func isElsewhere(_ point: CGPoint) -> Bool {
    guard let frame, !frame.isEmpty else { return false }
    return !frame.insetBy(dx: -2, dy: -2).contains(point)
  }
}
