import Foundation

/// Splits a term bank (an array of arrays) into raw cells without building an object
/// tree. This keeps the glossary byte-for-byte as published, including key order,
/// and avoids holding a parsed copy of every entry.
struct JSONRowScanner {
  struct Malformed: Error {}

  private let bytes: [UInt8]
  private var position = 0

  init(_ bytes: [UInt8]) {
    self.bytes = bytes
    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { position = 3 }  // UTF-8 byte order mark
  }

  /// Calls `body` with the cells of each inner array. Non-array rows are skipped.
  mutating func forEachRow(_ body: ([Cell]) throws -> Void) throws {
    try expect(UInt8(ascii: "["))
    if consume(UInt8(ascii: "]")) { return try expectEnd() }
    repeat {
      skipSpace()
      if peek == UInt8(ascii: "[") {
        try body(try row())
      } else {
        try skipValue()
      }
    } while consume(UInt8(ascii: ","))
    try expect(UInt8(ascii: "]"))
    try expectEnd()
  }

  struct Cell {
    fileprivate let bytes: ArraySlice<UInt8>

    var raw: String { String(decoding: bytes, as: UTF8.self) }
    private var isString: Bool { bytes.first == UInt8(ascii: "\"") }

    /// The cell as text: strings are unescaped, null is empty, numbers keep their digits.
    var text: String {
      guard isString else { return raw == "null" ? "" : raw }
      let inner = bytes.dropFirst().dropLast()
      if !inner.contains(UInt8(ascii: "\\")) { return String(decoding: inner, as: UTF8.self) }
      let decoded = try? JSONSerialization.jsonObject(with: Data(bytes), options: .fragmentsAllowed)
      return decoded as? String ?? ""
    }

    var integer: Int64? {
      guard !isString else { return nil }
      if let exact = Int64(raw) { return exact }
      return Double(raw).flatMap { $0.isFinite && abs($0) < 9e18 ? Int64($0) : nil }
    }
  }

  private mutating func row() throws -> [Cell] {
    try expect(UInt8(ascii: "["))
    if consume(UInt8(ascii: "]")) { return [] }
    var cells: [Cell] = []
    repeat {
      skipSpace()
      let start = position
      try skipValue()
      cells.append(Cell(bytes: bytes[start..<position]))
    } while consume(UInt8(ascii: ","))
    try expect(UInt8(ascii: "]"))
    return cells
  }

  private var peek: UInt8? { position < bytes.count ? bytes[position] : nil }

  private mutating func skipSpace() {
    while let byte = peek, byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09 {
      position += 1
    }
  }

  private mutating func consume(_ byte: UInt8) -> Bool {
    skipSpace()
    guard peek == byte else { return false }
    position += 1
    return true
  }

  private mutating func expect(_ byte: UInt8) throws {
    guard consume(byte) else { throw Malformed() }
  }

  private mutating func expectEnd() throws {
    skipSpace()
    guard peek == nil else { throw Malformed() }
  }

  private mutating func skipString() throws {
    position += 1
    while let byte = peek {
      position += 1
      if byte == UInt8(ascii: "\\") { position += 1 } else if byte == UInt8(ascii: "\"") { return }
    }
    throw Malformed()
  }

  private mutating func skipValue() throws {
    guard let first = peek else { throw Malformed() }
    switch first {
    case UInt8(ascii: "\""):
      try skipString()
    case UInt8(ascii: "["), UInt8(ascii: "{"):
      var depth = 0
      while let byte = peek {
        switch byte {
        case UInt8(ascii: "\""):
          try skipString()
          continue
        case UInt8(ascii: "["), UInt8(ascii: "{"): depth += 1
        case UInt8(ascii: "]"), UInt8(ascii: "}"): depth -= 1
        default: break
        }
        position += 1
        if depth == 0 { return }
      }
      throw Malformed()
    default:
      let start = position
      while let byte = peek, ![0x2C, 0x5D, 0x7D, 0x20, 0x0A, 0x0D, 0x09].contains(byte) {
        position += 1
      }
      if position == start { throw Malformed() }
    }
  }
}
