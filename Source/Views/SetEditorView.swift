import Foundation
import OSLog
import SwiftData
import SwiftUI

/// One form for adding a set and for editing a set's details, so both stay
/// in step as fields are added.
struct SetEditorView: View {
  enum Mode {
    case add
    case edit(LegoSet)
  }

  let mode: Mode
  /// Called with a newly added set, after it is inserted.
  var onAdd: (LegoSet) -> Void = { _ in }

  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Query private var allSets: [LegoSet]
  @State private var draft: SetDetailsDraft
  /// The details the form opened with, so saving writes only what changed.
  /// State, so a rebuild after a synced change keeps this session's snapshot.
  @State private var original: SetDetailsDraft
  @State private var saveFailed = false
  @FocusState private var focusedField: Field?
  @State private var photoLookup = PhotoSetLookup()
  @State private var lookupTask: Task<Void, Never>?
  @State private var keepsLookupPhoto = true
  @State private var isFillingFromCatalog = false
  @State private var catalogMessage: String?
  @State private var catalogNeedsKey = false
  @State private var isShowingCamera = false
  @State private var isScanningBox = false
  /// The add form's offer to set up the catalog key, once turned down.
  @AppStorage(SettingsKey.rebrickableKeyTipDismissed) private var keyTipDismissed = false

  private enum Field: Hashable { case name, setNumber, theme, pieces, storageSpot, bags }

  init(mode: Mode, onAdd: @escaping (LegoSet) -> Void = { _ in }) {
    self.mode = mode
    self.onAdd = onAdd
    let opened: SetDetailsDraft
    switch mode {
    case .add: opened = SetDetailsDraft()
    case .edit(let set): opened = SetDetailsDraft(set)
    }
    _original = State(initialValue: opened)
    _draft = State(initialValue: opened)
  }

  private var isAdding: Bool {
    if case .add = mode { return true }
    return false
  }

  /// The settings' services pick up a key added while the sheet is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }

  private var themeChoices: [String] {
    SetDetailsDraft.themeChoices(from: allSets.map(\.theme))
  }

  private var canSave: Bool {
    switch mode {
    case .add: draft.canSave
    case .edit: draft.canSave && draft != original
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        if showsKeyTip {
          keyTip
        }

        if isAdding {
          PhotoLookupSection(
            lookup: photoLookup,
            selectedSetNumber: draft.setNumber,
            keepsPhoto: $keepsLookupPhoto,
            onPhoto: lookUp(photo:),
            onPick: pick,
            onTakePhoto: { isShowingCamera = true }
          )
        }

        Section {
          // The number comes first: with a catalog key, Return fills in the rest.
          LabeledContent("Set number") {
            TextField("Set number", text: $draft.setNumber, prompt: Text("e.g. 75316"))
              .labelsHidden()
              .focused($focusedField, equals: .setNumber)
              .autocorrectionDisabled()
              #if os(iOS)
              .keyboardType(.numbersAndPunctuation)
              .textInputAutocapitalization(.never)
              #endif
              .submitLabel(.next)
              .onSubmit(setNumberSubmitted)
            Button("Fill from Catalog", systemImage: "text.magnifyingglass", action: fillFromCatalog)
              .labelStyle(.iconOnly)
              .buttonStyle(.borderless)
              .disabled(draft.cleaned.setNumber.isEmpty || isFillingFromCatalog)
              .help("Fill in the name, theme and pieces from the catalog")
            if BoxNumberScanner.isAvailable {
              Button("Scan Box", systemImage: "camera.viewfinder") { isScanningBox = true }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Read the set number from the box with the camera")
            }
          }
          LabeledContent("Name") {
            TextField("Name", text: $draft.name, prompt: Text("Required"))
              .labelsHidden()
              .focused($focusedField, equals: .name)
              .submitLabel(.next)
              .onSubmit { focusedField = .theme }
          }
          LabeledContent("Theme") {
            HStack(spacing: 8) {
              TextField("Theme", text: $draft.theme, prompt: Text("e.g. Star Wars"))
                .labelsHidden()
                .focused($focusedField, equals: .theme)
                .submitLabel(.next)
                .onSubmit { focusedField = .pieces }
              if !themeChoices.isEmpty {
                Menu {
                  Picker("Theme", selection: $draft.theme) {
                    ForEach(themeChoices, id: \.self) { Text($0).tag($0) }
                  }
                  .pickerStyle(.inline)
                } label: {
                  Label("Pick a theme", systemImage: "chevron.up.chevron.down")
                    .labelStyle(.iconOnly)
                }
                .menuIndicator(.hidden)
                .fixedSize()
              }
            }
          }
          LabeledContent("Pieces") {
            TextField("Pieces", value: $draft.pieceCount, format: .number, prompt: Text("Optional"))
              .labelsHidden()
              .focused($focusedField, equals: .pieces)
              #if os(iOS)
              .keyboardType(.numberPad)
              #endif
          }
        } footer: {
          VStack(alignment: .leading, spacing: 6) {
            if saveFailed {
              Text("Couldn't save. Try again.")
                .foregroundStyle(BrickPalette.danger)
            }
            if isFillingFromCatalog {
              Text("Looking up the set…")
            } else if let catalogMessage {
              Text(catalogMessage)
            }
            if !draft.cleaned.theme.isEmpty {
              // Shows the brick color the theme gets across the app.
              HStack(spacing: 8) {
                Text("Theme brick")
                BrickTag(theme: draft.cleaned.theme)
              }
            }
          }
          .multilineTextAlignment(.leading)
          .padding(.top, 4)
        }
        .multilineTextAlignment(.trailing)

        Section {
          Picker("Kind of set", selection: $draft.kind) {
            ForEach(SetKind.allCases) { kind in
              Text(kind.title).tag(kind)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          if draft.kind.tracksBags {
            LabeledContent("Bags") {
              TextField("Bags", value: $draft.bagCount, format: .number, prompt: Text("e.g. 8"))
                .labelsHidden()
                .focused($focusedField, equals: .bags)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            }
          }
          LabeledContent("Stored in") {
            TextField("Stored in", text: $draft.storageSpot, prompt: Text("e.g. Blue bin 3"))
              .labelsHidden()
              .focused($focusedField, equals: .storageSpot)
          }
        } header: {
          Text("Collection")
        } footer: {
          Text(draft.kind.explanation)
        }

        if catalogNeedsKey {
          Section {
            NavigationLink("Add Rebrickable Key") { RebrickableKeyForm() }
          }
        }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .background(BrickPalette.baseplate)
      .navigationTitle(isAdding ? "Add Set" : "Edit Set")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(isAdding ? "Add" : "Save", action: save)
            .disabled(!canSave)
        }
      }
    }
    #if os(iOS)
    // Shown from here, not from the photo section's row: a full-screen view
    // presented from inside a form row closes when the row redraws.
    .fullScreenCover(isPresented: $isShowingCamera) {
      CameraPicker(onCapture: lookUp(photo:)) { isShowingCamera = false }
        .ignoresSafeArea()
    }
    .fullScreenCover(isPresented: $isScanningBox) {
      BoxNumberScanner { number in
        isScanningBox = false
        guard let number else { return }
        draft.setNumber = number
        setNumberSubmitted()
      }
      .ignoresSafeArea()
    }
    #endif
    .onDisappear { lookupTask?.cancel() }
    .onChange(of: serviceSettings?.rebrickableKey) { _, key in
      // A key added mid-lookup: finish the lookup with the same photo.
      guard let key, !key.isEmpty, photoLookup.needsCatalogKey, let photo = photoLookup.photoData else { return }
      lookUp(photo: photo)
    }
    #if os(macOS)
    .frame(minWidth: 420, minHeight: 300)
    #endif
  }

  /// Offered once on the add form until there's a key or it's turned down.
  private var showsKeyTip: Bool {
    isAdding && !keyTipDismissed && serviceSettings?.hasRebrickableKey == false
  }

  private var keyTip: some View {
    Section {
      VStack(alignment: .leading, spacing: 6) {
        Text("Fill in sets from the catalog")
          .font(.brick(.headline))
          .foregroundStyle(BrickPalette.ink)
        Text("Add a free Rebrickable key once, and typing a set number fills in its name, theme and pieces. Finding a set from a photo of pieces needs it too.")
          .font(.callout)
          .foregroundStyle(BrickPalette.inkSecondary)
      }
      .multilineTextAlignment(.leading)
      .padding(.vertical, 4)
      NavigationLink("Add Rebrickable Key") { RebrickableKeyForm() }
      Button("Not Now") { keyTipDismissed = true }
    }
  }

  /// Return in the set number field: fills in the details from the catalog
  /// when nothing's been typed yet, else moves on to the name.
  private func setNumberSubmitted() {
    if draft.cleaned.name.isEmpty, serviceSettings?.hasRebrickableKey == true, !draft.cleaned.setNumber.isEmpty {
      // The fill writes the name and theme, so nothing typed meanwhile is lost.
      focusedField = nil
      fillFromCatalog()
    } else {
      focusedField = .name
    }
  }

  private func save() {
    saveFailed = false
    var added: LegoSet?
    var edited: SavedSetState?
    switch mode {
    case .add:
      let newSet = LegoSet(setNumber: "", name: "", theme: "")
      draft.apply(to: newSet)
      modelContext.insert(newSet)
      if keepsLookupPhoto, !photoLookup.candidates.isEmpty, let photoData = photoLookup.photoData {
        let photo = SetPhoto(imageData: photoData, caption: SetPictureRules.piecesCaption)
        modelContext.insert(photo)
        photo.legoSet = newSet
      }
      added = newSet
    case .edit(let set):
      // Deleted while the sheet was open (from the list, or on another
      // device through sync): there's nothing left to write to.
      guard !set.isDeleted, set.modelContext != nil else {
        dismiss()
        return
      }
      edited = SavedSetState(set)
      draft.apply(to: set, changedFrom: original)
    }
    do {
      try modelContext.save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving set details failed: \(error.localizedDescription, privacy: .public)")
      // Keep the sheet open with the draft, so Save can be tried again.
      // Roll back what this save changed, so Cancel leaves the set as it
      // was and a later save elsewhere doesn't write it.
      if let added { modelContext.delete(added) }
      edited?.restore()
      saveFailed = true
      return
    }
    if let added { onAdd(added) }
    dismiss()
  }

  private func lookUp(photo data: Data) {
    let owned = Set(allSets.map(\.setNumber).filter { !$0.isEmpty })
    lookupTask?.cancel()
    lookupTask = Task {
      await photoLookup.look(at: data, services: currentServices, ownedSetNumbers: owned)
    }
  }

  private func pick(_ candidate: SetCandidate) {
    var picked = SetDetailsDraft(candidate.set, existingThemes: themeChoices, kind: draft.kind)
    // A photo match knows the set, not where you keep it or its bags.
    picked.storageSpot = draft.storageSpot
    picked.bagCount = draft.bagCount
    draft = picked
    catalogMessage = nil
  }

  /// Fills the name, theme and pieces from the catalog for the typed number.
  private func fillFromCatalog() {
    // Look up the number as typed, so a variant like "6000-2" isn't swapped
    // for the "-1" set that cleaning the number down to "6000" would find.
    let number = draft.setNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !number.isEmpty else { return }
    focusedField = nil
    isFillingFromCatalog = true
    catalogMessage = nil
    catalogNeedsKey = false
    Task {
      defer { isFillingFromCatalog = false }
      do {
        let found = try await currentServices.catalog.set(number: number)
        // The number may have changed (typed, or a photo match picked)
        // while the lookup ran; then these details belong to another set.
        guard draft.setNumber.trimmingCharacters(in: .whitespacesAndNewlines) == number else { return }
        let filled = SetDetailsDraft(found, existingThemes: themeChoices)
        draft.name = filled.name
        draft.theme = filled.theme
        draft.pieceCount = filled.pieceCount ?? draft.pieceCount
        catalogMessage = "Filled in from Rebrickable."
      } catch ServiceError.notConfigured {
        catalogNeedsKey = true
        // A key that's there but refused (`ServiceError.unauthorized`) reads as not configured too.
        catalogMessage = serviceSettings?.hasRebrickableKey == true
          ? "Rebrickable didn't accept your key. Check it in Settings."
          : "Looking up a set needs your Rebrickable key."
      } catch {
        catalogMessage = PhotoSetLookup.describe(error)
      }
    }
  }
}

/// What saving the editor can change on a set, kept so a failed save can
/// put it back exactly.
private struct SavedSetState {
  let set: LegoSet
  let details: SetDetailsDraft
  let storedKind: String
  let bagCount: Int
  let bagsDone: Int
  let progress: Double
  let instructionsRaw: String
  let instructionsCheckedAt: Date?

  init(_ set: LegoSet) {
    self.set = set
    details = SetDetailsDraft(set)
    storedKind = set.kindRawValue
    bagCount = set.bagCount
    bagsDone = set.bagsDone
    progress = set.buildProgress
    instructionsRaw = set.instructionsRaw
    instructionsCheckedAt = set.instructionsCheckedAt
  }

  func restore() {
    details.restore(set)
    // The stored text, so a kind this build doesn't know survives too.
    set.kindRawValue = storedKind
    // Exactly as they were: putting the old bag count back through
    // `setBagCount` would round the progress to whole bags.
    set.bagCount = bagCount
    set.bagsDone = bagsDone
    set.buildProgress = progress
    // A changed set number clears saved instructions; put them back too.
    set.instructionsRaw = instructionsRaw
    set.instructionsCheckedAt = instructionsCheckedAt
  }
}

#Preview("Add") {
  SetEditorView(mode: .add)
    .modelContainer(PreviewSampleData.container())
}

#Preview("Edit") {
  let container = PreviewSampleData.container()
  if let set = try? container.mainContext.fetch(FetchDescriptor<LegoSet>()).first {
    SetEditorView(mode: .edit(set))
      .modelContainer(container)
  }
}
