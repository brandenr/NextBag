import NextBagKit
import SwiftUI

/// A set page's "Retail Price": LEGO.com's price where the device is and
/// whether the set is still sold, from Brickset with the user's key. Looks
/// the set up when shown; a set seen in the last week comes from the cache,
/// so revisiting a page spends no lookup. Without a key, it says how to add one.
///
/// Place it inside a `Form` or `List`; it adds one section.
struct RetailPriceSection: View {
  let setNumber: String
  /// Called with what a finished lookup found (nil when Brickset doesn't
  /// know the set) and the number it was for, so the page can save it, as
  /// the catalog page does on a wishlist entry.
  var onFound: ((RetailInfo?, String) -> Void)?

  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(RetailPriceLookup.self) private var sharedLookup: RetailPriceLookup?
  @State private var model = RetailPriceModel()
  /// Stands in for the app's lookup in previews, which have none.
  @State private var fallbackLookup = RetailPriceLookup(cache: RetailPriceCache(defaults: nil))

  init(setNumber: String, onFound: ((RetailInfo?, String) -> Void)? = nil) {
    self.setNumber = setNumber
    self.onFound = onFound
  }

  /// The settings' services pick up a key added while the page is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }
  private var lookup: RetailPriceLookup { sharedLookup ?? fallbackLookup }
  private var trimmedNumber: String { setNumber.trimmingCharacters(in: .whitespacesAndNewlines) }
  /// Known to have no key. Without the settings (previews), the lookup finds out.
  private var lacksKey: Bool { serviceSettings?.hasBricksetKey == false }
  private var region: RetailRegion { RetailRegion(locale: .current) }

  var body: some View {
    Section {
      if lacksKey {
        Text("Add a Brickset key in Settings to see this set's LEGO.com price and whether it's retired.")
          .font(.callout)
          .foregroundStyle(BrickPalette.inkSecondary)
        NavigationLink("Add Brickset Key") { ServiceKeyForm(.brickset) }
      } else if trimmedNumber.isEmpty {
        Text("Add the set's number to see its LEGO.com price.")
          .font(.callout)
          .foregroundStyle(BrickPalette.inkSecondary)
      } else {
        content
      }
    } header: {
      Text("Retail Price")
    } footer: {
      if !lacksKey, !trimmedNumber.isEmpty {
        Text("LEGO.com's price, from Brickset. Checked about once a week.")
      }
    }
    .task(id: LoadID(setNumber: trimmedNumber, key: serviceSettings?.bricksetKey)) {
      guard !lacksKey, !trimmedNumber.isEmpty else { return }
      await load()
    }
  }

  @ViewBuilder
  private var content: some View {
    switch model.currentPhase(for: trimmedNumber) {
    case .loading:
      HStack(spacing: 14) {
        BrickBuildingIndicator()
        Text("Checking Brickset…")
          .font(.brick(.subheadline, weight: .semibold))
          .foregroundStyle(BrickPalette.ink)
      }
      .padding(.vertical, 6)
    case .loaded(let info):
      RetailPriceRow(info: info)
    case .unlisted:
      Text("Brickset has no LEGO.com price for this set.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
    case .failed(let message):
      Text(message)
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      Button("Try Again", systemImage: "arrow.clockwise") {
        Task { await load() }
      }
      .buttonStyle(.brick(.blue))
      .padding(.vertical, 4)
    case .needsKey:
      Text("Brickset turned down the key. Check your Brickset key in Settings.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      NavigationLink("Check Brickset Key") { ServiceKeyForm(.brickset) }
    }
  }

  private func load() async {
    let number = trimmedNumber
    if let found = await model.load(setNumber: number, region: region, lookup: lookup, provider: currentServices.prices) {
      onFound?(found, number)
    }
  }

  /// Looks again when the number or the key changes.
  private struct LoadID: Hashable {
    var setNumber: String
    var key: String?
  }
}

/// The price, where it's from, and the set's status as a tag.
struct RetailPriceRow: View {
  let info: RetailInfo

  var body: some View {
    let status = info.status()
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        if let price = info.priceText() {
          Text(price)
            .font(.brick(.title2))
            .monospacedDigit()
            .foregroundStyle(BrickPalette.ink)
          Text("at LEGO.com (\(info.region.rawValue))")
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
        } else {
          Text("LEGO.com lists no price here")
            .font(.brick(.subheadline, weight: .bold))
            .foregroundStyle(BrickPalette.ink)
        }
        if !info.availability.isEmpty {
          // Brickset's own words, such as "LEGO exclusive".
          Text(verbatim: info.availability)
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      Spacer(minLength: 0)
      if let label = status.label() {
        BrickTag(label, color: status.isRetired ? .charcoal : .green)
      }
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

#Preview {
  Form {
    RetailPriceSection(setNumber: "75316")
    Section {
      RetailPriceRow(info: RetailInfo(region: .unitedStates, price: 59.99, firstAvailable: .now.addingTimeInterval(-400 * 86_400), availability: "Retail"))
    }
  }
  .formStyle(.grouped)
}
