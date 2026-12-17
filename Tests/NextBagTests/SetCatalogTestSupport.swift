import Foundation
@testable import NextBagKit

/// A test catalog that answers only the calls its tests need. Catalog search
/// and the theme list throw "not set up" unless a fake gives its own.
nonisolated protocol PartialSetCatalog: SetCatalog {}

nonisolated extension PartialSetCatalog {
  func searchSets(_ query: CatalogQuery) async throws -> CatalogPage {
    throw ServiceError.notConfigured(feature: "Set catalog")
  }

  func themes() async throws -> [CatalogTheme] {
    throw ServiceError.notConfigured(feature: "Set catalog")
  }
}
