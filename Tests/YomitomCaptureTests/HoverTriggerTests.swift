import AppKit
import Testing

@testable import YomitomCapture

@MainActor
struct HoverTriggerTests {
  private final class Log { var events: [HoverTrigger.Event] = [] }
  private let log = Log()
  private let trigger = HoverTrigger()
  private let point = CGPoint(x: 10, y: 10)

  init() { trigger.onEvent = { [log] in log.events.append($0) } }

  private func wait(_ seconds: TimeInterval) async { try? await Task.sleep(for: .seconds(seconds)) }

  @Test func holdingTheKeyLooksUpAfterAPause() async {
    trigger.flagsChanged(.maskAlternate, at: point)
    #expect(log.events == [.began])
    await wait(0.3)
    #expect(log.events == [.began, .dwelled(point)])
    trigger.flagsChanged([], at: point)
    #expect(log.events.last == .ended)
  }

  @Test func capsLockAndFnDoNotDisableTheTrigger() {
    trigger.flagsChanged([.maskAlternate, .maskAlphaShift, .maskSecondaryFn, .maskNumericPad], at: point)
    #expect(trigger.isHeld)
  }

  @Test func otherShortcutsAreLeftAlone() {
    trigger.flagsChanged([.maskAlternate, .maskCommand], at: point)
    #expect(log.events.isEmpty)
  }

  @Test func typingWithTheKeyHeldIsNotAHover() async {
    trigger.flagsChanged(.maskAlternate, at: point)
    trigger.keyPressed(14)
    #expect(log.events == [.began, .ended])
    trigger.mouseMoved(to: CGPoint(x: 90, y: 90), flags: .maskAlternate)
    trigger.flagsChanged([.maskAlternate, .maskAlphaShift], at: point)
    await wait(0.2)
    #expect(log.events == [.began, .ended])
    // Letting go and holding again starts afresh.
    trigger.flagsChanged([], at: point)
    trigger.flagsChanged(.maskAlternate, at: point)
    #expect(trigger.isHeld)
  }

  @Test func escapeCancelsTheLookupThatIsWaiting() async {
    trigger.flagsChanged(.maskAlternate, at: point)
    trigger.keyPressed(53)
    // A hand resting on the mouse must not bring the popup back.
    trigger.mouseMoved(to: CGPoint(x: 12, y: 11), flags: .maskAlternate)
    await wait(0.3)
    #expect(!log.events.contains { if case .dwelled = $0 { true } else { false } })
    #expect(log.events.contains(.escape))
    // Pointing somewhere else with the key still down looks up again.
    let next = CGPoint(x: 60, y: 10)
    trigger.mouseMoved(to: next, flags: .maskAlternate)
    await wait(0.3)
    #expect(log.events.last == .dwelled(next))
  }

  /// Key-up events can be lost, which would leave the popup stuck on screen.
  @Test func aMissedKeyUpIsNoticedOnTheNextMouseMove() {
    trigger.flagsChanged(.maskAlternate, at: point)
    trigger.mouseMoved(to: CGPoint(x: 50, y: 50), flags: [])
    #expect(log.events == [.began, .ended])
  }

  @Test func tinyMovementsDoNotLookUpAgain() async {
    trigger.flagsChanged(.maskAlternate, at: point)
    await wait(0.25)
    trigger.mouseMoved(to: CGPoint(x: 13, y: 12), flags: .maskAlternate)
    await wait(0.25)
    #expect(log.events.filter { if case .dwelled = $0 { true } else { false } }.count == 1)
  }

  /// Ordinary typing must never reach the app, also when event taps are unavailable.
  @Test func withoutEventTapsInputIsOnlyFollowedWhileTheKeyIsHeld() throws {
    let monitor = HoverMonitor()
    let event = try #require(CGEvent(source: nil))
    monitor.startGlobalMonitors()
    #expect(!monitor.isFollowingInput)
    event.flags = .maskAlternate
    monitor.receive(.flagsChanged, event)
    #expect(monitor.isFollowingInput)
    event.flags = []
    monitor.receive(.flagsChanged, event)
    #expect(!monitor.isFollowingInput)
    event.flags = .maskAlternate
    monitor.receive(.flagsChanged, event)
    monitor.stop()
    #expect(!monitor.isFollowingInput)
  }

  @Test func shiftHasToBeHeldLonger() async {
    trigger.key = .shift
    trigger.flagsChanged(.maskShift, at: point)
    await wait(0.15)
    #expect(log.events == [.began])
    trigger.keyPressed(0)  // A capital A.
    await wait(0.4)
    #expect(log.events == [.began, .ended])
  }
}
