import Foundation
import Testing
import YomitomCore

@testable import Yomitom

@MainActor
final class DictionaryLibraryTests {
  private let folder = URL.temporaryDirectory.appending(path: "yomitom-tests-\(UUID().uuidString)")
  private let jitendex = RecommendedDictionary.all[0]
  private let names = RecommendedDictionary.all[1]

  deinit { try? FileManager.default.removeItem(at: folder) }

  private func library(_ fetch: @escaping DictionaryDownload.Fetch) throws -> DictionaryLibrary {
    DictionaryLibrary(store: try DictionaryStore(url: folder.appending(path: "test.db")), fetch: fetch)
  }

  /// A one-word dictionary, as a download would deliver it.
  private nonisolated static func zip(
    _ title: String, in folder: URL, bank: String = "term_bank_1.json",
    rows: String = #"[["猫", "ねこ", "", "", 0, ["cat"], 1, ""]]"#
  ) throws -> URL {
    let source = folder.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try Data(#"{"title": "\#(title)", "format": 3}"#.utf8).write(to: source.appending(path: "index.json"))
    try Data(rows.utf8).write(to: source.appending(path: bank))
    let zip = folder.appending(path: "\(UUID().uuidString).tmp")
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/zip")
    process.arguments = ["-qrX", "-", "."]
    process.currentDirectoryURL = source
    FileManager.default.createFile(atPath: zip.path, contents: nil)
    process.standardOutput = try FileHandle(forWritingTo: zip)
    try process.run()
    process.waitUntilExit()
    return zip
  }

  @Test func downloadsAreInstalledInTurnAndCleanedUp() async throws {
    let folder = folder
    let files = Log<URL>()
    let library = try library { url, onProgress in
      onProgress(0.5)
      let file = try Self.zip(
        url.absoluteString.contains("JMnedict") ? "JMnedict [2026-01-01]" : "Jitendex.org [2026-11-23]",
        in: folder)
      files.append(file)
      return file
    }
    library.download(jitendex)
    library.download(names)
    library.download(names)
    #expect(library.downloads == [jitendex, names])
    await library.downloadTask?.value
    #expect(library.dictionaries.map(\.title) == ["Jitendex.org [2026-11-23]", "JMnedict [2026-01-01]"])
    #expect(jitendex.installed(in: library.dictionaries)?.title == "Jitendex.org [2026-11-23]")
    #expect(names.installed(in: library.dictionaries)?.title == "JMnedict [2026-01-01]")
    #expect(library.dictionaries.map { RecommendedDictionary.download(for: $0) } == [jitendex, names])
    #expect(!library.isBusy && library.downloads.isEmpty && library.notice?.isError == false)
    #expect(files.values.count == 2)
    #expect(!files.values.contains { FileManager.default.fileExists(atPath: $0.path) })
  }

  @Test func oneFailedDownloadDoesNotStopTheNext() async throws {
    let folder = folder
    let library = try library { url, _ in
      if url.absoluteString.contains("jitendex") { throw DictionaryDownload.Refused(status: 503) }
      return try Self.zip("JMnedict", in: folder)
    }
    library.download(jitendex)
    library.download(names)
    await library.downloadTask?.value
    #expect(library.dictionaries.map(\.title) == ["JMnedict"])
    #expect(library.notice?.isError == true)
    #expect(library.notice?.text.contains("Jitendex: The server didn’t provide the file (error 503)") == true)
  }

  @Test func cancellingStopsEverythingQuietly() async throws {
    let library = try library { _, _ in
      try await Task.sleep(for: .seconds(60))
      throw CancellationError()
    }
    library.download(jitendex)
    library.download(names)
    library.cancelDownloads()
    await library.downloadTask?.value
    #expect(library.dictionaries.isEmpty && library.downloads.isEmpty)
    #expect(!library.isBusy && library.canDownload && library.notice == nil)
  }

  @Test func onlyAnEnabledDictionaryWithWordsIsEnoughToLookUp() async throws {
    let folder = folder
    let library = try library { url, _ in
      url.absoluteString.contains("kanjium")
        ? try Self.zip(
          "Kanjium Pitch Accents", in: folder, bank: "term_meta_bank_1.json",
          rows: #"[["猫", "pitch", {"reading":"ねこ","pitches":[{"position":1}]}]]"#)
        : try Self.zip("Jitendex", in: folder)
    }
    #expect(!library.canLookUp)
    library.download(try #require(RecommendedDictionary.all.first { $0.kind == .pitch }))
    await library.downloadTask?.value
    #expect(library.dictionaries.count == 1 && !library.canLookUp)
    library.download(jitendex)
    await library.downloadTask?.value
    #expect(library.canLookUp)
    #expect(try library.store.lookup("猫", at: 0).matches.first?.pitches.first?.positions == [1])
    library.setEnabled(false, library.dictionaries[1])
    #expect(!library.canLookUp)
  }

  @Test func manualImportsDoNotInheritDownloadCreditsByTitle() throws {
    let library = try library { _, _ in throw CancellationError() }
    _ = try library.store.importDictionary(from: Self.zip("Jitendex", in: folder))
    let imported = try #require(try library.store.dictionaries().first)
    #expect(RecommendedDictionary.download(for: imported) == nil)
    _ = try library.store.importDictionary(from: Self.zip("JMnedict Custom", in: folder))
    #expect(try names.installed(in: library.store.dictionaries()) == nil)
  }

  @Test func offlineDocumentationIsAvailable() {
    for name in ["Licence", "JMdict", "JMnedict"] {
      let text = Resources.text("EDRDG/\(name).txt")
      #expect(text.contains("https://www.edrdg.org/"))
      #expect(text.contains("https://creativecommons.org/licenses/by-sa/4.0/"))
    }
  }

  @Test func recommendationsAreDownloadedSecurely() {
    #expect(RecommendedDictionary.all.map(\.name) == ["Jitendex", "JMnedict", "Kanjium Pitch Accents"])
    for dictionary in RecommendedDictionary.all {
      #expect(dictionary.terms.scheme == "https" && !dictionary.credit.isEmpty)
      #expect(dictionary.download.scheme == "https" && dictionary.homepage.scheme == "https")
    }
  }

  /// Uses the network, so only on request: YOMITOM_TEST_DOWNLOADS=1 swift test --filter realDownloads
  @Test(.enabled(if: ProcessInfo.processInfo.environment["YOMITOM_TEST_DOWNLOADS"] != nil))
  func realDownloadsInstall() async throws {
    let progress = Log<Double>()
    let library = try library { url, onProgress in
      try await DictionaryDownload.fetch(url) {
        progress.append($0)
        onProgress($0)
      }
    }
    RecommendedDictionary.all.forEach(library.download)
    await library.downloadTask?.value
    #expect(library.notice?.isError == false, "\(library.notice?.text ?? "")")
    for dictionary in RecommendedDictionary.all {
      let installed = try #require(dictionary.installed(in: library.dictionaries), "\(dictionary.name)")
      #expect(RecommendedDictionary.download(for: installed) == dictionary)
      #expect(installed.credits?.attribution != nil)
      if dictionary.kind == .pitch {
        #expect(installed.metaCount > 0 && installed.termCount == 0)
      }
    }
    #expect(progress.values.contains { $0 > 0.1 && $0 < 0.9 })
  }
}

private final class Log<Value: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: [Value] = []
  var values: [Value] { lock.withLock { stored } }
  func append(_ value: Value) { lock.withLock { stored.append(value) } }
}
