import Foundation
import SQLite3

/// Minimal SQLite wrapper. Not thread-safe: `DictionaryStore` serialises access.
final class SQLiteDatabase {
  private(set) var handle: OpaquePointer?
  private var cached: [String: Statement] = [:]

  init(url: URL, readOnly: Bool = false) throws {
    let flags =
      (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
      | SQLITE_OPEN_NOMUTEX
    guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK else {
      let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open file"
      sqlite3_close_v2(handle)
      handle = nil
      throw YomitomError.database(message)
    }
    sqlite3_busy_timeout(handle, 5000)
  }

  deinit { close() }

  func close() {
    cached.removeAll()
    sqlite3_close_v2(handle)
    handle = nil
  }

  var lastError: YomitomError {
    .database(handle.map { String(cString: sqlite3_errmsg($0)) } ?? "database is closed")
  }

  func execute(_ sql: String) throws {
    guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw lastError }
  }

  /// Returns a reusable prepared statement, reset and ready to bind.
  func prepare(_ sql: String) throws -> Statement {
    if let statement = cached[sql] {
      statement.reset()
      return statement
    }
    var pointer: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &pointer, nil) == SQLITE_OK, let pointer else {
      throw lastError
    }
    let statement = Statement(pointer: pointer)
    cached[sql] = statement
    return statement
  }

  func run(_ sql: String, _ values: Value...) throws {
    let statement = try prepare(sql)
    try statement.bind(values)
    while try step(statement) {}
    statement.reset()
  }

  func step(_ statement: Statement) throws -> Bool {
    switch sqlite3_step(statement.pointer) {
    case SQLITE_ROW: return true
    case SQLITE_DONE: return false
    default:
      let error = lastError
      statement.reset()
      throw error
    }
  }

  func rows<T>(_ sql: String, _ values: [Value] = [], map: (Statement) throws -> T) throws -> [T] {
    let statement = try prepare(sql)
    defer { statement.reset() }
    try statement.bind(values)
    var result: [T] = []
    while try step(statement) { result.append(try map(statement)) }
    return result
  }

  func integer(_ sql: String, _ values: Value...) throws -> Int64? {
    try rows(sql, values) { $0.int64(0) }.first
  }

  func transaction<T>(_ body: () throws -> T) throws -> T {
    try execute("BEGIN IMMEDIATE")
    do {
      let result = try body()
      try execute("COMMIT")
      return result
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }

  enum Value {
    case integer(Int64)
    case text(String)
    case null
  }

  final class Statement {
    let pointer: OpaquePointer
    init(pointer: OpaquePointer) { self.pointer = pointer }
    deinit { sqlite3_finalize(pointer) }

    func reset() {
      sqlite3_reset(pointer)
      sqlite3_clear_bindings(pointer)
    }

    func bind(_ values: [Value]) throws {
      for (offset, value) in values.enumerated() {
        let index = Int32(offset + 1)
        let status: Int32
        switch value {
        case .integer(let number): status = sqlite3_bind_int64(pointer, index, number)
        case .null: status = sqlite3_bind_null(pointer, index)
        case .text(var string):
          // SQLITE_TRANSIENT: SQLite copies the bytes before this closure returns.
          let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
          status = string.withUTF8 { buffer in
            buffer.withMemoryRebound(to: CChar.self) {
              // An empty string can have a nil base address, which would bind NULL.
              sqlite3_bind_text(pointer, index, $0.baseAddress ?? emptyText, Int32($0.count), transient)
            }
          }
        }
        guard status == SQLITE_OK else { throw YomitomError.database("cannot bind value \(index)") }
      }
    }

    func int64(_ column: Int32) -> Int64 { sqlite3_column_int64(pointer, column) }
    func int(_ column: Int32) -> Int { Int(int64(column)) }
    func isNull(_ column: Int32) -> Bool { sqlite3_column_type(pointer, column) == SQLITE_NULL }
    func text(_ column: Int32) -> String {
      guard let bytes = sqlite3_column_text(pointer, column) else { return "" }
      let count = Int(sqlite3_column_bytes(pointer, column))
      return String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self)
    }
    func optionalText(_ column: Int32) -> String? { isNull(column) ? nil : text(column) }
  }
}

nonisolated(unsafe) private let emptyText: UnsafePointer<CChar> = {
  let pointer = UnsafeMutablePointer<CChar>.allocate(capacity: 1)
  pointer.initialize(to: 0)
  return UnsafePointer(pointer)
}()
