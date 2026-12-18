import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagKit

/// A wishlist set without SwiftData, for the organizer's rules.
private nonisolated struct WantedSet: WishlistSortable {
  var setNumber: String
  var name: String
  var theme = ""
  var note = ""
  var priority = WishlistPriority.medium
  var dateAdded = Date(timeIntervalSince1970: 0)
  var retailPrice: Double?
}

struct WishlistOrganizerTests {
  private let sets = [
    WantedSet(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", priority: .high, dateAdded: Date(timeIntervalSince1970: 300), retailPrice: 59.99),
    WantedSet(setNumber: "21137-1", name: "The Mountain Cave", theme: "Minecraft", note: "Birthday idea", priority: .low, dateAdded: Date(timeIntervalSince1970: 100)),
    WantedSet(setNumber: "75360-1", name: "Yoda's Jedi Starfighter", theme: "Star Wars", priority: .medium, dateAdded: Date(timeIntervalSince1970: 200), retailPrice: 29.99),
    WantedSet(setNumber: "10230-1", name: "Mini Modulars", priority: .high, dateAdded: Date(timeIntervalSince1970: 200)),
  ]

  @Test func priorityGroupsMostWantedFirstAndSortsByName() {
    let sections = WishlistOrganizer.sections(for: sets, order: .priority)
    #expect(sections.map(\.title) == [WishlistPriority.high.title, WishlistPriority.medium.title, WishlistPriority.low.title])
    #expect(sections.first?.items.map(\.name) == ["Mandalorian Starfighter", "Mini Modulars"])
  }

  @Test func themeGroupsByThemeWithMostWantedFirst() {
    let sections = WishlistOrganizer.sections(for: sets, order: .theme)
    #expect(sections.map(\.title) == ["Minecraft", SetOrganizer.noTheme, "Star Wars"])
    #expect(sections.last?.items.map(\.name) == ["Mandalorian Starfighter", "Yoda's Jedi Starfighter"])
  }

  @Test func dateAddedPutsNewestFirstWithTiesByName() {
    let sections = WishlistOrganizer.sections(for: sets, order: .dateAdded)
    #expect(sections.count == 1)
    #expect(sections.first?.items.map(\.name) == ["Mandalorian Starfighter", "Mini Modulars", "Yoda's Jedi Starfighter", "The Mountain Cave"])
  }

  @Test func priceSortsCheapestFirstWithUnpricedLast() {
    let sections = WishlistOrganizer.sections(for: sets, order: .price)
    #expect(sections.first?.items.map(\.name) == ["Yoda's Jedi Starfighter", "Mandalorian Starfighter", "Mini Modulars", "The Mountain Cave"])
  }

  @Test func priceWithNoPricesFallsBackToPriority() {
    let unpriced = sets.map { set in
      var copy = set
      copy.retailPrice = nil
      return copy
    }
    #expect(!WishlistOrganizer.hasPrices(unpriced))
    let byPrice = WishlistOrganizer.sections(for: unpriced, order: .price)
    let byPriority = WishlistOrganizer.sections(for: unpriced, order: .priority)
    #expect(byPrice.map(\.title) == byPriority.map(\.title))
    #expect(WishlistSortOrder.available(hasPrices: false) == [.priority, .theme, .dateAdded])
    #expect(WishlistSortOrder.available(hasPrices: true) == WishlistSortOrder.allCases)
  }

  @Test func searchMatchesNameNumberThemeAndNote() {
    #expect(WishlistOrganizer.search(sets, query: "yoda").map(\.setNumber) == ["75360-1"])
    #expect(WishlistOrganizer.search(sets, query: "10230").map(\.setNumber) == ["10230-1"])
    #expect(WishlistOrganizer.search(sets, query: "minecraft").map(\.setNumber) == ["21137-1"])
    #expect(WishlistOrganizer.search(sets, query: "birthday").map(\.setNumber) == ["21137-1"])
    #expect(WishlistOrganizer.search(sets, query: "  ").count == sets.count)
  }

  @Test func emptyListHasNoSections() {
    #expect(WishlistOrganizer.sections(for: [WantedSet](), order: .theme).isEmpty)
  }
}

/// A store list with no stores, for a set no store can look up.
private nonisolated struct NoStoreLinks: StoreLinkProvider {
  func links(forSetNumber setNumber: String, name: String) -> [StoreLink] { [] }
}

struct WishlistExporterTests {
  private let sets = [
    WantedSet(setNumber: "21137-1", name: "The Mountain Cave", priority: .low),
    WantedSet(setNumber: "75360-1", name: "Yoda's Jedi Starfighter", priority: .medium),
    WantedSet(setNumber: "75316-1", name: "Mandalorian Starfighter", priority: .high),
    WantedSet(setNumber: "10230-1", name: "Mini Modulars", priority: .high),
  ]

  @Test func listsSetsByPriorityMostWantedFirstWithOneStoreLinkEach() {
    let text = WishlistExporter.shareText(for: sets, storeLinks: StoreSearchLinks())
    let expected = """
      \(WishlistExporter.title)

      \(WishlistPriority.high.title)
      • 75316 Mandalorian Starfighter
        https://www.lego.com/en-us/search?q=75316
      • 10230 Mini Modulars
        https://www.lego.com/en-us/search?q=10230

      \(WishlistPriority.medium.title)
      • 75360 Yoda's Jedi Starfighter
        https://www.lego.com/en-us/search?q=75360

      \(WishlistPriority.low.title)
      • 21137 The Mountain Cave
        https://www.lego.com/en-us/search?q=21137
      """
    #expect(text == expected)
  }

  @Test func emptyWishlistSharesNothing() {
    #expect(WishlistExporter.shareText(for: [WantedSet](), storeLinks: StoreSearchLinks()).isEmpty)
  }

  @Test func setWithNoStoreLinkGetsOnlyItsLine() {
    let text = WishlistExporter.shareText(for: [sets[2]], storeLinks: NoStoreLinks())
    #expect(text == "\(WishlistExporter.title)\n\n\(WishlistPriority.high.title)\n• 75316 Mandalorian Starfighter")
  }

  @Test func setWithoutANumberIsListedByName() {
    let custom = WantedSet(setNumber: "", name: "  Grandma's castle  ", priority: .high)
    let lines = WishlistExporter.lines(for: custom, storeLinks: StoreSearchLinks())
    #expect(lines.first == "• Grandma's castle")
    // Stores that search by name still give a link.
    #expect(lines.count == 2)
  }

  @Test func entryWithNoNumberOrNameIsLeftOut() {
    let blank = WantedSet(setNumber: " ", name: " ", priority: .low)
    #expect(WishlistExporter.lines(for: blank, storeLinks: StoreSearchLinks()).isEmpty)
    // No empty priority heading, and nothing to share when it's all blank.
    #expect(!WishlistExporter.shareText(for: [sets[2], blank], storeLinks: StoreSearchLinks()).contains(WishlistPriority.low.title))
    #expect(WishlistExporter.shareText(for: [blank], storeLinks: StoreSearchLinks()).isEmpty)
  }

  @Test func sharedListPastesBackIntoAddSets() {
    let text = WishlistExporter.shareText(for: sets, storeLinks: StoreSearchLinks())
    let parsed = SetListParser.parse(text)
    #expect(parsed.map(\.setNumber) == ["75316-1", "10230-1", "75360-1", "21137-1"])
    #expect(parsed.map(\.name) == ["Mandalorian Starfighter", "Mini Modulars", "Yoda's Jedi Starfighter", "The Mountain Cave"])
  }
}

/// The wishlist against a real (in-memory) SwiftData store.
struct WishlistStoreTests {
  /// Held for the whole test: a context doesn't keep its container alive,
  /// and using one after its container is gone crashes.
  private let container: ModelContainer

  init() throws {
    let schema = NextBagStore.schema
    container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  private let starfighter = CatalogSet(
    setNumber: "75316-1",
    name: "Mandalorian Starfighter",
    theme: "Star Wars",
    year: 2021,
    pieceCount: 544,
    imageURL: URL(string: "https://cdn.rebrickable.com/media/sets/75316-1.jpg")
  )

  @Test func addingSavesTheCatalogDetails() throws {
    let context = container.mainContext
    let outcome = try Wishlist.add(starfighter, to: context, existing: [])
    guard case .added(let item) = outcome else {
      Issue.record("Expected a new entry")
      return
    }
    #expect(!context.hasChanges)
    #expect(item.name == "Mandalorian Starfighter")
    #expect(item.year == 2021 && item.pieceCount == 544)
    #expect(item.catalogSet.imageURL == starfighter.imageURL)
    #expect(item.priority == .medium)
    #expect(item.needsCatalogPicture)
  }

  @Test func addingASetAlreadyListedChangesNothing() throws {
    let context = container.mainContext
    let first = try Wishlist.add(starfighter, to: context, existing: []).item
    // "75316" is the same set as "75316-1".
    var bare = starfighter
    bare.setNumber = "75316"
    let again = try Wishlist.add(bare, to: context, existing: [first])
    guard case .alreadyListed(let listed) = again else {
      Issue.record("Expected the existing entry")
      return
    }
    #expect(listed === first)
    #expect(try context.fetchCount(FetchDescriptor<WishlistItem>()) == 1)
  }

  @Test func updatingSavesPriorityAndTrimmedNote() throws {
    let context = container.mainContext
    let item = try Wishlist.add(starfighter, to: context, existing: []).item
    try Wishlist.update(item, priority: .high, note: "  For the shelf  ", in: context)
    #expect(item.priority == .high)
    #expect(item.note == "For the shelf")
    #expect(!context.hasChanges)
  }

  private func id(_ last: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", last))!
  }

  @Test func duplicatesFromTwoDevicesMergeIntoOne() throws {
    let context = container.mainContext
    let older = WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", note: "Gift idea", priority: .low, dateAdded: Date(timeIntervalSince1970: 100), currencyCode: "USD")
    let newer = WishlistItem(setNumber: "75316", name: "", theme: "", year: 2021, note: "Saw it on sale", priority: .high, dateAdded: Date(timeIntervalSince1970: 200), currencyCode: "USD")
    older.entryID = id(1)
    newer.entryID = id(2)
    newer.retailPrice = 59.99
    newer.picture = Data([0xFF, 0xD8])
    let other = WishlistItem(setNumber: "21137-1", name: "The Mountain Cave", theme: "Minecraft")
    // Sets with no number are never merged with each other.
    let unnumberedA = WishlistItem(setNumber: "", name: "Mixels", theme: "Mixels")
    let unnumberedB = WishlistItem(setNumber: "", name: "Blacktron", theme: "Space")
    for item in [older, newer, other, unnumberedA, unnumberedB] { context.insert(item) }
    try context.save()

    Wishlist.mergeDuplicates(context)

    let items = try context.fetch(FetchDescriptor<WishlistItem>())
    #expect(items.count == 4)
    #expect(items.contains { $0 === older })
    #expect(!items.contains { $0 === newer })
    #expect(older.priority == .high)
    #expect(older.note == "Gift idea\n\nSaw it on sale")
    #expect(older.name == "Mandalorian Starfighter")
    #expect(older.year == 2021)
    #expect(older.retailPrice == 59.99)
    #expect(older.picture != nil)
    #expect(!context.hasChanges)
  }

  @Test func mergingKeepsPricesInTheirOwnCurrency() throws {
    let context = container.mainContext
    let keeper = WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", dateAdded: Date(timeIntervalSince1970: 100), currencyCode: "USD")
    keeper.entryID = id(1)
    keeper.targetPrice = 45
    let other = WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", dateAdded: Date(timeIntervalSince1970: 200), currencyCode: "CAD")
    other.entryID = id(2)
    other.retailPrice = 79.99
    context.insert(keeper)
    context.insert(other)
    try context.save()

    Wishlist.mergeDuplicates(context)

    #expect(keeper.targetPrice == 45)
    #expect(keeper.retailPrice == nil)
    #expect(keeper.currencyCode == "USD")
  }

  /// Two devices must keep the same entry whatever order they find them
  /// in, or each deletes the other's keeper and the set is lost.
  @Test(arguments: [false, true])
  func everyDeviceKeepsTheSameEntry(reversed: Bool) throws {
    let context = container.mainContext
    let date = Date(timeIntervalSince1970: 500)
    let first = WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", dateAdded: date.addingTimeInterval(0.0004))
    let second = WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", dateAdded: date)
    first.entryID = id(1)
    second.entryID = id(2)
    for item in reversed ? [second, first] : [first, second] { context.insert(item) }
    try context.save()

    Wishlist.mergeDuplicates(context)

    let items = try context.fetch(FetchDescriptor<WishlistItem>())
    #expect(items.count == 1)
    #expect(items.first?.entryID == id(1))
    // The keeper takes the earliest date.
    #expect(items.first?.dateAdded == date)
  }

  @Test func attachingAPictureSavesIt() throws {
    let context = container.mainContext
    let item = try Wishlist.add(starfighter, to: context, existing: []).item
    #expect(try item.attachCatalogPicture(Data([0xFF, 0xD8])))
    #expect(!item.needsCatalogPicture)
    #expect(!context.hasChanges)
  }

  @Test func aSetWithNoCatalogNumberNeedsNoPicture() {
    let item = WishlistItem(setNumber: "", name: "Mixels", theme: "Mixels")
    #expect(!item.needsCatalogPicture)
  }

  @Test func priorityFromANewerBuildIsClampedIntoRange() {
    #expect(WishlistPriority(storedValue: 7) == .high)
    #expect(WishlistPriority(storedValue: -1) == .low)
    let item = WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars")
    item.priorityRawValue = 9
    #expect(item.priority == .high)
  }

  @Test func currencyComesFromTheLocale() {
    #expect(WishlistItem.localCurrencyCode(Locale(identifier: "en_CA")) == "CAD")
    #expect(WishlistItem.localCurrencyCode(Locale(identifier: "en_US")) == "USD")
  }
}

/// Got It: moving a wishlist set into the collection (issue 26), against an
/// in-memory store. The add form inserts the set, stages the move and saves
/// once; Cancel never stages it.
struct WishlistMoveTests {
  /// Held for the whole test, as in `WishlistStoreTests`.
  private let container: ModelContainer

  init() throws {
    let schema = NextBagStore.schema
    container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  private let picture = Data([0xFF, 0xD8, 0xFF, 0xD9])

  private func listedStarfighter(picture: Data? = nil) throws -> WishlistItem {
    let item = WishlistItem(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", year: 2021, pieceCount: 544)
    item.picture = picture
    container.mainContext.insert(item)
    try container.mainContext.save()
    return item
  }

  /// What the add form does on Add: a new set from the draft, inserted, then the move.
  private func add(_ draft: SetDetailsDraft, moving move: WishlistMove) -> (set: LegoSet, staged: Bool) {
    let context = container.mainContext
    let newSet = LegoSet(setNumber: "", name: "", theme: "")
    draft.apply(to: newSet)
    context.insert(newSet)
    return (newSet, move.stage(into: newSet, in: context))
  }

  @Test func draftIsTheCatalogsDetailsAsANewBuild() throws {
    let item = try listedStarfighter()
    let move = WishlistMove(item, existingThemes: ["star wars", "Town"])
    #expect(move.draft.kind == .newBuild)
    #expect(move.draft.name == "Mandalorian Starfighter")
    #expect(move.draft.setNumber == "75316")
    #expect(move.draft.pieceCount == 544)
    // The collection's spelling of the theme wins.
    #expect(move.draft.theme == "star wars")
    // The same details the catalog page's Add to Collection starts from, only the kind differs.
    #expect(move.draft == SetDetailsDraft(item.catalogSet, existingThemes: ["star wars", "Town"], kind: .newBuild))
    #expect(move.catalogSet.setNumber == "75316-1")
    #expect(move.id == item.persistentModelID)
  }

  @Test func gotItAddsTheSetWithItsPictureAndTakesItOffTheWishlist() throws {
    let context = container.mainContext
    let item = try listedStarfighter(picture: picture)
    let move = WishlistMove(item)
    let (newSet, staged) = add(move.draft, moving: move)
    #expect(staged)
    try context.save()

    #expect(try context.fetchCount(FetchDescriptor<WishlistItem>()) == 0)
    let sets = try context.fetch(FetchDescriptor<LegoSet>())
    #expect(sets.count == 1)
    #expect(sets.first === newSet)
    #expect(newSet.name == "Mandalorian Starfighter")
    #expect(newSet.kind == .newBuild)
    #expect(newSet.sortedPhotos.count == 1)
    #expect(newSet.sortedPhotos.first?.role == .catalog)
    #expect(newSet.sortedPhotos.first?.imageData == picture)
    #expect(!newSet.needsCatalogPicture)
  }

  @Test func withoutAStoredPictureTheSetStillNeedsOne() throws {
    let context = container.mainContext
    let move = WishlistMove(try listedStarfighter())
    let (newSet, _) = add(move.draft, moving: move)
    try context.save()
    #expect(newSet.sortedPhotos.isEmpty)
    #expect(newSet.needsCatalogPicture)
    #expect(try context.fetchCount(FetchDescriptor<WishlistItem>()) == 0)
  }

  @Test func aNumberChangedInTheFormLeavesThePictureBehind() throws {
    let context = container.mainContext
    let move = WishlistMove(try listedStarfighter(picture: picture))
    var draft = move.draft
    draft.setNumber = "75360"
    let (newSet, staged) = add(draft, moving: move)
    #expect(staged)
    try context.save()
    // The picture shows another set, but the entry was still the one picked.
    #expect(newSet.sortedPhotos.isEmpty)
    #expect(try context.fetchCount(FetchDescriptor<WishlistItem>()) == 0)
  }

  @Test func aFailedSaveRolledBackLeavesBothListsAsTheyWere() throws {
    let context = container.mainContext
    let item = try listedStarfighter(picture: picture)
    let move = WishlistMove(item)
    _ = add(move.draft, moving: move)
    // What the add form does when the save throws.
    context.rollback()
    #expect(try context.fetchCount(FetchDescriptor<LegoSet>()) == 0)
    #expect(try context.fetchCount(FetchDescriptor<SetPhoto>()) == 0)
    let items = try context.fetch(FetchDescriptor<WishlistItem>())
    #expect(items.count == 1)
    #expect(items.first?.picture == picture)
  }

  @Test func anEntryRemovedMeanwhileStillLetsTheSetBeAdded() throws {
    let context = container.mainContext
    let item = try listedStarfighter(picture: picture)
    let move = WishlistMove(item)
    // Removed on another device while the form was open.
    context.delete(item)
    try context.save()
    let (newSet, staged) = add(move.draft, moving: move)
    #expect(!staged)
    try context.save()
    #expect(try context.fetchCount(FetchDescriptor<LegoSet>()) == 1)
    #expect(newSet.sortedPhotos.isEmpty)
  }

  @Test func anEntryMergedIntoAnotherDevicesCopyMovesThatCopy() throws {
    let context = container.mainContext
    let tapped = try listedStarfighter()
    let move = WishlistMove(tapped)
    // A sync merge kept the other device's entry for the same set.
    let kept = WishlistItem(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars")
    kept.picture = picture
    context.insert(kept)
    context.delete(tapped)
    try context.save()

    let (newSet, staged) = add(move.draft, moving: move)
    #expect(staged)
    try context.save()
    #expect(try context.fetchCount(FetchDescriptor<WishlistItem>()) == 0)
    #expect(newSet.sortedPhotos.first?.imageData == picture)
  }
}
