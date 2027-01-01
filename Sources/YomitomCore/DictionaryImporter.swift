import Foundation

extension DictionaryStore {
  /// Imports a Yomitan format 3 zip. Blocking: call it off the main thread.
  ///
  /// The new dictionary stays hidden until every bank is in, then replaces any
  /// dictionary with the same title, or another release of it, in one step. A failed or
  /// empty import leaves the existing dictionary alone.
  public func importDictionary(
    from zip: URL, downloadedFrom: URL? = nil, onProgress: @Sendable (ImportProgress) -> Void = { _ in }
  ) throws -> ImportSummary {
    let archive = try ZipArchive(url: zip)
    let index = try Self.readIndex(archive, downloadedFrom: downloadedFrom)
    let credits = String(decoding: try JSONEncoder().encode(index.credits), as: UTF8.self)
    let termBanks = Self.banks(in: archive, kind: "term_bank")
    let metaBanks = Self.banks(in: archive, kind: "term_meta_bank")
    guard !termBanks.isEmpty || !metaBanks.isEmpty else {
      throw YomitomError.notADictionary("“\(index.title)” contains no terms, pitch or frequency data.")
    }
    try requireFreeSpace(forUncompressedBytes: (termBanks + metaBanks).reduce(0) { $0 + $1.uncompressedSize })

    var progress = ImportProgress(
      title: index.title, phase: .opening, banksDone: 0,
      banksTotal: termBanks.count + metaBanks.count, termCount: 0, metaCount: 0)
    onProgress(progress)

    let id = try write { database in
      try database.run(
        "INSERT INTO dictionaries(title, revision, credits, enabled, importing, imported_at) VALUES(?, ?, ?, 0, 1, ?)",
        .text("importing-\(UUID().uuidString)"), index.revision.map { .text($0) } ?? .null,
        .text(credits), .text(Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))))
      return try database.integer("SELECT last_insert_rowid()") ?? 0
    }

    do {
      for bank in termBanks {
        progress.phase = .terms
        progress.termCount += try importBank(archive, bank) { try Self.insertTerm($0, id, $1) }
        progress.banksDone += 1
        onProgress(progress)
      }
      for bank in metaBanks {
        progress.phase = .meta
        progress.metaCount += try importBank(archive, bank) { try Self.insertMeta($0, id, $1) }
        progress.banksDone += 1
        onProgress(progress)
      }
      guard progress.termCount + progress.metaCount > 0 else {
        throw YomitomError.notADictionary("“\(index.title)” has no entries, so nothing was changed.")
      }
      progress.phase = .finishing
      onProgress(progress)
      let (terms, metas) = (progress.termCount, progress.metaCount)
      let replaced = try write { database in
        let replaced = try database.transaction {
          try Self.publish(database, id: id, title: index.title, terms: terms, metas: metas)
        }
        Self.reclaimSpace(database)
        return replaced
      }
      return ImportSummary(
        dictionaryID: id, title: index.title, termCount: terms, metaCount: metas, replaced: replaced)
    } catch {
      try? write { database in
        try database.transaction { try Self.deleteRows(database, dictionaryID: id) }
      }
      if error is JSONRowScanner.Malformed {
        throw YomitomError.damagedArchive("“\(index.title)” contains a file that is not valid JSON.")
      }
      throw error
    }
  }

  // MARK: Reading

  private struct Index {
    let title: String
    let revision: String?
    let credits: DictionaryCredits
  }

  private static func readIndex(_ archive: ZipArchive, downloadedFrom: URL?) throws -> Index {
    guard let entry = archive.entries.first(where: { $0.name.split(separator: "/").last == "index.json" })
    else { throw YomitomError.notADictionary("This is not a Yomitan dictionary: index.json is missing.") }
    guard
      let json = try JSONSerialization.jsonObject(with: Data(archive.read(entry))) as? [String: Any],
      let title = json["title"] as? String, !title.isEmpty
    else { throw YomitomError.notADictionary("The dictionary has no title in index.json.") }
    let format = json["format"] as? Int ?? json["version"] as? Int
    guard format == 3 else {
      throw YomitomError.unsupportedFormat(
        "“\(title)” uses dictionary format \(format.map(String.init) ?? "unknown"). Only Yomitan format 3 is supported."
      )
    }
    func field(_ key: String) -> String? {
      guard let value = json[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { return nil }
      return value
    }
    let credits = DictionaryCredits(
      author: field("author"), source: field("url"), licence: field("license") ?? field("licence"),
      attribution: field("attribution"), downloadedFrom: downloadedFrom)
    return Index(title: title, revision: json["revision"] as? String, credits: credits)
  }

  private static func banks(in archive: ZipArchive, kind: String) -> [ZipArchive.Entry] {
    archive.entries.compactMap { entry -> (Int, ZipArchive.Entry)? in
      guard let file = entry.name.split(separator: "/").last, file.hasPrefix("\(kind)_"),
        file.hasSuffix(".json"),
        let number = Int(file.dropFirst(kind.count + 1).dropLast(".json".count))
      else { return nil }
      return (number, entry)
    }
    .sorted { $0.0 < $1.0 }
    .map(\.1)
  }

  private func requireFreeSpace(forUncompressedBytes bytes: Int) throws {
    // Measured on Jitendex: rows plus indexes come to about 1.2 times the JSON.
    let needed = Int64(Double(bytes) * 1.3) + 50_000_000
    try Self.requireFreeSpace(needed, at: url)
  }

  static func requireFreeSpace(_ needed: Int64, at url: URL) throws {
    let values = try? url.deletingLastPathComponent().resourceValues(
      forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    if let free = values?.volumeAvailableCapacityForImportantUsage, free > 0, free < needed {
      throw YomitomError.notEnoughSpace(neededBytes: needed)
    }
  }

  // MARK: Writing

  /// One transaction per bank, returning the number of rows inserted.
  private func importBank(
    _ archive: ZipArchive, _ entry: ZipArchive.Entry,
    insert: (SQLiteDatabase, [JSONRowScanner.Cell]) throws -> Bool
  ) throws -> Int {
    let bytes = try archive.read(entry)
    return try write { database in
      try database.transaction {
        var scanner = JSONRowScanner(bytes)
        var count = 0
        try scanner.forEachRow { if try insert(database, $0) { count += 1 } }
        return count
      }
    }
  }

  private static func insertTerm(
    _ database: SQLiteDatabase, _ id: Int64, _ row: [JSONRowScanner.Cell]
  ) throws -> Bool {
    guard row.count >= 8 else { return false }
    try database.run(
      """
      INSERT INTO terms(dict_id, expression, reading, def_tags, rules, score, glossary_json, sequence, term_tags)
      VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)
      """,
      .integer(id), .text(row[0].text), .text(row[1].text), .text(row[2].text), .text(row[3].text),
      .integer(row[4].integer ?? 0), .text(row[5].raw), row[6].integer.map { .integer($0) } ?? .null,
      .text(row[7].text))
    return true
  }

  private static func insertMeta(
    _ database: SQLiteDatabase, _ id: Int64, _ row: [JSONRowScanner.Cell]
  ) throws -> Bool {
    guard row.count >= 3 else { return false }
    try database.run(
      "INSERT INTO term_meta(dict_id, expression, mode, data_json) VALUES(?, ?, ?, ?)",
      .integer(id), .text(row[0].text), .text(row[1].text), .text(row[2].raw))
    return true
  }

  /// Makes a finished import visible, inheriting the position and on/off state of the
  /// dictionary it replaces.
  private static func publish(
    _ database: SQLiteDatabase, id: Int64, title: String, terms: Int, metas: Int
  ) throws -> Bool {
    let others = try database.rows(
      "SELECT id, enabled, priority, title FROM dictionaries WHERE importing = 0 ORDER BY priority, id"
    ) { (id: $0.int64(0), enabled: $0.int64(1), priority: $0.int64(2), title: $0.text(3)) }
    let old =
      others.first { $0.title == title }
      ?? others.first { DictionaryInfo.titleWithoutDate($0.title) == DictionaryInfo.titleWithoutDate(title) }
    let next = try database.integer(
      "SELECT COALESCE(MAX(priority), -1) + 1 FROM dictionaries WHERE importing = 0")
    if let old { try deleteRows(database, dictionaryID: old.id) }
    try database.run(
      """
      UPDATE dictionaries
      SET title = ?, enabled = ?, priority = ?, term_count = ?, meta_count = ?, importing = 0
      WHERE id = ?
      """,
      .text(title), .integer(old?.enabled ?? 1), .integer(old?.priority ?? next ?? 0),
      .integer(Int64(terms)), .integer(Int64(metas)), .integer(id))
    return old != nil
  }
}
