import Foundation

/// Rule-based Japanese deinflector, walking surface form → dictionary form.
///
/// Each rule rewrites a suffix and carries word-class conditions. `requires` is what
/// the inflected form must be for the rule to apply (`any` = no constraint); `yields`
/// is what the result is. A candidate is only valid for an entry whose own
/// conjugation class overlaps the candidate's.
///
/// The rule table is modelled on japanese-transforms.js from Yomitan,
/// Copyright (C) 2024-2026 Yomitan Authors, GPL-3.0-or-later.
/// https://github.com/yomidevs/yomitan
/// Rewritten in Swift for Yomitom with a different structure, January 2027. The Yomitan
/// revision it was first based on was not recorded.
struct Conditions: OptionSet, Hashable, Sendable {
  let rawValue: UInt8
  static let ichidan = Conditions(rawValue: 1 << 0)
  static let godan = Conditions(rawValue: 1 << 1)
  static let suru = Conditions(rawValue: 1 << 2)
  static let kuru = Conditions(rawValue: 1 << 3)
  static let zuru = Conditions(rawValue: 1 << 4)
  /// い-adjectives, including the ない and たい auxiliaries.
  static let adjective = Conditions(rawValue: 1 << 5)
  static let te = Conditions(rawValue: 1 << 6)
  static let masu = Conditions(rawValue: 1 << 7)
  static let any: Conditions = []

  /// Reads a dictionary entry's `rules` field, such as "v1" or "v5 vt".
  init(entryRules: String) {
    var result: Conditions = []
    for tag in entryRules.split(whereSeparator: \.isWhitespace) {
      if tag.hasPrefix("v1") {
        result.insert(.ichidan)
      } else if tag.hasPrefix("v5") {
        result.insert(.godan)
      } else if tag == "vs" {
        result.insert(.suru)
      } else if tag == "vk" {
        result.insert(.kuru)
      } else if tag == "vz" {
        result.insert(.zuru)
      } else if tag == "adj-i" {
        result.insert(.adjective)
      }
    }
    self = result
  }

  init(rawValue: UInt8) { self.rawValue = rawValue }
}

struct DeinflectionCandidate: Equatable {
  let term: Term
  /// Possible word classes; empty when nothing was deinflected.
  let conditions: Conditions
  let trace: [String]

  /// Entries without a conjugation class (nouns, adverbs) never inflect, so a
  /// deinflected candidate must not match them. Otherwise しない, reached from
  /// しなければ, would match every noun read しない (市内, 竹刀…).
  func matches(entryRules: String) -> Bool {
    conditions.isEmpty || !Conditions(entryRules: entryRules).isDisjoint(with: conditions)
  }
}

enum Deinflector {
  private struct Rule: Sendable {
    let suffixIn: Term
    let suffixOut: Term
    let requires: Conditions
    var yields: Conditions
    let name: String
    /// Only valid on raw text. Allowed mid-chain, these stem rules produce absurd
    /// derivations (知らせてく → 知る) that outrank correct shorter matches.
    let initialOnly: Bool
  }

  private static let maxDepth = 8
  private static let maxCandidates = 500

  private static let rules = buildRules()
  private static let bareStemRules = rules.filter(\.suffixIn.isEmpty)
  private static let rulesByLastUnit = Dictionary(
    grouping: rules.filter { !$0.suffixIn.isEmpty }, by: { $0.suffixIn.last! })

  static func deinflect(_ text: String) -> [DeinflectionCandidate] { deinflect(Term(text)) }

  static func deinflect(_ text: Term) -> [DeinflectionCandidate] {
    struct Seen: Hashable {
      let term: Term
      let conditions: Conditions
    }
    let ru: UInt16 = 0x308B  // る
    let initial = DeinflectionCandidate(term: text, conditions: .any, trace: [])
    var results = [initial]
    var seen: Set<Seen> = [Seen(term: text, conditions: .any)]
    var frontier = [initial]

    for _ in 0..<maxDepth where !frontier.isEmpty {
      var next: [DeinflectionCandidate] = []
      for candidate in frontier {
        let bySuffix = candidate.term.last.flatMap { rulesByLastUnit[$0] } ?? []
        for bucket in [bareStemRules, bySuffix] {
          for rule in bucket {
            if rule.initialOnly, !candidate.trace.isEmpty { continue }
            if !candidate.conditions.isEmpty, !rule.requires.isEmpty,
              candidate.conditions.isDisjoint(with: rule.requires)
            {
              continue
            }
            guard candidate.term.hasSuffix(rule.suffixIn) else { continue }
            let stem = candidate.term.dropLast(rule.suffixIn.count)
            // Stops the bare masu-stem rule from appending る for ever.
            if rule.suffixIn.isEmpty, stem.last == ru { continue }
            let term = Term(stem + rule.suffixOut)
            guard !term.isEmpty, term.count <= text.count + 6,
              seen.insert(Seen(term: term, conditions: rule.yields)).inserted
            else { continue }
            let found = DeinflectionCandidate(
              term: term, conditions: rule.yields, trace: candidate.trace + [rule.name])
            results.append(found)
            next.append(found)
            if results.count >= maxCandidates { return results }
          }
        }
      }
      frontier = next
    }
    return results
  }

  private static func buildRules() -> [Rule] {
    var rules: [Rule] = []
    var indexByKey: [String: Int] = [:]
    func add(
      _ suffixIn: String, _ suffixOut: String, _ requires: Conditions, _ yields: Conditions,
      _ name: String, initialOnly: Bool = false
    ) {
      guard suffixIn != suffixOut else { return }
      let key = "\(suffixIn) \(suffixOut) \(requires.rawValue)"
      if let existing = indexByKey[key] {
        rules[existing].yields.formUnion(yields)
      } else {
        indexByKey[key] = rules.count
        rules.append(
          Rule(
            suffixIn: Term(suffixIn), suffixOut: Term(suffixOut), requires: requires,
            yields: yields, name: name, initialOnly: initialOnly))
      }
    }

    // Godan rows: [dict ending, i-row, a-row, e-row, o-row, te-form, ta-form]
    let godan: [[String]] = [
      ["う", "い", "わ", "え", "お", "って", "った"],
      ["く", "き", "か", "け", "こ", "いて", "いた"],
      ["ぐ", "ぎ", "が", "げ", "ご", "いで", "いだ"],
      ["す", "し", "さ", "せ", "そ", "して", "した"],
      ["つ", "ち", "た", "て", "と", "って", "った"],
      ["ぬ", "に", "な", "ね", "の", "んで", "んだ"],
      ["ぶ", "び", "ば", "べ", "ぼ", "んで", "んだ"],
      ["む", "み", "ま", "め", "も", "んで", "んだ"],
      ["る", "り", "ら", "れ", "ろ", "って", "った"],
    ]

    for row in godan {
      let (u, i, a, e, o, te, ta) = (row[0], row[1], row[2], row[3], row[4], row[5], row[6])
      add(te, u, .te, .godan, "-te")
      add(ta, u, .any, .godan, "past")
      add("\(ta)ら", u, .any, .godan, "-tara")
      add("\(ta)り", u, .any, .godan, "-tari")
      add("\(i)ます", u, .masu, .godan, "polite")
      add(i, u, .any, .godan, "masu stem", initialOnly: true)
      add("\(i)やすい", u, .adjective, .godan, "-yasui")
      add("\(i)にくい", u, .adjective, .godan, "-nikui")
      add("\(i)づらい", u, .adjective, .godan, "-zurai")
      add("\(i)がたい", u, .adjective, .godan, "-gatai")
      add("\(a)ん", u, .any, .godan, "negative (colloquial)")
      add("\(a)なきゃ", u, .any, .godan, "-nakya (contracted)")
      add("\(a)なくちゃ", u, .any, .godan, "-nakucha (contracted)")
      add("\(i)たい", u, .adjective, .godan, "-tai")
      add("\(i)たがる", u, .godan, .godan, "-tagaru")
      add("\(i)そう", u, .any, .godan, "-sou")
      add("\(i)すぎる", u, .ichidan, .godan, "-sugiru")
      add("\(i)ながら", u, .any, .godan, "-nagara")
      add("\(i)なさい", u, .any, .godan, "-nasai")
      add("\(a)ない", u, .adjective, .godan, "negative")
      add("\(a)ず", u, .any, .godan, "-zu")
      add("\(a)ずに", u, .any, .godan, "-zu-ni")
      add("\(a)れる", u, .ichidan, .godan, "passive")
      add("\(a)せる", u, .ichidan, .godan, "causative")
      if u != "す" { add("\(a)される", u, .ichidan, .godan, "causative-passive") }
      add("\(e)ば", u, .any, .godan, "-ba")
      add(e, u, .any, .godan, "imperative")
      add("\(e)る", u, .ichidan, .godan, "potential")
      add("\(o)う", u, .any, .godan, "volitional")
    }

    // Ichidan (v1)
    let ichidan: [(String, Conditions, String)] = [
      ("て", .te, "-te"),
      ("た", .any, "past"),
      ("たら", .any, "-tara"),
      ("たり", .any, "-tari"),
      ("ない", .adjective, "negative"),
      ("ず", .any, "-zu"),
      ("ずに", .any, "-zu-ni"),
      ("ます", .masu, "polite"),
      ("たい", .adjective, "-tai"),
      ("たがる", .godan, "-tagaru"),
      ("そう", .any, "-sou"),
      ("すぎる", .ichidan, "-sugiru"),
      ("ながら", .any, "-nagara"),
      ("なさい", .any, "-nasai"),
      ("れば", .any, "-ba"),
      ("ろ", .any, "imperative"),
      ("よ", .any, "imperative"),
      ("よう", .any, "volitional"),
      ("られる", .ichidan, "passive/potential"),
      ("させる", .ichidan, "causative"),
      ("れる", .ichidan, "ra-nuki potential"),
    ]
    for (suffix, condIn, name) in ichidan { add(suffix, "る", condIn, .ichidan, name) }
    add("", "る", .any, .ichidan, "masu stem", initialOnly: true)
    add("やすい", "る", .adjective, .ichidan, "-yasui")
    add("にくい", "る", .adjective, .ichidan, "-nikui")
    add("づらい", "る", .adjective, .ichidan, "-zurai")
    add("がたい", "る", .adjective, .ichidan, "-gatai")
    add("ん", "る", .any, .ichidan, "negative (colloquial)")
    add("なきゃ", "る", .any, .ichidan, "-nakya (contracted)")
    add("なくちゃ", "る", .any, .ichidan, "-nakucha (contracted)")
    add("せん", "する", .any, .suru, "negative (colloquial)")
    add("しなきゃ", "する", .any, .suru, "-nakya (contracted)")
    add("しなくちゃ", "する", .any, .suru, "-nakucha (contracted)")

    // Suru (vs)
    let suru: [(String, Conditions, String)] = [
      ("して", .te, "-te"),
      ("した", .any, "past"),
      ("したら", .any, "-tara"),
      ("したり", .any, "-tari"),
      ("しない", .adjective, "negative"),
      ("せず", .any, "-zu"),
      ("せずに", .any, "-zu-ni"),
      ("します", .masu, "polite"),
      ("したい", .adjective, "-tai"),
      ("しよう", .any, "volitional"),
      ("しろ", .any, "imperative"),
      ("せよ", .any, "imperative"),
      ("すれば", .any, "-ba"),
      ("される", .ichidan, "passive"),
      ("させる", .ichidan, "causative"),
      ("できる", .ichidan, "potential"),
      ("し", .any, "masu stem"),
      ("しそう", .any, "-sou"),
      ("しすぎる", .ichidan, "-sugiru"),
      ("しながら", .any, "-nagara"),
      ("しなさい", .any, "-nasai"),
    ]
    for (suffix, condIn, name) in suru { add(suffix, "する", condIn, .suru, name) }

    // Kuru (vk), kana and kanji writings
    let kuruKana: [(String, Conditions, String)] = [
      ("きて", .te, "-te"),
      ("きた", .any, "past"),
      ("きたら", .any, "-tara"),
      ("きたり", .any, "-tari"),
      ("こない", .adjective, "negative"),
      ("こず", .any, "-zu"),
      ("こずに", .any, "-zu-ni"),
      ("きます", .masu, "polite"),
      ("きたい", .adjective, "-tai"),
      ("こよう", .any, "volitional"),
      ("こい", .any, "imperative"),
      ("くれば", .any, "-ba"),
      ("こられる", .ichidan, "passive/potential"),
      ("こさせる", .ichidan, "causative"),
      ("き", .any, "masu stem"),
    ]
    for (suffix, condIn, name) in kuruKana { add(suffix, "くる", condIn, .kuru, name) }
    let kuruKanji: [(String, Conditions, String)] = [
      ("来て", .te, "-te"),
      ("来た", .any, "past"),
      ("来たら", .any, "-tara"),
      ("来たり", .any, "-tari"),
      ("来ない", .adjective, "negative"),
      ("来ず", .any, "-zu"),
      ("来ます", .masu, "polite"),
      ("来たい", .adjective, "-tai"),
      ("来よう", .any, "volitional"),
      ("来い", .any, "imperative"),
      ("来れば", .any, "-ba"),
      ("来られる", .ichidan, "passive/potential"),
      ("来させる", .ichidan, "causative"),
      ("来", .any, "masu stem"),
    ]
    for (suffix, condIn, name) in kuruKanji { add(suffix, "来る", condIn, .kuru, name) }

    // Zuru (vz), e.g. 信ずる
    let zuru: [(String, Conditions, String)] = [
      ("じて", .te, "-te"),
      ("じた", .any, "past"),
      ("じない", .adjective, "negative"),
      ("じます", .masu, "polite"),
      ("じよう", .any, "volitional"),
      ("ずれば", .any, "-ba"),
      ("じられる", .ichidan, "passive/potential"),
      ("じさせる", .ichidan, "causative"),
      ("じ", .any, "masu stem"),
    ]
    for (suffix, condIn, name) in zuru { add(suffix, "ずる", condIn, .zuru, name) }

    // I-adjectives
    let adjective: [(String, Conditions, String)] = [
      ("くない", .adjective, "negative"),
      ("かった", .any, "past"),
      ("かったら", .any, "-tara"),
      ("かったり", .any, "-tari"),
      ("くて", .any, "-te"),
      ("ければ", .any, "-ba"),
      ("そう", .any, "-sou"),
      ("すぎる", .ichidan, "-sugiru"),
      ("かろう", .any, "volitional"),
    ]
    for (suffix, condIn, name) in adjective { add(suffix, "い", condIn, .adjective, name) }
    // Stem-completion rules: only valid on raw surface text. Allowing them
    // mid-chain lets absurd derivations (e.g. 知らせてく→…→知る) outrank
    // correct shorter matches.
    add("く", "い", .any, .adjective, "adverbial", initialOnly: true)
    add("さ", "い", .any, .adjective, "nominalizing -sa", initialOnly: true)

    // Polite chains
    add("ました", "ます", .any, .masu, "polite past")
    add("ません", "ます", .any, .masu, "polite negative")
    add("ませんでした", "ます", .any, .masu, "polite past negative")
    add("まして", "ます", .any, .masu, "polite -te")
    add("ましょう", "ます", .any, .masu, "polite volitional")

    // Progressive / auxiliary contractions back to te-form
    add("ている", "て", .ichidan, .te, "progressive")
    add("でいる", "で", .ichidan, .te, "progressive")
    add("てる", "て", .ichidan, .te, "progressive (contracted)")
    add("でる", "で", .ichidan, .te, "progressive (contracted)")
    add("ておる", "て", .godan, .te, "progressive (humble)")
    add("でおる", "で", .godan, .te, "progressive (humble)")
    add("ておく", "て", .godan, .te, "-te oku")
    add("でおく", "で", .godan, .te, "-te oku")
    add("とく", "て", .godan, .te, "-toku (contracted)")
    add("どく", "で", .godan, .te, "-doku (contracted)")
    add("ちゃう", "て", .godan, .te, "-chau (contracted)")
    add("じゃう", "で", .godan, .te, "-jau (contracted)")
    add("ちまう", "て", .godan, .te, "-chimau (contracted)")
    add("じまう", "で", .godan, .te, "-jimau (contracted)")

    // Irregular 行く te/ta forms
    add("行って", "行く", .te, .godan, "-te")
    add("いって", "いく", .te, .godan, "-te")
    add("行った", "行く", .any, .godan, "past")
    add("いった", "いく", .any, .godan, "past")
    add("行ったら", "行く", .any, .godan, "-tara")
    add("いったら", "いく", .any, .godan, "-tara")
    add("行ったり", "行く", .any, .godan, "-tari")
    add("いったり", "いく", .any, .godan, "-tari")

    return rules
  }
}
