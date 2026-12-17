import NextBagKit
import SwiftData
import SwiftUI

/// Every set a picture could be from, for Visual Intelligence's More
/// Results. The same lookup as Photo Lookup (`PhotoSetLookup`), with the
/// sets the collection has first. An owned set opens its own page; any
/// other opens its catalog page (`CatalogSetView`).
struct PhotoMatchesView: View {
  let imageData: Data
  /// Called with an owned set the user opens, after which the sheet closes.
  /// Nil opens owned sets' catalog pages instead.
  var onSelect: ((LegoSet) -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Query(sort: \LegoSet.name) private var allSets: [LegoSet]
  @State private var lookup = PhotoSetLookup()
  /// The catalog pages pushed over the results.
  @State private var path: [CatalogSet] = []

  /// The settings' services pick up a key added while the sheet is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }

  /// Sets in the collection, leaving out any waiting to be deleted.
  private var ownedSets: [LegoSet] { allSets.leavingOutPendingDeletes(pendingDeletes) }

  /// Owned sets first, each group in ranked order.
  private var candidates: [SetCandidate] {
    lookup.candidates.filter(\.isOwned) + lookup.candidates.filter { !$0.isOwned }
  }

  var body: some View {
    NavigationStack(path: $path) {
      List { content }
        .scrollContentBackground(.hidden)
        .background(BrickPalette.baseplate)
        .navigationTitle("Sets in This Picture")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationDestination(for: CatalogSet.self) { catalogSet in
          CatalogSetView(catalogSet: catalogSet, onOpenOwned: ownedOpener)
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
          }
        }
    }
    // Rerun once a key is added or changed, so fixing a rejected key retries.
    .task(id: serviceSettings?.rebrickableKey) {
      await lookup.look(
        at: imageData,
        services: currentServices,
        ownedSetNumbers: Set(ownedSets.map(\.setNumber))
      )
    }
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 520)
    #endif
  }

  @ViewBuilder
  private var content: some View {
    switch lookup.phase {
    case .idle, .looking:
      HStack(spacing: 14) {
        BrickBuildingIndicator()
        Text("Looking at the picture…")
          .font(.brick(.subheadline, weight: .semibold))
          .foregroundStyle(BrickPalette.ink)
      }
      .padding(.vertical, 6)
    case .finished:
      summary
      if !candidates.isEmpty {
        Section {
          ForEach(candidates) { candidate in
            // Plain style, so a tap picks only this row.
            Button { open(candidate) } label: {
              SetCandidateRow(candidate: candidate, showsChevron: true)
            }
            .buttonStyle(.plain)
          }
        } header: {
          Text("Sets it could be from")
        }
      }
    }
  }

  @ViewBuilder
  private var summary: some View {
    if !lookup.spottedPieces.isEmpty || lookup.message != nil {
      Section {
        if !lookup.spottedPieces.isEmpty {
          LabeledContent("Looks like") {
            Text(lookup.spottedPieces.map(\.name).joined(separator: " or "))
              .multilineTextAlignment(.trailing)
          }
          .font(.callout)
        }
        if let message = lookup.message {
          Text(message)
            .font(.callout)
            .foregroundStyle(BrickPalette.inkSecondary)
          if lookup.needsCatalogKey {
            NavigationLink("Check Rebrickable Key") { ServiceKeyForm(.rebrickable) }
          }
        }
      }
    }
  }

  private func open(_ candidate: SetCandidate) {
    if onSelect != nil,
      let owned = OwnedSetMatcher.firstMatch(for: candidate.set.setNumber, in: ownedSets, number: \.setNumber)
    {
      openOwned(owned)
    } else {
      path.append(candidate.set)
    }
  }

  /// Opens the collection's copy from a catalog page, when there's a window to open it in.
  private var ownedOpener: ((LegoSet) -> Void)? {
    guard onSelect != nil else { return nil }
    return { openOwned($0) }
  }

  private func openOwned(_ set: LegoSet) {
    onSelect?(set)
    dismiss()
  }
}
