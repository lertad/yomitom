import Foundation
import SwiftUI
import YomitomCore

/// The Japanese dictionaries that Yomitan recommends and Yomitom can show.
///
/// Follows Yomitan's recommended-dictionaries.json and https://yomitan.wiki/dictionaries/.
/// Left out: KANJIDIC, as single-kanji entries aren't supported, and Jiten, as its server
/// refuses downloads from apps.
struct RecommendedDictionary: Identifiable, Equatable, Sendable {
  enum Kind: String, CaseIterable {
    case words = "Words"
    case names = "Names"
    case frequency = "Frequency"
  }

  let name: String
  let kind: Kind
  let summary: String
  let size: String
  let homepage: URL
  let download: URL
  /// Start of the title inside the file, which can go on with a date.
  let titlePrefix: String
  /// Whether new releases keep coming out.
  let isMaintained: Bool

  var id: String { name }

  func installed(in dictionaries: [DictionaryInfo]) -> DictionaryInfo? {
    dictionaries.first { $0.title.hasPrefix(titlePrefix) }
  }

  static let guide = URL(string: "https://yomitan.wiki/dictionaries/#japanese")!

  static let all = [
    RecommendedDictionary(
      name: "Jitendex", kind: .words,
      summary: "Japanese–English, with example sentences and usage notes. Start with this one.",
      size: "39 MB", homepage: URL(string: "https://jitendex.org")!,
      download: URL(
        string:
          "https://github.com/stephenmk/stephenmk.github.io/releases/latest/download/jitendex-yomitan.zip")!,
      titlePrefix: "Jitendex", isMaintained: true),
    RecommendedDictionary(
      name: "JMnedict", kind: .names,
      summary: "Readings of people, places, organisations and other proper names.",
      size: "11 MB",
      homepage: URL(string: "https://github.com/yomidevs/jmdict-yomitan#jmnedict-for-yomitan")!,
      download: URL(
        string: "https://github.com/yomidevs/jmdict-yomitan/releases/latest/download/JMnedict.zip")!,
      titlePrefix: "JMnedict", isMaintained: true),
    RecommendedDictionary(
      name: "BCCWJ", kind: .frequency,
      summary: "How common a word is in books, magazines, newspapers and blogs.",
      size: "19 MB",
      homepage: URL(string: "https://github.com/Kuuuube/yomitan-dictionaries#bccwj-suw-luw-combined")!,
      download: URL(
        string:
          "https://github.com/Kuuuube/yomitan-dictionaries/releases/download/yomitan-permalink/BCCWJ_SUW_LUW_combined.zip"
      )!,
      titlePrefix: "BCCWJ", isMaintained: false),
    RecommendedDictionary(
      name: "JPDB", kind: .frequency,
      summary: "How common a word is in anime, dramas, novels and games.",
      size: "6 MB",
      homepage: URL(string: "https://github.com/Kuuuube/yomitan-dictionaries#jpdb-v22-frequency")!,
      download: URL(
        string:
          "https://github.com/Kuuuube/yomitan-dictionaries/releases/download/yomitan-permalink/JPDB_v2.2_Frequency_Kana.zip"
      )!,
      titlePrefix: "JPDB", isMaintained: false),
  ]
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
      Form {
        ForEach(RecommendedDictionary.Kind.allCases, id: \.self) { kind in
          Section {
            ForEach(RecommendedDictionary.all.filter { $0.kind == kind }) { row($0) }
          } header: {
            VStack(alignment: .leading, spacing: 14) {
              if kind == .words {
                Text("Yomitan’s recommendations for Japanese. Yomitom downloads and installs them for you.")
                  .font(.body).fontWeight(.regular).fixedSize(horizontal: false, vertical: true)
              }
              Text(kind.rawValue)
            }
          }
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
        Link("More on Yomitan’s dictionary page", destination: RecommendedDictionary.guide)
          .help("Download a Japanese dictionary there, then use Import Dictionary…")
        Spacer()
        Button("Done", action: done).keyboardShortcut(.defaultAction)
      }
      .padding(16)
    }
    .frame(width: 540, height: 640)
  }

  private func row(_ dictionary: RecommendedDictionary) -> some View {
    let installed = dictionary.installed(in: library.dictionaries)
    return LabeledContent {
      if library.downloads.first == dictionary {
        ProgressView().controlSize(.small)
      } else if library.downloads.contains(dictionary) {
        Text("Waiting…").foregroundStyle(.secondary)
      } else if installed == nil || dictionary.isMaintained {
        Button(installed == nil ? "Download" : "Get Latest") { library.download(dictionary) }
          .disabled(!library.canDownload)
          .accessibilityLabel("\(installed == nil ? "Download" : "Get latest") \(dictionary.name)")
      } else {
        StatusBadge(isGranted: true, text: "Installed")
      }
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(dictionary.name)
          Link("About", destination: dictionary.homepage).font(.caption)
            .accessibilityLabel("About \(dictionary.name)")
        }
        Group {
          Text(dictionary.summary)
          Text(installed.map { "Installed: \($0.title)" } ?? "\(dictionary.size) download")
        }
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
