// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Yomitom",
  platforms: [.macOS(.v14)],
  targets: [
    // Dictionary engine: storage, import, deinflection, lookup. No UI, no permissions.
    .target(name: "YomitomCore", linkerSettings: [.linkedLibrary("sqlite3")]),
    // Reading text under the pointer: Accessibility, OCR, global input.
    .target(name: "YomitomCapture"),
    // The menu bar app.
    .executableTarget(name: "Yomitom", dependencies: ["YomitomCore", "YomitomCapture"]),
    // Headless developer checks (lookup, import, OCR). Not shipped in the app.
    .executableTarget(name: "yomitom-dev", dependencies: ["YomitomCore", "YomitomCapture"]),
    .testTarget(name: "YomitomCoreTests", dependencies: ["YomitomCore"]),
    .testTarget(name: "YomitomCaptureTests", dependencies: ["YomitomCapture"]),
    .testTarget(name: "YomitomTests", dependencies: ["Yomitom"]),
  ]
)
