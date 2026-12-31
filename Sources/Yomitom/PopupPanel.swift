import AppKit
import YomitomCapture
import YomitomCore

/// The floating popup. It never takes focus from the app being read.
@MainActor
final class PopupPanel: NSPanel, PopupPresenting {
  var settings = Settings() {
    didSet { entries.zoom = settings.popupTextSize.zoom }
  }
  private let entries = EntryWebView(isPopup: true)

  /// Created at launch so the first hover is as fast as the rest.
  init() {
    super.init(
      contentRect: CGRect(x: 0, y: 0, width: 420, height: 300),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    // Above menus, so that menu items can be looked up.
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    isMovable = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    setAccessibilityLabel("Yomitom dictionary")

    let background = NSVisualEffectView()
    background.material = .popover
    background.state = .active
    background.maskImage = Self.roundedMask(radius: 11)
    contentView = background
    entries.view.frame = background.bounds
    entries.view.autoresizingMask = [.width, .height]
    background.addSubview(entries.view)
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  var visibleFrame: CGRect? { isVisible ? Self.flip(frame) : nil }
  var windowID: CGWindowID? { isVisible ? CGWindowID(windowNumber) : nil }

  func present(_ result: LookupResult, word: CGRect) async {
    await entries.show(result.matches)
    if Task.isCancelled { return }
    let size = CGSize(width: settings.popupWidth, height: settings.popupHeight)
    setFrame(
      Self.flip(PopupPlacement.frame(size: size, word: word, workArea: Self.workArea(for: word))),
      display: true)
    invalidateShadow()
    orderFrontRegardless()
  }

  func hide() {
    if isVisible { orderOut(nil) }
  }

  // MARK: Geometry

  private static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

  private static func flip(_ rect: CGRect) -> CGRect {
    PopupPlacement.flip(rect, primaryScreenHeight: primaryHeight)
  }

  private static func workArea(for word: CGRect) -> CGRect {
    let center = CGPoint(x: word.midX, y: word.midY)
    let screen =
      NSScreen.screens.first { flip($0.frame).contains(center) } ?? NSScreen.main
      ?? NSScreen.screens.first
    guard let screen else { return CGRect(x: 0, y: 0, width: 1280, height: 720) }
    return flip(screen.visibleFrame)
  }

  private static func roundedMask(radius: CGFloat) -> NSImage {
    let side = radius * 2 + 1
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
      return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    return image
  }
}
