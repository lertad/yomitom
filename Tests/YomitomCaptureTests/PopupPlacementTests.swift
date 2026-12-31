import CoreGraphics
import Testing

@testable import YomitomCapture

struct PopupPlacementTests {
  private let screen = CGRect(x: 0, y: 25, width: 1512, height: 900)
  private let size = CGSize(width: 420, height: 300)

  @Test func sitsBelowTheWord() {
    let word = CGRect(x: 200, y: 300, width: 60, height: 20)
    #expect(
      PopupPlacement.frame(size: size, word: word, workArea: screen)
        == CGRect(x: 200, y: 328, width: 420, height: 300))
  }

  @Test func flipsAboveNearTheBottom() {
    let word = CGRect(x: 200, y: 800, width: 60, height: 20)
    #expect(PopupPlacement.frame(size: size, word: word, workArea: screen).maxY == 792)
  }

  @Test func staysOnScreenAtTheRightEdge() {
    let word = CGRect(x: 1490, y: 300, width: 20, height: 20)
    #expect(PopupPlacement.frame(size: size, word: word, workArea: screen).maxX == 1508)
  }

  @Test func worksOnADisplayLeftOfTheMainOne() {
    let display = CGRect(x: -2560, y: -200, width: 2560, height: 1410)
    let frame = PopupPlacement.frame(
      size: size, word: CGRect(x: -2600, y: -100, width: 20, height: 20), workArea: display)
    #expect(display.contains(frame))
  }

  /// A tall popup used to be pushed over the word, which put the pointer inside it.
  @Test func shrinksRatherThanCoverTheWord() {
    let word = CGRect(x: 200, y: 430, width: 60, height: 20)
    let frame = PopupPlacement.frame(
      size: CGSize(width: 420, height: 600), word: word, workArea: screen)
    #expect(!frame.intersects(word))
    #expect(screen.contains(frame))
  }

  @Test func wordBoundsCoverTheWholeMatch() {
    let character = CGRect(x: 100, y: 0, width: 20, height: 24)
    #expect(
      PopupPlacement.wordBounds(character: character, pointer: .zero, offset: 2, length: 4)
        == CGRect(x: 60, y: 0, width: 80, height: 24))
  }

  @Test func flippingTwiceIsIdentity() {
    let rect = CGRect(x: -50, y: 120, width: 420, height: 300)
    let once = PopupPlacement.flip(rect, primaryScreenHeight: 982)
    #expect(once.minY == 562)
    #expect(PopupPlacement.flip(once, primaryScreenHeight: 982) == rect)
  }
}
