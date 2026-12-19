import Foundation
import NextBagIntents
import NextBagKit
import SwiftUI

/// Settings' "Show all LEGO sets in Spotlight" switch (issue 46) and how the
/// catalog's part of Spotlight stands. Hidden where the app runs without the
/// catalog indexer, as in UI tests.
struct SpotlightCatalogSection: View {
  @Environment(CatalogSpotlightIndexer.self) private var indexer: CatalogSpotlightIndexer?
  @AppStorage(SettingsKey.catalogSpotlightEnabled) private var isEnabled = false

  var body: some View {
    if let indexer {
      Section {
        Toggle("Show All LEGO Sets in Spotlight", isOn: Binding(
          get: { isEnabled },
          set: { indexer.setEnabled($0) }
        ))
        if isEnabled {
          status(indexer.status)
        }
      } header: {
        Text("Spotlight")
      } footer: {
        Text("Your sets always show in Spotlight, first. With this on, every other LEGO set shows too, and opens its page here. The list comes from Rebrickable and is checked once a week.")
      }
    }
  }

  @ViewBuilder
  private func status(_ status: CatalogSpotlightIndexer.Status) -> some View {
    switch status {
    case .off:
      EmptyView()
    case .working:
      HStack(spacing: 12) {
        ProgressView()
        Text("Adding sets to Spotlight…")
          .foregroundStyle(BrickPalette.inkSecondary)
      }
    case .ready(let count, let checkedAt):
      LabeledContent {
        Text(checkedAt, format: .dateTime.month().day())
      } label: {
        Text("\(count) sets in Spotlight")
      }
    case .failed:
      Text("The list of sets couldn't be downloaded. Next Bag tries again the next time it opens.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
  }
}
