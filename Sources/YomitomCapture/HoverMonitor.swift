import AppKit

public enum TriggerKey: String, CaseIterable, Sendable {
  case option, control, shift, command

  public var flag: CGEventFlags {
    switch self {
    case .option: .maskAlternate
    case .control: .maskControl
    case .shift: .maskShift
    case .command: .maskCommand
    }
  }
}

/// Decides when a hover happens. Pure logic, fed by `HoverMonitor`, so it can be tested
/// without real input.
@MainActor
public final class HoverTrigger {
  public enum Event: Equatable, Sendable {
    case began, ended
    case moved(CGPoint)
    case dwelled(CGPoint)
    case escape
  }

  public var key: TriggerKey = .option { didSet { if key != oldValue { release() } } }
  public var onEvent: (Event) -> Void = { _ in }
  public private(set) var isHeld = false

  /// Real modifiers only. Caps Lock and fn are also reported as flags, and comparing
  /// against them made the trigger look dead whenever Caps Lock was on.
  private static let modifiers: CGEventFlags = [
    .maskAlternate, .maskControl, .maskShift, .maskCommand,
  ]
  static let dwell: TimeInterval = 0.1
  /// Shift is also used to type capitals, so it has to be held a little longer.
  static let firstShiftDwell: TimeInterval = 0.35
  static let movementThreshold: CGFloat = 6

  /// Set when another key is pressed: this is a shortcut or typing, not a hover.
  private var isSuppressed = false
  private var position = CGPoint.zero
  private var lastLookup: CGPoint?
  private var timer: Timer?

  public init() {}

  func flagsChanged(_ flags: CGEventFlags, at point: CGPoint) {
    let held = flags.intersection(Self.modifiers) == key.flag
    if !flags.contains(key.flag) { isSuppressed = false }
    guard held != isHeld else { return }
    guard held else { return release() }
    if isSuppressed { return }
    isHeld = true
    position = point
    lastLookup = nil
    onEvent(.began)
    schedule(after: key == .shift ? Self.firstShiftDwell : Self.dwell)
  }

  func mouseMoved(to point: CGPoint, flags: CGEventFlags) {
    // Key-up can be missed (sleep, secure input). Every mouse event carries the truth.
    if isHeld, flags.intersection(Self.modifiers) != key.flag { return release() }
    guard isHeld else { return }
    position = point
    onEvent(.moved(point))
    if let lastLookup, hypot(point.x - lastLookup.x, point.y - lastLookup.y) < Self.movementThreshold {
      return
    }
    let isFirstShiftWait = key == .shift && lastLookup == nil
    schedule(after: isFirstShiftWait ? Self.firstShiftDwell : Self.dwell)
  }

  func keyPressed(_ code: Int64) {
    if code == 53 {
      // Also drops a lookup that is still waiting, until the pointer really moves on.
      timer?.invalidate()
      timer = nil
      lastLookup = position
      return onEvent(.escape)
    }
    isSuppressed = true
    release()
  }

  public func release() {
    timer?.invalidate()
    timer = nil
    guard isHeld else { return }
    isHeld = false
    onEvent(.ended)
  }

  private func schedule(after delay: TimeInterval) {
    timer?.invalidate()
    let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.fire() }
    }
    // Common modes, so it still fires while a menu is open.
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private func fire() {
    timer = nil
    guard isHeld else { return }
    lastLookup = position
    onEvent(.dwelled(position))
  }
}

/// Feeds global input to a `HoverTrigger`.
///
/// Uses session event taps because `NSEvent` global monitors go silent while a menu is
/// open. Only modifier changes are watched all the time. Mouse and key events are only
/// received while the trigger is held, which saves power and means ordinary typing is
/// never seen.
@MainActor
public final class HoverMonitor {
  public enum Source: String {
    case eventTap = "event tap"
    case globalMonitors = "global monitors"
  }

  public let trigger = HoverTrigger()
  public private(set) var source: Source?
  public var isRunning: Bool { source != nil }

  private var modifierTap: Tap?
  private var pointerTap: Tap?
  private var monitors: [Any] = []
  /// Stand in for `pointerTap`, so they also exist only while the trigger is held.
  private var pointerMonitors: [Any] = []

  public init() {}

  public func start() {
    guard !isRunning else { return }
    let context = Unmanaged.passUnretained(self).toOpaque()
    if let modifiers = Tap([.flagsChanged], context),
      let pointer = Tap([.mouseMoved, .leftMouseDragged, .rightMouseDragged, .keyDown], context)
    {
      pointer.isEnabled = false
      (modifierTap, pointerTap) = (modifiers, pointer)
      source = .eventTap
    } else {
      startGlobalMonitors()
    }
  }

  public func stop() {
    guard isRunning else { return }
    trigger.release()
    modifierTap?.invalidate()
    pointerTap?.invalidate()
    (modifierTap, pointerTap) = (nil, nil)
    (monitors + pointerMonitors).forEach(NSEvent.removeMonitor)
    (monitors, pointerMonitors) = ([], [])
    source = nil
  }

  public static var pointerLocation: CGPoint { CGEvent(source: nil)?.location ?? .zero }

  var isFollowingInput: Bool { pointerTap?.isEnabled ?? !pointerMonitors.isEmpty }

  func receive(_ type: CGEventType, _ event: CGEvent) {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      // macOS switches off taps it considers slow. Re-read the keys in case one changed.
      modifierTap?.isEnabled = true
      trigger.flagsChanged(
        CGEventSource.flagsState(.combinedSessionState), at: Self.pointerLocation)
    case .flagsChanged: trigger.flagsChanged(event.flags, at: event.location)
    case .keyDown: trigger.keyPressed(event.getIntegerValueField(.keyboardEventKeycode))
    default: trigger.mouseMoved(to: event.location, flags: event.flags)
    }
    if isFollowingInput != trigger.isHeld { followInput(trigger.isHeld) }
  }

  private func followInput(_ isOn: Bool) {
    if let pointerTap {
      pointerTap.isEnabled = isOn
    } else if isOn {
      pointerMonitors = [
        watch([.mouseMoved, .leftMouseDragged, .rightMouseDragged], as: .mouseMoved),
        watch(.keyDown, as: .keyDown),
      ].compactMap { $0 }
    } else {
      pointerMonitors.forEach(NSEvent.removeMonitor)
      pointerMonitors = []
    }
  }

  func startGlobalMonitors() {
    monitors = [watch(.flagsChanged, as: .flagsChanged)].compactMap { $0 }
    source = .globalMonitors
  }

  private func watch(_ mask: NSEvent.EventTypeMask, as type: CGEventType) -> Any? {
    NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
      MainActor.assumeIsolated { if let event = event.cgEvent { self?.receive(type, event) } }
    }
  }
}

/// A listen-only event tap on the main run loop.
@MainActor
private final class Tap {
  private let port: CFMachPort
  private let source: CFRunLoopSource

  init?(_ types: [CGEventType], _ context: UnsafeMutableRawPointer) {
    let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
    let port = CGEvent.tapCreate(
      tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
      eventsOfInterest: mask,
      callback: { _, type, event, context in
        if let context {
          // Delivered on the main run loop, where the source was added.
          nonisolated(unsafe) let (event, context) = (event, context)
          MainActor.assumeIsolated {
            Unmanaged<HoverMonitor>.fromOpaque(context).takeUnretainedValue().receive(type, event)
          }
        }
        return Unmanaged.passUnretained(event)
      }, userInfo: context)
    guard let port, let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return nil }
    self.port = port
    self.source = source
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
  }

  var isEnabled: Bool {
    get { CGEvent.tapIsEnabled(tap: port) }
    set { CGEvent.tapEnable(tap: port, enable: newValue) }
  }

  func invalidate() {
    isEnabled = false
    CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
    CFMachPortInvalidate(port)
  }
}
