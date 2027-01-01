import SwiftUI
import YomitomCore

/// First launch, and later the Permissions… window.
struct SetupView: View {
  let model: AppModel
  let openSettings: () -> Void
  let openDebug: () -> Void
  let done: () -> Void
  @State private var showsRecommended = false

  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section {
          EmptyView()
        } header: {
          Text(
            "Hold \(model.settings.current.triggerKey.label) and hover over Japanese text anywhere on your Mac to see its reading, pitch accent, frequency, and definition."
          )
          .font(.body).foregroundStyle(.primary).textCase(nil)
          .fixedSize(horizontal: false, vertical: true)
        }
        accessibility
        screenRecording
        dictionaries
      }
      .formStyle(.grouped)
      Divider()
      HStack {
        Button("Open Settings…", action: openSettings)
        Button("Try It in the Debug Window", action: openDebug)
        Spacer()
        Button("Done", action: done).keyboardShortcut(.defaultAction)
      }
      .padding(16)
    }
    .frame(width: 560, height: 580)
    .onAppear { model.permissions.refresh() }
    .sheet(isPresented: $showsRecommended) {
      RecommendedDictionariesView(library: model.library) { showsRecommended = false }
    }
  }

  private var accessibility: some View {
    let isGranted = model.permissions.accessibility
    return Section {
      step(
        "1. Accessibility access", isDone: isGranted,
        "Lets Yomitom read the text under your cursor and watch for the \(model.settings.current.triggerKey.name) key."
      )
      if !isGranted {
        HStack {
          Button("Grant Access") { model.permissions.request(.accessibility) }
            .buttonStyle(.borderedProminent)
          Button("Open System Settings") { model.permissions.openSystemSettings(.accessibility) }
          Spacer()
          Text("Continues by itself once granted.").font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private var screenRecording: some View {
    let isGranted = model.permissions.screenRecording
    return Section {
      step(
        "2. Screen Recording", isDone: isGranted,
        "Lets Yomitom read text in images, PDFs, subtitles and games, where apps don’t expose it. The picture is read on your Mac and never saved. Everything else works without this.",
        pending: "Optional", isOptional: true)
      if !isGranted {
        HStack {
          Button("Grant Access") { model.permissions.request(.screenRecording) }
          Button("Open System Settings") { model.permissions.openSystemSettings(.screenRecording) }
          Spacer()
          if model.permissions.askedForScreenRecording {
            Button("Relaunch Yomitom") { model.relaunch() }
              .help("macOS only applies this permission when an app starts")
          }
        }
      }
    }
  }

  private var dictionaries: some View {
    let count = model.library.dictionaries.count
    let canLookUp = model.library.canLookUp
    return Section {
      step(
        "3. Dictionaries", isDone: canLookUp,
        canLookUp
          ? "\(count) installed. Add, reorder or remove them in Settings."
          : count > 0
            ? "No installed dictionary with definitions is turned on. Pitch accent and frequency dictionaries only add to one. Get Jitendex, or turn yours on in Settings."
            : "Yomitom needs at least one Yomitan format 3 dictionary, such as Jitendex. Yomitom can download the ones Yomitan recommends.",
        pending: count > 0 ? "No definitions" : "None yet")
      if model.library.activity != nil || model.library.notice != nil {
        LibraryStatus(library: model.library)
      }
      if !model.library.isBusy {
        HStack {
          if !canLookUp {
            Button("Get Recommended Dictionaries…") { showsRecommended = true }
              .buttonStyle(.borderedProminent)
          } else {
            Button("Get Recommended Dictionaries…") { showsRecommended = true }
          }
          Button("Import Dictionary…") { model.library.chooseAndImport() }
        }
      }
    }
  }

  private func step(
    _ title: String, isDone: Bool, _ explanation: String, pending: String = "Needed",
    isOptional: Bool = false
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(title).font(.headline)
        Spacer()
        StatusBadge(isGranted: isDone, text: isDone ? "Ready" : pending, isOptional: isOptional)
      }
      Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}
