import Foundation

public struct DictionaryInfo: Identifiable, Equatable, Sendable {
  public let id: Int64
  public let title: String
  public let revision: String?
  public var isEnabled: Bool
  public let priority: Int
  public let termCount: Int
  public let metaCount: Int
  public let importedAt: Date?
  /// Nil for imports made before credits were saved.
  public let credits: DictionaryCredits?

  /// Some dictionaries carry their release date in the title: "Jitendex.org [2026-11-23]".
  public static func titleWithoutDate(_ title: String) -> String {
    title.replacing(/\s*\[\d{4}-\d{2}-\d{2}\]$/, with: "")
  }
}

/// Archive fields are untrusted plain text. Only the caller supplies the actual download location.
public struct DictionaryCredits: Codable, Equatable, Sendable {
  public let author: String?
  public let source: String?
  public let licence: String?
  public let attribution: String?
  public let downloadedFrom: URL?
}

public struct ImportProgress: Equatable, Sendable {
  public enum Phase: String, Sendable { case opening, terms, meta, finishing }
  public var title: String
  public var phase: Phase
  public var banksDone: Int
  public var banksTotal: Int
  public var termCount: Int
  public var metaCount: Int

  public init(
    title: String, phase: Phase, banksDone: Int, banksTotal: Int, termCount: Int, metaCount: Int
  ) {
    self.title = title
    self.phase = phase
    self.banksDone = banksDone
    self.banksTotal = banksTotal
    self.termCount = termCount
    self.metaCount = metaCount
  }

  public var fraction: Double {
    banksTotal > 0 ? Double(banksDone) / Double(banksTotal) : 0
  }
}

public struct ImportSummary: Equatable, Sendable {
  public let dictionaryID: Int64
  public let title: String
  public let termCount: Int
  public let metaCount: Int
  public let replaced: Bool
}

public struct PitchInfo: Codable, Equatable, Sendable {
  public let reading: String
  public let positions: [Int]
}

public struct FrequencyInfo: Codable, Equatable, Sendable {
  public let dictionary: String
  public let display: String
}

public struct LookupMatch: Codable, Equatable, Sendable {
  public let id: Int64
  public let expression: String
  public let reading: String
  /// Length of the match in Unicode scalars of the *source* text.
  public let matchLength: Int
  public let matchedText: String
  /// Inflection names, surface form first.
  public let trace: [String]
  public let dictionary: String
  public let score: Int
  public let rules: [String]
  public let defTags: [String]
  public let termTags: [String]
  /// The glossary exactly as it appeared in the dictionary file. Kept as text so
  /// key order survives: CSS shorthand and longhand styles depend on it.
  public var glossaryJSON: String
  public var pitches: [PitchInfo]
  public var frequencies: [FrequencyInfo]
}

public struct LookupResult: Codable, Equatable, Sendable {
  public let scanText: String
  /// Unicode scalar index in the source text where the scan began.
  public let startIndex: Int
  public let durationMs: Double
  public let matches: [LookupMatch]

  public var longestMatch: Int { matches.first?.matchLength ?? 0 }
}

public enum YomitomError: LocalizedError, Equatable {
  case database(String)
  case notADictionary(String)
  case unsupportedFormat(String)
  case damagedArchive(String)
  case notEnoughSpace(neededBytes: Int64)

  public var errorDescription: String? {
    switch self {
    case .database(let message): "Database error: \(message)"
    case .notADictionary(let message): message
    case .unsupportedFormat(let message): message
    case .damagedArchive(let message): message
    case .notEnoughSpace(let bytes):
      "Not enough free disk space. About \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) is needed."
    }
  }
}
