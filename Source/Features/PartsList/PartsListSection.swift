import Foundation
import NextBagKit
import SwiftUI

/// Missing-piece marks on a parts list: what's marked now and how to save a
/// change. Only an owned set has them.
struct MissingPiecesMarking {
  /// Reads the stored marks each time, so two quick changes in a row each
  /// start from the latest marks rather than from the last redraw.
  var current: () -> MissingParts
  /// Saves new marks. False when the save failed.
  var save: (MissingParts) -> Bool

  var missing: MissingParts { current() }
}

/// Any set's parts list by its number: loads the list from the catalog when
/// asked and shows it grouped (parts, then stickers, then printed parts).
/// With `marking`, as on an owned set's page, the user can also mark how many
/// of each piece are missing; without it, as for a set from the catalog, the
/// list is read only.
///
/// Place it inside a `Form` or `List`. It adds a "Parts List" section and
/// one section per group, so modifiers belong on the form, not on this view.
struct PartsListSection: View {
  let setNumber: String
  var marking: MissingPiecesMarking?

  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @State private var loader = SetPartsLoader()
  @State private var missingOnly = false
  @State private var saveFailed = false

  init(setNumber: String, marking: MissingPiecesMarking? = nil) {
    self.setNumber = setNumber
    self.marking = marking
  }

  /// The settings' services pick up a key added while the page is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }

  /// The loader holds something for the current number.
  private var isCurrent: Bool { loader.isShowing(setNumber: setNumber) }

  private var hasSetNumber: Bool {
    !setNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    summarySection
    if isCurrent, loader.phase == .loaded {
      let missing = marking?.missing ?? MissingParts()
      let groups = PartsListRules.groups(for: loader.parts, missing: missing, missingOnly: marking != nil && missingOnly)
      if groups.isEmpty, marking != nil {
        Section {
          Text("No pieces are marked missing.")
            .font(.callout)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      ForEach(groups) { group in
        Section {
          ForEach(group.lines) { line in
            PartRow(
              line: line,
              missing: marking == nil ? nil : missing.count(for: line.key),
              onChange: marking == nil ? nil : { setMissing($0, for: line) }
            )
          }
        } header: {
          HStack {
            Text(group.kind.title)
            Spacer()
            Text("\(group.pieceCount) pieces")
              .monospacedDigit()
          }
        }
      }
    }
  }

  private var summarySection: some View {
    Section {
      if isCurrent {
        switch loader.phase {
        case .idle:
          loadPrompt
        case .loading:
          HStack(spacing: 14) {
            BrickBuildingIndicator()
            Text("Loading the parts list…")
              .font(.brick(.subheadline, weight: .semibold))
              .foregroundStyle(BrickPalette.ink)
          }
          .padding(.vertical, 6)
        case .loaded:
          loadedSummary
        case .failed:
          if let message = loader.message {
            Text(message)
              .font(.callout)
              .foregroundStyle(BrickPalette.inkSecondary)
          }
          if loader.needsCatalogKey {
            NavigationLink("Add Rebrickable Key") { ServiceKeyForm(.rebrickable) }
          }
          if hasSetNumber {
            Button("Try Again", systemImage: "arrow.clockwise", action: load)
              .buttonStyle(.brick(.yellow))
              .padding(.vertical, 4)
          }
        }
      } else {
        loadPrompt
      }
      if saveFailed {
        Text("The missing pieces couldn't be saved. Try again.")
          .font(.footnote)
          .foregroundStyle(BrickPalette.danger)
      }
    } header: {
      Text("Parts List")
    }
  }

  @ViewBuilder
  private var loadedSummary: some View {
    if let marking {
      let missingPieces = PartsListRules.missingPieces(in: loader.parts, missing: marking.missing)
      Text(PartsListRules.summary(missingPieces: missingPieces))
        .font(.brick(.headline))
        .foregroundStyle(missingPieces > 0 ? BrickPalette.danger : BrickPalette.ink)
        .contentTransition(.numericText(value: Double(missingPieces)))
      Toggle("Show missing only", isOn: $missingOnly)
    } else {
      Text("\(PartsListRules.totalPieces(in: loader.parts)) pieces")
        .font(.brick(.headline))
        .foregroundStyle(BrickPalette.ink)
        .monospacedDigit()
    }
  }

  @ViewBuilder
  private var loadPrompt: some View {
    let marked = marking?.missing.totalPieces ?? 0
    if marked > 0 {
      Text(PartsListRules.summary(missingPieces: marked))
        .font(.brick(.headline))
        .foregroundStyle(BrickPalette.danger)
    }
    if hasSetNumber {
      Group {
        if marking != nil {
          Text("See every piece in the set, stickers and printed parts too, and mark the ones that are missing.")
        } else {
          Text("See every piece in the set, stickers and printed parts too.")
        }
      }
      .font(.callout)
      .foregroundStyle(BrickPalette.inkSecondary)
      Button("Load parts list", systemImage: "list.bullet.rectangle", action: load)
        .buttonStyle(.brick(.blue))
        .padding(.vertical, 4)
    } else {
      Text("Add the set's number to look up its parts.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
  }

  private func load() {
    let number = setNumber
    let catalog = currentServices.catalog
    missingOnly = false
    Task { await loader.load(setNumber: number, catalog: catalog) }
  }

  private func setMissing(_ count: Int, for line: PartsListLine) {
    guard let marking else { return }
    let before = marking.missing
    var missing = before
    missing.setCount(PartsListRules.clamped(count, quantity: line.part.quantity), for: line.key)
    guard missing != before else { return }
    saveFailed = !marking.save(missing)
  }
}
