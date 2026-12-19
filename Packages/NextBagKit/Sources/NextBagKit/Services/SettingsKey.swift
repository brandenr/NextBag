import Foundation

/// Every `@AppStorage` and `UserDefaults` key the app uses, in one place.
/// The strings are what's already saved on people's devices: never change
/// one, or their setting is lost. Add a new key instead.
public nonisolated enum SettingsKey {
  /// The list's sort order (`SetSortOrder`).
  public static let setSortOrder = "setSortOrder"
  /// The list's kind filter (`SetKindFilter`).
  public static let setKindFilter = "setKindFilter"
  /// The add form's offer to set up the Rebrickable key, once turned down.
  public static let rebrickableKeyTipDismissed = "rebrickableKeyTipDismissed"
  /// Whether spilling bricks is on. On by default.
  public static let brickSpillEnabled = "brickSpillEnabled"
  /// Whether shaking the device spills a random handful. Off by default,
  /// so the motion sensor stays off.
  public static let brickSpillOnShake = "brickSpillOnShake"
  /// That a first iCloud download finished on this device (`SyncMonitor`).
  public static let hasImportedFromICloud = "hasImportedFromICloud"
  /// Sets whose catalog lookup found nothing to fill, with when
  /// (`CatalogLookupMemo`).
  public static let catalogLookupUnfilled = "catalogLookupUnfilled"
  /// The wishlist's sort order (`WishlistSortOrder`).
  public static let wishlistSortOrder = "wishlistSortOrder"
  /// LEGO.com prices looked up from Brickset, per set and region, with when
  /// (`RetailPriceCache`).
  public static let retailPriceCache = "retailPriceCache"
  /// Whether Spotlight shows every LEGO set, not only owned ones
  /// (`CatalogSpotlightIndexer`). Off by default.
  public static let catalogSpotlightEnabled = "catalogSpotlightEnabled"
}
