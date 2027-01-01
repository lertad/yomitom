import AppKit
import OSLog
import Observation
import YomitomCapture
import YomitomCore

@MainActor
protocol PopupPresenting: AnyObject {
  /// Quartz coordinates. Nil while hidden.
  var visibleFrame: CGRect? { get }
  var windowID: CGWindowID? { get }
  /// Draws the result, then shows it. Does nothing if the task was cancelled meanwhile.
  func present(_ result: LookupResult, word: CGRect) async
  func hide()
}

/// One hover, kept in memory for the Debug window. Never written to disk: it contains
/// text from the screen.
struct HoverRecord: Identifiable {
  let id = UUID()
  let date = Date.now
  let point: CGPoint
  let app: String
  /// How the text was read, or why not. Like `detail`, never contains text from the screen.
  let method: String
  let detail: String
  let milliseconds: Double
  /// The entry that was shown.
  var word: String?
  /// The text at the pointer.
  var text: String?

  var outcome: String { word.map { "\(method): \($0)" } ?? method }
  var fullDetail: String { text.map { "\(detail) text=\($0)" } ?? detail }

  /// A line for a bug report. What was on screen is only included when asked for.
  func line(includingText: Bool) -> String {
    let result = includingText ? outcome : method
    return
      "\(date.formatted(.iso8601)) \(app) (\(Int(point.x)), \(Int(point.y))) \(result) \(Int(milliseconds)) ms \(includingText ? fullDetail : detail)"
  }
}

/// Connects the trigger, capture, lookup and popup.
///
/// Every hover runs in one task. Releasing the key, pressing Escape or starting another
/// hover cancels it, and nothing is shown after a cancel. Otherwise a slow
/// capture could finish after release and leave the popup stuck.
@MainActor @Observable
final class HoverController {
  typealias CaptureText =
    @Sendable (CGPoint, CaptureMode, CGWindowID?) async
    -> Result<Capture, CaptureFailure>
  typealias LookUp = @Sendable (Capture, _ scanLength: Int) async throws -> LookupResult

  private static let wordPadding: CGFloat = 10
  private static let popupPadding: CGFloat = 8
  private static let recordLimit = 50

  var records: [HoverRecord] = []
  @ObservationIgnored var settings = Settings()

  @ObservationIgnored private let popup: PopupPresenting
  @ObservationIgnored private let captureText: CaptureText
  @ObservationIgnored private let lookUp: LookUp
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var pointer = CGPoint.zero
  @ObservationIgnored private var shown: (word: CGRect, matches: [Int64], text: String)?
  @ObservationIgnored private let log = Logger(subsystem: "me.lertad.yomitom", category: "hover")

  init(popup: PopupPresenting, captureText: @escaping CaptureText, lookUp: @escaping LookUp) {
    self.popup = popup
    self.captureText = captureText
    self.lookUp = lookUp
  }

  func handle(_ event: HoverTrigger.Event) {
    switch event {
    case .began: break
    case .ended, .escape: dismiss()
    case .moved(let point):
      pointer = point
      if let shown, !isInside(point, word: shown.word) { hidePopup() }
    case .dwelled(let point):
      pointer = point
      // Reading or scrolling the popup must not look up its own text.
      if popup.visibleFrame?.contains(point) == true { return }
      task?.cancel()
      task = Task { await hover(at: point) }
    }
  }

  func clearRecords() { records = [] }

  func dismiss() {
    task?.cancel()
    task = nil
    hidePopup()
  }

  /// Lets tests wait for the current hover.
  func finishCurrentHover() async { await task?.value }

  private func hidePopup() {
    shown = nil
    popup.hide()
  }

  private func isInside(_ point: CGPoint, word: CGRect) -> Bool {
    word.insetBy(dx: -Self.wordPadding, dy: -Self.wordPadding).contains(point)
      || popup.visibleFrame?.insetBy(dx: -Self.popupPadding, dy: -Self.popupPadding).contains(point)
        == true
  }

  private func hover(at point: CGPoint) async {
    let clock = ContinuousClock.now
    func record(_ method: String, _ detail: String, word: String? = nil, text: String? = nil) {
      let elapsed = clock.duration(to: .now) / .milliseconds(1)
      let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
      // Only how the text was read. The word itself is private and stays in memory.
      log.info("\(method, privacy: .public) in \(elapsed, format: .fixed(precision: 1)) ms")
      records.append(
        HoverRecord(
          point: point, app: app, method: method, detail: detail, milliseconds: elapsed, word: word,
          text: text))
      if records.count > Self.recordLimit { records.removeFirst() }
    }

    let captured = await captureText(point, settings.captureMode, popup.windowID)
    if Task.isCancelled { return }
    switch captured {
    case .failure(let failure):
      record(failure.reason, failure.detail)
      hidePopup()
    case .success(let capture):
      do {
        let result = try await lookUp(capture, settings.scanLength)
        if Task.isCancelled { return }
        guard let best = result.matches.first else {
          record("\(capture.strategy.rawValue), no match", capture.detail, text: capture.preview)
          return hidePopup()
        }
        record(
          capture.strategy.rawValue, capture.detail, word: best.expression, text: capture.preview)
        await show(result, for: capture, at: point)
      } catch {
        record("lookup-failed", error.localizedDescription)
        hidePopup()
      }
    }
  }

  private func show(_ result: LookupResult, for capture: Capture, at point: CGPoint) async {
    let word = PopupPlacement.wordBounds(
      character: capture.characterBounds, pointer: point,
      offset: capture.cursorIndex - result.startIndex, length: result.longestMatch)
    // The pointer has already left the word. The next pause will look up the new place.
    guard isInside(pointer, word: word) || pointer == point else { return }

    let matches = result.matches.map(\.id)
    let text = result.matches[0].matchedText
    // Still on the same word: leave the popup, and its scroll position, alone.
    if let shown, shown.matches == matches, shown.text == text, shown.word.intersects(word) { return }

    await popup.present(result, word: word)
    if Task.isCancelled { return }
    shown = (word, matches, text)
  }
}

extension DictionaryStore {
  /// The right kind of lookup for how sure the capture is about the position.
  nonisolated func lookup(_ capture: Capture, scanLength: Int) async throws -> LookupResult {
    capture.isApproximate
      ? try lookupAround(capture.text, at: capture.cursorIndex, scanLength: scanLength)
      : try lookup(capture.text, at: capture.cursorIndex, scanLength: scanLength)
  }
}
