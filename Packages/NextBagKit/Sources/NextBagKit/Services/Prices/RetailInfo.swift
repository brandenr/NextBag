import Foundation

/// A LEGO.com country Brickset lists prices for. Each has its own currency.
public nonisolated enum RetailRegion: String, CaseIterable, Codable, Sendable {
  // Raw values are Brickset's keys under "LEGOCom" and are saved in the
  // price cache: never change one.
  case unitedStates = "US"
  case unitedKingdom = "UK"
  case canada = "CA"
  case germany = "DE"

  /// The region whose LEGO.com prices suit a locale: its own country where
  /// Brickset has it, Germany for other euro countries, else the US.
  public init(locale: Locale = .current) {
    switch locale.region?.identifier.uppercased() {
    case "GB": self = .unitedKingdom
    case "CA": self = .canada
    case "DE": self = .germany
    default: self = locale.currency?.identifier == "EUR" ? .germany : .unitedStates
    }
  }

  /// ISO 4217 code of the prices LEGO.com lists there.
  public var currencyCode: String {
    switch self {
    case .unitedStates: "USD"
    case .unitedKingdom: "GBP"
    case .canada: "CAD"
    case .germany: "EUR"
    }
  }
}

/// Where a set stands at LEGO.com.
public nonisolated enum RetailStatus: Hashable, Sendable {
  /// Not out yet; on sale from this date.
  case comingSoon(Date)
  /// On sale now, since this date when known.
  case onSale(since: Date?)
  /// No longer sold, since this date.
  case retired(Date)
  /// Brickset gives no dates to tell.
  case unknown
}

/// A set's retail price and availability at LEGO.com in one region, as a
/// price source (Brickset) lists it.
public nonisolated struct RetailInfo: Hashable, Codable, Sendable {
  public var region: RetailRegion
  /// LEGO.com's price in `currencyCode`; nil when the region has none.
  public var price: Double?
  /// When LEGO.com in this region first and last listed the set.
  public var firstAvailable: Date?
  public var lastAvailable: Date?
  /// The set's planned launch and retirement, across all regions.
  public var launchDate: Date?
  public var exitDate: Date?
  /// The source's own words for how the set is sold, such as "Retail" or
  /// "LEGO exclusive". Empty when not given.
  public var availability: String

  public init(
    region: RetailRegion, price: Double?, firstAvailable: Date? = nil, lastAvailable: Date? = nil,
    launchDate: Date? = nil, exitDate: Date? = nil, availability: String = ""
  ) {
    self.region = region
    self.price = price
    self.firstAvailable = firstAvailable
    self.lastAvailable = lastAvailable
    self.launchDate = launchDate
    self.exitDate = exitDate
    self.availability = availability
  }

  public var currencyCode: String { region.currencyCode }

  /// How long after LEGO.com last listed a set, with no retirement date
  /// given, it counts as retired. The last-listed date of a set still on
  /// sale trails today by however long ago the source last checked.
  public static let unlistedGrace: TimeInterval = 60 * 24 * 60 * 60

  /// Where the set stands on `now`. A retirement date that has passed wins;
  /// without one, a set LEGO.com stopped listing a while ago is retired.
  public func status(now: Date = .now) -> RetailStatus {
    if let exitDate, exitDate <= now { return .retired(exitDate) }
    if exitDate == nil, let lastAvailable, now.timeIntervalSince(lastAvailable) > Self.unlistedGrace {
      return .retired(lastAvailable)
    }
    let start = firstAvailable ?? launchDate
    if let start, start > now { return .comingSoon(start) }
    if start != nil || price != nil { return .onSale(since: start) }
    return .unknown
  }

  /// "$59.99", or nil without a price.
  public func priceText(locale: Locale = .current) -> String? {
    price.map { Self.priceText($0, currencyCode: currencyCode, locale: locale) }
  }

  /// "$59.99 at LEGO.com · Retired 2024", or whichever parts are known;
  /// nil when there's neither a price nor a status to show. Takes a saved
  /// price, as a wishlist entry keeps.
  public static func summary(price: Double?, currencyCode: String, status: RetailStatus?, locale: Locale = .current) -> String? {
    let priceText = price.map { Self.priceText($0, currencyCode: currencyCode, locale: locale) }
    switch (priceText, status?.label(locale: locale)) {
    case let (price?, status?): return String(localized: "\(price) at LEGO.com · \(status)", bundle: .module)
    case let (price?, nil): return String(localized: "\(price) at LEGO.com", bundle: .module)
    case let (nil, status?): return status
    case (nil, nil): return nil
    }
  }

  /// A price in a currency, as the locale writes it ("$59.99").
  public static func priceText(_ price: Double, currencyCode: String, locale: Locale = .current) -> String {
    price.formatted(.currency(code: currencyCode).locale(locale))
  }
}

public nonisolated extension RetailStatus {
  /// "Retired 2024", "On sale since 2021", "Coming Mar 2027" or "On sale";
  /// nil when unknown.
  func label(locale: Locale = .current) -> String? {
    switch self {
    case .retired(let date):
      let year = Self.year(date, locale: locale)
      return String(localized: "Retired \(year)", bundle: .module)
    case .onSale(let since?):
      let year = Self.year(since, locale: locale)
      return String(localized: "On sale since \(year)", bundle: .module)
    case .onSale(nil):
      return String(localized: "On sale", bundle: .module)
    case .comingSoon(let date):
      let month = date.formatted(.dateTime.month(.abbreviated).year().locale(locale))
      return String(localized: "Coming \(month)", bundle: .module)
    case .unknown:
      return nil
    }
  }

  var isRetired: Bool {
    if case .retired = self { return true }
    return false
  }

  /// The year as text, so it's never written with a thousands separator.
  private static func year(_ date: Date, locale: Locale) -> String {
    date.formatted(.dateTime.year().locale(locale))
  }
}
