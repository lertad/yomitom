// Headless developer checks. Run `swift run -c release yomitom-dev help`.
import Foundation
import YomitomCore

let arguments = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("\(message)\n".utf8))
  exit(1)
}

do {
  switch arguments.first {
  case "import" where arguments.count == 3:
    let store = try DictionaryStore(url: URL(filePath: arguments[1]))
    let start = Date()
    let summary = try store.importDictionary(from: URL(filePath: arguments[2]))
    print("\(summary) in \(Date().timeIntervalSince(start))s")

  case "copy-previous" where arguments.count == 2:
    guard let previous = PreviousVersion() else { fail("No previous version found") }
    let store = try DictionaryStore(url: URL(filePath: arguments[1]))
    let start = Date()
    try previous.copyDictionaries(into: store)
    for dictionary in try store.dictionaries() { print(dictionary) }
    print("copied in \(Date().timeIntervalSince(start))s")

  case "lookup" where arguments.count == 2:
    // One JSON result per line of standard input, scanning from each character.
    let store = try DictionaryStore(url: URL(filePath: arguments[1]))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    while let line = readLine() {
      for index in line.unicodeScalars.indices.enumerated().map(\.offset) {
        print(String(decoding: try encoder.encode(store.lookup(line, at: index)), as: UTF8.self))
      }
    }

  default:
    print(
      """
      yomitom-dev import <database> <dictionary.zip>
      yomitom-dev copy-previous <database>     copy from the Glaze app (read-only)
      yomitom-dev lookup <database> < text     JSON results for every character
      """)
  }
} catch {
  fail("Error: \(error.localizedDescription)")
}
