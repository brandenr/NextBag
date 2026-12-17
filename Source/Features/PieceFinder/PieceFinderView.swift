import Foundation
import NextBagKit
import SwiftData
import SwiftUI

/// "Which of my sets is this piece from?": photograph a loose piece, or type
/// its part number, and see which of the sets in the collection have it.
/// Shown as a sheet; it has its own navigation stack and Done button.
struct PieceFinderView: View {
  /// Called with the set the user picks from the results, after which the
  /// sheet closes. Nil shows the results without making them tappable.
  var onSelect: ((LegoSet) -> Void)?
  /// A part to look up as the sheet opens, such as one Visual Intelligence saw.
  var initialPartNumber: String?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Query(sort: \LegoSet.name) private var allSets: [LegoSet]
  @State private var model = PieceFinderModel()
  @State private var searchTask: Task<Void, Never>?
  @State private var partNumber = ""
  /// The part the sheet opened for has been looked up (or replaced by the
  /// person), so it isn't searched again.
  @State private var initialPartHandled = false
  @State private var photoInput = PhotoInput()
  @FocusState private var isTypingNumber: Bool

  init(initialPartNumber: String? = nil, onSelect: ((LegoSet) -> Void)? = nil) {
    self.initialPartNumber = initialPartNumber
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
    // On the screen, not a form row: a full-screen view presented from
    // inside a row closes when the row redraws. A newer pick, a typed
    // search or leaving the screen cancels a photo still loading, so a slow
    // photo never replaces the search the person asked for since.
    .photoInput(photoInput) { photo in
      lookUp(photo: photo)
      return .used
    }
    // Runs again when a key is added, so the part waiting in the field gets
    // looked up then.
    .task(id: hasKey) { searchInitialPart() }
    .onDisappear {
      photoInput.cancel()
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
      NavigationLink("Add Rebrickable Key") { ServiceKeyForm(.rebrickable) }
    }
  }

  private var photoSection: some View {
    Section {
      Text("Photograph one loose piece, close up on a plain background. Printed pieces and stickers narrow it down best.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      PhotoSourceButtons(input: photoInput, libraryTitle: "Choose Photo")
        .disabled(isLooking || !hasKey)
        .padding(.vertical, 4)
      if photoInput.loadFailed {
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
        NavigationLink("Check Rebrickable Key") { ServiceKeyForm(.rebrickable) }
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

  /// Fills in the part the sheet opened for, and looks it up once a key is
  /// there, unless the person has typed another number or started a search.
  private func searchInitialPart() {
    guard let initialPartNumber, !initialPartHandled else { return }
    if partNumber.isEmpty { partNumber = initialPartNumber }
    guard hasKey else { return }
    initialPartHandled = true
    guard partNumber == initialPartNumber, model.phase == .idle else { return }
    searchTypedNumber()
  }

  private func searchTypedNumber() {
    guard !isLooking, PieceFinder.cleanedPartNumber(partNumber) != nil else { return }
    let text = partNumber
    let owned = ownedSetNumbers
    let current = currentServices
    isTypingNumber = false
    photoInput.cancel()
    searchTask?.cancel()
    searchTask = Task {
      await model.search(partNumber: text, services: current, ownedSetNumbers: owned)
    }
  }
}

/// One owned set that has the piece: its picture, name, number and theme.
private struct OwnedMatchRow: View {
  let set: LegoSet
  let match: OwnedPieceMatch
  let showsChevron: Bool

  private var why: String {
    guard let piece = match.matchedPieces.first else { return String(localized: "Has this piece") }
    return String(localized: "Has \(piece)")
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
