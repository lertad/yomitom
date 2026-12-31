import AppKit
import ApplicationServices
import Observation

/// Live state of the two macOS permissions.
@MainActor @Observable
final class Permissions {
  enum Kind { case accessibility, screenRecording }

  private(set) var accessibility = false
  private(set) var screenRecording = false
  /// Asked for during this run. macOS only reports Screen Recording after a relaunch.
  private(set) var askedForScreenRecording = false

  @ObservationIgnored var onChange: () -> Void = {}
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var observer: NSObjectProtocol?
  @ObservationIgnored private let isFixed: Bool

  /// Fixed values, for screenshots and tests.
  init(accessibility: Bool, screenRecording: Bool) {
    isFixed = true
    self.accessibility = accessibility
    self.screenRecording = screenRecording
  }

  init() {
    isFixed = false
    refresh()
    // Undocumented but long-standing: posted when any app's Accessibility access changes.
    // Polling covers the case where it never arrives.
    observer = DistributedNotificationCenter.default().addObserver(
      forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        // The new value is only readable a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.refresh() }
      }
    }
    schedulePoll()
  }

  func refresh() {
    if isFixed { return }
    let now = (AXIsProcessTrusted(), CGPreflightScreenCaptureAccess())
    guard now != (accessibility, screenRecording) else { return }
    (accessibility, screenRecording) = now
    onChange()
  }

  func request(_ kind: Kind) {
    switch kind {
    case .accessibility:
      // The constant's global is not concurrency-safe, so its value is spelled out.
      _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    case .screenRecording:
      askedForScreenRecording = true
      // Shows the system prompt once. Afterwards only System Settings can change it.
      if !CGRequestScreenCaptureAccess() { openSystemSettings(kind) }
    }
    refresh()
  }

  func openSystemSettings(_ kind: Kind) {
    let pane = kind == .accessibility ? "Privacy_Accessibility" : "Privacy_ScreenCapture"
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
      NSWorkspace.shared.open(url)
    }
  }

  /// Every two seconds until Accessibility is granted, then only occasionally.
  private func schedulePoll() {
    timer = Timer.scheduledTimer(withTimeInterval: accessibility ? 30 : 2, repeats: false) {
      [weak self] _ in
      MainActor.assumeIsolated {
        self?.refresh()
        self?.schedulePoll()
      }
    }
    timer?.tolerance = 0.5
  }
}
