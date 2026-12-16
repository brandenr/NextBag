import Foundation

/// Every `@AppStorage` and `UserDefaults` key the app uses, in one place.
/// The strings are what's already saved on people's devices: never change
/// one, or their setting is lost. Add a new key instead.
nonisolated enum SettingsKey {
  /// The list's sort order (`SetSortOrder`).
  static let setSortOrder = "setSortOrder"
  /// The list's kind filter (`SetKindFilter`).
  static let setKindFilter = "setKindFilter"
  /// The add form's offer to set up the Rebrickable key, once turned down.
  static let rebrickableKeyTipDismissed = "rebrickableKeyTipDismissed"
  /// Whether spilling bricks is on. On by default.
  static let brickSpillEnabled = "brickSpillEnabled"
  /// Whether shaking the device spills a random handful. Off by default,
  /// so the motion sensor stays off.
  static let brickSpillOnShake = "brickSpillOnShake"
  /// That a first iCloud download finished on this device (`SyncMonitor`).
  static let hasImportedFromICloud = "hasImportedFromICloud"
}
