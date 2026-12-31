import Foundation

extension DictionaryStore {
  public static let defaultScanLength = 20
  /// Characters to search back through when the pointer position is an estimate.
  static let approximateSlack = 3
  private static let keysPerQuery = 400

  /// Finds the longest dictionary matches starting at `cursorIndex`, a Unicode scalar
  /// index into `text`.
  public func lookup(
    _ text: String, at cursorIndex: Int, scanLength: Int = defaultScanLength, limit: Int = 48
  ) throws -> LookupResult {
    try lookup(Array(text.unicodeScalars), at: cursorIndex, scanLength: scanLength, limit: limit)
  }

  /// For places that never publish where their text is drawn (menus, some web text)
  /// the index is measured, not reported. Also tries slightly earlier starts and keeps
  /// the longest match that still covers the estimated character.
  public func lookupAround(
    _ text: String, at cursorIndex: Int, scanLength: Int = defaultScanLength
  ) throws -> LookupResult {
    let scalars = Array(text.unicodeScalars)
    var best = try lookup(scalars, at: cursorIndex, scanLength: scanLength, limit: 48)
    for back in 1...Self.approximateSlack where cursorIndex - back >= 0 {
      let candidate = try lookup(scalars, at: cursorIndex - back, scanLength: scanLength, limit: 48)
      let coversCursor = candidate.startIndex + candidate.longestMatch > cursorIndex
      if coversCursor, candidate.longestMatch > best.longestMatch { best = candidate }
    }
    return best
  }

  private struct CandidateRef {
    let units: Int
    let candidate: DeinflectionCandidate
  }

  private struct Scored {
    let match: LookupMatch
    let isPrimary: Bool
    let dictionaryPriority: Int
    let sequence: Int
  }

  private func lookup(
    _ scalars: [Unicode.Scalar], at cursorIndex: Int, scanLength: Int, limit: Int
  ) throws -> LookupResult {
    let clock = ContinuousClock.now
    var start = cursorIndex
    // Pointing at a detached voicing mark means the kana before it.
    if start > 0, start < scalars.count, Japanese.isVoicingMark(scalars[start]) { start -= 1 }

    func result(_ scanText: String, _ matches: [LookupMatch]) -> LookupResult {
      let elapsed = clock.duration(to: .now) / .milliseconds(1)
      return LookupResult(scanText: scanText, startIndex: start, durationMs: elapsed, matches: matches)
    }
    func source(_ length: Int) -> String {
      var view = String.UnicodeScalarView()
      view.append(contentsOf: scalars[start..<start + length])
      return String(view)
    }

    guard scalars.indices.contains(start) else { return result("", []) }
    let units = Japanese.scanUnits(scalars, from: start, limit: min(max(scanLength, 1), 40))
    guard !units.isEmpty else { return result("", []) }

    // Every prefix, longest first, as written and in every deinflected form.
    var variants: [Term: [CandidateRef]] = [:]
    for length in stride(from: units.count, through: 1, by: -1) {
      let prefix = Term(units[..<length].flatMap(\.term))
      for candidate in Deinflector.deinflect(prefix) {
        let ref = CandidateRef(units: length, candidate: candidate)
        for term in Set([
          candidate.term, Japanese.katakanaToHiragana(candidate.term),
          Japanese.hiraganaToKatakana(candidate.term),
        ]) {
          variants[term, default: []].append(ref)
        }
      }
    }

    let matches = try read { database in
      var scored = try Self.findTerms(database, keys: variants.keys.map(\.string)).compactMap {
        row -> Scored? in
        guard let (ref, isPrimary) = Self.bestCandidate(for: row, in: variants) else { return nil }
        let length = units[..<ref.units].reduce(0) { $0 + $1.sourceLength }
        return Scored(
          match: LookupMatch(
            id: row.id, expression: row.expression, reading: row.reading, matchLength: length,
            matchedText: source(length), trace: ref.candidate.trace, dictionary: row.dictionary,
            score: row.score, rules: Self.tags(row.rules), defTags: Self.tags(row.defTags),
            termTags: Self.tags(row.termTags), glossaryJSON: "[]", pitches: [], frequencies: []),
          isPrimary: isPrimary, dictionaryPriority: row.priority, sequence: row.sequence)
      }
      scored.sort { a, b in
        if a.match.matchLength != b.match.matchLength { return a.match.matchLength > b.match.matchLength }
        if a.isPrimary != b.isPrimary { return a.isPrimary }
        if a.match.trace.count != b.match.trace.count { return a.match.trace.count < b.match.trace.count }
        if a.match.score != b.match.score { return a.match.score > b.match.score }
        if a.dictionaryPriority != b.dictionaryPriority { return a.dictionaryPriority < b.dictionaryPriority }
        if a.sequence != b.sequence { return a.sequence < b.sequence }
        return a.match.id < b.match.id
      }
      var top = scored.prefix(limit).map(\.match)
      try Self.attachGlossaries(database, to: &top)
      try Self.attachMeta(database, to: &top)
      return top
    }
    return result(source(units.reduce(0) { $0 + $1.sourceLength }), matches)
  }

  // MARK: Terms

  private struct TermRow {
    let id: Int64
    let expression: String
    let reading: String
    let defTags: String
    let rules: String
    let score: Int
    let sequence: Int
    let termTags: String
    let dictionary: String
    let priority: Int
  }

  private static func findTerms(_ database: SQLiteDatabase, keys: [String]) throws -> [TermRow] {
    var found: [Int64: TermRow] = [:]
    // Two indexed queries. CROSS JOIN pins the order so SQLite never starts from the
    // dictionaries table and walks every term.
    for column in ["expression", "reading"] {
      let sql = """
        SELECT t.id, t.expression, t.reading, t.def_tags, t.rules, t.score, t.sequence, t.term_tags,
               d.title, d.priority
        FROM terms t CROSS JOIN dictionaries d ON d.id = t.dict_id
        WHERE d.enabled = 1 AND d.importing = 0 AND t.\(column) IN (\(placeholders))
        """
      for chunk in padded(keys) {
        for row in try database.rows(
          sql, chunk,
          map: { row in
            TermRow(
              id: row.int64(0), expression: row.text(1), reading: row.text(2), defTags: row.text(3),
              rules: row.text(4), score: row.int(5), sequence: row.int(6), termTags: row.text(7),
              dictionary: row.text(8), priority: row.int(9))
          })
        { found[row.id] = row }
      }
    }
    return Array(found.values)
  }

  /// Statements always bind `keysPerQuery` values so one prepared statement is reused.
  private static let placeholders = Array(repeating: "?", count: keysPerQuery).joined(separator: ",")

  private static func padded(_ keys: [String]) -> [[SQLiteDatabase.Value]] {
    stride(from: 0, to: keys.count, by: keysPerQuery).map { start in
      let chunk = keys[start..<min(start + keysPerQuery, keys.count)]
      return chunk.map { .text($0) } + Array(repeating: .null, count: keysPerQuery - chunk.count)
    }
  }

  /// Longest wins, then primary over secondary, then the simplest derivation.
  /// Primary means the written form matched, or a reading reached by deinflection
  /// (こなかった → くる for 来る). A bare reading hit (しない → 市内) is secondary.
  private static func bestCandidate(
    for row: TermRow, in variants: [Term: [CandidateRef]]
  ) -> (CandidateRef, isPrimary: Bool)? {
    var best: (ref: CandidateRef, isPrimary: Bool)?
    let expression = Term(row.expression)
    let reading = Term(row.reading)
    var sources = [(variants[expression] ?? [], true)]
    if !reading.isEmpty, reading != expression { sources.append((variants[reading] ?? [], false)) }

    for (refs, isExpression) in sources {
      for ref in refs where ref.candidate.matches(entryRules: row.rules) {
        let isPrimary = isExpression || !ref.candidate.trace.isEmpty
        guard let current = best else {
          best = (ref, isPrimary)
          continue
        }
        let isBetter =
          ref.units != current.ref.units
          ? ref.units > current.ref.units
          : isPrimary != current.isPrimary
            ? isPrimary : ref.candidate.trace.count < current.ref.candidate.trace.count
        if isBetter { best = (ref, isPrimary) }
      }
    }
    return best.map { ($0.ref, $0.isPrimary) }
  }

  private static func tags(_ value: String) -> [String] {
    value.split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// Fetched only for the entries that will be shown. Glossaries are large, and a
  /// single kana can match thousands of rows.
  private static func attachGlossaries(
    _ database: SQLiteDatabase, to matches: inout [LookupMatch]
  ) throws {
    for index in matches.indices {
      let glossary = try database.rows(
        "SELECT glossary_json FROM terms WHERE id = ?", [.integer(matches[index].id)]
      ) { $0.text(0) }
      matches[index].glossaryJSON = glossary.first ?? "[]"
    }
  }

  // MARK: Pitch and frequency

  private static func attachMeta(
    _ database: SQLiteDatabase, to matches: inout [LookupMatch]
  ) throws {
    struct Meta {
      let mode: String
      let json: String
      let dictionary: String
    }
    let sql = """
      SELECT m.mode, m.data_json, d.title
      FROM term_meta m CROSS JOIN dictionaries d ON d.id = m.dict_id
      WHERE d.enabled = 1 AND d.importing = 0 AND m.expression = ?
      ORDER BY d.priority, m.rowid
      """
    var cache: [String: [Meta]] = [:]
    for index in matches.indices {
      let expression = matches[index].expression
      let metas =
        try cache[expression]
        ?? database.rows(sql, [.text(expression)]) {
          Meta(mode: $0.text(0), json: $0.text(1), dictionary: $0.text(2))
        }
      cache[expression] = metas
      let reading = matches[index].reading.isEmpty ? expression : matches[index].reading
      for meta in metas {
        guard
          let data = try? JSONSerialization.jsonObject(
            with: Data(meta.json.utf8), options: .fragmentsAllowed)
        else { continue }
        if meta.mode == "pitch", let pitch = parsePitch(data, reading: reading) {
          matches[index].pitches.append(pitch)
        } else if meta.mode == "freq", let display = parseFrequency(data, reading: reading) {
          matches[index].frequencies.append(
            FrequencyInfo(dictionary: meta.dictionary, display: display))
        }
      }
    }
  }

  private static func isSameReading(_ a: String, _ b: String) -> Bool {
    Japanese.katakanaToHiragana(a) == Japanese.katakanaToHiragana(b)
  }

  static func parsePitch(_ data: Any, reading: String) -> PitchInfo? {
    guard let object = data as? [String: Any] else { return nil }
    let ownReading = object["reading"] as? String ?? ""
    if !ownReading.isEmpty, !isSameReading(ownReading, reading) { return nil }
    let positions = (object["pitches"] as? [[String: Any]] ?? []).compactMap { $0["position"] as? Int }
    guard !positions.isEmpty else { return nil }
    return PitchInfo(reading: ownReading.isEmpty ? reading : ownReading, positions: positions)
  }

  /// Dictionaries disagree on the shape: a number, a string, `{value, displayValue}`
  /// or `{reading, frequency}` wrapping any of those.
  static func parseFrequency(_ data: Any, reading: String) -> String? {
    if let object = data as? [String: Any] {
      if let ownReading = object["reading"] as? String, let inner = object["frequency"] {
        return isSameReading(ownReading, reading) ? parseFrequency(inner, reading: reading) : nil
      }
      if let display = object["displayValue"] as? String { return display }
      return (object["value"] as? NSNumber).map(formatted)
    }
    if let text = data as? String { return text }
    return (data as? NSNumber).map(formatted)
  }

  private static func formatted(_ number: NSNumber) -> String {
    number.doubleValue.formatted(
      .number.precision(.fractionLength(0...3)).locale(Locale(identifier: "en_US")))
  }
}
