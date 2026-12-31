import Foundation
import SQLite3

/// Copies dictionaries out of the Glaze-built Yomitom. The old files are opened
/// read-only and never changed, so that app keeps working.
public struct PreviousVersion: Sendable {
  public static let bundleIdentifier = "app.glaze.macos.pznc7hzy-local"

  public let folder: URL
  var databaseURL: URL { folder.appending(path: "yomitom.db") }
  var settingsURL: URL { folder.appending(path: "settings.json") }

  /// Nil when the old app's data isn't on this Mac.
  public init?(
    folder: URL = .applicationSupportDirectory.appending(path: PreviousVersion.bundleIdentifier)
  ) {
    self.folder = folder
    guard FileManager.default.fileExists(atPath: databaseURL.path) else { return nil }
  }

  public func settings() -> [String: Any] {
    guard let data = try? Data(contentsOf: settingsURL) else { return [:] }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
  }

  public func dictionaryTitles() -> [String] {
    guard let database = try? SQLiteDatabase(url: databaseURL, readOnly: true) else { return [] }
    return
      (try? database.rows("SELECT title FROM dictionaries ORDER BY priority, id") { $0.text(0) }) ?? []
  }

  /// Blocking. Uses SQLite's backup API, which is consistent even while the old app
  /// has the database open; copying the file alone would miss its write-ahead log.
  public func copyDictionaries(
    into store: DictionaryStore, onProgress: @Sendable (Double) -> Void = { _ in }
  ) throws {
    guard try store.dictionaries().isEmpty else { throw YomitomError.dictionariesAlreadyPresent }
    let size = (try? FileManager.default.attributesOfItem(atPath: databaseURL.path)[.size]) as? Int64
    try DictionaryStore.requireFreeSpace((size ?? 0) + 100_000_000, at: store.url)

    let partial = store.url.appendingPathExtension("copying")
    func removePartial() {
      for suffix in ["", "-wal", "-shm", "-journal"] {
        try? FileManager.default.removeItem(atPath: partial.path + suffix)
      }
    }
    removePartial()
    defer { removePartial() }

    let source = try SQLiteDatabase(url: databaseURL, readOnly: true)
    let target = try SQLiteDatabase(url: partial)
    guard let backup = sqlite3_backup_init(target.handle, "main", source.handle, "main") else {
      throw target.lastError
    }
    var status = SQLITE_OK
    var retries = 0
    repeat {
      status = sqlite3_backup_step(backup, 4096)
      let total = sqlite3_backup_pagecount(backup)
      if total > 0 {
        onProgress(1 - Double(sqlite3_backup_remaining(backup)) / Double(total))
      }
      if status == SQLITE_BUSY || status == SQLITE_LOCKED {
        retries += 1
        if retries > 100 { break }
        sqlite3_sleep(50)
      }
    } while status == SQLITE_OK || status == SQLITE_BUSY || status == SQLITE_LOCKED
    guard sqlite3_backup_finish(backup) == SQLITE_OK, status == SQLITE_DONE else {
      throw YomitomError.database("could not copy the previous dictionaries")
    }

    // Prove the copy is complete before putting it in place.
    for table in ["dictionaries", "terms", "term_meta"] {
      let count = "SELECT COUNT(*) FROM \(table)"
      guard try source.integer(count) == target.integer(count) else {
        throw YomitomError.database("the copied dictionaries are incomplete")
      }
    }
    // Folds the write-ahead log into the file so it can be moved on its own.
    try target.execute("PRAGMA journal_mode = DELETE")
    target.close()
    try store.replaceDatabase(with: partial)
  }
}
