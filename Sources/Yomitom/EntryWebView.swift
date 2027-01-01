import SwiftUI
import WebKit
import YomitomCore

/// Shows dictionary entries. Used by the popup and the Debug window.
///
/// The renderer runs in its own script world and the page allows no scripts, network or
/// navigation, because dictionary files come from anywhere.
@MainActor
final class EntryWebView: NSObject, WKNavigationDelegate {
  let view: WKWebView
  private let html: String
  private var isLoaded = false
  private var waiting: [CheckedContinuation<Void, Never>] = []
  private var lastMatches: [LookupMatch] = []

  init(isPopup: Bool) {
    let configuration = WKWebViewConfiguration()
    // The popup is drawn while hidden, so that it never flashes the previous word.
    configuration.preferences.inactiveSchedulingPolicy = .none
    configuration.websiteDataStore = .nonPersistent()
    configuration.userContentController.addUserScript(
      WKUserScript(
        source: Resources.text("Web/entry.js"), injectionTime: .atDocumentEnd, forMainFrameOnly: true,
        in: .defaultClient))
    html = """
      <!doctype html><html><head><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
      <style>\(Resources.text("Web/entry.css"))</style></head>
      <body class="\(isPopup ? "popup" : "")"><main></main></body></html>
      """
    view = WKWebView(frame: .zero, configuration: configuration)
    super.init()
    // Not public API, but the only way to let the window's vibrancy through.
    view.setValue(false, forKey: "drawsBackground")
    view.navigationDelegate = self
    load()
  }

  var zoom: CGFloat {
    get { view.pageZoom }
    set { if view.pageZoom != newValue { view.pageZoom = newValue } }
  }

  /// Returns once the entries are in the page.
  func show(_ matches: [LookupMatch]) async {
    lastMatches = matches
    await untilLoaded()
    await render(matches)
  }

  private func render(_ matches: [LookupMatch]) async {
    guard let data = try? JSONEncoder().encode(matches) else { return }
    _ = try? await view.callAsyncJavaScript(
      "render(JSON.parse(json))", arguments: ["json": String(decoding: data, as: UTF8.self)],
      contentWorld: .defaultClient)
  }

  private func load() {
    isLoaded = false
    view.loadHTMLString(html, baseURL: nil)
  }

  private func untilLoaded() async {
    if isLoaded { return }
    await withCheckedContinuation { waiting.append($0) }
  }

  private func finishLoading() {
    isLoaded = true
    waiting.forEach { $0.resume() }
    waiting = []
  }

  // MARK: WKNavigationDelegate

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finishLoading() }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    finishLoading()
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction
  ) async -> WKNavigationActionPolicy {
    action.navigationType == .other && action.request.url?.absoluteString == "about:blank"
      ? .allow : .cancel
  }

  /// macOS can stop the page's process to free memory. Without this the popup would stay
  /// blank until the app restarts.
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    load()
    let matches = lastMatches
    Task { await show(matches) }
  }
}

enum Resources {
  /// From the app bundle, or from the source tree when run with `swift run`.
  static func url(_ path: String) -> URL {
    var candidates = [Bundle.main.resourceURL?.appending(path: path)]
    #if DEBUG
      candidates.append(
        URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/\(path)"))
    #endif
    for case let url? in candidates {
      if FileManager.default.isReadableFile(atPath: url.path) { return url }
    }
    fatalError("The app is damaged: \(path) is missing.")
  }

  static func text(_ path: String) -> String {
    guard let text = try? String(contentsOf: url(path), encoding: .utf8) else {
      fatalError("The app is damaged: \(path) is unreadable.")
    }
    return text
  }
}
