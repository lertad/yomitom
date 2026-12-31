import Foundation

@testable import YomitomCore

/// A temporary folder with a database, removed when the test ends.
final class Workspace {
  let folder: URL
  let store: DictionaryStore

  init() throws {
    folder = .temporaryDirectory.appending(path: "yomitom-tests-\(UUID().uuidString)")
    store = try DictionaryStore(url: folder.appending(path: "dictionaries.db"))
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  /// Zips the given files. Raw strings are written as they are, so tests can be malformed.
  func zip(_ files: [String: String]) throws -> URL {
    let source = folder.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    for (name, content) in files { try Data(content.utf8).write(to: source.appending(path: name)) }
    let zip = folder.appending(path: "\(UUID().uuidString).zip")
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/zip")
    process.arguments = ["-qrX", zip.path, "."]
    process.currentDirectoryURL = source
    try process.run()
    process.waitUntilExit()
    return zip
  }

  func dictionary(
    _ title: String, revision: String = "1", terms: [String] = [], meta: [String] = []
  ) throws -> URL {
    var files = ["index.json": #"{"title": "\#(title)", "revision": "\#(revision)", "format": 3}"#]
    if !terms.isEmpty { files["term_bank_1.json"] = "[\(terms.joined(separator: ",\n"))]" }
    if !meta.isEmpty { files["term_meta_bank_1.json"] = "[\(meta.joined(separator: ",\n"))]" }
    return try zip(files)
  }

  func install(_ title: String, terms: [String] = [], meta: [String] = []) throws {
    _ = try store.importDictionary(from: dictionary(title, terms: terms, meta: meta))
  }

  /// Written forms found at the first character, best first.
  func words(_ text: String, at index: Int = 0) throws -> [String] {
    try store.lookup(text, at: index).matches.map(\.expression)
  }

  func rowCount(_ table: String) throws -> Int64? {
    try store.read { try $0.integer("SELECT COUNT(*) FROM \(table)") }
  }
}

/// A term bank row.
func term(
  _ expression: String, _ reading: String = "", _ rules: String = "", score: Int = 0,
  gloss: String = #"["meaning"]"#
) -> String {
  #"["\#(expression)", "\#(reading)", "n", "\#(rules)", \#(score), \#(gloss), 1, ""]"#
}

let commonTerms = [
  term("食べる", "たべる", "v1"), term("行く", "いく", "v5"), term("高い", "たかい", "adj-i"),
  term("勉強", "べんきょう", "vs"), term("勉強する", "べんきょうする", "vs"),
  term("来る", "くる", "vk"), term("する", "", "vs"), term("市内", "しない"),
  term("日本", "にほん"), term("日本語", "にほんご"), term("コーヒー"),
  term("𠮟る", "しかる", "v5"), term("ガラス"), term("ください", "", ""),
]
