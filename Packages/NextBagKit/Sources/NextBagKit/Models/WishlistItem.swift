import Foundation
import OSLog
import SwiftData

/// A set the person would like to get. Kept apart from the collection (its
/// own model, not a `SetKind`), so owned counts, sorting and progress don't
/// change, and synced through iCloud like everything else. Added in schema
/// version 3; follows the CloudKit rules in `LegoSet.swift`.
@Model
public final class WishlistItem {
  /// The catalog's set number, such as "75316-1". Matched with
  /// `OwnedSetMatcher`, so "75316" and "75316-1" are the same set.
  public var setNumber: String = ""
  public var name: String = ""
  public var theme: String = ""
  public var year: Int?
  public var pieceCount: Int?
  /// The catalog picture's web address as text; empty when unknown.
  public var catalogImageURL: String = ""
  /// The catalog picture, shrunk to `WishlistItem.pictureEdge`, so the list
  /// shows it offline.
  @Attribute(.externalStorage)
  public var picture: Data?
  public var note: String = ""
  /// `WishlistPriority`'s raw value. Read and write it through `priority`.
  public var priorityRawValue: Int = WishlistPriority.medium.rawValue
  public var dateAdded: Date = Date.now
  /// Made once per entry and synced with it, so every device picks the
  /// same entry to keep when two share a `dateAdded`.
  public var entryID: UUID = UUID()
  // Kept for the price features (issues 28 to 30), so they need no second
  // schema change. Prices are in `currencyCode`.
  /// The price the person would buy at.
  public var targetPrice: Double?
  /// The set's retail price.
  public var retailPrice: Double?
  /// ISO 4217 code for the prices, from the locale when the set was added.
  public var currencyCode: String = ""
  /// When `retailPrice` was last looked up. Nil means never.
  public var priceCheckedAt: Date?

  public init(
    setNumber: String,
    name: String,
    theme: String,
    year: Int? = nil,
    pieceCount: Int? = nil,
    catalogImageURL: String = "",
    note: String = "",
    priority: WishlistPriority = .medium,
    dateAdded: Date = .now,
    currencyCode: String = WishlistItem.localCurrencyCode()
  ) {
    self.setNumber = setNumber
    self.name = name
    self.theme = theme
    self.year = year
    self.pieceCount = pieceCount
    self.catalogImageURL = catalogImageURL
    self.note = note
    self.priorityRawValue = priority.rawValue
    self.dateAdded = dateAdded
    self.currencyCode = currencyCode
  }

  /// A wishlist entry for a catalog set, with the catalog's details.
  public convenience init(_ catalogSet: CatalogSet, dateAdded: Date = .now, currencyCode: String = WishlistItem.localCurrencyCode()) {
    self.init(
      setNumber: catalogSet.setNumber,
      name: catalogSet.name,
      theme: catalogSet.theme,
      year: catalogSet.year,
      pieceCount: catalogSet.pieceCount,
      catalogImageURL: catalogSet.imageURL?.absoluteString ?? "",
      dateAdded: dateAdded,
      currencyCode: currencyCode
    )
  }

  /// Small enough to sync cheaply, sharp in a list row or a card.
  public static let pictureEdge = 512

  /// The device's currency, else US dollars.
  public nonisolated static func localCurrencyCode(_ locale: Locale = .current) -> String {
    locale.currency?.identifier ?? "USD"
  }

  public var priority: WishlistPriority {
    get { WishlistPriority(storedValue: priorityRawValue) }
    set { priorityRawValue = newValue.rawValue }
  }

  /// The set as the catalog describes it, to open its catalog page.
  public var catalogSet: CatalogSet {
    CatalogSet(
      setNumber: setNumber,
      name: name,
      theme: theme,
      year: year,
      pieceCount: pieceCount,
      imageURL: URL(string: catalogImageURL)
    )
  }
}

extension WishlistItem: WishlistSortable {}

extension WishlistItem: CatalogPictureTarget {
  /// Only a catalog picture: details came with the set when it was added.
  public var needsCatalogPicture: Bool {
    picture == nil && SetPictureRules.hasCatalogNumber(setNumber)
  }

  /// Saves the picture with the item. False when the item is gone; throws
  /// when the save fails, after taking the picture back out.
  public func attachCatalogPicture(_ jpeg: Data) throws -> Bool {
    guard !isDeleted, let modelContext else { return false }
    picture = jpeg
    do {
      try modelContext.save()
      return true
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving a wishlist picture failed: \(error.localizedDescription, privacy: .public)")
      picture = nil
      throw error
    }
  }
}

/// How much the person wants a wishlist set.
public nonisolated enum WishlistPriority: Int, CaseIterable, Identifiable, Comparable, Sendable {
  case low = 0
  case medium = 1
  case high = 2

  public var id: Self { self }

  /// Reads a stored value, clamping one from a newer build into range.
  public init(storedValue: Int) {
    self = WishlistPriority(rawValue: min(max(storedValue, Self.low.rawValue), Self.high.rawValue)) ?? .medium
  }

  public var title: String {
    switch self {
    case .low: String(localized: "Someday", bundle: .module)
    case .medium: String(localized: "Would like", bundle: .module)
    case .high: String(localized: "Really want", bundle: .module)
    }
  }

  /// SF Symbol for the priority.
  public var symbolName: String {
    switch self {
    case .low: "star"
    case .medium: "star.leadinghalf.filled"
    case .high: "star.fill"
    }
  }

  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}
