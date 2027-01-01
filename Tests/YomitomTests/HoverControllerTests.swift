import CoreGraphics
import Foundation
import Testing
import YomitomCapture
import YomitomCore

@testable import Yomitom

@MainActor
struct HoverControllerTests {
  private final class FakePopup: PopupPresenting {
    var visibleFrame: CGRect?
    var windowID: CGWindowID? { visibleFrame == nil ? nil : 1 }
    var presented: [CGRect] = []
    func present(_ result: LookupResult, word: CGRect) async {
      presented.append(word)
      visibleFrame = CGRect(x: word.minX, y: word.maxY + 8, width: 420, height: 300)
    }
    func hide() { visibleFrame = nil }
  }

  /// A capture that waits until the test lets it finish.
  private actor Gate {
    private var isOpen: Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var arrivals = 0
    init(isOpen: Bool) { self.isOpen = isOpen }
    func pass() async {
      arrivals += 1
      if !isOpen { await withCheckedContinuation { waiting.append($0) } }
    }
    func open() {
      isOpen = true
      waiting.forEach { $0.resume() }
      waiting = []
    }
  }

  private let popup = FakePopup()
  private let store: DictionaryStore
  private let folder = URL.temporaryDirectory.appending(path: "yomitom-hover-\(UUID().uuidString)")
  private let point = CGPoint(x: 110, y: 110)

  init() throws {
    let source = folder.appending(path: "zip")
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try Data(#"{"title": "T", "format": 3}"#.utf8).write(to: source.appending(path: "index.json"))
    try Data(#"[["日本語","にほんご","n","",0,["Japanese"],1,""],["勉強","べんきょう","n","",0,["study"],2,""]]"#.utf8)
      .write(to: source.appending(path: "term_bank_1.json"))
    let zip = Process()
    zip.executableURL = URL(filePath: "/usr/bin/zip")
    zip.arguments = ["-qr", folder.appending(path: "t.zip").path, "."]
    zip.currentDirectoryURL = source
    try zip.run()
    zip.waitUntilExit()
    store = try DictionaryStore(url: folder.appending(path: "dictionaries.db"))
    _ = try store.importDictionary(from: folder.appending(path: "t.zip"))
  }

  /// 20 pt characters starting at x = 100: 日本語の勉強.
  private func controller(_ gate: Gate = Gate(isOpen: true)) -> HoverController {
    HoverController(
      popup: popup,
      captureText: { point, _, _ in
        await gate.pass()
        let index = Int((point.x - 100) / 20)
        guard (0..<6).contains(index), (90..<130).contains(point.y) else {
          return .failure(CaptureFailure(reason: "no-text", detail: ""))
        }
        return .success(
          Capture(
            text: "日本語の勉強", cursorIndex: index,
            characterBounds: CGRect(x: 100 + index * 20, y: 100, width: 20, height: 20),
            strategy: .range, detail: "role=AXStaticText"))
      },
      lookUp: { [store] in try await store.lookup($0, scanLength: $1) })
  }

  @Test func showsTheWordUnderThePointer() async {
    let controller = controller()
    controller.handle(.dwelled(point))
    await controller.finishCurrentHover()
    #expect(popup.presented == [CGRect(x: 100, y: 100, width: 60, height: 20)])
    #expect(controller.records.last?.outcome == "range: 日本語")
  }

  /// The log goes into public bug reports, so what was on screen has to be asked for.
  @Test func theLogLeavesOutTheTextUnlessAskedForIt() async throws {
    let controller = controller()
    for place in [point, CGPoint(x: 165, y: 110)] {  // A word, and の, which has no entry.
      controller.handle(.dwelled(place))
      await controller.finishCurrentHover()
    }
    #expect(controller.records.count == 2)
    for record in controller.records {
      let line = record.line(includingText: false)
      #expect(line.contains("range") && line.contains("role=AXStaticText"))
      #expect(!"日本語の勉強".contains { line.contains($0) })
    }
    #expect(controller.records[0].line(includingText: true).contains("range: 日本語"))
    #expect(controller.records[1].line(includingText: true).contains("text=の勉強"))
    controller.clearRecords()
    #expect(controller.records.isEmpty)
  }

  /// A capture that finishes late must not leave the popup on screen.
  @Test(arguments: [HoverTrigger.Event.ended, .escape])
  func nothingAppearsAfterReleaseDuringASlowCapture(event: HoverTrigger.Event) async {
    let gate = Gate(isOpen: false)
    let controller = controller(gate)
    controller.handle(.dwelled(point))
    while await gate.arrivals == 0 { await Task.yield() }
    controller.handle(event)
    await gate.open()
    try? await Task.sleep(for: .milliseconds(50))
    #expect(popup.presented.isEmpty)
    #expect(popup.visibleFrame == nil)
  }

  @Test func aNewHoverReplacesASlowOne() async {
    let gate = Gate(isOpen: false)
    let controller = controller(gate)
    controller.handle(.dwelled(point))
    while await gate.arrivals == 0 { await Task.yield() }
    controller.handle(.dwelled(CGPoint(x: 185, y: 110)))
    while await gate.arrivals < 2 { await Task.yield() }
    await gate.open()
    await controller.finishCurrentHover()
    #expect(popup.presented == [CGRect(x: 180, y: 100, width: 40, height: 20)])
  }

  @Test func releasingAndEscapeHideThePopup() async {
    let controller = controller()
    for event in [HoverTrigger.Event.ended, .escape] {
      controller.handle(.dwelled(point))
      await controller.finishCurrentHover()
      #expect(popup.visibleFrame != nil)
      controller.handle(event)
      #expect(popup.visibleFrame == nil)
    }
  }

  @Test func thePopupStaysWhileThePointerIsOnTheWordOrThePopup() async {
    let controller = controller()
    controller.handle(.dwelled(point))
    await controller.finishCurrentHover()
    for inside in [CGPoint(x: 158, y: 105), CGPoint(x: 130, y: 124), CGPoint(x: 400, y: 300)] {
      controller.handle(.moved(inside))
      #expect(popup.visibleFrame != nil)
    }
    controller.handle(.moved(CGPoint(x: 800, y: 110)))
    #expect(popup.visibleFrame == nil)
  }

  @Test func pausingOverThePopupDoesNotLookUpItsText() async {
    let gate = Gate(isOpen: true)
    let controller = controller(gate)
    controller.handle(.dwelled(point))
    await controller.finishCurrentHover()
    controller.handle(.dwelled(CGPoint(x: 200, y: 200)))
    await controller.finishCurrentHover()
    #expect(await gate.arrivals == 1)
    #expect(popup.visibleFrame != nil)
  }

  @Test func theSameWordIsNotDrawnTwice() async {
    let controller = controller()
    controller.handle(.dwelled(point))
    await controller.finishCurrentHover()
    controller.handle(.dwelled(CGPoint(x: 104, y: 112)))
    await controller.finishCurrentHover()
    #expect(popup.presented.count == 1)
  }

  @Test func hidesWhenThereIsNoTextOrNoMatch() async {
    let controller = controller()
    for miss in [CGPoint(x: 165, y: 95), CGPoint(x: 900, y: 900)] {
      controller.handle(.dwelled(point))
      await controller.finishCurrentHover()
      controller.handle(.dwelled(miss))
      await controller.finishCurrentHover()
      #expect(popup.visibleFrame == nil)
    }
    #expect(controller.records.map(\.outcome).contains("range, no match"))
    #expect(controller.records.last?.outcome == "no-text")
  }
}
