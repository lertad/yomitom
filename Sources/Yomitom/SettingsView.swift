import SwiftUI
import YomitomCapture
import YomitomCore

struct SettingsView: View {
  let model: AppModel
  let openSetup: () -> Void

  var body: some View {
    @Bindable var store = model.settings
    Form {
      Section {
        Toggle(isOn: $store.current.isEnabled) {
          RowLabel(
            "Popup dictionary",
            "Hold \(store.current.triggerKey.label) and hover Japanese text anywhere")
        }
        Picker(selection: $store.current.triggerKey) {
          ForEach(TriggerKey.allCases, id: \.self) {
            Text($0.symbol).accessibilityLabel($0.name).tag($0)
          }
        } label: {
          RowLabel(
            "Trigger key",
            store.current.triggerKey == .shift
              ? "Hold slightly longer, as Shift also types capitals"
              : "Held alone, so shortcuts still work")
        }
        .pickerStyle(.segmented)
        LabeledContent {
          Picker("Capture mode", selection: $store.current.captureMode) {
            Text("Auto").tag(CaptureMode.auto)
            Text("Accessibility").tag(CaptureMode.accessibility)
            Text("OCR").tag(CaptureMode.ocr)
          }
          .labelsHidden()
          .pickerStyle(.radioGroup)
          .horizontalRadioGroupLayout()
        } label: {
          RowLabel("Capture mode", "OCR reads pixels where apps don’t expose text")
        }
        SliderRow(
          title: "Scan length", caption: "Characters scanned forward from the cursor",
          value: $store.current.scanLength, range: Settings.scanLengthRange, step: 1)
      }

      Section {
        SliderRow(
          title: "Popup width", value: $store.current.popupWidth, range: Settings.popupWidthRange,
          step: 10)
        SliderRow(
          title: "Popup height", value: $store.current.popupHeight, range: Settings.popupHeightRange,
          step: 10)
        Picker("Popup text size", selection: $store.current.popupTextSize) {
          ForEach(Settings.TextSize.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
        }
        .pickerStyle(.segmented)
        Picker("Theme", selection: $store.current.theme) {
          Text("Auto").tag(Settings.Theme.system)
          Text("Light").tag(Settings.Theme.light)
          Text("Dark").tag(Settings.Theme.dark)
        }
        .pickerStyle(.segmented)
      }

      Section {
        Toggle(
          isOn: Binding {
            model.launchesAtLogin
          } set: {
            model.setLaunchesAtLogin($0)
          }
        ) {
          RowLabel(
            "Launch at login",
            model.loginItemProblem ?? "Start Yomitom in the menu bar when you sign in")
        }
        LabeledContent {
          HStack(spacing: 12) {
            StatusBadge(isGranted: model.permissions.accessibility, text: "Accessibility")
            StatusBadge(
              isGranted: model.permissions.screenRecording, text: "Screen Recording", isOptional: true)
            Button("Permissions…", action: openSetup)
          }
        } label: {
          Text("Permissions")
        }
      }

      DictionariesSection(library: model.library)
    }
    .formStyle(.grouped)
    .frame(width: 580)
    .frame(minHeight: 420, idealHeight: 760)
    .onAppear {
      model.permissions.refresh()
      model.refreshLoginItem()
    }
  }
}

private struct SliderRow: View {
  let title: String
  var caption: String?
  @Binding var value: Int
  let range: ClosedRange<Int>
  let step: Int

  var body: some View {
    LabeledContent {
      HStack(spacing: 10) {
        // Rounded here: giving Slider a step draws a tick mark for every value.
        Slider(
          value: Binding {
            Double(value)
          } set: {
            value = Int(($0 / Double(step)).rounded()) * step
          }, in: Double(range.lowerBound)...Double(range.upperBound)
        )
        .frame(width: 190)
        .accessibilityLabel(title)
        .accessibilityValue(String(value))
        Text(String(value)).monospacedDigit().foregroundStyle(.secondary)
          .frame(width: 32, alignment: .trailing)
      }
    } label: {
      RowLabel(title, caption)
    }
  }
}

private struct DictionariesSection: View {
  let library: DictionaryLibrary
  @State private var showingCredits: DictionaryInfo?
  @State private var pendingDelete: DictionaryInfo?
  @State private var showsRecommended = false

  var body: some View {
    Section {
      LabeledContent {
        HStack {
          Button("Get Recommended…") { showsRecommended = true }
          Button("Import…") { library.chooseAndImport() }.disabled(library.isBusy)
        }
      } label: {
        RowLabel("Dictionaries", "Yomitan format 3 zip files, in order of preference")
      }
      if library.activity != nil || library.notice != nil { LibraryStatus(library: library) }
      if library.dictionaries.isEmpty, !library.isBusy {
        Text("No dictionaries imported yet.").foregroundStyle(.secondary)
      }
      ForEach(library.dictionaries) { dictionary in row(dictionary) }
    }
    .dropDestination(for: URL.self) { urls, _ in
      let zips = urls.filter { $0.pathExtension.lowercased() == "zip" }
      library.importDictionaries(zips)
      return !zips.isEmpty
    }
    .sheet(isPresented: $showsRecommended) {
      RecommendedDictionariesView(library: library) { showsRecommended = false }
    }
    .sheet(item: $showingCredits) { dictionary in
      DictionaryCreditsView(dictionary: dictionary) { showingCredits = nil }
    }
    .confirmationDialog(
      "Delete “\(pendingDelete?.title ?? "")”?",
      isPresented: Binding {
        pendingDelete != nil
      } set: {
        if !$0 { pendingDelete = nil }
      },
      presenting: pendingDelete
    ) { dictionary in
      Button("Delete", role: .destructive) { library.delete(dictionary) }
    } message: { _ in
      Text("All of its entries will be removed. You can import the zip again later.")
    }
  }

  private func row(_ dictionary: DictionaryInfo) -> some View {
    let isFirst = dictionary.id == library.dictionaries.first?.id
    let isLast = dictionary.id == library.dictionaries.last?.id
    return HStack(spacing: 10) {
      RowLabel(dictionary.title, summary(of: dictionary)).lineLimit(1)
      Spacer()
      Group {
        Button("Dictionary Credits", systemImage: "info.circle") { showingCredits = dictionary }
          .help("Dictionary Credits")
          .accessibilityLabel("Credits for \(dictionary.title)")
        Button("Move Up", systemImage: "arrow.up") { library.move(dictionary, by: -1) }
          .disabled(isFirst)
        Button("Move Down", systemImage: "arrow.down") { library.move(dictionary, by: 1) }
          .disabled(isLast)
        Button("Delete", systemImage: "trash") { pendingDelete = dictionary }
          .disabled(library.isBusy)
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.borderless)
      Toggle(
        "Use \(dictionary.title)",
        isOn: Binding {
          dictionary.isEnabled
        } set: {
          library.setEnabled($0, dictionary)
        }
      )
      .labelsHidden()
      .toggleStyle(.switch)
      .controlSize(.small)
    }
  }

  private func summary(of dictionary: DictionaryInfo) -> String {
    var parts: [String] = []
    if dictionary.termCount > 0 { parts.append("\(dictionary.termCount.formatted()) terms") }
    if dictionary.metaCount > 0 {
      parts.append("\(dictionary.metaCount.formatted()) pitch or frequency entries")
    }
    if let revision = dictionary.revision { parts.append(revision) }
    return parts.joined(separator: " · ")
  }
}
