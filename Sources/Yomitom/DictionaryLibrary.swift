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
    case importing(ImportProgress?)
    case copying(Double)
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

  init(store: DictionaryStore) {
    self.store = store
    reload()
  }

  var isBusy: Bool { activity != nil }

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
      var imported: [String] = []
      var failures: [String] = []
      for url in urls {
        activity = .importing(nil)
        do {
          let summary = try await Task.detached { [store] in
            try store.importDictionary(from: url) { progress in
              Task { @MainActor in self.activity = .importing(progress) }
            }
          }.value
          imported.append("“\(summary.title)” (\(summary.termCount.formatted()) terms)")
        } catch {
          failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
        }
        reload()
      }
      // Lets progress already on its way arrive before the bar is removed.
      await Task.yield()
      activity = nil
      notice =
        failures.isEmpty
        ? Notice(text: "Imported \(imported.formatted()).")
        : Notice(text: "Import failed. \(failures.joined(separator: " "))", isError: true)
    }
  }

  /// Returns whether the dictionaries were copied.
  func copy(from previous: PreviousVersion) async -> Bool {
    guard !isBusy else { return false }
    notice = nil
    activity = .copying(0)
    defer {
      activity = nil
      reload()
    }
    do {
      try await Task.detached { [store] in
        try previous.copyDictionaries(into: store) { fraction in
          Task { @MainActor in if case .copying = self.activity { self.activity = .copying(fraction) } }
        }
      }.value
      return true
    } catch {
      report(error)
      return false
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
