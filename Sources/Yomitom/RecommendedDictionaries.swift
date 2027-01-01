import Foundation
import SwiftUI
import YomitomCore

/// Independently maintained downloads reviewed for source and licence. No files are bundled.
struct RecommendedDictionary: Identifiable, Equatable, Sendable {
  enum Kind: String {
    case words = "Words"
    case names = "Names"
    case pitch = "Pitch accent"
  }

  let name: String
  let kind: Kind
  let summary: String
  let credit: String
  let terms: URL
  let size: String
  let homepage: URL
  let download: URL
  /// Whether new releases keep coming out.
  let isMaintained: Bool

  var id: String { name }

  func installed(in dictionaries: [DictionaryInfo]) -> DictionaryInfo? {
    dictionaries.first { dictionary in
      let title = DictionaryInfo.titleWithoutDate(dictionary.title)
      return title == name || (kind == .words && title == "Jitendex.org")
    }
  }

  static let shareAlike = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!
  static let examples = URL(string: "https://creativecommons.org/licenses/by/2.0/fr/")!

  /// A manually imported zip can have any title. Only attach our licence links
  /// to downloads that came from the corresponding catalogue URL.
  static func download(for dictionary: DictionaryInfo) -> Self? {
    all.first { $0.download == dictionary.credits?.downloadedFrom }
  }

  static let all = [
    RecommendedDictionary(
      name: "Jitendex", kind: .words,
      summary: "Japanese–English, with example sentences and usage notes. Start with this one.",
      credit: "Stephen Kraus · JMdict by EDRDG · Examples from Tatoeba",
      terms: URL(string: "https://jitendex.org/pages/legal.html")!,
      size: "39 MB", homepage: URL(string: "https://jitendex.org")!,
      download: URL(
        string:
          "https://github.com/stephenmk/stephenmk.github.io/releases/latest/download/jitendex-yomitan.zip")!,
      isMaintained: true),
    RecommendedDictionary(
      name: "JMnedict", kind: .names,
      summary: "Readings of people, places, organisations and other proper names.",
      credit: "EDRDG · Yomitan edition by yomidevs",
      terms: URL(string: "https://www.edrdg.org/edrdg/licence.html")!,
      size: "11 MB",
      homepage: URL(string: "https://github.com/yomidevs/jmdict-yomitan#jmnedict-for-yomitan")!,
      download: URL(
        string: "https://github.com/yomidevs/jmdict-yomitan/releases/latest/download/JMnedict.zip")!,
      isMaintained: true),
    RecommendedDictionary(
      name: "Kanjium Pitch Accents", kind: .pitch,
      summary: "Adds pitch patterns to definitions. Install a word dictionary first.",
      credit: "Pitch notation by Uros Ozvatic · Converted by toasted-nutbread",
      terms: URL(string: "https://github.com/mifunetoshiro/kanjium#readme")!,
      size: "1 MB",
      homepage: URL(string: "https://github.com/toasted-nutbread/yomichan-pitch-accent-dictionary")!,
      download: URL(
        string: "https://github.com/yomidevs/yomitan/raw/dictionaries/kanjium_pitch_accents.zip")!,
      isMaintained: false),
  ]
}

struct DictionarySourceLinks: View {
  let dictionary: RecommendedDictionary

  var body: some View {
    HStack(spacing: 10) {
      Link("Source", destination: dictionary.homepage)
        .accessibilityLabel("Source for \(dictionary.name)")
      Link("CC BY-SA 4.0", destination: RecommendedDictionary.shareAlike)
      if dictionary.kind == .words {
        Link("Examples · CC BY 2.0 FR", destination: RecommendedDictionary.examples)
      }
      Link("Terms", destination: dictionary.terms)
        .accessibilityLabel("Terms for \(dictionary.name)")
    }
    .font(.caption)
  }
}

/// Downloads to a temporary file, which the caller removes. Nothing but the request for the
/// file is sent, and no cookies or cache are kept.
enum DictionaryDownload {
  typealias Fetch = @Sendable (URL, @escaping @Sendable (Double) -> Void) async throws -> URL

  struct Refused: LocalizedError {
    let status: Int
    var errorDescription: String? { "The server didn’t provide the file (error \(status))." }
  }

  static let fetch: Fetch = { url, onProgress in
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    let (file, response) = try await session.download(from: url, delegate: Watcher(onProgress))
    if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
      try? FileManager.default.removeItem(at: file)
      throw Refused(status: status)
    }
    return file
  }

  /// The async download call doesn't report bytes to its delegate, but its task has a Progress.
  private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?
    init(_ onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
      observation = task.progress.observe(\.fractionCompleted) { [onProgress] progress, _ in
        onProgress(progress.fractionCompleted)
      }
    }
  }
}

/// Shown as a sheet over Settings and Setup.
struct RecommendedDictionariesView: View {
  let library: DictionaryLibrary
  let done: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 5) {
        Text("Recommended Dictionaries").font(.title2.bold())
        Text("Each dictionary is maintained independently and has its own licence.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 20).padding(.vertical, 14)
      Form {
        ForEach(RecommendedDictionary.all) { dictionary in
          Section(dictionary.kind.rawValue) { row(dictionary) }
        }
      }
      .formStyle(.grouped)
      Divider()
      // Outside the list, so that progress is never scrolled out of sight.
      if library.activity != nil || library.notice != nil {
        LibraryStatus(library: library)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding([.horizontal, .top], 16)
      }
      HStack {
        Menu("EDRDG Documents") {
          ForEach(["Licence", "JMdict", "JMnedict"], id: \.self) { name in
            Button(name) {
              NSWorkspace.shared.open(Resources.url("EDRDG/\(name).txt"))
            }
          }
        }
        .fixedSize()
        Text("Use Get Latest regularly for Jitendex and JMnedict.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button("Done", action: done).keyboardShortcut(.defaultAction)
      }
      .padding(16)
    }
    .frame(width: 540, height: 640)
  }

  private func row(_ dictionary: RecommendedDictionary) -> some View {
    let installed = dictionary.installed(in: library.dictionaries)
    let action = installed == nil ? "Download" : dictionary.isMaintained ? "Get Latest" : "Download Again"
    return LabeledContent {
      if library.downloads.first == dictionary {
        ProgressView().controlSize(.small)
      } else if library.downloads.contains(dictionary) {
        Text("Waiting…").foregroundStyle(.secondary)
      } else if installed?.credits == nil || dictionary.isMaintained {
        Button(action) { library.download(dictionary) }
          .disabled(!library.canDownload)
          .accessibilityLabel("\(action) \(dictionary.name)")
      } else {
        StatusBadge(isGranted: true, text: "Installed")
      }
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(dictionary.name).fontWeight(.medium)
        Group {
          Text(dictionary.summary)
          Text(dictionary.credit)
          Text(installed.map { "Installed: \($0.title)" } ?? "\(dictionary.size) download")
        }
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        DictionarySourceLinks(dictionary: dictionary).padding(.top, 3)
      }
    }
  }
}
