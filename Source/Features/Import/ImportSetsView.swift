import Foundation
import NextBagKit
import OSLog
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A sheet for adding many sets at once from a pasted list or a CSV or text
/// file, such as Rebrickable's set list export. Shows which numbers are new
/// before importing, skips sets already in the collection, and fills in
/// names, themes and pieces from Rebrickable when a key is saved.
struct ImportSetsView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Query private var sets: [LegoSet]

  @State private var text = ""
  @State private var kind = SetKind.project
  @State private var fillsFromCatalog = true
  @State private var isChoosingFile = false
  @State private var fileMessage: String?
  @State private var importer = SetListImporter()
  @State private var importTask: Task<Void, Never>?

  /// The settings' services pick up a key added while the sheet is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }
  private var hasCatalogKey: Bool { serviceSettings?.hasRebrickableKey ?? false }

  private var parsed: [ParsedSet] { SetListParser.parse(text) }
  private var ownedNumbers: Set<String> { Set(sets.map { OwnedSetMatcher.normalized($0.setNumber) }) }

  var body: some View {
    let found = self.parsed
    let owned = ownedNumbers
    let newCount = SetListImporter.newSets(found, existingNumbers: sets.map(\.setNumber)).count

    NavigationStack {
      Form {
        listSection
        if !found.isEmpty {
          previewSection(found, owned: owned, newCount: newCount)
        }
        optionsSection
        importSection(newCount: newCount)
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .background(BrickPalette.baseplate)
      .navigationTitle("Import Sets")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(isFinished ? "Done" : "Cancel") {
            importTask?.cancel()
            dismiss()
          }
        }
      }
      .fileImporter(
        isPresented: $isChoosingFile,
        allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]
      ) { result in
        readFile(result)
      }
      .interactiveDismissDisabled(importer.isRunning)
    }
    #if os(macOS)
    .frame(minWidth: 480, idealWidth: 560, minHeight: 560, idealHeight: 680)
    #endif
    .onDisappear { importTask?.cancel() }
  }

  private var isFinished: Bool {
    if case .finished = importer.phase { return true }
    return false
  }

  // MARK: Sections

  private var listSection: some View {
    Section {
      TextEditor(text: $text)
        .font(.body.monospaced())
        .frame(minHeight: 140)
        .autocorrectionDisabled()
        #if os(iOS)
        .textInputAutocapitalization(.never)
        #endif
        .overlay(alignment: .topLeading) {
          if text.isEmpty {
            Text("75316 Mandalorian Starfighter\n10497\n21335-1")
              .font(.body.monospaced())
              .foregroundStyle(BrickPalette.inkSecondary)
              .padding(.top, 8)
              .padding(.leading, 5)
              .allowsHitTesting(false)
              .accessibilityHidden(true)
          }
        }
        .disabled(importer.isRunning)
        .accessibilityLabel("Set numbers")
      HStack(spacing: 12) {
        Button("Choose File", systemImage: "doc") { isChoosingFile = true }
          .buttonStyle(.brick(.yellow))
        if !text.isEmpty {
          Button("Clear", systemImage: "xmark") {
            text = ""
            fileMessage = nil
          }
          .buttonStyle(.brick(.white))
        }
      }
      .disabled(importer.isRunning)
      .padding(.vertical, 4)
      if let fileMessage {
        Text(fileMessage)
          .font(.footnote)
          .foregroundStyle(BrickPalette.inkSecondary)
      }
    } header: {
      Text("Sets to add")
    } footer: {
      Text("Paste set numbers, one per line or separated by commas, with names if you like. Or choose a CSV or text file, such as the set list you can export from Rebrickable.")
    }
  }

  private func previewSection(_ parsed: [ParsedSet], owned: Set<String>, newCount: Int) -> some View {
    Section {
      ForEach(parsed) { item in
        PreviewRow(item: item, isOwned: owned.contains(OwnedSetMatcher.normalized(item.setNumber)))
      }
    } header: {
      Text(previewTitle(total: parsed.count, newCount: newCount))
    }
  }

  private var optionsSection: some View {
    Section {
      Picker("Add as", selection: $kind) {
        ForEach(SetKind.allCases) { kind in
          Text(kind.title).tag(kind)
        }
      }
      if hasCatalogKey {
        Toggle("Fill in details from Rebrickable", isOn: $fillsFromCatalog)
      }
    } header: {
      Text("Import as")
    } footer: {
      Text(optionsFooter)
    }
    .disabled(importer.isRunning)
  }

  private func importSection(newCount: Int) -> some View {
    Section {
      switch importer.phase {
      case .running(let done, let total):
        HStack(spacing: 14) {
          BrickBuildingIndicator()
          ProgressView(value: Double(done), total: Double(max(total, 1))) {
            Text("Adding sets")
              .font(.brick(.subheadline, weight: .bold))
          } currentValueLabel: {
            Text("\(done) of \(total)")
              .monospacedDigit()
          }
          .tint(BrickColor.blue.fill)
        }
        .accessibilityElement(children: .combine)
      case .idle, .finished, .failed:
        Button("Import \(newCount) Sets", systemImage: "square.and.arrow.down") {
          startImport()
        }
        .buttonStyle(.brick(.green))
        .disabled(newCount == 0)
        .padding(.vertical, 4)
      }
      if let result = resultMessage {
        Text(result)
          .font(.callout)
          .foregroundStyle(isFailure ? BrickPalette.danger : BrickPalette.ink)
      }
    }
  }

  // MARK: Text

  private func previewTitle(total: Int, newCount: Int) -> String {
    let found = String(localized: "\(total) sets found")
    let owned = total - newCount
    return owned == 0 ? found : String(localized: "\(found), \(owned) already added")
  }

  private var optionsFooter: String {
    var lines = [kind.explanation]
    if hasCatalogKey, fillsFromCatalog {
      lines.append(String(localized: "Each set's name, theme and pieces come from Rebrickable, about one set a second. Sets it doesn't know are added with their number."))
    } else if !hasCatalogKey {
      lines.append(String(localized: "Add a Rebrickable key in Settings to fill in names, themes and pieces. Without one, sets are added with their number and any name in your list."))
    }
    return lines.joined(separator: " ")
  }

  private var resultMessage: String? {
    switch importer.phase {
    case .finished(let summary): SetListImporter.message(for: summary)
    case .failed(let message): message
    case .idle, .running: nil
    }
  }

  private var isFailure: Bool {
    if case .failed = importer.phase { return true }
    return false
  }

  // MARK: Actions

  private func startImport() {
    let items = parsed
    let catalog: (any SetCatalog)? = hasCatalogKey && fillsFromCatalog ? currentServices.catalog : nil
    let chosenKind = kind
    importTask = Task {
      await importer.importSets(items, kind: chosenKind, catalog: catalog, into: modelContext)
      // The imported sets are in the collection now; clear the list so a
      // second tap can't add them again.
      if case .finished = importer.phase { text = "" }
    }
  }

  private func readFile(_ result: Result<URL, any Error>) {
    switch result {
    case .success(let url):
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let data: Data
      do {
        data = try Data(contentsOf: url)
      } catch {
        Logger(subsystem: "com.goplaysoftware.nextbag", category: "Import")
          .error("Reading an import file failed: \(error.localizedDescription, privacy: .public)")
        fileMessage = String(localized: "That file couldn't be read.")
        return
      }
      guard let contents = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
        fileMessage = String(localized: "That file couldn't be read.")
        return
      }
      let found = SetListParser.parse(contents).count
      guard found > 0 else {
        fileMessage = String(localized: "No set numbers were found in \(url.lastPathComponent).")
        return
      }
      text = SetListParser.combined(text, with: contents)
      fileMessage = String(localized: "\(found) sets found in \(url.lastPathComponent).")
    case .failure:
      fileMessage = String(localized: "That file couldn't be opened.")
    }
  }
}

private struct PreviewRow: View {
  let item: ParsedSet
  let isOwned: Bool

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(SetDetailsDraft.cleanedSetNumber(item.setNumber))
          .font(.brick(.subheadline, weight: .bold))
          .monospacedDigit()
          .foregroundStyle(BrickPalette.ink)
        if let name = item.name {
          Text(name)
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
            .lineLimit(1)
        }
      }
      Spacer(minLength: 8)
      if isOwned {
        BrickTag("Already added", color: .charcoal)
      } else {
        BrickTag("New", color: .green)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

#Preview(traits: .sampleData) {
  ImportSetsView()
    .environment(ServiceSettings())
}
