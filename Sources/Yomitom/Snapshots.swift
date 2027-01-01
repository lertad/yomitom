#if DEBUG
  import AppKit
  import SwiftUI
  import WebKit
  import YomitomCapture
  import YomitomCore

  /// Renders the interface to PNG files from windows that are never put on screen.
  /// Usage: Yomitom --snapshots <output folder> <database>
  @MainActor
  enum Snapshots {
    static func run(arguments: [String]) -> Never {
      guard arguments.count == 2 else { fatalError("Expected an output folder and a database") }
      Task {
        do {
          try await render(to: URL(filePath: arguments[0]), database: URL(filePath: arguments[1]))
          exit(0)
        } catch {
          print("Snapshots failed: \(error)")
          exit(1)
        }
      }
      NSApp.run()
      exit(0)
    }

    private static func render(to folder: URL, database: URL) async throws {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let store = try DictionaryStore(url: database)
      let empty = try DictionaryStore(
        url: .temporaryDirectory.appending(path: "yomitom-empty-\(UUID().uuidString)/dictionaries.db"))
      defer { try? FileManager.default.removeItem(at: empty.url.deletingLastPathComponent()) }

      func model(_ store: DictionaryStore, granted: Bool) -> AppModel {
        let defaults = UserDefaults(suiteName: "me.lertad.yomitom.snapshots")!
        defaults.removePersistentDomain(forName: "me.lertad.yomitom.snapshots")
        return AppModel(
          store: store, settings: SettingsStore(defaults: defaults),
          permissions: Permissions(accessibility: granted, screenRecording: granted))
      }
      let ready = model(store, granted: true)
      let fresh = model(empty, granted: false)
      let importing = model(store, granted: true)
      importing.library.activity = .importing(
        ImportProgress(
          title: "Jitendex.org [2025-06-01]", phase: .terms, banksDone: 61, banksTotal: 210,
          termCount: 121_480, metaCount: 0))

      let downloading = model(store, granted: true)
      downloading.library.activity = .downloading("Jitendex", 0.42)

      for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        NSApp.appearance = NSAppearance(named: appearance)
        func save(_ view: some View, _ title: String, size: CGSize) async throws {
          try await write(view, to: folder.appending(path: "\(title)-\(name).png"), size: size)
        }
        try await save(
          SettingsView(model: ready, openSetup: {}), "settings", size: CGSize(width: 580, height: 980))
        try await save(
          SettingsView(model: importing, openSetup: {}), "settings-importing",
          size: CGSize(width: 580, height: 1040))
        try await save(
          SetupView(model: fresh, openSettings: {}, openDebug: {}, done: {}), "setup",
          size: CGSize(width: 560, height: 580))
        try await save(
          SetupView(model: ready, openSettings: {}, openDebug: {}, done: {}), "setup-done",
          size: CGSize(width: 560, height: 580))
        try await save(
          RecommendedDictionariesView(library: fresh.library, done: {}), "recommended",
          size: CGSize(width: 540, height: 640))
        try await save(
          RecommendedDictionariesView(library: downloading.library, done: {}), "recommended-busy",
          size: CGSize(width: 540, height: 640))
        if let dictionary = ready.library.dictionaries.first {
          try await save(
            DictionaryCreditsView(dictionary: dictionary, done: {}), "dictionary-credits",
            size: CGSize(width: 500, height: 420))
        }
        try await save(
          DebugView(model: ready, openSettings: {}, initialIndex: 5), "debug",
          size: CGSize(width: 900, height: 560))
        ready.hover.records = [
          HoverRecord(
            point: CGPoint(x: 412, y: 300), app: "Finder", method: "range",
            detail: "role=AXStaticText web=false chars=12 frame=380,290 160x20 index=3", milliseconds: 9,
            word: "書類", text: "書類を開く"),
          HoverRecord(
            point: CGPoint(x: 90, y: 41), app: "Safari", method: "no-text-element+ocr-no-char",
            detail: "role=AXToolbar web=false chars=0 frame=0,30 1440x52", milliseconds: 142),
        ]
        try await save(
          DebugView(model: ready, openSettings: {}, pane: .hovers), "debug-hovers",
          size: CGSize(width: 900, height: 560))
        for (title, text) in [
          ("popup-verb", "食べさせられたくなかった"), ("popup-noun", "日本語の勉強"), ("popup-long", "掛ける"),
        ] {
          try await popup(
            store.lookup(text, at: 0).matches, to: folder.appending(path: "\(title)-\(name).png"))
        }
      }
      print("Wrote snapshots to \(folder.path)")
    }

    private static func write(_ view: some View, to url: URL, size: CGSize) async throws {
      let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
      let window = NSWindow(
        contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered,
        defer: false)
      window.contentView = host
      host.frame = CGRect(origin: .zero, size: size)
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(700))
      let bitmap = try bitmap(for: host)
      // Web content is drawn by another process and has to be added separately.
      if let web = host.firstDescendant(of: WKWebView.self), !web.isHidden {
        let image = try await web.takeSnapshot(configuration: nil)
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let frame = web.convert(web.bounds, to: host)
        image.draw(
          in: host.isFlipped
            ? CGRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height)
            : frame)
        NSGraphicsContext.current = nil
      }
      try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// Vibrancy can't be drawn off screen, so a plain colour stands in for it.
    private static func popup(_ matches: [LookupMatch], to url: URL) async throws {
      let entries = EntryWebView(isPopup: true)
      entries.view.frame = CGRect(x: 0, y: 0, width: 420, height: 300)
      let window = NSWindow(
        contentRect: entries.view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = entries.view
      await entries.show(matches)
      let image = try await entries.view.takeSnapshot(configuration: nil)
      let bitmap = try bitmap(for: entries.view)
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
      NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
        NSColor.windowBackgroundColor.setFill()
        entries.view.bounds.fill()
      }
      image.draw(in: entries.view.bounds)
      NSGraphicsContext.current = nil
      try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func bitmap(for view: NSView) throws -> NSBitmapImageRep {
      let scale = 2
      let size = view.bounds.size
      guard
        let bitmap = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
      else { throw CocoaError(.fileWriteUnknown) }
      bitmap.size = size
      view.cacheDisplay(in: view.bounds, to: bitmap)
      return bitmap
    }
  }

  extension NSView {
    fileprivate func firstDescendant<T: NSView>(of type: T.Type) -> T? {
      for view in subviews {
        if let match = view as? T ?? view.firstDescendant(of: type) { return match }
      }
      return nil
    }
  }
#endif
