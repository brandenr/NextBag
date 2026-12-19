import Foundation
import NextBagKit
import SwiftUI

/// Missing-minifigure marks: what's marked now and how to save a change.
/// Only an owned set has them.
struct MissingMinifiguresMarking {
  /// Reads the stored marks each time, so two quick changes in a row each
  /// start from the latest marks rather than from the last redraw.
  var current: () -> MissingMinifigures
  /// Saves new marks. False when the save failed.
  var save: (MissingMinifigures) -> Bool

  var missing: MissingMinifigures { current() }
}

/// Any set's minifigures by its number (issue 37): loads the list from the
/// catalog when asked and shows each figure. With `marking`, as on an owned
/// set's page, the user can mark how many of each are missing; without it,
/// as for a set from the catalog, the list is read only.
///
/// Place it inside a `Form` or `List`; it adds one "Minifigures" section.
struct MinifiguresSection: View {
  let setNumber: String
  var marking: MissingMinifiguresMarking?

  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @State private var loader = CatalogListLoader<CatalogMinifigure>(wording: .minifigures)
  @State private var saveFailed = false

  init(setNumber: String, marking: MissingMinifiguresMarking? = nil) {
    self.setNumber = setNumber
    self.marking = marking
  }

  /// The settings' services pick up a key added while the page is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }
  private var isCurrent: Bool { loader.isShowing(setNumber: setNumber) }
  private var hasSetNumber: Bool {
    !setNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    Section {
      if isCurrent, loader.phase == .loaded {
        loadedRows
      } else if isCurrent, loader.phase != .idle {
        CatalogListStatusRows(loader: loader, loadingTitle: "Loading the minifigures…", canRetry: hasSetNumber, retry: load)
      } else {
        loadPrompt
      }
      if saveFailed {
        Text("The missing minifigures couldn't be saved. Try again.")
          .font(.footnote)
          .foregroundStyle(BrickPalette.danger)
      }
    } header: {
      HStack {
        Text("Minifigures")
        Spacer()
        if isCurrent, loader.phase == .loaded {
          Text("\(MinifigureRules.totalFigures(in: loader.items)) minifigures")
            .monospacedDigit()
        }
      }
    }
  }

  @ViewBuilder
  private var loadedRows: some View {
    let missing = marking?.missing ?? MissingMinifigures()
    if marking != nil {
      let count = MinifigureRules.missingFigures(in: loader.items, missing: missing)
      Text(MinifigureRules.summary(missingFigures: count))
        .font(.brick(.headline))
        .foregroundStyle(count > 0 ? BrickPalette.danger : BrickPalette.ink)
        .contentTransition(.numericText(value: Double(count)))
    }
    ForEach(loader.items) { figure in
      MinifigureRow(
        figure: figure,
        missing: marking == nil ? nil : MinifigureRules.clamped(missing.count(for: figure.figureNumber), quantity: figure.quantity),
        onChange: marking == nil ? nil : { setMissing($0, for: figure) }
      )
    }
  }

  @ViewBuilder
  private var loadPrompt: some View {
    let marked = marking?.missing.totalFigures ?? 0
    if marked > 0 {
      Text(MinifigureRules.summary(missingFigures: marked))
        .font(.brick(.headline))
        .foregroundStyle(BrickPalette.danger)
    }
    if hasSetNumber {
      Group {
        if marking != nil {
          Text("See which minifigures come with the set, and mark the ones you no longer have.")
        } else {
          Text("See which minifigures come with the set.")
        }
      }
      .font(.callout)
      .foregroundStyle(BrickPalette.inkSecondary)
      Button("Load minifigures", systemImage: "person.2", action: load)
        .buttonStyle(.brick(.blue))
        .padding(.vertical, 4)
    } else {
      Text("Add the set's number to look up its minifigures.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
  }

  private func load() {
    let number = setNumber
    let catalog = currentServices.catalog
    Task { await loader.load(setNumber: number) { try await catalog.minifigures(inSet: $0) } }
  }

  private func setMissing(_ count: Int, for figure: CatalogMinifigure) {
    guard let marking else { return }
    let before = marking.missing
    var missing = before
    missing.setCount(MinifigureRules.clamped(count, quantity: figure.quantity), for: figure.figureNumber)
    guard missing != before else { return }
    saveFailed = !marking.save(missing)
  }
}

nonisolated extension CatalogListWording {
  static let minifigures = CatalogListWording(
    noNumber: String(localized: "Add the set's number to look up its minifigures."),
    empty: String(localized: "No minifigures come with this set."),
    cancelled: String(localized: "The minifigures didn't finish loading. Try again."),
    needsKey: String(localized: "Add or check your Rebrickable key in Settings to see this set's minifigures."),
    notFound: String(localized: "Rebrickable has no minifigures list for this set number."),
    other: String(localized: "The minifigures couldn't be loaded this time. Try again.")
  )
}
