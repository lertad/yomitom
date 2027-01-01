import SwiftUI
import YomitomCore

struct DictionaryCreditsView: View {
  let dictionary: DictionaryInfo
  let done: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text("Dictionary Credits").font(.title2.bold())
          Text(verbatim: dictionary.title).font(.headline)
          if let edition = RecommendedDictionary.download(for: dictionary) {
            VStack(alignment: .leading, spacing: 6) {
              Text(edition.credit)
              DictionarySourceLinks(dictionary: edition)
            }
            Divider()
          }
          if let credits = dictionary.credits {
            if let author = credits.author { field("Author", author) }
            if let source = credits.source { field("Source", source) }
            if let licence = credits.licence { field("Licence", licence) }
            if let attribution = credits.attribution { field("Attribution", attribution) }
            if credits.licence == nil && credits.attribution == nil && credits.downloadedFrom == nil {
              Text(
                "No licence or attribution was included in the dictionary index. Check with the publisher before sharing."
              )
              .foregroundStyle(.secondary)
            }
          } else {
            Text(
              "This dictionary was installed before credits were saved. Import its zip again or download it again to see any credits it includes."
            )
            .foregroundStyle(.secondary)
          }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
      }
      Divider()
      HStack {
        Spacer()
        Button("Done", action: done).keyboardShortcut(.defaultAction)
      }
      .padding(16)
    }
    .frame(width: 500, height: 420)
  }

  // Never interpret archive metadata as markup or clickable URLs.
  private func field(_ name: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(name).font(.headline)
      Text(verbatim: value).fixedSize(horizontal: false, vertical: true)
    }
  }
}
