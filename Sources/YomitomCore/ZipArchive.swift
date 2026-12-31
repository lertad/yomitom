import Compression
import Foundation

/// Read-only zip reader for dictionary files. The archive is memory-mapped and one
/// entry is inflated at a time: Jitendex is about 767 MB uncompressed.
public struct ZipArchive {
  public struct Entry: Sendable {
    public let name: String
    public let uncompressedSize: Int
    let compressedSize: Int
    let method: UInt16
    let crc: UInt32
    let headerOffset: Int
    let isEncrypted: Bool
  }

  /// Real term banks are a few MB. Anything near this is damaged or hostile.
  static let maxEntrySize = 512 * 1024 * 1024

  public let entries: [Entry]
  private let data: Data

  public init(url: URL) throws {
    try self.init(data: Data(contentsOf: url, options: .alwaysMapped))
  }

  init(data: Data) throws {
    self.data = data
    let notZip = YomitomError.damagedArchive("This file is not a readable zip archive.")
    // The end record is 22 bytes plus a comment of up to 65,535 bytes.
    guard data.count >= 22 else { throw notZip }
    var end = data.count - 22
    let lowest = max(0, end - 0xFFFF)
    while end >= lowest, data.uint32(end) != 0x0605_4B50 { end -= 1 }
    guard end >= lowest, let count = data.uint16(end + 10), let start = data.uint32(end + 16)
    else { throw notZip }
    guard start != 0xFFFF_FFFF, count != 0xFFFF else {
      throw YomitomError.damagedArchive("Zip64 archives are not supported.")
    }

    var entries: [Entry] = []
    var offset = Int(start)
    for _ in 0..<count {
      guard data.uint32(offset) == 0x0201_4B50,
        let flags = data.uint16(offset + 8), let method = data.uint16(offset + 10),
        let crc = data.uint32(offset + 16), let compressed = data.uint32(offset + 20),
        let uncompressed = data.uint32(offset + 24), let nameLength = data.uint16(offset + 28),
        let extraLength = data.uint16(offset + 30), let commentLength = data.uint16(offset + 32),
        let header = data.uint32(offset + 42),
        let name = data.slice(offset + 46, count: Int(nameLength))
      else { throw YomitomError.damagedArchive("The zip archive's file list is damaged.") }
      entries.append(
        Entry(
          name: String(decoding: name, as: UTF8.self), uncompressedSize: Int(uncompressed),
          compressedSize: Int(compressed), method: method, crc: crc, headerOffset: Int(header),
          isEncrypted: flags & 1 != 0))
      offset += 46 + Int(nameLength) + Int(extraLength) + Int(commentLength)
    }
    self.entries = entries
  }

  public func read(_ entry: Entry) throws -> [UInt8] {
    let damaged = YomitomError.damagedArchive("“\(entry.name)” in the zip archive is damaged.")
    guard !entry.isEncrypted else {
      throw YomitomError.damagedArchive("The zip archive is password-protected.")
    }
    guard entry.uncompressedSize <= Self.maxEntrySize else { throw damaged }
    guard data.uint32(entry.headerOffset) == 0x0403_4B50,
      let nameLength = data.uint16(entry.headerOffset + 26),
      let extraLength = data.uint16(entry.headerOffset + 28),
      let source = data.slice(
        entry.headerOffset + 30 + Int(nameLength) + Int(extraLength), count: entry.compressedSize)
    else { throw damaged }
    if entry.uncompressedSize == 0 { return [] }

    let output: [UInt8]
    switch entry.method {
    case 0:
      output = Array(source)
    case 8:
      output = [UInt8](unsafeUninitializedCapacity: entry.uncompressedSize) { buffer, count in
        count = source.withUnsafeBytes { raw in
          compression_decode_buffer(
            buffer.baseAddress!, entry.uncompressedSize,
            raw.bindMemory(to: UInt8.self).baseAddress!, raw.count, nil, COMPRESSION_ZLIB)
        }
      }
    default:
      throw YomitomError.damagedArchive("“\(entry.name)” uses an unsupported compression method.")
    }
    guard output.count == entry.uncompressedSize, CRC32.checksum(output) == entry.crc else {
      throw damaged
    }
    return output
  }
}

enum CRC32 {
  private static let table: [UInt32] = (0..<256).map { value in
    (0..<8).reduce(UInt32(value)) { crc, _ in crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
  }

  static func checksum(_ bytes: [UInt8]) -> UInt32 {
    table.withUnsafeBufferPointer { table in
      bytes.withUnsafeBufferPointer { bytes in
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFF_FFFF
      }
    }
  }
}

extension Data {
  fileprivate func slice(_ offset: Int, count length: Int) -> Data? {
    guard offset >= 0, length >= 0, offset <= count - length else { return nil }
    return self[startIndex + offset..<startIndex + offset + length]
  }
  fileprivate func uint16(_ offset: Int) -> UInt16? {
    slice(offset, count: 2).map { $0.reversed().reduce(0) { $0 << 8 | UInt16($1) } }
  }
  fileprivate func uint32(_ offset: Int) -> UInt32? {
    slice(offset, count: 4).map { $0.reversed().reduce(0) { $0 << 8 | UInt32($1) } }
  }
}
