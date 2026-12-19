import Testing
@testable import NextBag
@testable import NextBagKit

/// Saved settings are found by these exact strings, so changing one would
/// lose what people already chose.
struct SettingsKeyTests {
  @Test func keysKeepTheirSavedNames() {
    #expect(SettingsKey.setSortOrder == "setSortOrder")
    #expect(SettingsKey.setKindFilter == "setKindFilter")
    #expect(SettingsKey.rebrickableKeyTipDismissed == "rebrickableKeyTipDismissed")
    #expect(SettingsKey.brickSpillEnabled == "brickSpillEnabled")
    #expect(SettingsKey.brickSpillOnShake == "brickSpillOnShake")
    #expect(SettingsKey.hasImportedFromICloud == "hasImportedFromICloud")
    #expect(SettingsKey.catalogLookupUnfilled == "catalogLookupUnfilled")
    #expect(SettingsKey.wishlistSortOrder == "wishlistSortOrder")
    #expect(SettingsKey.retailPriceCache == "retailPriceCache")
    #expect(SettingsKey.catalogSpotlightEnabled == "catalogSpotlightEnabled")
  }
}
