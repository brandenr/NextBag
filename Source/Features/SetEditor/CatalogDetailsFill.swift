import Foundation
import NextBagKit
import Observation

/// Looks a typed set number up in the catalog for the editor, and says how
/// it went: busy, filled, needs a key, or why it failed.
@Observable
final class CatalogDetailsFill {
  private(set) var isFilling = false
  /// What the form's footer says about the last lookup.
  private(set) var message: String?
  /// The catalog wants a Rebrickable key (none saved, or it was refused).
  private(set) var needsKey = false

  /// The catalog's name, theme and pieces for the number, or nil with
  /// `message` saying why. Whether to use them is the caller's call: the
  /// number may have changed while the lookup ran.
  func details(
    for number: String,
    from catalog: any SetCatalog,
    hasKey: Bool,
    existingThemes: [String]
  ) async -> SetDetailsDraft? {
    isFilling = true
    message = nil
    needsKey = false
    defer { isFilling = false }
    do {
      let found = try await catalog.set(number: number)
      return SetDetailsDraft(found, existingThemes: existingThemes)
    } catch ServiceError.notConfigured {
      needsKey = true
      // A key that's there but refused (`ServiceError.unauthorized`) reads as not configured too.
      message = hasKey
        ? String(localized: "Rebrickable didn't accept your key. Check it in Settings.")
        : String(localized: "Looking up a set needs your Rebrickable key.")
      return nil
    } catch {
      message = PhotoSetLookup.describe(error)
      return nil
    }
  }

  /// The details were used.
  func markFilled() { message = String(localized: "Filled in from Rebrickable.") }

  /// The form's details came from somewhere else, such as a photo match.
  func clearMessage() { message = nil }
}
