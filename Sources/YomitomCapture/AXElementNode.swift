import AppKit
import ApplicationServices

struct AXElementNode: ElementNode {
  let element: AXUIElement

  static func at(_ point: CGPoint) -> AXElementNode? {
    var element: AXUIElement?
    let status = AXUIElementCopyElementAtPosition(
      AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &element)
    guard status == .success, let element else { return nil }
    return AXElementNode(element: element)
  }

  /// A hung app must not block capture for the default six seconds.
  static func limitWaiting(to seconds: Float) {
    AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
  }

  var processID: pid_t? {
    var pid: pid_t = 0
    return AXUIElementGetPid(element, &pid) == .success && pid > 0 ? pid : nil
  }

  var role: String { copy(kAXRoleAttribute) as? String ?? "" }
  var value: String? { copy(kAXValueAttribute) as? String }
  var title: String? { copy(kAXTitleAttribute) as? String }
  var reportedCharacterCount: Int? { copy(kAXNumberOfCharactersAttribute) as? Int }
  var children: [AXElementNode] {
    (copy(kAXChildrenAttribute) as? [AXUIElement] ?? []).map(AXElementNode.init)
  }

  var parent: AXElementNode? {
    guard let value = copy(kAXParentAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
      return nil
    }
    return AXElementNode(element: value as! AXUIElement)
  }

  var frame: CGRect? {
    if let rect: CGRect = unwrap(copy("AXFrame"), .cgRect, .zero) { return rect }
    guard let origin: CGPoint = unwrap(copy(kAXPositionAttribute), .cgPoint, .zero),
      let size: CGSize = unwrap(copy(kAXSizeAttribute), .cgSize, .zero)
    else { return nil }
    return CGRect(origin: origin, size: size)
  }

  var isWebContent: Bool {
    var names: CFArray?
    guard AXUIElementCopyAttributeNames(element, &names) == .success else { return false }
    return (names as? [String])?.contains("AXDOMIdentifier") ?? false
  }

  func reportedIndex(at point: CGPoint) -> Int? {
    var point = point
    let answer = copy(
      kAXRangeForPositionParameterizedAttribute, parameter: AXValueCreate(.cgPoint, &point))
    guard let range: CFRange = unwrap(answer, .cfRange, CFRange()) else { return nil }
    return range.location >= 0 ? range.location : nil
  }

  func string(location: Int, length: Int) -> String? {
    guard location >= 0, length > 0 else { return nil }
    var range = CFRange(location: location, length: length)
    return copy(kAXStringForRangeParameterizedAttribute, parameter: AXValueCreate(.cfRange, &range))
      as? String
  }

  func reportedBounds(location: Int, length: Int) -> CGRect? {
    guard location >= 0, length > 0 else { return nil }
    var range = CFRange(location: location, length: length)
    return unwrap(
      copy(kAXBoundsForRangeParameterizedAttribute, parameter: AXValueCreate(.cfRange, &range)),
      .cgRect, .zero)
  }

  private func copy(_ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return status == .success ? value : nil
  }

  private func copy(_ attribute: String, parameter: AXValue?) -> CFTypeRef? {
    guard let parameter else { return nil }
    var value: CFTypeRef?
    let status = AXUIElementCopyParameterizedAttributeValue(
      element, attribute as CFString, parameter, &value)
    return status == .success ? value : nil
  }

  private func unwrap<T: BitwiseCopyable>(_ value: CFTypeRef?, _ type: AXValueType, _ initial: T) -> T? {
    guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    var result = initial
    return AXValueGetValue(value as! AXValue, type, &result) ? result : nil
  }
}

/// Chromium and Electron keep their accessibility tree off until something asks.
///
/// Unchecked because it is only ever used on the accessibility queue.
final class AccessibilityActivator: @unchecked Sendable {
  private struct Activation {
    var lastAttempt: Date
    var flags: Set<String>
  }

  private var activations: [pid_t: Activation] = [:]
  /// Chromium can switch the tree off again, so this has to be repeatable.
  private let cooldown: TimeInterval = 30

  /// Returns true when the app was just asked, so the caller should wait and retry.
  func activateIfNeeded(_ pid: pid_t, now: Date = .now) -> Bool {
    guard pid > 0, pid != getpid() else { return false }
    if let previous = activations[pid], now.timeIntervalSince(previous.lastAttempt) < cooldown {
      return false
    }
    var flags = activations[pid]?.flags ?? []
    // AXEnhancedUserInterface makes Chromium animate window resizes and slows heavy
    // pages, so it is only used when the polite flag is refused.
    if !set("AXManualAccessibility", true, pid, recordingIn: &flags) {
      _ = set("AXEnhancedUserInterface", true, pid, recordingIn: &flags)
    }
    activations[pid] = Activation(lastAttempt: now, flags: flags)
    return true
  }

  /// The flags outlive this app, so clear the ones it set. Flags that were already on
  /// belong to someone else (VoiceOver, for example) and are left alone.
  func deactivateAll() {
    for (pid, activation) in activations where NSRunningApplication(processIdentifier: pid) != nil {
      for flag in activation.flags {
        AXUIElementSetAttributeValue(
          AXUIElementCreateApplication(pid), flag as CFString, kCFBooleanFalse)
      }
    }
    activations.removeAll()
  }

  private func set(
    _ flag: String, _ on: Bool, _ pid: pid_t, recordingIn flags: inout Set<String>
  ) -> Bool {
    let app = AXUIElementCreateApplication(pid)
    var current: CFTypeRef?
    if AXUIElementCopyAttributeValue(app, flag as CFString, &current) == .success,
      current as? Bool == true
    {
      return true
    }
    // Chrome reports an error even when the flag has an effect, so remember every attempt.
    flags.insert(flag)
    return AXUIElementSetAttributeValue(app, flag as CFString, kCFBooleanTrue) == .success
  }
}
