import Foundation
import NextBagKit

/// Loads one set's parts list for `PartsListSection`.
typealias SetPartsLoader = CatalogListLoader<CatalogPart>

extension CatalogListLoader where Item == CatalogPart {
  convenience init() {
    self.init(wording: .partsList)
  }

  /// The parts list as the catalog sent it, spare parts left out.
  var parts: [CatalogPart] { items }

  func load(setNumber: String, catalog: any SetCatalog) async {
    await load(setNumber: setNumber) { try await catalog.parts(inSet: $0) }
  }

  /// A short, plain reason a parts list couldn't be loaded.
  static func describe(_ error: any Error) -> String {
    CatalogListWording.partsList.describe(error)
  }
}

nonisolated extension CatalogListWording {
  static let partsList = CatalogListWording(
    noNumber: String(localized: "Add the set's number to look up its parts."),
    empty: String(localized: "Rebrickable lists no parts for this set."),
    cancelled: String(localized: "The parts list didn't finish loading. Try again."),
    needsKey: String(localized: "Add or check your Rebrickable key in Settings to see this set's parts."),
    notFound: String(localized: "Rebrickable has no parts list for this set number."),
    other: String(localized: "The parts list couldn't be loaded this time. Try again.")
  )
}
