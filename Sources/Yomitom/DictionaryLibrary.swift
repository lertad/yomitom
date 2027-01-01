import AppKit
import Observation
import UniformTypeIdentifiers
import YomitomCore

/// The installed dictionaries and any work in progress on them.
///
/// Changes run off the main thread: a change can wait for a running import, and
/// shrinking the file after one takes seconds.
@MainActor @Observable
final class DictionaryLibrary {
  enum Activity: Equatable {
    case downloading(String, Double)
    case importing(ImportProgress?)
    case deleting(String)
  }
  struct Notice: Equatable {
    var text: String
    var isError = false
  }

  @ObservationIgnored let store: DictionaryStore
  private(set) var dictionaries: [DictionaryInfo] = []
  var activity: Activity?
  var notice: Notice?

  /// Recommended dictionaries being fetched, the current one first.
  private(set) var downloads: [RecommendedDictionary] = []
  @ObservationIgnored private(set) var downloadTask: Task<Void, Never>?
  @ObservationIgnored private let fetch: DictionaryDownload.Fetch

  init(store: DictionaryStore, fetch: @escaping DictionaryDownload.Fetch = DictionaryDownload.fetch) {
    self.store = store
    self.fetch = fetch
    reload()
  }

  var isBusy: Bool { activity != nil }

  /// Pitch accent and frequency lists only add to a definition, so they aren't enough alone.
  var canLookUp: Bool { dictionaries.contains { $0.isEnabled && $0.termCount > 0 } }

  func reload() {
    do { dictionaries = try store.dictionaries() } catch { report(error) }
  }

  func setEnabled(_ isEnabled: Bool, _ dictionary: DictionaryInfo) {
    if let index = dictionaries.firstIndex(where: { $0.id == dictionary.id }) {
      dictionaries[index].isEnabled = isEnabled
    }
    change { try $0.setEnabled(isEnabled, dictionaryID: dictionary.id) }
  }

  func move(_ dictionary: DictionaryInfo, by offset: Int) {
    guard let index = dictionaries.firstIndex(where: { $0.id == dictionary.id }),
      dictionaries.indices.contains(index + offset)
    else { return }
    dictionaries.swapAt(index, index + offset)
    let ids = dictionaries.map(\.id)
    change { try $0.reorder(ids) }
  }

  func delete(_ dictionary: DictionaryInfo) {
    guard !isBusy else { return }
    activity = .deleting(dictionary.title)
    Task {
      await change { try $0.delete(dictionaryID: dictionary.id) }.value
      activity = nil
    }
  }

  func chooseAndImport() {
    let panel = NSOpenPanel()
    panel.title = "Import Yomitan Dictionary"
    panel.message = "Choose one or more Yomitan format 3 zip files."
    panel.prompt = "Import"
    panel.allowedContentTypes = [.zip]
    panel.allowsMultipleSelection = true
    if panel.runModal() == .OK { importDictionaries(panel.urls) }
  }

  func importDictionaries(_ urls: [URL]) {
    guard !isBusy, !urls.isEmpty else { return }
    notice = nil
    activity = .importing(nil)
    Task {
      var results = Results()
      for url in urls {
        do { results.imported.append(try await importFile(url)) } catch {
          results.failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
        }
      }
      await finish(results)
    }
  }

  // MARK: Downloads

  /// More can be added while one is on its way, but not during other work.
  var canDownload: Bool { !isBusy || !downloads.isEmpty }

  func download(_ dictionary: RecommendedDictionary) {
    guard canDownload, !downloads.contains(dictionary) else { return }
    downloads.append(dictionary)
    guard downloads.count == 1 else { return }
    notice = nil
    activity = .downloading(dictionary.name, 0)
    downloadTask = Task {
      var results = Results()
      while let next = downloads.first {
        activity = .downloading(next.name, 0)
        do {
          let file = try await fetch(next.download) { fraction in
            Task { @MainActor in
              if case .downloading(next.name, _) = self.activity {
                self.activity = .downloading(next.name, fraction)
              }
            }
          }
          defer { try? FileManager.default.removeItem(at: file) }
          try Task.checkCancellation()
          results.imported.append(try await importFile(file, downloadedFrom: next.download))
        } catch {
          // Cancelling stops the ones that are waiting, too.
          if Task.isCancelled { break }
          results.failures.append("\(next.name): \(error.localizedDescription)")
        }
        downloads.removeFirst()
      }
      downloads = []
      await finish(results)
    }
  }

  func cancelDownloads() { downloadTask?.cancel() }

  // MARK: Work

  private struct Results {
    var imported: [String] = []
    var failures: [String] = []
  }

  /// Returns a description of what was imported.
  private func importFile(_ url: URL, downloadedFrom: URL? = nil) async throws -> String {
    activity = .importing(nil)
    defer { reload() }
    let summary = try await Task.detached { [store] in
      try store.importDictionary(from: url, downloadedFrom: downloadedFrom) { progress in
        Task { @MainActor in
          if case .importing = self.activity { self.activity = .importing(progress) }
        }
      }
    }.value
    let count =
      summary.termCount > 0
      ? "\(summary.termCount.formatted()) terms" : "\(summary.metaCount.formatted()) entries"
    return "“\(summary.title)” (\(count))"
  }

  private func finish(_ results: Results) async {
    // Lets progress already on its way arrive before the bar is removed.
    await Task.yield()
    activity = nil
    if !results.failures.isEmpty {
      notice = Notice(text: "Import failed. \(results.failures.joined(separator: " "))", isError: true)
    } else if !results.imported.isEmpty {
      notice = Notice(text: "Imported \(results.imported.formatted()).")
    }
  }

  @discardableResult
  private func change(_ body: @escaping @Sendable (DictionaryStore) throws -> Void) -> Task<Void, Never> {
    Task {
      do { try await Task.detached { [store] in try body(store) }.value } catch { report(error) }
      reload()
    }
  }

  private func report(_ error: Error) {
    notice = Notice(text: error.localizedDescription, isError: true)
  }
}
