import Foundation
import NextBagKit
import OSLog
import SwiftData
import SwiftUI

/// One form for adding a set and for editing a set's details, so both stay
/// in step as fields are added.
struct SetEditorView: View {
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
  @FocusState private var focusedField: SetEditorField?
  @State private var photoLookup = PhotoSetLookup()
  @State private var lookupTask: Task<Void, Never>?
  @State private var keepsLookupPhoto = true
  @State private var catalogFill = CatalogDetailsFill()
  @State private var photoInput = PhotoInput()
  @State private var isScanningBox = false
  /// The add form's offer to set up the catalog key, once turned down.
  @AppStorage(SettingsKey.rebrickableKeyTipDismissed) private var keyTipDismissed = false

  init(mode: Mode, onAdd: @escaping (LegoSet) -> Void = { _ in }) {
    self.mode = mode
    self.onAdd = onAdd
    let opened = mode.openingDraft
    _original = State(initialValue: opened)
    _draft = State(initialValue: opened)
  }

  private var isAdding: Bool { mode.isAdding }

  /// The settings' services pick up a key added while the sheet is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }

  private var themeChoices: [String] {
    SetDetailsDraft.themeChoices(from: allSets.map(\.theme))
  }

  private var canSave: Bool {
    isAdding ? draft.canSave : draft.canSave && draft != original
  }

  var body: some View {
    NavigationStack {
      Form {
        if showsKeyTip {
          CatalogKeyTip { keyTipDismissed = true }
        }

        if mode.offersPhotoLookup {
          PhotoLookupSection(
            lookup: photoLookup,
            selectedSetNumber: draft.setNumber,
            keepsPhoto: $keepsLookupPhoto,
            photoInput: photoInput,
            onPick: pick
          )
        }

        SetDetailsFields(
          draft: $draft,
          focusedField: $focusedField,
          themeChoices: themeChoices,
          saveFailed: saveFailed,
          isFillingFromCatalog: catalogFill.isFilling,
          catalogMessage: catalogFill.message,
          onSubmitNumber: setNumberSubmitted,
          onFillFromCatalog: fillFromCatalog,
          onScanBox: { isScanningBox = true }
        )

        SetCollectionFields(draft: $draft, focusedField: $focusedField)

        if catalogFill.needsKey {
          Section {
            NavigationLink("Add Rebrickable Key") { ServiceKeyForm(.rebrickable) }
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
    // On the form, not the photo section's row: a full-screen view
    // presented from inside a form row closes when the row redraws.
    .photoInput(photoInput) { photo in
      lookUp(photo: photo)
      return .used
    }
    #if os(iOS)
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
    case .add, .addPrefilled, .moveFromWishlist:
      let newSet = LegoSet(setNumber: "", name: "", theme: "")
      draft.apply(to: newSet)
      modelContext.insert(newSet)
      mode.wishlistMove?.stage(into: newSet, in: modelContext)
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
      if mode.wishlistMove != nil {
        // Also brings back the wishlist entry the move deleted.
        modelContext.rollback()
      } else if let added {
        modelContext.delete(added)
      }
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
    catalogFill.clearMessage()
  }

  /// Fills the name, theme and pieces from the catalog for the typed number.
  private func fillFromCatalog() {
    // Look up the number as typed, so a variant like "6000-2" isn't swapped
    // for the "-1" set that cleaning the number down to "6000" would find.
    let number = draft.setNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !number.isEmpty else { return }
    focusedField = nil
    let catalog = currentServices.catalog
    let hasKey = serviceSettings?.hasRebrickableKey == true
    Task {
      guard let filled = await catalogFill.details(for: number, from: catalog, hasKey: hasKey, existingThemes: themeChoices),
            // The number may have changed (typed, or a photo match picked)
            // while the lookup ran; then these details belong to another set.
            draft.setNumber.trimmingCharacters(in: .whitespacesAndNewlines) == number else { return }
      draft.name = filled.name
      draft.theme = filled.theme
      draft.pieceCount = filled.pieceCount ?? draft.pieceCount
      catalogFill.markFilled()
    }
  }
}

#Preview("Add", traits: .sampleData) {
  SetEditorView(mode: .add)
}

#Preview("Edit", traits: .sampleData) {
  @Previewable @Query(sort: \LegoSet.name) var sets: [LegoSet]
  if let set = sets.first {
    SetEditorView(mode: .edit(set))
  }
}
