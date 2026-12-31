import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit
@preconcurrency import Vision

/// Reads text from pixels: images, PDFs, subtitles, games, and browser parts that
/// publish nothing to Accessibility.
actor ScreenTextReader {
  /// Japanese reads rightward, so most of the region sits right of the pointer.
  private static let regionSize = CGSize(width: 600, height: 160)
  private static let contentLifetime: TimeInterval = 5

  private var content: (value: SCShareableContent, date: Date)?

  /// `excludedWindow` is the popup, so that Yomitom never looks up its own text.
  func capture(
    around point: CGPoint, excluding excludedWindow: CGWindowID?
  ) async -> Result<Capture, CaptureFailure> {
    func failure(_ reason: String) -> Result<Capture, CaptureFailure> {
      .failure(CaptureFailure(reason: reason, detail: "OCR"))
    }
    guard CGPreflightScreenCaptureAccess() else { return failure("ocr-no-permission") }
    do {
      let content = try await shareableContent(including: excludedWindow)
      guard let display = content.displays.first(where: { $0.frame.contains(point) }) else {
        return failure("ocr-no-display")
      }
      let region = CGRect(
        x: point.x - Self.regionSize.width * 0.3, y: point.y - Self.regionSize.height / 2,
        width: Self.regionSize.width, height: Self.regionSize.height
      ).intersection(display.frame).integral
      guard region.width > 8, region.height > 8 else { return failure("ocr-empty-region") }

      let filter = SCContentFilter(
        display: display, excludingWindows: content.windows.filter { $0.windowID == excludedWindow })
      let scale = CGFloat(filter.pointPixelScale)
      let configuration = SCStreamConfiguration()
      configuration.sourceRect = region.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
      configuration.width = Int(region.width * scale)
      configuration.height = Int(region.height * scale)
      configuration.showsCursor = false
      configuration.captureResolution = .best
      let image = try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: configuration)
      if Task.isCancelled { return failure("cancelled") }
      return Self.recognize(image, region: region, point: point)
    } catch {
      content = nil  // A stale window list is the usual cause.
      return failure("ocr-capture-failed")
    }
  }

  /// Listing windows is slow, so it is cached briefly. The cache is skipped when it
  /// predates the popup, which would otherwise end up in the picture.
  private func shareableContent(including window: CGWindowID?) async throws -> SCShareableContent {
    if let content, Date.now.timeIntervalSince(content.date) < Self.contentLifetime,
      window == nil || content.value.windows.contains(where: { $0.windowID == window })
    {
      return content.value
    }
    let fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    content = (fresh, .now)
    return fresh
  }

  // MARK: Recognition

  /// Finds the character drawn at `point`. `region` is the part of the screen `image` shows.
  static func recognize(
    _ image: CGImage, region: CGRect, point: CGPoint
  ) -> Result<Capture, CaptureFailure> {
    func failure(_ reason: String) -> Result<Capture, CaptureFailure> {
      .failure(CaptureFailure(reason: reason, detail: "OCR"))
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["ja-JP", "en-US"]
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch {
      return failure("ocr-vision-failed")
    }
    guard let observations = request.results, !observations.isEmpty else {
      return failure("ocr-no-text")
    }

    // Vision uses a normalised bottom-left origin; the screen uses top-left.
    func onScreen(_ box: CGRect) -> CGRect {
      CGRect(
        x: region.minX + box.minX * region.width, y: region.minY + (1 - box.maxY) * region.height,
        width: box.width * region.width, height: box.height * region.height)
    }

    var best: (text: String, index: Int, bounds: CGRect, distance: CGFloat)?
    for observation in observations {
      guard let candidate = observation.topCandidates(1).first else { continue }
      let line = onScreen(observation.boundingBox).insetBy(dx: 0, dy: -12)
      guard (line.minY...line.maxY).contains(point.y) else { continue }
      for (index, bounds) in characterBounds(candidate, onScreen: onScreen) {
        let distance = distance(from: point, to: bounds.insetBy(dx: 0, dy: -3))
        if distance < best?.distance ?? .infinity {
          best = (candidate.string, index, bounds, distance)
        }
      }
    }
    guard let best, best.distance <= 24 else { return failure("ocr-no-char") }

    let scalars = Array(best.text.unicodeScalars)
    let start = max(best.index - CaptureResolver.lookBehind, 0)
    let end = min(best.index + CaptureResolver.lookAhead, scalars.count)
    var slice = String.UnicodeScalarView()
    slice.append(contentsOf: scalars[start..<end])
    let text = String(slice)
    return .success(
      Capture(
        text: text, cursorIndex: best.index - start, characterBounds: best.bounds, strategy: .ocr,
        detail: "text=\(String(text.dropFirst(best.index - start).prefix(6)))"))
  }

  /// Vision sometimes returns one box for several characters. Those boxes are shared
  /// out, or the first character would claim the whole word.
  private static func characterBounds(
    _ candidate: VNRecognizedText, onScreen: (CGRect) -> CGRect
  ) -> [(index: Int, bounds: CGRect)] {
    var result: [(index: Int, bounds: CGRect)] = []
    var group: [(index: Int, weight: CGFloat)] = []
    var groupBox: CGRect?
    func flush() {
      guard let box = groupBox else { return }
      let total = group.reduce(0) { $0 + $1.weight }
      var x = box.minX
      for (index, weight) in group {
        let width = box.width * weight / total
        result.append((index, CGRect(x: x, y: box.minY, width: width, height: box.height)))
        x += width
      }
      group = []
      groupBox = nil
    }
    let text = candidate.string
    var offset = 0
    for position in text.indices {
      let character = text[position]
      if let box = try? candidate.boundingBox(for: position..<text.index(after: position)) {
        let rect = onScreen(box.boundingBox)
        if let current = groupBox, abs(current.minX - rect.minX) > 1 || abs(current.width - rect.width) > 1 {
          flush()
        }
        groupBox = rect
        let isWide = character.unicodeScalars.first.map(TextMeasurement.isWide) ?? false
        group.append((offset, isWide ? 1 : 0.52))
      }
      offset += character.unicodeScalars.count
    }
    flush()
    return result
  }

  private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
    hypot(
      max(rect.minX - point.x, point.x - rect.maxX, 0),
      max(rect.minY - point.y, point.y - rect.maxY, 0))
  }
}
