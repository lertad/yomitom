import AppKit
import Observation
import YomitomCapture
import YomitomCore

struct Settings: Equatable {
  enum TextSize: String, CaseIterable {
    case small, medium, large
    var zoom: CGFloat {
      switch self {
      case .small: 0.85
      case .medium: 1
      case .large: 1.18
      }
    }
  }

  enum Theme: String, CaseIterable {
    case system, light, dark
    var appearance: NSAppearance? {
      switch self {
      case .system: nil
      case .light: NSAppearance(named: .aqua)
      case .dark: NSAppearance(named: .darkAqua)
      }
    }
  }

  static let scanLengthRange = 4...40
  static let popupWidthRange = 300...720
  static let popupHeightRange = 180...600

  var isEnabled = true
  var triggerKey = TriggerKey.option
  var captureMode = CaptureMode.auto
  var scanLength = DictionaryStore.defaultScanLength { didSet { scanLength.clamp(to: Self.scanLengthRange) } }
  var popupWidth = 420 { didSet { popupWidth.clamp(to: Self.popupWidthRange) } }
  var popupHeight = 300 { didSet { popupHeight.clamp(to: Self.popupHeightRange) } }
  var popupTextSize = TextSize.medium
  var theme = Theme.system
  var onboardingCompleted = false

  init() {}

  /// Reads one value at a time, so a setting that is missing or no longer valid falls
  /// back to its default instead of resetting everything.
  init(values: [String: Any]) {
    func apply<T>(_ key: String, _ target: WritableKeyPath<Settings, T>) {
      if let value = values[key] as? T { self[keyPath: target] = value }
    }
    func applyChoice<T: RawRepresentable>(_ key: String, _ target: WritableKeyPath<Settings, T>)
    where T.RawValue == String {
      if let value = (values[key] as? String).flatMap(T.init) { self[keyPath: target] = value }
    }
    apply("enabled", \.isEnabled)
    apply("scanLength", \.scanLength)
    apply("popupWidth", \.popupWidth)
    apply("popupHeight", \.popupHeight)
    apply("onboardingCompleted", \.onboardingCompleted)
    applyChoice("triggerKey", \.triggerKey)
    applyChoice("captureMode", \.captureMode)
    applyChoice("popupTextSize", \.popupTextSize)
    applyChoice("theme", \.theme)
  }

  var values: [String: Any] {
    [
      "enabled": isEnabled, "triggerKey": triggerKey.rawValue, "captureMode": captureMode.rawValue,
      "scanLength": scanLength, "popupWidth": popupWidth, "popupHeight": popupHeight,
      "popupTextSize": popupTextSize.rawValue, "theme": theme.rawValue,
      "onboardingCompleted": onboardingCompleted,
    ]
  }
}

extension TriggerKey {
  var symbol: String {
    switch self {
    case .option: "⌥"
    case .control: "⌃"
    case .shift: "⇧"
    case .command: "⌘"
    }
  }
  var name: String { rawValue.capitalized }
  var label: String { "\(symbol) \(name)" }
}

extension Int {
  fileprivate mutating func clamp(to range: ClosedRange<Int>) {
    let clamped = Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    if clamped != self { self = clamped }
  }
}

/// Settings in UserDefaults, saved on every change.
@MainActor @Observable
final class SettingsStore {
  var current: Settings {
    didSet {
      guard current != oldValue else { return }
      save()
      onChange(current)
    }
  }
  @ObservationIgnored var onChange: (Settings) -> Void = { _ in }
  @ObservationIgnored private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    current = Settings(values: defaults.dictionaryRepresentation())
  }

  private func save() {
    for (key, value) in current.values { defaults.set(value, forKey: key) }
  }
}
