import Foundation
import Testing
@testable import NextBagKit

/// Store links are built from the set alone, so every rule is checked here
/// without going online.
struct StoreLinksTests {
  private let stores = StoreSearchLinks()

  private func url(_ storeID: String, setNumber: String, name: String = "Mandalorian Starfighter") -> String? {
    stores.links(forSetNumber: setNumber, name: name).first { $0.storeID == storeID }?.url.absoluteString
  }

  @Test func unitedStatesListsTheStoresInOrder() {
    let links = stores.links(forSetNumber: "75316-1", name: "Mandalorian Starfighter")
    #expect(links.map(\.storeID) == ["lego", "amazon", "walmart", "target", "bricklink"])
    #expect(links.map(\.storeName) == ["LEGO.com", "Amazon", "Walmart", "Target", "BrickLink"])
    #expect(links.allSatisfy { $0.url.scheme == "https" })
    #expect(Set(links.map(\.id)).count == links.count)
  }

  @Test func searchesUseTheNumberWithoutItsCatalogVariant() {
    #expect(url("lego", setNumber: "75316-1") == "https://www.lego.com/en-us/search?q=75316")
    #expect(url("amazon", setNumber: "75316-1") == "https://www.amazon.com/s?k=LEGO%2075316")
    #expect(url("walmart", setNumber: " 75316 ") == "https://www.walmart.com/search?q=LEGO%2075316")
    #expect(url("target", setNumber: "6038") == "https://www.target.com/s?searchTerm=LEGO%206038")
  }

  @Test func brickLinkOpensTheCatalogPageWithAVariant() {
    let page = "https://www.bricklink.com/v2/catalog/catalogitem.page?S="
    #expect(url("bricklink", setNumber: "75316") == page + "75316-1")
    #expect(url("bricklink", setNumber: "75316-1") == page + "75316-1")
    // A second release keeps its own variant.
    #expect(url("bricklink", setNumber: "6038-2") == page + "6038-2")
    // A promo number keeps the variant the catalog gave it.
    #expect(url("bricklink", setNumber: "comcon012-1") == page + "comcon012-1")
    #expect(stores.links(forSetNumber: "75316", name: "").first { $0.storeID == "bricklink" }?.kind == .productPage)
    #expect(stores.links(forSetNumber: "75316", name: "").first { $0.storeID == "amazon" }?.kind == .search)
  }

  @Test func aSetWithoutANumberIsSearchedByName() {
    let links = stores.links(forSetNumber: "  ", name: " Blacktron set with cabinet ")
    #expect(!links.contains { $0.storeID == "bricklink" })
    #expect(links.first { $0.storeID == "amazon" }?.url.absoluteString == "https://www.amazon.com/s?k=LEGO%20Blacktron%20set%20with%20cabinet")
    #expect(links.first { $0.storeID == "lego" }?.url.absoluteString == "https://www.lego.com/en-us/search?q=Blacktron%20set%20with%20cabinet")
  }

  @Test func aSetWithNothingToLookForHasNoLinks() {
    #expect(stores.links(forSetNumber: "", name: "  ").isEmpty)
  }

  @Test func reservedCharactersAndAccentsAreEncoded() {
    #expect(StoreLinkTemplate.encoded("Yoda's & Rey #1 + more") == "Yoda%27s%20%26%20Rey%20%231%20%2B%20more")
    #expect(StoreLinkTemplate.encoded("Café") == "Caf%C3%A9")
    #expect(url("target", setNumber: "", name: "Anna's Canoe Expedition") == "https://www.target.com/s?searchTerm=LEGO%20Anna%27s%20Canoe%20Expedition")
  }

  @Test func aTemplateKeepsItsOwnQueryItems() throws {
    let template = StoreLinkTemplate(
      id: "toys",
      name: "Toys",
      page: try #require(URL(string: "https://example.com/find?dept=toys")),
      lookup: .search(parameter: "q")
    )
    #expect(template.link(setNumber: "10230-1", name: "")?.url.absoluteString == "https://example.com/find?dept=toys&q=LEGO%2010230")
  }

  @Test func addingAStoreIsOneEntry() throws {
    let extra = StoreLinkTemplate(
      id: "shop",
      name: "Shop",
      page: try #require(URL(string: "https://shop.example/search")),
      lookup: .search(parameter: "term", addsBrand: false)
    )
    let links = StoreSearchLinks(stores: [extra]).links(forSetNumber: "21137-1", name: "The Mountain Cave")
    #expect(links.map(\.url.absoluteString) == ["https://shop.example/search?term=21137"])
  }

  @Test func everyBuildOfTheServicesHasStoreLinks() {
    #expect(AppServices.unconfigured.storeLinks.links(forSetNumber: "75316", name: "").count == 5)
    #expect(AppServices.live(rebrickableKey: "").storeLinks.links(forSetNumber: "75316", name: "").count == 5)
  }
}
