import Foundation
import Testing

@testable import YomitomCore

struct LookupTests {
  private let workspace: Workspace

  init() throws {
    workspace = try Workspace()
    try workspace.install("Words", terms: commonTerms)
  }

  @Test(arguments: [
    ("食べさせられたくなかった", "食べる"), ("行っていました", "行く"), ("高くなかった", "高い"),
    ("来ませんでした", "来る"), ("たべた", "食べる"), ("こなかった", "来る"),
    ("勉強させられています", "勉強する"),
  ])
  func findsTheDictionaryForm(text: String, expected: String) throws {
    let match = try #require(try workspace.store.lookup(text, at: 0).matches.first)
    #expect(match.expression == expected)
    #expect(match.matchedText == text)
    #expect(!match.trace.isEmpty)
  }

  @Test func theLongestWordWins() throws {
    #expect(try workspace.words("日本語を") == ["日本語", "日本"])
  }

  /// しない is a form of する long before it is the reading of 市内.
  @Test func inflectionsBeatAccidentalReadings() throws {
    #expect(try workspace.words("しない").first == "する")
    #expect(try !workspace.words("しなければ").contains("市内"))
  }

  @Test func onlyRealInflectionsMatch() throws {
    // 高い is an adjective, so it has no te-iru form.
    #expect(try !workspace.words("高っている").contains("高い"))
  }

  @Test func hiraganaAndKatakanaAreInterchangeable() throws {
    #expect(try workspace.words("がらす").first == "ガラス")
    #expect(try workspace.words("クダサイ").first == "ください")
  }

  @Test func halfWidthKatakanaMatches() throws {
    let match = try #require(try workspace.store.lookup("ｶﾞﾗｽの", at: 0).matches.first)
    #expect(match.expression == "ガラス")
    // ｶ and ﾞ are separate characters in the source, and both belong to the match.
    #expect(match.matchLength == 4)
  }

  /// Finder file names keep the voicing mark separate from the kana.
  @Test func decomposedKanaMatches() throws {
    let decomposed = "ガラス".decomposedStringWithCanonicalMapping
    #expect(decomposed.unicodeScalars.count == 4)
    for index in 0...1 {
      let result = try workspace.store.lookup(decomposed, at: index)
      #expect(result.matches.first?.expression == "ガラス")
      #expect(result.startIndex == 0)
      #expect(result.longestMatch == 4)
    }
  }

  @Test func positionsCountCharactersNotUTF16() throws {
    #expect(try workspace.words("👍👍𠮟る", at: 2).first == "𠮟る")
    #expect(try workspace.store.lookup("𠮟った", at: 0).matches.first?.matchLength == 3)
  }

  @Test func scanLengthLimitsTheMatch() throws {
    #expect(try workspace.store.lookup("日本語", at: 0, scanLength: 2).matches.map(\.expression) == ["日本"])
  }

  @Test(arguments: ["", "hello", "。日本", "\n日本"])
  func nothingToFind(text: String) throws {
    #expect(try workspace.words(text).isEmpty)
    #expect(try workspace.words(text, at: 99).isEmpty)
    #expect(try workspace.words(text, at: -1).isEmpty)
  }

  @Test func anEstimatedPositionMayStartEarlier() throws {
    // Off by one: pointing at 本 while the pointer is really on 日.
    let around = try workspace.store.lookupAround("今日本語を", at: 2)
    #expect(around.matches.first?.expression == "日本語")
    #expect(around.startIndex == 1)
    // A longer word that ends before the pointer must not win.
    #expect(try workspace.store.lookupAround("日本語を", at: 3).matches.isEmpty)
  }

  @Test func pitchAndFrequencyFollowTheReading() throws {
    try workspace.install(
      "Pitch",
      meta: [
        #"["日本", "pitch", {"reading": "にほん", "pitches": [{"position": 2}]}]"#,
        #"["日本", "pitch", {"reading": "やまと", "pitches": [{"position": 1}]}]"#,
        #"["日本", "freq", {"reading": "ニホン", "frequency": {"value": 12, "displayValue": "12㋕"}}]"#,
        #"["日本", "freq", {"reading": "やまと", "frequency": 9999}]"#,
        #"["日本", "freq", 1234.5]"#, #"["日本", "freq", "top 100"]"#,
      ])
    let match = try #require(try workspace.store.lookup("日本", at: 0).matches.first)
    #expect(match.pitches == [PitchInfo(reading: "にほん", positions: [2])])
    #expect(match.frequencies.map(\.display) == ["12㋕", "1,234.5", "top 100"])
    #expect(match.frequencies.allSatisfy { $0.dictionary == "Pitch" })
  }

  @Test func disabledDictionariesAreSkipped() throws {
    let id = try #require(try workspace.store.dictionaries().first?.id)
    try workspace.store.setEnabled(false, dictionaryID: id)
    #expect(try workspace.words("日本").isEmpty)
    try workspace.store.setEnabled(true, dictionaryID: id)
    #expect(try workspace.words("日本") == ["日本"])
  }

  @Test func dictionaryOrderBreaksTies() throws {
    try workspace.install("Names", terms: [term("日本", "にほん")])
    #expect(try workspace.store.lookup("日本", at: 0).matches.map(\.dictionary) == ["Words", "Names"])
    try workspace.store.reorder(workspace.store.dictionaries().map(\.id).reversed())
    #expect(try workspace.store.lookup("日本", at: 0).matches.map(\.dictionary) == ["Names", "Words"])
  }
}
