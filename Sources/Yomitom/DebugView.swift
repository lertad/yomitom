import SwiftUI
import YomitomCore

/// Try lookups on any text, and see what recent hovers did.
struct DebugView: View {
  enum Pane { case lookup, hovers }
  static let sample = """
    彼は野菜を食べさせられたくなかったのに、結局食べさせられた。
    日本語の勉強を続けている。辞書は高くなかったので、二冊買った。
    昨日、友達が来ませんでした。行っていましたか。
    """

  let model: AppModel
  let openSettings: () -> Void
  @State var pane = Pane.lookup
  @State var text = Self.sample
  /// Where to look up on opening. Used by screenshots.
  var initialIndex: Int?

  @State private var result: LookupResult?
  @State private var problem: String?
  @State private var entries = EntryWebView(isPopup: false)

  var body: some View {
    HSplitView {
      VStack(alignment: .leading, spacing: 8) {
        Text("Paste Japanese text, then hover, click or move the cursor with the arrow keys.")
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        HoverTextView(text: $text, highlight: highlight, onHover: lookUp)
          .clipShape(RoundedRectangle(cornerRadius: 8))
          .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
        if !model.library.canLookUp {
          HStack {
            Text(
              model.library.dictionaries.isEmpty
                ? "No dictionaries imported yet." : "No dictionary with definitions is on."
            ).foregroundStyle(.secondary)
            Button("Open Settings…", action: openSettings)
          }
        }
      }
      .padding(16)
      .frame(minWidth: 300, idealWidth: 380)

      VStack(spacing: 0) {
        Picker("View", selection: $pane) {
          Text("Lookup").tag(Pane.lookup)
          Text("Recent Hovers").tag(Pane.hovers)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize().padding(.vertical, 10)
        Divider()
        switch pane {
        case .lookup: lookup
        case .hovers: HoverLog(hover: model.hover)
        }
      }
      .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(minWidth: 760, minHeight: 440)
    .onChange(of: text) { result = nil }
    .onAppear { if let initialIndex { lookUp(initialIndex) } }
  }

  @ViewBuilder private var lookup: some View {
    HStack(spacing: 12) {
      if let result {
        Text("\(result.durationMs, format: .number.precision(.fractionLength(1))) ms")
          .monospacedDigit()
        Text("scan: “\(result.scanText)”").foregroundStyle(.secondary).lineLimit(1)
        Spacer()
        Text("\(result.matches.count) matches").monospacedDigit().foregroundStyle(.secondary)
        Button("Copy as JSON") { copyJSON(result) }.disabled(result.matches.isEmpty)
      } else {
        Text(problem ?? "Ready").foregroundStyle(.secondary)
        Spacer()
      }
    }
    .font(.callout)
    .padding(.horizontal, 14).frame(height: 36)
    Divider()
    ZStack {
      EntryContainer(entries: entries).opacity(result?.matches.isEmpty == false ? 1 : 0)
      if result?.matches.isEmpty != false {
        ContentUnavailableView(
          result == nil ? "Hover over the text" : "No matches", systemImage: "character.book.closed",
          description: Text(
            result == nil
              ? "Definitions, readings, pitch accent, and frequency appear here."
              : "No dictionary entry matched at that position."))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  /// The matched characters, as a range in the text.
  private var highlight: NSRange? {
    guard let result, result.longestMatch > 0 else { return nil }
    let scalars = text.unicodeScalars
    guard
      let start = scalars.index(scalars.startIndex, offsetBy: result.startIndex, limitedBy: scalars.endIndex),
      let end = scalars.index(start, offsetBy: result.longestMatch, limitedBy: scalars.endIndex)
    else { return nil }
    return NSRange(start..<end, in: text)
  }

  private func lookUp(_ index: Int) {
    do {
      let found = try model.library.store.lookup(
        text, at: index, scanLength: model.settings.current.scanLength)
      (result, problem) = (found, nil)
      Task { await entries.show(found.matches) }
    } catch { (result, problem) = (nil, error.localizedDescription) }
  }

  private func copyJSON(_ result: LookupResult) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if let data = try? encoder.encode(result) { copy(String(decoding: data, as: UTF8.self)) }
  }
}

@MainActor private func copy(_ text: String) {
  NSPasteboard.general.clearContents()
  NSPasteboard.general.setString(text, forType: .string)
}

private struct EntryContainer: NSViewRepresentable {
  let entries: EntryWebView
  func makeNSView(context: Context) -> NSView { entries.view }
  func updateNSView(_ view: NSView, context: Context) {}
}

/// How each recent hover was read. The first thing to look at when an app misbehaves.
private struct HoverLog: View {
  let hover: HoverController
  @State private var selection: Set<HoverRecord.ID> = []

  var body: some View {
    if hover.records.isEmpty {
      ContentUnavailableView(
        "No hovers yet", systemImage: "cursorarrow.rays",
        description: Text("Hold the trigger key over text in any app. Kept in memory only."))
    } else {
      Table(hover.records.reversed(), selection: $selection) {
        TableColumn("Time") { Text($0.date, format: .dateTime.hour().minute().second()) }.width(70)
        TableColumn("App", value: \.app).width(min: 60, ideal: 90)
        TableColumn("Result", value: \.outcome).width(min: 90, ideal: 150)
        TableColumn("ms") { Text($0.milliseconds, format: .number.precision(.fractionLength(0))) }
          .width(36)
        TableColumn("Detail", value: \.fullDetail)
      }
      Divider()
      VStack(alignment: .leading, spacing: 8) {
        Text(
          "Kept in memory only. Copy Log leaves out the text you pointed at. To include it, select rows and choose Copy With Text."
        )
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        HStack {
          Button("Clear") { hover.clearRecords() }
          Spacer()
          Button("Copy With Text") {
            copyLog(hover.records.filter { selection.contains($0.id) }, includingText: true)
          }
          .disabled(!hover.records.contains { selection.contains($0.id) })
          .help("Copies the selected rows, including the words in them")
          Button("Copy Log") { copyLog(hover.records, includingText: false) }
        }
      }
      .padding(10)
    }
  }

  private func copyLog(_ records: [HoverRecord], includingText: Bool) {
    copy(records.map { $0.line(includingText: includingText) }.joined(separator: "\n"))
  }
}

/// An editable text view that reports the character under the pointer or caret.
private struct HoverTextView: NSViewRepresentable {
  @Binding var text: String
  let highlight: NSRange?
  /// Called with a Unicode scalar index.
  let onHover: (Int) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSScrollView {
    let view = TrackingTextView.make()
    view.delegate = context.coordinator
    view.onHover = { [coordinator = context.coordinator] in coordinator.hover($0) }
    view.string = text
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.documentView = view
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    context.coordinator.parent = self
    guard let view = scroll.documentView as? TrackingTextView, let layout = view.layoutManager else {
      return
    }
    if view.string != text { view.string = text }
    let all = NSRange(location: 0, length: (view.string as NSString).length)
    layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
    if let highlight, NSMaxRange(highlight) <= all.length {
      layout.addTemporaryAttribute(
        .backgroundColor, value: NSColor.controlAccentColor.withAlphaComponent(0.3),
        forCharacterRange: highlight)
    }
  }

  @MainActor
  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: HoverTextView
    private var pending: Task<Void, Never>?
    init(_ parent: HoverTextView) { self.parent = parent }

    func textDidChange(_ notification: Notification) {
      if let view = notification.object as? NSTextView { parent.text = view.string }
    }

    func textViewDidChangeSelection(_ notification: Notification) {
      guard let view = notification.object as? NSTextView, view.window?.firstResponder === view,
        view.selectedRange().length == 0, view.string == parent.text
      else { return }
      hover(view.selectedRange().location)
    }

    func hover(_ location: Int?) {
      pending?.cancel()
      guard let location else { return }
      pending = Task {
        try? await Task.sleep(for: .milliseconds(100))
        let units = parent.text.utf16
        guard !Task.isCancelled, location < units.count else { return }
        let index = units.index(units.startIndex, offsetBy: location)
        parent.onHover(parent.text.unicodeScalars.distance(from: parent.text.startIndex, to: index))
      }
    }
  }
}

private final class TrackingTextView: NSTextView {
  var onHover: (Int?) -> Void = { _ in }

  static func make() -> TrackingTextView {
    // TextKit 1, for its simple hit testing and temporary highlights.
    let view = TrackingTextView(usingTextLayoutManager: false)
    view.font = .systemFont(ofSize: 18)
    view.isRichText = false
    view.allowsUndo = true
    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isContinuousSpellCheckingEnabled = false
    view.textContainerInset = NSSize(width: 8, height: 10)
    view.isVerticallyResizable = true
    view.autoresizingMask = [.width]
    view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
    let style = NSMutableParagraphStyle()
    style.lineSpacing = 8
    view.defaultParagraphStyle = style
    view.typingAttributes[.paragraphStyle] = style
    view.setAccessibilityLabel("Text to look up")
    return view
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.filter { $0.owner === self && $0.userInfo?["hover"] != nil }.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
        owner: self, userInfo: ["hover": true]))
  }

  override func mouseMoved(with event: NSEvent) {
    super.mouseMoved(with: event)
    onHover(characterIndex(under: convert(event.locationInWindow, from: nil)))
  }

  override func mouseExited(with event: NSEvent) { onHover(nil) }

  private func characterIndex(under point: CGPoint) -> Int? {
    guard let layoutManager, let textContainer, layoutManager.numberOfGlyphs > 0 else { return nil }
    let local = CGPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
    let glyph = layoutManager.glyphIndex(for: local, in: textContainer)
    let bounds = layoutManager.boundingRect(
      forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
    return bounds.contains(local) ? layoutManager.characterIndexForGlyph(at: glyph) : nil
  }
}
