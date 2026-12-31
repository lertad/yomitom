import SwiftUI
import YomitomCore

/// A label with a caption under it, as used on the left of every settings row.
struct RowLabel: View {
  let title: String
  var caption: String?

  init(_ title: String, _ caption: String? = nil) {
    self.title = title
    self.caption = caption
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
      if let caption { Text(caption).font(.caption).foregroundStyle(.secondary) }
    }
  }
}

struct StatusBadge: View {
  let isGranted: Bool
  let text: String

  var body: some View {
    Label(text, systemImage: isGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
      .foregroundStyle(isGranted ? .green : .orange)
      .labelStyle(BadgeStyle())
  }

  private struct BadgeStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
      HStack(spacing: 4) {
        configuration.icon
        configuration.title.foregroundStyle(Color.primary)
      }
      .font(.callout)
      .fixedSize()
    }
  }
}

/// Progress and results of dictionary work. Empty when there is nothing to say.
struct LibraryStatus: View {
  let library: DictionaryLibrary

  var body: some View {
    if let activity = library.activity {
      switch activity {
      case .importing(let progress?):
        ProgressView(value: progress.fraction) {
          Text("Importing “\(progress.title)”").lineLimit(1)
        } currentValueLabel: {
          Text(description(of: progress)).monospacedDigit()
        }
      case .importing(nil): ProgressView { Text("Opening zip…") }.progressViewStyle(.linear)
      case .copying(let fraction):
        ProgressView(value: fraction) { Text("Copying dictionaries…") }
      case .deleting(let title):
        ProgressView { Text("Deleting “\(title)”…").lineLimit(1) }.progressViewStyle(.linear)
      }
    } else if let notice = library.notice {
      Label(
        notice.text,
        systemImage: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
      )
      .foregroundStyle(notice.isError ? .orange : .secondary)
      .font(.callout)
      .fixedSize(horizontal: false, vertical: true)
      .textSelection(.enabled)
    }
  }

  private func description(of progress: ImportProgress) -> String {
    if progress.phase == .finishing { return "Finishing…" }
    return
      "\(progress.banksDone) of \(progress.banksTotal) files · \(progress.termCount.formatted()) terms"
  }
}

/// Shown while the Glaze version runs, because both would react to the same key.
struct PreviousVersionNotice: View {
  let model: AppModel

  var body: some View {
    if model.isPreviousVersionRunning {
      HStack(alignment: .firstTextBaseline) {
        Label {
          Text("The Glaze version of Yomitom is also running, so two popups can appear.")
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        Spacer()
        Button("Quit Glaze Version") { model.quitPreviousVersion() }
      }
    }
  }
}
