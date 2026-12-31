import Foundation

/// Owns the dictionary database.
///
/// Two connections: a reader for lookups and a writer for changes, so hovering keeps
/// working during a long import (the database is in WAL mode).
public final class DictionaryStore: Sendable {
  public let url: URL
  private let reader: Connection
  private let writer: Connection

  /// SQLite handles are only ever touched while holding the lock.
  private final class Connection: @unchecked Sendable {
    private let lock = NSLock()
    private var database: SQLiteDatabase
    init(_ database: SQLiteDatabase) { self.database = database }

    func use<T>(_ body: (inout SQLiteDatabase) throws -> T) rethrows -> T {
      lock.lock()
      defer { lock.unlock() }
      return try body(&database)
    }
  }

  public init(url: URL) throws {
    self.url = url
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    writer = Connection(try Self.openWriter(url))
    reader = Connection(try SQLiteDatabase(url: url))
  }

  func read<T>(_ body: (SQLiteDatabase) throws -> T) throws -> T {
    try reader.use { try body($0) }
  }

  func write<T>(_ body: (SQLiteDatabase) throws -> T) throws -> T {
    try writer.use { try body($0) }
  }

  // MARK: Schema

  static let schemaVersion: Int64 = 2

  private static func openWriter(_ url: URL) throws -> SQLiteDatabase {
    let database = try SQLiteDatabase(url: url)
    try database.execute("PRAGMA journal_mode = WAL")
    // NORMAL is safe against corruption in WAL mode. The old importer used OFF.
    try database.execute("PRAGMA synchronous = NORMAL")
    try migrate(database)
    try removeAbandonedImports(database)
    return database
  }

  private static func migrate(_ database: SQLiteDatabase) throws {
    let version = try database.integer("PRAGMA user_version") ?? 0
    guard version <= schemaVersion else {
      throw YomitomError.database("the dictionary file was created by a newer version of Yomitom")
    }
    if version < 1 {
      try database.transaction {
        try database.execute(
          """
          CREATE TABLE dictionaries(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL UNIQUE,
            revision TEXT,
            enabled INTEGER NOT NULL DEFAULT 1,
            priority INTEGER NOT NULL DEFAULT 0,
            term_count INTEGER NOT NULL DEFAULT 0,
            meta_count INTEGER NOT NULL DEFAULT 0,
            imported_at TEXT
          );
          CREATE TABLE terms(
            id INTEGER PRIMARY KEY,
            dict_id INTEGER NOT NULL REFERENCES dictionaries(id),
            expression TEXT NOT NULL,
            reading TEXT NOT NULL,
            def_tags TEXT,
            rules TEXT NOT NULL DEFAULT '',
            score INTEGER NOT NULL DEFAULT 0,
            glossary_json TEXT NOT NULL,
            sequence INTEGER,
            term_tags TEXT
          );
          CREATE INDEX idx_terms_expression ON terms(expression);
          CREATE INDEX idx_terms_reading ON terms(reading);
          CREATE TABLE term_meta(
            dict_id INTEGER NOT NULL REFERENCES dictionaries(id),
            expression TEXT NOT NULL,
            mode TEXT NOT NULL,
            data_json TEXT NOT NULL
          );
          CREATE INDEX idx_term_meta_expression ON term_meta(expression);
          PRAGMA user_version = 1;
          """)
      }
    }
    if version < 2 {
      // Version 1 is the Glaze app's schema. Version 2 makes deleting a large
      // dictionary fast and lets an import stay invisible until it completes.
      try database.transaction {
        try database.execute(
          """
          ALTER TABLE dictionaries ADD COLUMN importing INTEGER NOT NULL DEFAULT 0;
          CREATE INDEX idx_terms_dictionary ON terms(dict_id);
          CREATE INDEX idx_term_meta_dictionary ON term_meta(dict_id);
          PRAGMA user_version = 2;
          """)
      }
    }
  }

  /// Clears rows left behind if the app quit during an import.
  private static func removeAbandonedImports(_ database: SQLiteDatabase) throws {
    for id in try database.rows("SELECT id FROM dictionaries WHERE importing = 1", map: { $0.int64(0) }) {
      try database.transaction { try deleteRows(database, dictionaryID: id) }
    }
  }

  static func deleteRows(_ database: SQLiteDatabase, dictionaryID: Int64) throws {
    try database.run("DELETE FROM terms WHERE dict_id = ?", .integer(dictionaryID))
    try database.run("DELETE FROM term_meta WHERE dict_id = ?", .integer(dictionaryID))
    try database.run("DELETE FROM dictionaries WHERE id = ?", .integer(dictionaryID))
  }

  // MARK: Management

  public func dictionaries() throws -> [DictionaryInfo] {
    try read { database in
      try database.rows(
        """
        SELECT id, title, revision, enabled, priority, term_count, meta_count, imported_at
        FROM dictionaries WHERE importing = 0 ORDER BY priority, id
        """
      ) { row in
        DictionaryInfo(
          id: row.int64(0), title: row.text(1), revision: row.optionalText(2),
          isEnabled: row.int(3) != 0, priority: row.int(4), termCount: row.int(5),
          metaCount: row.int(6),
          importedAt: row.optionalText(7).flatMap {
            try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0)
          })
      }
    }
  }

  public func setEnabled(_ enabled: Bool, dictionaryID: Int64) throws {
    try write {
      try $0.run(
        "UPDATE dictionaries SET enabled = ? WHERE id = ?", .integer(enabled ? 1 : 0),
        .integer(dictionaryID))
    }
  }

  public func reorder(_ ids: [Int64]) throws {
    try write { database in
      try database.transaction {
        for (index, id) in ids.enumerated() {
          try database.run(
            "UPDATE dictionaries SET priority = ? WHERE id = ?", .integer(Int64(index)), .integer(id))
        }
      }
    }
  }

  public func delete(dictionaryID: Int64) throws {
    try write { database in
      try database.transaction { try Self.deleteRows(database, dictionaryID: dictionaryID) }
      Self.reclaimSpace(database)
    }
  }

  /// Shrinks the file after a large delete. SQLite otherwise keeps the freed pages, so
  /// replacing Jitendex would leave the file at twice its size. Best effort: it needs
  /// temporary disk space, and failing only means the file stays large.
  static func reclaimSpace(_ database: SQLiteDatabase) {
    let free = (try? database.integer("PRAGMA freelist_count")) ?? 0
    let total = (try? database.integer("PRAGMA page_count")) ?? 0
    if free > 1000, free > total / 5 { try? database.execute("VACUUM") }
    try? database.execute("PRAGMA wal_checkpoint(TRUNCATE)")
  }

  /// Swaps in a prepared database file. Used when copying from the previous version.
  func replaceDatabase(with prepared: URL) throws {
    try writer.use { writer in
      try reader.use { reader in
        reader.close()
        writer.close()
        for suffix in ["-wal", "-shm"] {
          try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
        let move = Result { try FileManager.default.replaceItemAt(url, withItemAt: prepared) }
        // Reopen whatever is now in place, even if the move failed.
        writer = try Self.openWriter(url)
        reader = try SQLiteDatabase(url: url)
        _ = try move.get()
      }
    }
  }
}
