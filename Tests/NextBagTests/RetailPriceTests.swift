import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagKit

/// Fixed moments for the status rules, read as UTC days.
private func day(_ text: String) -> Date {
  BricksetDate.parse(text)!
}

/// A price source that counts its calls, for the cache and wishlist rules.
private final nonisolated class CountingPrices: PriceProvider, @unchecked Sendable {
  private let lock = NSLock()
  private var answers: [String: Result<RetailInfo, ServiceError>]
  private var count = 0

  init(_ answers: [String: Result<RetailInfo, ServiceError>]) {
    self.answers = answers
  }

  var calls: Int { lock.withLock { count } }

  func retailInfo(forSet setNumber: String, region: RetailRegion) async throws -> RetailInfo {
    let answer: Result<RetailInfo, ServiceError> = lock.withLock {
      count += 1
      return answers[setNumber] ?? .failure(.notFound)
    }
    // Lets a second caller arrive while this lookup is still running.
    await Task.yield()
    return try answer.get()
  }
}

struct BricksetRetailPricesTests {
  private let path = "/api/v3.asmx/getSets"

  private func key(_ setNumber: String, apiKey: String = "k") -> String {
    #"\#(path)?apiKey=\#(apiKey)&userHash=&params={"setNumber":"\#(setNumber)"}"#
  }

  private let starfighter = """
  {"status":"success","matches":1,"sets":[{
    "setID":31254,"number":"75316","numberVariant":1,"name":"Mandalorian Starfighter",
    "availability":" Retail ","launchDate":"2021-08-01T00:00:00Z","exitDate":"2023-12-31T00:00:00Z",
    "LEGOCom":{
      "US":{"retailPrice":59.99,"dateFirstAvailable":"2021-08-01T00:00:00Z","dateLastAvailable":"2023-11-30T00:00:00Z"},
      "UK":{"retailPrice":54.99,"dateFirstAvailable":"2021-08-02T00:00:00Z"},
      "CA":{},
      "DE":null
    }
  }]}
  """

  @Test func asksGetSetsForTheBoxNumber() async throws {
    let http = FakeHTTPClient([key("75316-1", apiKey: "secret"): [.init(status: 200, body: starfighter)]])
    _ = try await BricksetRetailPrices(apiKey: "secret", http: http).retailInfo(forSet: " 75316 ", region: .unitedStates)

    let request = try #require(http.requests.first)
    let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
    #expect(components.host == "brickset.com")
    #expect(components.path == path)
    #expect(components.queryItems?.first?.name == "apiKey")
    #expect(components.queryItems?.first { $0.name == "params" }?.value == #"{"setNumber":"75316-1"}"#)
  }

  @Test func readsTheRegionsPriceAndDates() async throws {
    let http = FakeHTTPClient([key("75316-1"): [.init(status: 200, body: starfighter)]])
    let prices = BricksetRetailPrices(apiKey: "k", http: http)

    let us = try await prices.retailInfo(forSet: "75316", region: .unitedStates)
    #expect(us.price == 59.99)
    #expect(us.currencyCode == "USD")
    #expect(us.firstAvailable == day("2021-08-01"))
    #expect(us.lastAvailable == day("2023-11-30"))
    #expect(us.launchDate == day("2021-08-01"))
    #expect(us.exitDate == day("2023-12-31"))
    #expect(us.availability == "Retail")

    let uk = try await prices.retailInfo(forSet: "75316", region: .unitedKingdom)
    #expect(uk.price == 54.99 && uk.currencyCode == "GBP")
    #expect(uk.lastAvailable == nil)

    // An empty or null region has no price, but the set's own dates remain.
    let canada = try await prices.retailInfo(forSet: "75316", region: .canada)
    let germany = try await prices.retailInfo(forSet: "75316", region: .germany)
    #expect(canada.price == nil && germany.price == nil)
    #expect(germany.exitDate == day("2023-12-31"))
  }

  @Test func picksTheMatchingVariant() async throws {
    let body = """
    {"status":"success","matches":2,"sets":[
      {"number":"6038","numberVariant":1,"LEGOCom":{"US":{"retailPrice":10}}},
      {"number":"6038","numberVariant":2,"LEGOCom":{"US":{"retailPrice":20}}}
    ]}
    """
    let http = FakeHTTPClient([key("6038-2"): [.init(status: 200, body: body)]])
    let info = try await BricksetRetailPrices(apiKey: "k", http: http).retailInfo(forSet: "6038-2", region: .unitedStates)
    #expect(info.price == 20)
  }

  @Test func aZeroPriceIsNoPrice() {
    let set = BSSet(number: "40145", numberVariant: 1, legoCom: ["US": BSRegionPrice(retailPrice: 0)])
    #expect(BricksetRetailPrices.info(from: set, region: .unitedStates).price == nil)
  }

  @Test func noSetIsNotFound() async {
    let http = FakeHTTPClient([key("99999-1"): [.init(status: 200, body: #"{"status":"success","matches":0,"sets":[]}"#)]])
    let prices = BricksetRetailPrices(apiKey: "k", http: http)
    await #expect(throws: ServiceError.notFound) { try await prices.retailInfo(forSet: "99999", region: .unitedStates) }
    await #expect(throws: ServiceError.notFound) { try await prices.retailInfo(forSet: "  ", region: .unitedStates) }
    // A blank number never reaches Brickset.
    #expect(http.requests.count == 1)
  }

  @Test(arguments: [
    (#"{"status":"error","message":"Invalid API key"}"#, ServiceError.notConfigured(feature: BricksetClient.keyFeature)),
    (#"{"status":"error","message":"API limit exceeded"}"#, ServiceError.rateLimited),
    ("not json", ServiceError.unreadableResponse),
  ])
  func errorsMapToServiceErrors(body: String, expected: ServiceError) async {
    let http = FakeHTTPClient([key("75316-1"): [.init(status: 200, body: body)]])
    let prices = BricksetRetailPrices(apiKey: "k", http: http)
    await #expect(throws: expected) { try await prices.retailInfo(forSet: "75316", region: .unitedStates) }
  }

  @Test func paramsAreCompactJSON() throws {
    #expect(try BricksetRetailPrices.params(setNumber: "comcon012-1") == #"{"setNumber":"comcon012-1"}"#)
  }

  @Test(arguments: [
    ("2021-08-01T00:00:00Z", "2021-08-01"),
    ("2021-08-01", "2021-08-01"),
    (" 2024-02-29T12:00:00 ", "2024-02-29"),
  ])
  func readsBricksetDates(text: String, expected: String) throws {
    let date = try #require(BricksetDate.parse(text))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    #expect(String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!) == expected)
  }

  @Test(arguments: [nil, "", "soon", "2023-02-30", "0000-00-00T00:00:00"] as [String?])
  func oddDatesAreNil(text: String?) {
    #expect(BricksetDate.parse(text) == nil)
  }

  @Test func servicesUseBricksetPricesOnlyWithAKey() async {
    #expect(AppServices.live(rebrickableKey: "", bricksetKey: "abc").prices is BricksetRetailPrices)
    let unconfigured = AppServices.live(rebrickableKey: "", bricksetKey: "  ").prices
    #expect(unconfigured is UnconfiguredService)
    await #expect(throws: ServiceError.notConfigured(feature: "Retail prices")) {
      try await unconfigured.retailInfo(forSet: "75316", region: .unitedStates)
    }
  }
}

struct RetailInfoTests {
  private let now = day("2026-12-18")

  @Test(arguments: [
    ("en_US", RetailRegion.unitedStates),
    ("en_GB", RetailRegion.unitedKingdom),
    ("fr_CA", RetailRegion.canada),
    ("de_DE", RetailRegion.germany),
    ("fr_FR", RetailRegion.germany),
    ("ja_JP", RetailRegion.unitedStates),
  ])
  func regionFollowsTheLocale(identifier: String, expected: RetailRegion) {
    #expect(RetailRegion(locale: Locale(identifier: identifier)) == expected)
  }

  @Test func aPassedExitDateIsRetired() {
    let info = RetailInfo(region: .unitedStates, price: 59.99, firstAvailable: day("2021-08-01"), exitDate: day("2023-12-31"))
    #expect(info.status(now: now) == .retired(day("2023-12-31")))
  }

  @Test func aFutureExitDateIsStillOnSale() {
    let info = RetailInfo(region: .unitedStates, price: 59.99, firstAvailable: day("2025-01-01"), lastAvailable: day("2025-06-01"), exitDate: day("2027-12-31"))
    #expect(info.status(now: now) == .onSale(since: day("2025-01-01")))
  }

  @Test func longUnlistedWithoutAnExitDateIsRetired() {
    let old = RetailInfo(region: .unitedStates, price: 19.99, firstAvailable: day("2019-01-01"), lastAvailable: day("2021-06-30"))
    #expect(old.status(now: now) == .retired(day("2021-06-30")))
    // Last listed a few weeks ago reads as a source that hasn't checked lately.
    let recent = RetailInfo(region: .unitedStates, price: 19.99, firstAvailable: day("2025-01-01"), lastAvailable: day("2026-11-20"))
    #expect(recent.status(now: now) == .onSale(since: day("2025-01-01")))
  }

  @Test func aFutureLaunchIsComingSoon() {
    let info = RetailInfo(region: .unitedStates, price: 99.99, launchDate: day("2027-03-01"))
    #expect(info.status(now: now) == .comingSoon(day("2027-03-01")))
  }

  @Test func onlyAPriceIsOnSaleAndNothingIsUnknown() {
    #expect(RetailInfo(region: .unitedStates, price: 9.99).status(now: now) == .onSale(since: nil))
    #expect(RetailInfo(region: .unitedStates, price: nil).status(now: now) == .unknown)
  }

  @Test func summaryJoinsPriceAndStatus() {
    let us = Locale(identifier: "en_US")
    let retired = RetailStatus.retired(day("2024-06-30"))
    #expect(RetailInfo.summary(price: 59.99, currencyCode: "USD", status: retired, locale: us) == "$59.99 at LEGO.com · Retired 2024")
    #expect(RetailInfo.summary(price: 59.99, currencyCode: "USD", status: .unknown, locale: us) == "$59.99 at LEGO.com")
    #expect(RetailInfo.summary(price: nil, currencyCode: "USD", status: retired, locale: us) == "Retired 2024")
    #expect(RetailInfo.summary(price: nil, currencyCode: "USD", status: nil, locale: us) == nil)
    #expect(RetailInfo(region: .unitedKingdom, price: 54.99).priceText(locale: Locale(identifier: "en_GB")) == "£54.99")
  }

  @Test func savesAndReadsBack() throws {
    let info = RetailInfo(region: .germany, price: 49.99, firstAvailable: day("2022-01-01"), availability: "Retail")
    let copy = try JSONDecoder().decode(RetailInfo.self, from: JSONEncoder().encode(info))
    #expect(copy == info)
  }
}

struct RetailPriceLookupTests {
  private let now = day("2026-12-18")
  private let starfighter = RetailInfo(region: .unitedStates, price: 59.99)

  private func lookup() -> RetailPriceLookup {
    RetailPriceLookup(cache: RetailPriceCache(defaults: nil))
  }

  @Test func repeatViewsSpendNoCalls() async throws {
    let prices = CountingPrices(["75316": .success(starfighter)])
    let lookup = lookup()
    let first = try await lookup.info(forSet: "75316", region: .unitedStates, using: prices, now: now)
    // The same set written another way is the same entry.
    let second = try await lookup.info(forSet: "75316-1", region: .unitedStates, using: prices, now: now.addingTimeInterval(86_400))
    #expect(first == starfighter && second == starfighter)
    #expect(prices.calls == 1)
    #expect(lookup.latestInfo(forSet: "75316", region: .unitedStates) == starfighter)
  }

  @Test func aWeekOldAnswerIsLookedUpAgain() async throws {
    let prices = CountingPrices(["75316": .success(starfighter)])
    let lookup = lookup()
    _ = try await lookup.info(forSet: "75316", region: .unitedStates, using: prices, now: now)
    let later = now.addingTimeInterval(8 * 86_400)
    #expect(lookup.freshAnswer(forSet: "75316", region: .unitedStates, now: later) == nil)
    _ = try await lookup.info(forSet: "75316", region: .unitedStates, using: prices, now: later)
    #expect(prices.calls == 2)
  }

  @Test func regionsAndVariantsAreSeparate() async throws {
    let prices = CountingPrices(["6038-1": .success(starfighter), "6038-2": .success(starfighter)])
    let lookup = lookup()
    _ = try await lookup.info(forSet: "6038-1", region: .unitedStates, using: prices, now: now)
    _ = try await lookup.info(forSet: "6038-2", region: .unitedStates, using: prices, now: now)
    _ = try await lookup.info(forSet: "6038-1", region: .canada, using: prices, now: now)
    #expect(prices.calls == 3)
  }

  @Test func anUnknownSetIsRememberedButFailuresAreNot() async throws {
    let prices = CountingPrices(["10230": .failure(.rateLimited)])
    let lookup = lookup()
    #expect(try await lookup.info(forSet: "99999", region: .unitedStates, using: prices, now: now) == nil)
    #expect(try await lookup.info(forSet: "99999", region: .unitedStates, using: prices, now: now) == nil)
    #expect(lookup.freshAnswer(forSet: "99999", region: .unitedStates, now: now) == .some(nil))

    await #expect(throws: ServiceError.rateLimited) {
      try await lookup.info(forSet: "10230", region: .unitedStates, using: prices, now: now)
    }
    #expect(lookup.freshAnswer(forSet: "10230", region: .unitedStates, now: now) == nil)
    #expect(prices.calls == 2)
  }

  @Test func callersAtOnceShareOneLookup() async throws {
    let prices = CountingPrices(["75316": .success(starfighter)])
    let lookup = lookup()
    async let first = lookup.info(forSet: "75316", region: .unitedStates, using: prices, now: now)
    async let second = lookup.info(forSet: "75316", region: .unitedStates, using: prices, now: now)
    let answers = try await [first, second]
    #expect(answers == [starfighter, starfighter])
    #expect(prices.calls == 1)
  }

  @Test func theCacheOutlivesTheApp() throws {
    let suite = "RetailPriceLookupTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    RetailPriceCache(defaults: defaults).store(starfighter, for: "75316", region: .unitedStates, now: now)
    let reopened = RetailPriceCache(defaults: defaults)
    #expect(reopened.freshAnswer(for: "75316-1", region: .unitedStates, now: now) == .some(starfighter))
  }

  @Test func oldAnswersAreDroppedWhenSaving() {
    let cache = RetailPriceCache(defaults: nil)
    cache.store(starfighter, for: "75316", region: .unitedStates, now: now)
    cache.store(nil, for: "10230", region: .unitedStates, now: now.addingTimeInterval(60 * 86_400))
    #expect(cache.latestInfo(for: "75316", region: .unitedStates) == nil)
  }

  @Test func theModelShowsWhatTheLookupFound() async {
    let lookup = lookup()
    let model = RetailPriceModel()
    let prices = CountingPrices(["75316": .success(starfighter)])
    let found = await model.load(setNumber: "75316", region: .unitedStates, lookup: lookup, provider: prices)
    #expect(found == .some(starfighter))
    #expect(model.currentPhase(for: "75316") == .loaded(starfighter))
    #expect(model.currentPhase(for: "10230") == .loading)

    await model.load(setNumber: "99999", region: .unitedStates, lookup: lookup, provider: prices)
    #expect(model.currentPhase(for: "99999") == .unlisted)

    await model.load(setNumber: "1", region: .unitedStates, lookup: lookup, provider: UnconfiguredService())
    #expect(model.currentPhase(for: "1") == .needsKey)
  }

  @Test func failuresGetAPlainMessage() {
    #expect(RetailPriceModel.describe(URLError(.notConnectedToInternet)) == String(localized: "Couldn't reach Brickset. Check your connection and try again."))
    #expect(RetailPriceModel.describe(ServiceError.rateLimited) == String(localized: "Brickset's daily limit for your key is used up. Try again tomorrow."))
    // Dates alone still say something; nothing at all is unlisted.
    #expect(RetailPriceModel.phase(for: RetailInfo(region: .unitedStates, price: nil)) == .unlisted)
    #expect(RetailPriceModel.phase(for: nil) == .unlisted)
  }
}

/// Wishlist prices against a real (in-memory) SwiftData store.
struct WishlistPricesTests {
  /// Held for the whole test: a context doesn't keep its container alive.
  private let container: ModelContainer
  private let now = day("2026-12-18")

  init() throws {
    let schema = NextBagStore.schema
    container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  private func item(_ number: String, currency: String = "USD") -> WishlistItem {
    let item = WishlistItem(setNumber: number, name: number, theme: "", currencyCode: currency)
    container.mainContext.insert(item)
    return item
  }

  @Test func needsRefreshWhenMissingOrAWeekOld() {
    let fresh = item("75316-1")
    #expect(WishlistPrices.needsRefresh(fresh, now: now))
    fresh.priceCheckedAt = now.addingTimeInterval(-86_400)
    #expect(!WishlistPrices.needsRefresh(fresh, now: now))
    fresh.priceCheckedAt = now.addingTimeInterval(-WishlistPrices.refreshAfter)
    #expect(WishlistPrices.needsRefresh(fresh, now: now))
    #expect(!WishlistPrices.needsRefresh(item("  "), now: now))
  }

  @Test func recordSavesThePriceAndCurrency() throws {
    let wanted = item("75316-1", currency: "EUR")
    try WishlistPrices.record(RetailInfo(region: .unitedStates, price: 59.99), on: wanted, checkedAt: now, in: container.mainContext)
    #expect(wanted.retailPrice == 59.99)
    #expect(wanted.currencyCode == "USD")
    #expect(wanted.priceCheckedAt == now)

    try WishlistPrices.record(nil, on: wanted, checkedAt: now, in: container.mainContext)
    #expect(wanted.retailPrice == nil)
    #expect(wanted.currencyCode == "USD")
  }

  @Test func aTargetInAnotherCurrencyKeepsItsCurrency() throws {
    let wanted = item("75316-1", currency: "GBP")
    wanted.targetPrice = 40
    try WishlistPrices.record(RetailInfo(region: .unitedStates, price: 59.99), on: wanted, checkedAt: now, in: container.mainContext)
    #expect(wanted.currencyCode == "GBP")
    #expect(wanted.retailPrice == nil)
    #expect(wanted.priceCheckedAt == now)
  }

  @Test func refreshLooksUpOnlyWhatsDueUpToTheLimit() async {
    let prices = CountingPrices([
      "75316-1": .success(RetailInfo(region: .unitedStates, price: 59.99)),
      "21137-1": .success(RetailInfo(region: .unitedStates, price: 99.99)),
      "10230-1": .success(RetailInfo(region: .unitedStates, price: 39.99)),
    ])
    let checked = item("10230-1")
    checked.priceCheckedAt = now
    let items = [item("75316-1"), item("21137-1"), checked]
    let lookup = RetailPriceLookup(cache: RetailPriceCache(defaults: nil))

    let failure = await WishlistPrices.refresh(items, region: .unitedStates, lookup: lookup, provider: prices, context: container.mainContext, limit: 1, now: now)
    #expect(failure == nil)
    #expect(prices.calls == 1)
    #expect(items[0].retailPrice == 59.99)
    #expect(items[1].retailPrice == nil)

    await WishlistPrices.refresh(items, region: .unitedStates, lookup: lookup, provider: prices, context: container.mainContext, now: now)
    #expect(items[1].retailPrice == 99.99)
    #expect(checked.retailPrice == nil)
    #expect(prices.calls == 2)
  }

  @Test func refreshStopsWhenTheKeyIsUsedUp() async {
    let prices = CountingPrices(["75316-1": .failure(.rateLimited), "21137-1": .failure(.rateLimited)])
    let items = [item("75316-1"), item("21137-1")]
    let lookup = RetailPriceLookup(cache: RetailPriceCache(defaults: nil))
    let failure = await WishlistPrices.refresh(items, region: .unitedStates, lookup: lookup, provider: prices, context: container.mainContext, now: now)
    #expect(failure == .busy)
    #expect(prices.calls == 1)
    #expect(items.allSatisfy { $0.priceCheckedAt == nil })
  }
}
