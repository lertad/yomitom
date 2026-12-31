import AppKit
import Foundation

public enum CaptureMode: String, CaseIterable, Sendable {
  case auto, accessibility, ocr
}

/// Two tiers: Accessibility first (exact and instant), then OCR.
///
/// Each capture runs in a task that the caller cancels when the pointer moves on or the
/// key is released, so a slow result can never appear late.
public final class CapturePipeline: Sendable {
  private let accessibility = AccessibilityReader()
  private let screen = ScreenTextReader()

  public init() {}

  public func capture(
    at point: CGPoint, mode: CaptureMode, excluding window: CGWindowID?
  ) async -> Result<Capture, CaptureFailure> {
    var failure: CaptureFailure?
    if mode != .ocr {
      switch await accessibility.capture(at: point) {
      case .success(let capture): return .success(capture)
      case .failure(let reason): failure = reason
      }
    }
    if mode == .accessibility || Task.isCancelled {
      return .failure(failure ?? CaptureFailure(reason: "cancelled", detail: ""))
    }
    return await screen.capture(around: point, excluding: window).mapError { ocr in
      guard let failure else { return ocr }
      return CaptureFailure(reason: "\(failure.reason)+\(ocr.reason)", detail: failure.detail)
    }
  }

  /// Clears the flags set on other apps. Waits, so it is safe to call while quitting.
  public func stop() { accessibility.stop() }
}

/// Accessibility calls block while the other app answers, so they run on their own queue.
/// The queue also matters for this app's own windows: asking about them from the main
/// thread would deadlock.
private final class AccessibilityReader: @unchecked Sendable {
  private let queue = DispatchQueue(label: "yomitom.accessibility", qos: .userInteractive)
  private let activator = AccessibilityActivator()

  init() { queue.async { AXElementNode.limitWaiting(to: 1.5) } }

  func capture(at point: CGPoint) async -> Result<Capture, CaptureFailure> {
    let first = await run(at: point, mayActivate: true)
    guard first.wasActivated else { return first.result }
    // The app was just asked to build its accessibility tree. Give it a moment.
    try? await Task.sleep(for: .milliseconds(500))
    if Task.isCancelled { return first.result }
    return await run(at: point, mayActivate: false).result
      .mapError { CaptureFailure(reason: "activated-\($0.reason)", detail: $0.detail) }
  }

  func stop() { queue.sync { activator.deactivateAll() } }

  private func run(
    at point: CGPoint, mayActivate: Bool
  ) async -> (result: Result<Capture, CaptureFailure>, wasActivated: Bool) {
    // Skip work that went stale while an earlier capture held the queue.
    if Task.isCancelled { return (.failure(CaptureFailure(reason: "cancelled", detail: "")), false) }
    return await withCheckedContinuation { continuation in
      queue.async { [activator] in
        let element = AXElementNode.at(point)
        let result =
          element.map { CaptureResolver.capture(from: $0, at: point) }
          ?? .failure(CaptureFailure(reason: "no-element", detail: ""))
        var wasActivated = false
        if mayActivate, case .failure = result {
          let pid = element?.processID ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
          wasActivated = activator.activateIfNeeded(pid ?? 0)
        }
        continuation.resume(returning: (result, wasActivated))
      }
    }
  }
}
