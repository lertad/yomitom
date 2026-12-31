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

  /// The Glaze version deleted the old dictionary before reading the new one.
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

  // MARK: Copying from the Glaze version

  /// Builds the old app's folder: schema version 1, with rows still in the write-ahead log.
  private func previousFolder() throws -> (URL, SQLiteDatabase) {
    let folder = workspace.folder.appending(path: "old")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(#"{"triggerKey": "control", "scanLength": 12}"#.utf8)
      .write(to: folder.appending(path: "settings.json"))
    let old = try SQLiteDatabase(url: folder.appending(path: "yomitom.db"))
    try old.execute(
      """
      PRAGMA journal_mode = WAL;
      CREATE TABLE dictionaries(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL UNIQUE,
        revision TEXT, enabled INTEGER NOT NULL DEFAULT 1, priority INTEGER NOT NULL DEFAULT 0,
        term_count INTEGER NOT NULL DEFAULT 0, meta_count INTEGER NOT NULL DEFAULT 0, imported_at TEXT);
      CREATE TABLE terms(id INTEGER PRIMARY KEY, dict_id INTEGER NOT NULL, expression TEXT NOT NULL,
        reading TEXT NOT NULL, def_tags TEXT, rules TEXT NOT NULL DEFAULT '', score INTEGER NOT NULL DEFAULT 0,
        glossary_json TEXT NOT NULL, sequence INTEGER, term_tags TEXT);
      CREATE INDEX idx_terms_expression ON terms(expression);
      CREATE INDEX idx_terms_reading ON terms(reading);
      CREATE TABLE term_meta(dict_id INTEGER NOT NULL, expression TEXT NOT NULL, mode TEXT NOT NULL,
        data_json TEXT NOT NULL);
      CREATE INDEX idx_term_meta_expression ON term_meta(expression);
      PRAGMA user_version = 1;
      INSERT INTO dictionaries(id, title, priority, term_count) VALUES(7, 'Old words', 0, 1);
      INSERT INTO terms(dict_id, expression, reading, glossary_json) VALUES(7, '猫', 'ねこ', '["cat"]');
      """)
    return (folder, old)
  }

  @Test func copiesFromThePreviousVersionWhileItIsOpen() throws {
    let (folder, old) = try previousFolder()
    let previous = try #require(PreviousVersion(folder: folder))
    #expect(previous.dictionaryTitles() == ["Old words"])
    #expect(previous.settings()["triggerKey"] as? String == "control")
    try previous.copyDictionaries(into: workspace.store)
    #expect(try workspace.words("猫") == ["猫"])
    // The copy is upgraded and usable; the original is untouched and still open.
    try workspace.install("New", terms: [term("犬", "いぬ")])
    #expect(try workspace.store.dictionaries().map(\.title) == ["Old words", "New"])
    #expect(try old.integer("PRAGMA user_version") == 1)
    #expect(try old.integer("SELECT COUNT(*) FROM terms") == 1)
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: workspace.folder.path)
    #expect(!leftovers.contains { $0.contains("copying") })
  }

  @Test func copyingNeverOverwritesInstalledDictionaries() throws {
    let (folder, _) = try previousFolder()
    try workspace.install("Mine", terms: [term("犬", "いぬ")])
    #expect(throws: YomitomError.dictionariesAlreadyPresent) {
      try PreviousVersion(folder: folder)?.copyDictionaries(into: workspace.store)
    }
    #expect(try workspace.words("犬") == ["犬"])
  }

  @Test func noPreviousVersion() {
    #expect(PreviousVersion(folder: workspace.folder.appending(path: "nowhere")) == nil)
  }
}

private final class ProgressLog: @unchecked Sendable {
  private(set) var values: [ImportProgress] = []
  func append(_ value: ImportProgress) { values.append(value) }
}
