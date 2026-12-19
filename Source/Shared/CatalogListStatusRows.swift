import NextBagKit
import SwiftUI

/// A catalog list's rows while it loads or after it failed: the busy row,
/// or the reason with a way to add the Rebrickable key and Try Again.
/// Shows nothing before a load or once the list is in. Shared by the parts
/// list and the minifigures, so they read the same.
struct CatalogListStatusRows<Item: Sendable>: View {
  let loader: CatalogListLoader<Item>
  let loadingTitle: LocalizedStringKey
  /// Try Again is offered only when there's a set number to look up.
  let canRetry: Bool
  let retry: () -> Void

  var body: some View {
    switch loader.phase {
    case .idle, .loaded:
      EmptyView()
    case .loading:
      HStack(spacing: 14) {
        BrickBuildingIndicator()
        Text(loadingTitle)
          .font(.brick(.subheadline, weight: .semibold))
          .foregroundStyle(BrickPalette.ink)
      }
      .padding(.vertical, 6)
    case .failed:
      if let message = loader.message {
        Text(message)
          .font(.callout)
          .foregroundStyle(BrickPalette.inkSecondary)
      }
      if loader.needsCatalogKey {
        NavigationLink("Add Rebrickable Key") { ServiceKeyForm(.rebrickable) }
      }
      if canRetry {
        Button("Try Again", systemImage: "arrow.clockwise", action: retry)
          .buttonStyle(.brick(.yellow))
          .padding(.vertical, 4)
      }
    }
  }
}
