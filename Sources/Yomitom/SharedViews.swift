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
  /// Nothing is wrong when it is missing.
  var isOptional = false

  var body: some View {
    Label(text, systemImage: symbol)
      .foregroundStyle(isGranted ? .green : isOptional ? .secondary : .orange)
      .labelStyle(BadgeStyle())
  }

  private var symbol: String {
    if isGranted { return "checkmark.circle.fill" }
    return isOptional ? "minus.circle" : "exclamationmark.triangle.fill"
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
      case .downloading(let name, let fraction):
        HStack(spacing: 12) {
          ProgressView(value: fraction) {
            Text("Downloading \(name)…")
          } currentValueLabel: {
            Text(fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
          }
          Button("Cancel") { library.cancelDownloads() }
        }
      case .importing(let progress?):
        ProgressView(value: progress.fraction) {
          Text("Importing “\(progress.title)”").lineLimit(1)
        } currentValueLabel: {
          Text(description(of: progress)).monospacedDigit()
        }
      case .importing(nil): ProgressView { Text("Opening zip…") }.progressViewStyle(.linear)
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
