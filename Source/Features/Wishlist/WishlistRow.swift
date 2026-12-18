import NextBagKit
import SwiftData
import SwiftUI

/// One wishlist set: its picture, name, number and year, LEGO.com price,
/// theme and how much it's wanted, and the start of its note.
struct WishlistRow: View {
  let item: WishlistItem
  /// Whether the set is still sold, when a price lookup said so.
  var status: RetailStatus?

  /// "$59.99 at LEGO.com · Retired 2024", or nil without a price.
  private var priceLine: String? {
    guard item.retailPrice != nil else { return nil }
    return RetailInfo.summary(price: item.retailPrice, currencyCode: item.currencyCode, status: status)
  }

  private var details: String {
    var parts = ["#\(SetDetailsDraft.cleanedSetNumber(item.setNumber))"]
    if let year = item.year { parts.append(String(year)) }
    if let pieces = item.pieceCount { parts.append(String(localized: "\(pieces) pieces")) }
    return parts.joined(separator: " · ")
  }

  var body: some View {
    HStack(spacing: 12) {
      WishlistThumbnail(item: item)

      VStack(alignment: .leading, spacing: 4) {
        Text(item.name)
          .font(.brick(.subheadline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
        Text(details)
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(BrickPalette.inkSecondary)
        if let priceLine {
          Text(priceLine)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(BrickPalette.ink)
        }
        HStack(spacing: 6) {
          WishlistPriorityTag(priority: item.priority)
          if !item.theme.isEmpty {
            BrickTag(theme: item.theme)
          }
        }
        let note = item.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
          Text(note)
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
            .lineLimit(2)
        }
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(BrickPalette.inkSecondary)
        .accessibilityHidden(true)
    }
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}

/// How much a set is wanted, as a tag.
struct WishlistPriorityTag: View {
  let priority: WishlistPriority

  var body: some View {
    Label(priority.title, systemImage: priority.symbolName)
      .labelStyle(.titleAndIcon)
      .font(.brick(.caption, weight: .bold))
      .foregroundStyle(color.label)
      .lineLimit(1)
      .padding(.horizontal, 10)
      .padding(.vertical, 3)
      .brickBackground(color)
  }

  private var color: BrickColor {
    switch priority {
    case .high: .red
    case .medium: .orange
    case .low: .white
    }
  }
}

/// The wishlist set's stored picture, else the catalog's picture from the
/// web while the stored one downloads (or for a set saved without one).
struct WishlistThumbnail: View {
  let item: WishlistItem
  var edge: CGFloat = 56

  var body: some View {
    // Reading the bytes is a trip to disk, but the wishlist is short and
    // rows redraw rarely.
    if item.picture != nil {
      StoredImage(id: item.persistentModelID, contentMode: .fit, thumbnailEdge: edge, cornerRadius: 6) { item.picture }
        .frame(width: edge, height: edge)
        .background(BrickPalette.tile, in: .rect(cornerRadius: 6))
        .accessibilityHidden(true)
    } else {
      CatalogThumbnail(url: URL(string: item.catalogImageURL), edge: edge)
    }
  }
}
