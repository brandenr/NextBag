import Foundation
import PhotosUI
import SwiftData
import SwiftUI

/// "Which of my sets is this piece from?": photograph a loose piece, or type
/// its part number, and see which of the sets in the collection have it.
/// Shown as a sheet; it has its own navigation stack and Done button.
struct PieceFinderView: View {
  /// Called with the set the user picks from the results, after which the
  /// sheet closes. Nil shows the results without making them tappable.
  var onSelect: ((LegoSet) -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Query(sort: \LegoSet.name) private var allSets: [LegoSet]
  @State private var model = PieceFinderModel()
  @State private var searchTask: Task<Void, Never>?
  @State private var photoTask: Task<Void, Never>?
  @State private var partNumber = ""
  @State private var pickerItem: PhotosPickerItem?
  @State private var photoLoadFailed = false
  @State private var isShowingCamera = false
  @FocusState private var isTypingNumber: Bool

  init(onSelect: ((LegoSet) -> Void)? = nil) {
    self.onSelect = onSelect
  }

  /// The settings' services pick up a key added while the sheet is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }
  private var hasKey: Bool { serviceSettings?.hasRebrickableKey ?? true }
  private var isLooking: Bool { model.phase == .looking }

  /// Sets that can be checked: in the collection, not waiting to be
  /// deleted, and with a set number to look up.
  private var checkableSets: [LegoSet] {
    allSets.filter { set in
      !set.setNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && pendingDeletes?.isHidden(set.persistentModelID) != true
    }
  }

  private var ownedSetNumbers: Set<String> { Set(checkableSets.map(\.setNumber)) }

  var body: some View {
    NavigationStack {
      Form {
        if !hasKey {
          keySection
        }
        photoSection
        numberSection
        if model.phase != .idle {
          resultsSection
        }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .background(BrickPalette.baseplate)
      .multilineTextAlignment(.leading)
      .navigationTitle("Find a Piece's Set")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    #if os(iOS)
    // Shown from the screen, not from a form row: a full-screen view
    // presented from inside a row closes when the row redraws.
    .fullScreenCover(isPresented: $isShowingCamera) {
      CameraPicker(onCapture: lookUp(photo:)) { isShowingCamera = false }
        .ignoresSafeArea()
    }
    #endif
    .onChange(of: pickerItem) { _, item in
      guard let item else { return }
      photoTask?.cancel()
      photoTask = Task { await loadPicked(item) }
    }
    .onDisappear {
      photoTask?.cancel()
      searchTask?.cancel()
    }
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 520)
    #endif
  }

  // MARK: Sections

  private var keySection: some View {
    Section {
      Text("Add your Rebrickable key in Settings to look up which of your sets have a piece.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      NavigationLink("Add Rebrickable Key") { RebrickableKeyForm() }
    }
  }

  private var photoSection: some View {
    Section {
      Text("Photograph one loose piece, close up on a plain background. Printed pieces and stickers narrow it down best.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      HStack(spacing: 12) {
        #if os(iOS)
        if CameraPicker.isAvailable {
          Button("Take Photo", systemImage: "camera") { isShowingCamera = true }
            .buttonStyle(.brick(.blue))
        }
        #endif
        PhotosPicker(selection: $pickerItem, matching: .images) {
          Label("Choose Photo", systemImage: "photo")
        }
        .buttonStyle(.brick(.yellow))
      }
      .disabled(isLooking || !hasKey)
      .padding(.vertical, 4)
      if photoLoadFailed {
        Text("That photo couldn't be loaded.")
          .font(.footnote)
          .foregroundStyle(BrickPalette.danger)
      }
    } header: {
      Text("From a photo")
    }
  }

  private var numberSection: some View {
    Section {
      HStack(spacing: 12) {
        TextField("Part number, like 3001", text: $partNumber)
          .focused($isTypingNumber)
          .autocorrectionDisabled()
          #if os(iOS)
          .textInputAutocapitalization(.never)
          #endif
          .submitLabel(.search)
          .onSubmit(searchTypedNumber)
        Button("Look Up", action: searchTypedNumber)
          .buttonStyle(.brick(.green))
          .disabled(isLooking || !hasKey || PieceFinder.cleanedPartNumber(partNumber) == nil)
      }
    } header: {
      Text("Or by part number")
    } footer: {
      Text("Most pieces have their number molded on them, often underneath. Rebrickable and BrickLink numbers both work.")
    }
  }

  private var resultsSection: some View {
    Section {
      switch model.phase {
      case .idle:
        EmptyView()
      case .looking:
        HStack(spacing: 14) {
          BrickBuildingIndicator()
          Text("Looking through your sets…")
            .font(.brick(.subheadline, weight: .semibold))
            .foregroundStyle(BrickPalette.ink)
        }
        .padding(.vertical, 6)
      case .finished:
        finishedResults
      }
    } header: {
      Text(model.matches.isEmpty ? "Results" : "In your sets")
    }
  }

  @ViewBuilder
  private var finishedResults: some View {
    if !model.spottedPieces.isEmpty {
      LabeledContent("Looks like") {
        Text(model.spottedPieces.map(\.name).joined(separator: " or "))
          .multilineTextAlignment(.trailing)
      }
      .font(.callout)
    }
    if let message = model.message {
      Text(message)
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      if model.needsCatalogKey, hasKey {
        // A key is saved but Rebrickable turned it down.
        NavigationLink("Check Rebrickable Key") { RebrickableKeyForm() }
      }
    }
    ForEach(model.matches) { match in
      ForEach(owners(of: match)) { set in
        resultRow(set, match: match)
      }
    }
  }

  @ViewBuilder
  private func resultRow(_ set: LegoSet, match: OwnedPieceMatch) -> some View {
    if let onSelect {
      // Plain style, so a tap picks only this row.
      Button {
        onSelect(set)
        dismiss()
      } label: {
        OwnedMatchRow(set: set, match: match, showsChevron: true)
      }
      .buttonStyle(.plain)
      .accessibilityHint("Opens the set")
    } else {
      OwnedMatchRow(set: set, match: match, showsChevron: false)
    }
  }

  private func owners(of match: OwnedPieceMatch) -> [LegoSet] {
    PieceFinder.owned(checkableSets, matching: match, setNumber: \.setNumber)
  }

  // MARK: Actions

  private func lookUp(photo data: Data) {
    let owned = ownedSetNumbers
    let current = currentServices
    isTypingNumber = false
    searchTask?.cancel()
    searchTask = Task {
      await model.look(at: data, services: current, ownedSetNumbers: owned)
    }
  }

  private func searchTypedNumber() {
    guard !isLooking, PieceFinder.cleanedPartNumber(partNumber) != nil else { return }
    let text = partNumber
    let owned = ownedSetNumbers
    let current = currentServices
    isTypingNumber = false
    photoTask?.cancel()
    searchTask?.cancel()
    searchTask = Task {
      await model.search(partNumber: text, services: current, ownedSetNumbers: owned)
    }
  }

  private func loadPicked(_ item: PhotosPickerItem) async {
    pickerItem = nil
    photoLoadFailed = false
    let data = try? await item.loadTransferable(type: Data.self)
    // A newer pick, a typed search or leaving the screen cancels this load,
    // so a slow photo never replaces the search the person asked for since.
    guard !Task.isCancelled else { return }
    if let data {
      lookUp(photo: data)
    } else {
      photoLoadFailed = true
    }
  }
}

/// One owned set that has the piece: its picture, name, number and theme.
private struct OwnedMatchRow: View {
  let set: LegoSet
  let match: OwnedPieceMatch
  let showsChevron: Bool

  private var why: String {
    guard let piece = match.matchedPieces.first else { return "Has this piece" }
    return "Has \(piece)"
  }

  var body: some View {
    HStack(spacing: 12) {
      SetThumbnail(set: set)

      VStack(alignment: .leading, spacing: 4) {
        Text(set.name.isEmpty ? "Untitled set" : set.name)
          .font(.brick(.subheadline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
        HStack(spacing: 6) {
          Text("#\(set.setNumber)")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(BrickPalette.inkSecondary)
          if !set.theme.isEmpty {
            BrickTag(theme: set.theme)
          }
        }
        Text(why)
          .font(.caption)
          .foregroundStyle(BrickPalette.inkSecondary)
          .lineLimit(2)
      }
      Spacer(minLength: 0)
      if showsChevron {
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(BrickPalette.inkSecondary)
          .accessibilityHidden(true)
      }
    }
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}
