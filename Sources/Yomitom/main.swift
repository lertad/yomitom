import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

#if DEBUG
  // Draws every window to image files without showing anything. See scripts/snapshots.sh.
  if let index = CommandLine.arguments.firstIndex(of: "--snapshots") {
    Snapshots.run(arguments: Array(CommandLine.arguments.dropFirst(index + 1)))
  }
#endif

let delegate = AppDelegate()
app.delegate = delegate
app.run()
