import AppKit
import SwiftUI
import YomitomCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
  private var model: AppModel?
  private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private var windows: [WindowKind: NSWindow] = [:]
  private var terminationSignal: DispatchSourceSignal?

  private enum WindowKind: String { case settings, setup, debug }

  // MARK: Life cycle

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard !quitIfAlreadyRunning() else { return }
    let store: DictionaryStore
    do {
      store = try DictionaryStore(
        url: .applicationSupportDirectory.appending(path: "Yomitom/dictionaries.db"))
    } catch { return failToOpen(error) }

    let model = AppModel(
      store: store, settings: SettingsStore(), permissions: Permissions(), previous: PreviousVersion())
    self.model = model
    NSApp.mainMenu = mainMenu()
    model.start()
    configureStatusItem()

    // Logging out or `kill` must also restore the apps whose Accessibility was turned on.
    signal(SIGTERM, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    source.setEventHandler { NSApp.terminate(nil) }
    source.resume()
    terminationSignal = source

    if !model.settings.current.onboardingCompleted { openSetup() }
  }

  func applicationWillTerminate(_ notification: Notification) { model?.stop() }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard model?.library.isBusy == true else { return .terminateNow }
    let alert = NSAlert()
    alert.messageText = "Quit while dictionaries are being changed?"
    alert.informativeText = "An unfinished import is discarded. Your other dictionaries are not affected."
    alert.addButton(withTitle: "Keep Working")
    alert.addButton(withTitle: "Quit")
    NSApp.activate()
    return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
  }

  /// Opening the app while it runs is the only sign of life it can give without a Dock icon.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if model?.settings.current.onboardingCompleted == false { openSetup() } else { openDebug() }
    return false
  }

  private func quitIfAlreadyRunning() -> Bool {
    guard let id = Bundle.main.bundleIdentifier else { return false }
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
      .filter { $0 != .current && !$0.isTerminated }
    guard !others.isEmpty else { return false }
    NSApp.terminate(nil)
    return true
  }

  private func failToOpen(_ error: Error) {
    let alert = NSAlert()
    alert.alertStyle = .critical
    alert.messageText = "Yomitom can’t open its dictionaries"
    alert.informativeText = error.localizedDescription
    alert.addButton(withTitle: "Quit")
    alert.addButton(withTitle: "Show in Finder")
    NSApp.activate()
    if alert.runModal() == .alertSecondButtonReturn {
      NSWorkspace.shared.open(.applicationSupportDirectory.appending(path: "Yomitom"))
    }
    NSApp.terminate(nil)
  }

  // MARK: Status item

  private func configureStatusItem() {
    let menu = NSMenu()
    menu.delegate = self
    menu.autoenablesItems = false
    statusItem.menu = menu
    updateStatusIcon()
  }

  /// Keeps the icon in step with the model.
  private func updateStatusIcon() {
    guard let model, let button = statusItem.button else { return }
    let refresh: @Sendable () -> Void = { [weak self] in
      Task { @MainActor in self?.updateStatusIcon() }
    }
    withObservationTracking {
      let needsAccess = !model.permissions.accessibility
      button.image = NSImage(
        systemSymbolName: "character.book.closed", accessibilityDescription: "Yomitom")
      button.appearsDisabled = !model.isListening
      button.imagePosition = .imageLeading
      button.title = needsAccess ? "!" : ""
      button.toolTip =
        needsAccess
        ? "Yomitom needs Accessibility access"
        : model.isListening ? "Yomitom is on" : "Yomitom is off"
    } onChange: {
      refresh()
    }
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    guard let model else { return }
    model.permissions.refresh()
    let settings = model.settings.current
    menu.removeAllItems()
    func add(_ title: String, _ action: Selector?, key: String = "") {
      let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
      item.target = action == #selector(NSApplication.terminate) ? NSApp : self
      item.isEnabled = action != nil
    }
    add(settings.isEnabled ? "Yomitom is on" : "Yomitom is off", nil)
    if !model.permissions.accessibility { add("⚠️ Accessibility access needed…", #selector(openSetup)) }
    if model.library.dictionaries.isEmpty { add("⚠️ No dictionaries yet…", #selector(openSetup)) }
    if model.isPreviousVersionRunning {
      add("⚠️ Glaze version is also running…", #selector(openSetup))
    }
    menu.addItem(.separator())
    add(settings.isEnabled ? "Disable" : "Enable", #selector(toggle))
    menu.addItem(.separator())
    add("Debug Window…", #selector(openDebug))
    add("Settings…", #selector(openSettings), key: ",")
    add("Permissions…", #selector(openSetup))
    menu.addItem(.separator())
    add("About Yomitom", #selector(openAbout))
    add("Quit Yomitom", #selector(NSApplication.terminate), key: "q")
  }

  @objc private func toggle() { model?.settings.current.isEnabled.toggle() }

  // MARK: Windows

  @objc private func openAbout() {
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(nil)
  }

  @objc private func openSettings() {
    guard let model else { return }
    show(.settings, title: "Yomitom Settings") {
      SettingsView(model: model, openSetup: { [weak self] in self?.openSetup() })
    }
  }

  @objc private func openSetup() {
    guard let model else { return }
    show(.setup, title: "Yomitom Setup") {
      SetupView(
        model: model, openSettings: { [weak self] in self?.openSettings() },
        openDebug: { [weak self] in self?.openDebug() },
        done: { [weak self] in
          model.settings.current.onboardingCompleted = true
          self?.windows[.setup]?.close()
        })
    }
  }

  @objc private func openDebug() {
    guard let model else { return }
    show(.debug, title: "Yomitom Debug") {
      DebugView(model: model, openSettings: { [weak self] in self?.openSettings() })
    }
  }

  private func show(_ kind: WindowKind, title: String, @ViewBuilder content: () -> some View) {
    let window =
      windows[kind]
      ?? {
        let window = AppWindow(contentViewController: NSHostingController(rootView: content()))
        window.title = title
        window.isReleasedWhenClosed = false
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        if kind == .setup { window.styleMask.remove(.resizable) }
        if kind == .debug { window.setContentSize(NSSize(width: 900, height: 560)) }
        window.center()
        window.setFrameAutosaveName("Yomitom.\(kind.rawValue)")
        windows[kind] = window
        return window
      }()
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  // MARK: Main menu

  /// Never drawn, as the app has no menu bar of its own, but it is what makes ⌘C, ⌘W and
  /// the rest work in the windows.
  private func mainMenu() -> NSMenu {
    let main = NSMenu()
    func menu(_ title: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags)]) {
      let submenu = NSMenu(title: title)
      for (title, action, key, modifiers) in items {
        submenu.addItem(withTitle: title, action: action, keyEquivalent: key)
          .keyEquivalentModifierMask = modifiers
      }
      main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = submenu
    }
    menu(
      "Yomitom",
      [
        ("Settings…", #selector(openSettings), ",", .command),
        ("Quit Yomitom", #selector(NSApplication.terminate), "q", .command),
      ])
    menu(
      "Edit",
      [
        ("Undo", Selector(("undo:")), "z", .command), ("Redo", Selector(("redo:")), "z", [.command, .shift]),
        ("Cut", #selector(NSText.cut), "x", .command), ("Copy", #selector(NSText.copy(_:)), "c", .command),
        ("Paste", #selector(NSText.paste), "v", .command),
        ("Select All", #selector(NSText.selectAll), "a", .command),
      ])
    menu(
      "Window",
      [
        ("Close", #selector(NSWindow.performClose), "w", .command),
        ("Minimize", #selector(NSWindow.performMiniaturize), "m", .command),
      ])
    return main
  }

  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { true }
}

/// Closes with Escape, like the Glaze version's windows.
private final class AppWindow: NSWindow {
  override func cancelOperation(_ sender: Any?) { performClose(sender) }
}
