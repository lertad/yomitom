import AppKit
import Observation
import ServiceManagement
import YomitomCapture
import YomitomCore

/// Everything the windows and the menu show, and the actions they offer.
@MainActor @Observable
final class AppModel {
  let settings: SettingsStore
  let permissions: Permissions
  let library: DictionaryLibrary
  let hover: HoverController
  @ObservationIgnored let previous: PreviousVersion?

  private(set) var isPreviousVersionRunning = false
  private(set) var launchesAtLogin = false
  private(set) var loginItemProblem: String?

  @ObservationIgnored private let popup: PopupPanel
  @ObservationIgnored private let monitor = HoverMonitor()
  @ObservationIgnored private let pipeline = CapturePipeline()
  @ObservationIgnored private var observers: [NSObjectProtocol] = []

  init(
    store: DictionaryStore, settings: SettingsStore, permissions: Permissions,
    previous: PreviousVersion?
  ) {
    self.settings = settings
    self.permissions = permissions
    self.previous = previous
    library = DictionaryLibrary(store: store)
    popup = PopupPanel()
    hover = HoverController(
      popup: popup,
      captureText: { [pipeline] in await pipeline.capture(at: $0, mode: $1, excluding: $2) },
      lookUp: { try await store.lookup($0, scanLength: $1) })
  }

  func start() {
    monitor.trigger.onEvent = { [hover] in hover.handle($0) }
    settings.onChange = { [weak self] _ in self?.apply() }
    permissions.onChange = { [weak self] in self?.apply() }
    let center = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
    ] {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.refreshPreviousVersion() }
        })
    }
    refreshPreviousVersion()
    refreshLoginItem()
    apply()
  }

  func stop() {
    monitor.stop()
    hover.dismiss()
    pipeline.stop()
  }

  var isListening: Bool { settings.current.isEnabled && permissions.accessibility }

  private func apply() {
    let current = settings.current
    NSApp.appearance = current.theme.appearance
    popup.settings = current
    hover.settings = current
    monitor.trigger.key = current.triggerKey
    if isListening {
      monitor.start()
    } else if monitor.isRunning {
      monitor.stop()
      hover.dismiss()
      // Other apps go back to how they were. Off the main thread, as it asks each of them.
      Task.detached { [pipeline] in pipeline.stop() }
    }
  }

  // MARK: Previous version

  private var previousApps: [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: PreviousVersion.bundleIdentifier)
  }

  private func refreshPreviousVersion() { isPreviousVersionRunning = !previousApps.isEmpty }

  func quitPreviousVersion() { previousApps.forEach { $0.terminate() } }

  var canCopyPrevious: Bool { previous != nil && library.dictionaries.isEmpty }

  /// Brings over dictionaries, then settings.
  func copyPrevious() async {
    guard let previous, await library.copy(from: previous) else { return }
    var copied = Settings(values: previous.settings())
    copied.theme = settings.current.theme
    // The setup window is still open, and the permissions are new.
    copied.onboardingCompleted = settings.current.onboardingCompleted
    settings.current = copied
    library.notice = .init(text: "Copied your dictionaries and settings.")
  }

  // MARK: Launch at login

  func refreshLoginItem() {
    launchesAtLogin = SMAppService.mainApp.status == .enabled
    loginItemProblem =
      SMAppService.mainApp.status == .requiresApproval
      ? "Allow Yomitom in System Settings → General → Login Items." : nil
  }

  func setLaunchesAtLogin(_ isOn: Bool) {
    var problem: String?
    do {
      if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    } catch { problem = error.localizedDescription }
    refreshLoginItem()
    if let problem, loginItemProblem == nil { loginItemProblem = problem }
  }

  // MARK: Relaunch

  /// Screen Recording access only takes effect in a new process.
  func relaunch() {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/sh")
    process.arguments = [
      "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; open \"$2\"", "sh",
      String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath,
    ]
    guard (try? process.run()) != nil else { return }
    NSApp.terminate(nil)
  }
}
