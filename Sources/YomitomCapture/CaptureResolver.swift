import CoreGraphics
import Foundation

public struct Capture: Equatable, Sendable {
  public enum Strategy: String, Sendable {
    /// The app reported the character.
    case range
    /// Found by searching the app's per-character bounds.
    case boundsSearch = "bsearch"
    case boundsScan = "scan"
    /// Measured by laying the text out again.
    case metrics
    case wrappedMetrics = "metrics-wrap"
    case estimate
    /// A short label, read from its start.
    case label
    /// Read from pixels.
    case ocr
  }

  public let text: String
  /// Unicode scalar index of the character under the pointer.
  public let cursorIndex: Int
  /// The character's rectangle, or nil when unknown.
  public let characterBounds: CGRect?
  public let strategy: Strategy
  /// How the text was found. Never contains any of it, so it is safe to share.
  public let detail: String

  public init(
    text: String, cursorIndex: Int, characterBounds: CGRect?, strategy: Strategy, detail: String
  ) {
    self.text = text
    self.cursorIndex = cursorIndex
    self.characterBounds = characterBounds
    self.strategy = strategy
    self.detail = detail
  }

  /// The first characters from the pointer on, to recognise the place by.
  public var preview: String {
    String(String.UnicodeScalarView(text.unicodeScalars.dropFirst(cursorIndex).prefix(6)))
  }

  /// The index was worked out rather than reported, so it can be off by a few characters.
  public var isApproximate: Bool {
    switch strategy {
    case .range, .boundsSearch, .boundsScan, .ocr: false
    case .metrics, .wrappedMetrics, .estimate, .label: true
    }
  }
}

public struct CaptureFailure: Error, Equatable, Sendable {
  public let reason: String
  public let detail: String

  public init(reason: String, detail: String) {
    self.reason = reason
    self.detail = detail
  }
}

/// Finds the text under a point through Accessibility.
///
/// The order of strategies and the guards between them come from a long series of
/// real failures. Read docs/CAPTURE.md before changing them.
enum CaptureResolver {
  static let lookBehind = 8
  static let lookAhead = 48
  /// Taller frames hold paragraphs that the measured strategies cannot model.
  private static let maxMeasuredHeight: CGFloat = 60

  /// Tries the element under the point, then text inside it, then up to two ancestors.
  /// Browsers usually report a wrapper (link, heading, group) and not the text itself.
  static func capture<Node: ElementNode>(
    from element: Node, at point: CGPoint
  ) -> Result<Capture, CaptureFailure> {
    var reason: String
    switch capture(element, at: point) {
    case .success(let found) where found.isPlausible(isDirectHit: true): return .success(found.capture)
    case .success: reason = "bounds-mismatch"
    case .failure(let failure): reason = failure.reason
    }

    var roots = [element]
    var ancestor = element.parent
    // Higher ancestors span unrelated parts of the page.
    while let current = ancestor, roots.count <= 2, current.covers(point) {
      roots.append(current)
      ancestor = current.parent
    }

    var attempts = 0
    search: for root in roots {
      for candidate in textCandidates(in: root, at: point) {
        attempts += 1
        if attempts > 12 { break search }
        switch capture(candidate, at: point) {
        case .success(let found) where found.isPlausible(isDirectHit: false):
          return .success(found.capture)
        case .success: reason = "bounds-mismatch"
        case .failure(let failure): reason = failure.reason
        }
      }
    }
    return .failure(CaptureFailure(reason: reason, detail: describe(element)))
  }

  /// Text-bearing descendants drawn under the point: real text before labels, then
  /// smallest first.
  static func textCandidates<Node: ElementNode>(in root: Node, at point: CGPoint) -> [Node] {
    var found: [(node: Node, isTitleOnly: Bool, area: CGFloat)] = []
    var queue: [(node: Node, depth: Int)] = [(root, 0)]
    var next = 0
    while next < queue.count, next < 160 {
      let (node, depth) = queue[next]
      next += 1
      if node.isElsewhere(point) { continue }
      // Only an element with a frame under the pointer may supply text. One without a
      // frame could be anywhere: hovering 日本語 once returned 視聴 from another paragraph.
      if node.covers(point), let frame = node.frame, let text = node.text {
        // A title on something large is window chrome, not content.
        if !text.isTitleOnly || (frame.width <= 900 && frame.height <= 80) {
          found.append((node, text.isTitleOnly, frame.width * frame.height))
        }
      }
      if depth < 5 {
        // Filter before the limit: long pages have hundreds of siblings, and the
        // paragraph under the pointer must not fall outside the budget. Children
        // without frames stay, because their descendants may have them.
        queue += node.children.lazy.filter { !$0.isElsewhere(point) }.prefix(120)
          .map { ($0, depth + 1) }
      }
    }
    return
      found
      .sorted { $0.isTitleOnly == $1.isTitleOnly ? $0.area < $1.area : !$0.isTitleOnly }
      .map(\.node)
  }

  // MARK: One element

  struct Found {
    let capture: Capture
    /// Geometry the app itself reported, if any.
    let reportedBounds: CGRect?
    let isCoveredByFrame: Bool

    /// Rejects text that is drawn away from the pointer. Results with no geometry are
    /// only trusted for the element the system placed under the pointer.
    func isPlausible(isDirectHit: Bool) -> Bool {
      // `capture` measured or searched from this point; check what the app claims.
      if let reportedBounds {
        return reportedBounds.insetBy(dx: -60, dy: -40).contains(point)
      }
      return isCoveredByFrame || isDirectHit
    }
    let point: CGPoint
  }

  static func capture<Node: ElementNode>(
    _ element: Node, at point: CGPoint
  ) -> Result<Found, CaptureFailure> {
    func failure(_ reason: String) -> Result<Found, CaptureFailure> {
      .failure(CaptureFailure(reason: reason, detail: ""))
    }
    let text = element.text
    // `characterCount` would fetch the whole text again.
    let total = text?.value.utf16.count ?? element.characterCount
    guard let hit = resolveIndex(element, at: point, text: text, total: total) else {
      return failure(total == nil ? "no-text-element" : "no-index")
    }
    let index = total.map { min(hit.index, max($0 - 1, 0)) } ?? hit.index

    // A little context before the pointer, then enough for the longest word.
    var start = max(index - lookBehind, 0)
    if let text { start = text.value.alignedUTF16Offset(start, forward: false) }
    var length = index - start + lookAhead
    if let total { length = min(length, total - start) }
    guard length > 0 else { return failure("empty-range") }

    // Slice the string we already hold when there is one; some apps have a value but
    // refuse range requests. Otherwise ask, shrinking until the app agrees.
    var slice = text.flatMap { $0.value.utf16Slice(start: start, length: length) }
    while slice == nil, length > 0 {
      slice = element.string(location: start, length: length).flatMap { $0.isEmpty ? nil : $0 }
      length = length > 8 ? length / 2 : length - 1
    }
    guard let slice else { return failure("no-text") }

    let reported = element.characterBounds(index)
    let cursor = slice.scalarIndex(utf16Offset: index - start)
    let capture = Capture(
      text: slice, cursorIndex: cursor, characterBounds: reported ?? hit.bounds,
      strategy: hit.strategy,
      detail: "\(describe(element, count: total)) index=\(index)")
    return .success(
      Found(
        capture: capture, reportedBounds: reported, isCoveredByFrame: element.covers(point),
        point: point))
  }

  struct IndexHit: Equatable {
    let index: Int
    let strategy: Capture.Strategy
    var bounds: CGRect?
  }

  static func resolveIndex<Node: ElementNode>(
    _ element: Node, at point: CGPoint, text: ElementText?, total: Int?
  ) -> IndexHit? {
    let total = total ?? 0
    let hasBounds = total > 0 && element.characterBounds(0) != nil
    let reported = element.reportedIndex(at: point)

    if hasBounds {
      // Several apps answer 0 for any point they cannot resolve, so confirm that the
      // character they name is really near the pointer.
      if let reported, let rect = element.characterBounds(min(reported, total - 1)),
        rect.insetBy(dx: -max(rect.width, 4), dy: -4).contains(point)
      {
        return IndexHit(index: reported, strategy: .range)
      }
      if let index = searchBounds(element, at: point, total: total) {
        return IndexHit(index: index, strategy: .boundsSearch)
      }
      if let index = scanBounds(element, at: point, total: total) {
        return IndexHit(index: index, strategy: .boundsScan)
      }
    }

    let measured = text.flatMap { measure(element, at: point, text: $0) }
    // Without bounds a reported index cannot be checked against geometry, so it has to
    // agree with the measurement. On its own it is still better than nothing.
    if !hasBounds, let reported, reported > 0 {
      guard let measured else { return IndexHit(index: reported, strategy: .range) }
      if abs(reported - measured.index) <= 4 {
        return IndexHit(index: reported, strategy: .range, bounds: measured.bounds)
      }
    }
    if let measured { return measured }
    if let text, text.isTitleOnly, text.value.unicodeScalars.count <= 24 {
      return IndexHit(index: 0, strategy: .label)
    }
    return nil
  }

  private static func measure<Node: ElementNode>(
    _ element: Node, at point: CGPoint, text: ElementText
  ) -> IndexHit? {
    guard !text.value.contains(where: \.isNewline), let frame = element.frame,
      frame.height <= maxMeasuredHeight
    else { return nil }
    let role = element.role
    let isWeb = element.isWebContent

    if isWeb, let hit = TextMeasurement.wrapped(text.value, frame: frame, point: point) {
      return IndexHit(index: hit.index, strategy: .wrappedMetrics, bounds: hit.bounds)
    }
    let startX = role.hasPrefix("AXMenu") ? contentStart(element, frame: frame) : nil
    if let hit = TextMeasurement.singleLine(
      text.value, frame: frame, point: point,
      layout: TextMeasurement.layout(role: role, frame: frame, isTitleOnly: text.isTitleOnly),
      startX: startX, stretch: isWeb)
    {
      return IndexHit(index: hit.index, strategy: .metrics, bounds: hit.bounds)
    }
    return TextMeasurement.estimate(text.value, frame: frame, point: point, stretch: isWeb)
      .map { IndexHit(index: $0.index, strategy: .estimate, bounds: $0.bounds) }
  }

  /// Where a menu row's text begins, when its checkmark or icon is exposed.
  private static func contentStart<Node: ElementNode>(_ element: Node, frame: CGRect) -> CGFloat? {
    element.children.prefix(8).compactMap(\.frame)
      // Leading decorations only, not the shortcut at the end.
      .filter { !$0.isEmpty && $0.maxX < frame.midX }
      .map(\.maxX).max().map { $0 + 5 }
  }

  // MARK: Searching reported bounds

  /// Distance along the line, or nil when the point is on a different line.
  private static func distanceOnLine(_ rect: CGRect, _ point: CGPoint) -> CGFloat? {
    (rect.minY...rect.maxY).contains(point.y) ? abs(point.x - rect.midX) : nil
  }

  /// Binary search in reading order. Only accepts a near miss on the same line.
  private static func searchBounds<Node: ElementNode>(
    _ element: Node, at point: CGPoint, total: Int
  ) -> Int? {
    var low = 0
    var high = total - 1
    var closest: (index: Int, distance: CGFloat)?
    for _ in 0..<24 where low <= high {
      // Line breaks have no width, so step to a neighbour that does.
      let probe = [0, 1, -1, 2, -2, 3, -3].lazy.map { (low + high) / 2 + $0 }
        .filter { (low...high).contains($0) }
        .compactMap { index in element.characterBounds(index).map { (index, $0) } }.first
      guard let (middle, rect) = probe else { return closest?.index }
      if rect.contains(point) { return middle }
      let distance = distanceOnLine(rect, point)
      if let distance, distance < closest?.distance ?? .infinity { closest = (middle, distance) }
      if point.y < rect.minY || (distance != nil && point.x < rect.minX) {
        high = middle - 1
      } else {
        low = middle + 1
      }
    }
    return closest?.index
  }

  private static func scanBounds<Node: ElementNode>(
    _ element: Node, at point: CGPoint, total: Int
  ) -> Int? {
    var closest: (index: Int, distance: CGFloat)?
    for index in 0..<min(total, 120) {
      guard let rect = element.characterBounds(index) else { continue }
      if rect.contains(point) { return index }
      if let distance = distanceOnLine(rect, point), distance < closest?.distance ?? 40 {
        closest = (index, distance)
      }
    }
    return closest?.index
  }

  static func describe<Node: ElementNode>(_ element: Node, count: Int? = nil) -> String {
    let frame =
      element.frame.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }
      ?? "none"
    return
      "role=\(element.role) web=\(element.isWebContent) chars=\(count ?? element.characterCount ?? 0) frame=\(frame)"
  }
}

extension String {
  /// Moves a UTF-16 offset that falls inside a surrogate pair to its edge.
  func alignedUTF16Offset(_ offset: Int, forward: Bool) -> Int {
    let units = utf16
    let offset = min(max(offset, 0), units.count)
    guard offset > 0, offset < units.count,
      UTF16.isTrailSurrogate(units[units.index(units.startIndex, offsetBy: offset)])
    else { return offset }
    return offset + (forward ? 1 : -1)
  }

  func utf16Slice(start: Int, length: Int) -> String? {
    guard start >= 0, start < utf16.count, length > 0 else { return nil }
    let from = alignedUTF16Offset(start, forward: false)
    let to = alignedUTF16Offset(start + length, forward: true)
    let units = utf16
    return String(
      units[units.index(units.startIndex, offsetBy: from)..<units.index(units.startIndex, offsetBy: to)])
  }

  /// Accessibility counts UTF-16 units; lookup counts Unicode scalars.
  func scalarIndex(utf16Offset: Int) -> Int {
    var remaining = utf16Offset
    var count = 0
    for scalar in unicodeScalars {
      if remaining <= 0 { break }
      remaining -= UTF16.width(scalar)
      count += 1
    }
    return count
  }
}
