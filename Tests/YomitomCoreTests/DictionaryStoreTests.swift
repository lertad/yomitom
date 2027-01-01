import Foundation
import SQLite3
import Testing

@testable import YomitomCore

struct DictionaryStoreTests {
  private let workspace: Workspace
  init() throws { workspace = try Workspace() }

  @Test func importsAndReportsProgress() throws {
    let zip = try workspace.dictionary(
      "Test", revision: "2027", terms: [term("日本", "にほん"), term("猫", "ねこ")],
      meta: [#"["日本", "freq", 1]"#])
    let log = ProgressLog()
    let summary = try workspace.store.importDictionary(from: zip) { log.append($0) }
    #expect((summary.termCount, summary.metaCount, summary.replaced) == (2, 1, false))
    #expect(log.values.map(\.phase) == [.opening, .terms, .meta, .finishing])
    #expect(log.values.last?.fraction == 1)
    let info = try #require(try workspace.store.dictionaries().first)
    #expect((info.title, info.revision, info.isEnabled) == ("Test", "2027", true))
    #expect(info.importedAt != nil)
  }

  @Test func creditsSurviveReopeningAndFollowTheInstalledEdition() throws {
    let zip = try workspace.zip([
      "index.json": #"""
      {"title":"Words","format":3,"author":"著者","url":"file:///untrusted",
       "license":"Example licence","attribution":"<b>Credit</b>\nSecond line",
       "downloadedFrom":"https://example.com"}
      """#,
      "term_bank_1.json": "[\(term("猫"))]",
    ])
    _ = try workspace.store.importDictionary(from: zip)
    let store = try DictionaryStore(url: workspace.store.url)
    let credits = try #require(try store.dictionaries().first?.credits)
    #expect(credits.author == "著者" && credits.source == "file:///untrusted")
    #expect(credits.attribution == "<b>Credit</b>\nSecond line")
    #expect(credits.licence == "Example licence" && credits.downloadedFrom == nil)

    let empty = try workspace.dictionary("Words", terms: ["[]"])
    #expect(throws: YomitomError.self) { try store.importDictionary(from: empty) }
    #expect(try store.dictionaries().first?.credits == credits)
    try workspace.install("Words", meta: [#"["猫", "freq", 1]"#])
    let updated = try #require(try store.dictionaries().first?.credits)
    #expect(updated.author == nil && updated.attribution == nil && updated.licence == nil)
  }

  @Test func existingVersionTwoDatabaseKeepsRowsAndCanRecoverCredits() throws {
    try workspace.install("Words", terms: [term("猫")])
    try workspace.install("Other", terms: [term("犬")])
    try workspace.store.setEnabled(false, dictionaryID: workspace.store.dictionaries()[1].id)
    try workspace.store.write { try $0.execute("ALTER TABLE dictionaries DROP COLUMN credits") }
    let upgraded = try DictionaryStore(url: workspace.store.url)
    let rows = try upgraded.dictionaries()
    #expect(rows.map(\.title) == ["Words", "Other"])
    #expect(rows.allSatisfy { $0.credits == nil })
    #expect(!rows[1].isEnabled)
    #expect(try upgraded.lookup("猫", at: 0).matches.count == 1)
    let zip = try workspace.zip([
      "index.json": #"{"title":"Other","format":3,"licence":"Updated","author":false}"#,
      "term_bank_1.json": "[\(term("犬"))]",
    ])
    _ = try upgraded.importDictionary(from: zip)
    let reopened = try DictionaryStore(url: workspace.store.url)
    let other = try reopened.dictionaries()[1]
    #expect(!other.isEnabled && other.credits?.licence == "Updated" && other.credits?.author == nil)
  }

  @Test func glossaryKeepsItsKeyOrder() throws {
    // `border` after `borderColor` would reset the colour.
    let gloss =
      #"[{"type":"structured-content","content":{"tag":"div","style":{"z":1,"border":2,"a":"\"]["}}}]"#
    try workspace.install("Order", terms: [term("猫", "ねこ", gloss: gloss)])
    #expect(try workspace.store.lookup("猫", at: 0).matches.first?.glossaryJSON == gloss)
  }

  @Test func reimportingReplacesAndKeepsPositionAndState() throws {
    try workspace.install("A", terms: [term("猫", "ねこ")])
    try workspace.install("B", terms: [term("犬", "いぬ")])
    let first = try workspace.store.dictionaries()[0]
    try workspace.store.setEnabled(false, dictionaryID: first.id)
    let summary = try workspace.store.importDictionary(
      from: workspace.dictionary("A", revision: "2", terms: [term("鳥", "とり"), term("魚", "さかな")]))
    #expect(summary.replaced)
    let all = try workspace.store.dictionaries()
    #expect(all.map(\.title) == ["A", "B"])
    #expect(all[0].revision == "2" && !all[0].isEnabled && all[0].termCount == 2)
    #expect(try workspace.rowCount("terms") == 3)
  }

  @Test func aNewReleaseReplacesTheOldOne() throws {
    try workspace.install("Words [2025-06-01]", terms: [term("猫", "ねこ")])
    try workspace.install("Words (names) [2025-06-01]", terms: [term("犬", "いぬ")])
    try workspace.store.setEnabled(false, dictionaryID: workspace.store.dictionaries()[0].id)
    try workspace.install("Words [2026-11-23]", terms: [term("鳥", "とり")])
    let all = try workspace.store.dictionaries()
    #expect(all.map(\.title) == ["Words [2026-11-23]", "Words (names) [2025-06-01]"])
    #expect(!all[0].isEnabled)
    #expect(try workspace.rowCount("terms") == 2)
  }

  @Test func aFailedImportLeavesTheOldDictionaryAlone() throws {
    try workspace.install("A", terms: [term("猫", "ねこ")])
    let broken = try workspace.zip([
      "index.json": #"{"title": "A", "format": 3}"#,
      "term_bank_1.json": "[\(term("鳥"))]", "term_bank_2.json": #"[["魚", "さかな""#,
    ])
    #expect(throws: YomitomError.self) { try workspace.store.importDictionary(from: broken) }
    #expect(try workspace.words("猫") == ["猫"])
    #expect(try workspace.words("鳥").isEmpty)
    #expect(try workspace.rowCount("terms") == 1)
    #expect(try workspace.rowCount("dictionaries") == 1)
  }

  @Test func anUpdateWithoutEntriesLeavesTheOldDictionaryAlone() throws {
    try workspace.install("A [2025-06-01]", terms: [term("猫", "ねこ")])
    // No rows at all, and rows too short to be entries.
    for rows in ["[]", #"[["鳥", "とり"]]"#] {
      let empty = try workspace.zip([
        "index.json": #"{"title": "A [2026-01-01]", "format": 3}"#, "term_bank_1.json": rows,
      ])
      #expect(throws: YomitomError.self) { try workspace.store.importDictionary(from: empty) }
      #expect(try workspace.words("猫") == ["猫"])
      #expect(try workspace.store.dictionaries().map(\.title) == ["A [2025-06-01]"])
      #expect(try workspace.rowCount("dictionaries") == 1)
    }
  }

  @Test func quittingDuringAnImportIsCleanedUp() throws {
    try workspace.install("A", terms: [term("猫", "ねこ")])
    try workspace.store.write {
      try $0.execute("UPDATE dictionaries SET importing = 1")
    }
    #expect(try workspace.words("猫").isEmpty)
    #expect(try workspace.store.dictionaries().isEmpty)
    let reopened = try DictionaryStore(url: workspace.store.url)
    #expect(try reopened.read { try $0.integer("SELECT COUNT(*) FROM terms") } == 0)
  }

  @Test func explainsFilesThatAreNotDictionaries() throws {
    func message(_ url: URL) -> String {
      do {
        _ = try workspace.store.importDictionary(from: url)
        return "imported"
      } catch { return error.localizedDescription }
    }
    #expect(message(try workspace.zip(["readme.txt": "hi"])).contains("index.json is missing"))
    #expect(
      message(try workspace.zip(["index.json": #"{"title": "Old", "format": 1}"#, "term_bank_1.json": "[]"]))
        .contains("Only Yomitan format 3"))
    #expect(
      message(
        try workspace.zip(["index.json": #"{"title": "Kanji", "format": 3}"#, "kanji_bank_1.json": "[]"])
      )
      .contains("contains no terms"))
    let text = workspace.folder.appending(path: "not.zip")
    try Data("hello".utf8).write(to: text)
    #expect(message(text) != "imported")
    #expect(try workspace.rowCount("dictionaries") == 0)
  }

  @Test func damagedArchivesAreRejected() throws {
    let rows = (0..<500).map { term("語\($0)") }
    let zip = try workspace.dictionary("A", terms: rows)
    var bytes = try Data(contentsOf: zip)
    // Flip bytes inside the compressed data.
    for index in 400..<440 { bytes[index] ^= 0xFF }
    let damaged = workspace.folder.appending(path: "damaged.zip")
    try bytes.write(to: damaged)
    #expect(throws: (any Error).self) { try workspace.store.importDictionary(from: damaged) }
    try bytes.prefix(bytes.count / 2).write(to: damaged)
    #expect(throws: (any Error).self) { try workspace.store.importDictionary(from: damaged) }
    #expect(try workspace.rowCount("terms") == 0)
  }

  @Test func deletingRemovesEverythingAndShrinksTheFile() throws {
    let filler = String(repeating: "x", count: 2000)
    try workspace.install("Keep", terms: [term("猫", "ねこ")])
    try workspace.install("Big", terms: (0..<4000).map { term("語\($0)", gloss: #"["\#(filler)"]"#) })
    func size() throws -> Int64 {
      try FileManager.default.attributesOfItem(atPath: workspace.store.url.path)[.size] as? Int64 ?? 0
    }
    #expect(try size() > 8_000_000)
    try workspace.store.delete(dictionaryID: workspace.store.dictionaries()[1].id)
    #expect(try size() < 1_000_000)
    #expect(try workspace.store.dictionaries().map(\.title) == ["Keep"])
    #expect(try workspace.words("猫") == ["猫"])
  }

  @Test func lookupsKeepWorkingDuringAnImport() async throws {
    try workspace.install("A", terms: [term("猫", "ねこ")])
    let zip = try workspace.dictionary(
      "B", terms: (0..<20_000).map { term("語\(Unicode.Scalar(0x4E00 + $0)!)") })
    let store = workspace.store
    let failures = ProgressLog()
    _ = try store.importDictionary(from: zip) { progress in
      if (try? store.lookup("猫", at: 0).matches.count) != 1 { failures.append(progress) }
      if (try? store.lookup("語一", at: 0).matches.isEmpty) != true { failures.append(progress) }
    }
    #expect(failures.values.isEmpty)
    #expect(try workspace.words("語一").first == "語一")
  }

  @Test func refusesFilesItDoesNotUnderstand() throws {
    for version in [1, 99] {
      let url = workspace.folder.appending(path: "version-\(version).db")
      try SQLiteDatabase(url: url).execute("PRAGMA user_version = \(version)")
      #expect(throws: YomitomError.self) { try DictionaryStore(url: url) }
    }
  }
}

private final class ProgressLog: @unchecked Sendable {
  private(set) var values: [ImportProgress] = []
  func append(_ value: ImportProgress) { values.append(value) }
}
