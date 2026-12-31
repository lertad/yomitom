import Foundation

/// Terms are compared as UTF-16 code units, never as Swift `String`s. Swift string
/// equality is canonical, so it would treat distinct kanji (compatibility forms)
/// as the same key.
typealias Term = [UInt16]

extension Term {
  init(_ string: String) { self = Array(string.utf16) }
  var string: String { String(decoding: self, as: UTF16.self) }

  func hasSuffix(_ suffix: Term) -> Bool {
    suffix.count <= count && self[(count - suffix.count)...].elementsEqual(suffix)
  }
}

enum Japanese {
  static func katakanaToHiragana(_ term: Term) -> Term {
    term.map { unit in
      switch unit {
      case 0x30A1...0x30F6: unit - 0x60
      case 0x30FD: 0x309D  // ヽ → ゝ
      case 0x30FE: 0x309E  // ヾ → ゞ
      default: unit
      }
    }
  }

  static func hiraganaToKatakana(_ term: Term) -> Term {
    term.map { unit in
      switch unit {
      case 0x3041...0x3096: unit + 0x60
      case 0x309D: 0x30FD
      case 0x309E: 0x30FE
      default: unit
      }
    }
  }

  static func katakanaToHiragana(_ string: String) -> String {
    katakanaToHiragana(Term(string)).string
  }

  /// True when the scalar can be part of a Japanese word.
  static func isScannable(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x3041...0x309E,  // hiragana, combining voicing marks, iteration marks
      0x30A1...0x30FA, 0x30FC...0x30FE,  // katakana, long vowel and iteration marks
      0x3005...0x3007,  // 々 〆 〇
      0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x20000...0x2FFFF,  // kanji
      0xFF66...0xFF9F:  // half-width katakana
      true
    default: false
    }
  }

  static func isVoicingMark(_ scalar: Unicode.Scalar) -> Bool {
    [0x3099, 0x309A, 0xFF9E, 0xFF9F].contains(scalar.value)
  }

  /// One searchable character plus how many source scalars it came from.
  struct ScanUnit: Equatable {
    let term: Term
    let sourceLength: Int
  }

  /// Normalises text from `start`, stopping at the first non-Japanese character.
  /// Composes decomposed kana (か + ゛, common in file names) and widens half-width
  /// katakana (ｶﾞ) while remembering how much source text each unit covers.
  static func scanUnits(_ scalars: [Unicode.Scalar], from start: Int, limit: Int) -> [ScanUnit] {
    var units: [ScanUnit] = []
    var index = start
    while index < scalars.count, units.count < limit, isScannable(scalars[index]) {
      var base = scalars[index]
      if (0xFF66...0xFF9D).contains(base.value) {
        base = halfWidthKatakana[Int(base.value - 0xFF66)]
      }
      var length = 1
      if index + 1 < scalars.count, isVoicingMark(scalars[index + 1]) {
        let isVoiced = [0x3099, 0xFF9E].contains(scalars[index + 1].value)
        let mark: Unicode.Scalar = isVoiced ? "\u{3099}" : "\u{309A}"
        var combined = String.UnicodeScalarView()
        combined.append(base)
        combined.append(mark)
        let composed = String(combined).precomposedStringWithCanonicalMapping.unicodeScalars
        if composed.count == 1, let only = composed.first {
          base = only
          length = 2
        }
      }
      units.append(ScanUnit(term: Term(String(base)), sourceLength: length))
      index += length
    }
    return units
  }

  /// Full-width equivalents of U+FF66...U+FF9D in order.
  private static let halfWidthKatakana = Array(
    "ヲァィゥェォャュョッーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン"
      .unicodeScalars)
}
