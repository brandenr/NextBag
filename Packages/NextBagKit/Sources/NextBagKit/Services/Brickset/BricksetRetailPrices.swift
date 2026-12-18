import Foundation

/// LEGO.com retail prices and dates from Brickset's API (v3) `getSets`,
/// with the user's own Brickset key. Each call counts against the key's
/// daily limit (about 100), so callers go through `RetailPriceLookup`,
/// which caches answers for a week.
nonisolated struct BricksetRetailPrices: PriceProvider {
  var client: BricksetClient

  init(apiKey: String, http: any HTTPClient) {
    client = BricksetClient(apiKey: apiKey, http: http)
  }

  func retailInfo(forSet setNumber: String, region: RetailRegion) async throws -> RetailInfo {
    guard let number = SetDetailsDraft.catalogSetNumber(setNumber) else { throw ServiceError.notFound }
    let request = try client.makeRequest(method: "getSets", query: [
      // Only needed for a user's own collection; the method still wants it.
      URLQueryItem(name: "userHash", value: ""),
      URLQueryItem(name: "params", value: try Self.params(setNumber: number)),
    ])
    let response = try await client.send(request, as: BSSetsResponse.self)
    guard let set = Self.match(number, in: response.sets ?? []) else { throw ServiceError.notFound }
    return Self.info(from: set, region: region)
  }

  // MARK: Helpers

  /// `getSets`' search, as JSON: `{"setNumber":"75316-1"}`.
  static func params(setNumber: String) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(["setNumber": setNumber])
    return String(decoding: data, as: UTF8.self)
  }

  /// The answer's set with this number and variant, else its only set.
  static func match(_ number: String, in sets: [BSSet]) -> BSSet? {
    let wanted = number.lowercased()
    return sets.first { $0.catalogNumber?.lowercased() == wanted } ?? (sets.count == 1 ? sets.first : nil)
  }

  static func info(from set: BSSet, region: RetailRegion) -> RetailInfo {
    let local = set.legoCom?[region.rawValue] ?? nil
    return RetailInfo(
      region: region,
      price: local?.retailPrice.flatMap { $0 > 0 ? $0 : nil },
      firstAvailable: BricksetDate.parse(local?.dateFirstAvailable),
      lastAvailable: BricksetDate.parse(local?.dateLastAvailable),
      launchDate: BricksetDate.parse(set.launchDate),
      exitDate: BricksetDate.parse(set.exitDate),
      availability: set.availability?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    )
  }
}

/// Brickset's dates ("2021-08-01T00:00:00Z", sometimes without the zone).
/// Only the day matters, read as that day in UTC.
nonisolated enum BricksetDate {
  static func parse(_ text: String?) -> Date? {
    guard let text, let match = text.trimmingCharacters(in: .whitespaces).prefixMatch(of: /(\d{4})-(\d{2})-(\d{2})/),
          let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
    else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let components = DateComponents(year: year, month: month, day: day)
    guard components.isValidDate(in: calendar) else { return nil }
    return calendar.date(from: components)
  }
}

// Brickset's JSON for `getSets`, only the fields used.

nonisolated struct BSSetsResponse: BricksetResponse {
  var status: String
  var message: String?
  var matches: Int?
  var sets: [BSSet]?
}

nonisolated struct BSSet: Decodable, Sendable {
  var number: String?
  var numberVariant: Int?
  var availability: String?
  var launchDate: String?
  var exitDate: String?
  /// Prices by region key ("US", "UK", "CA", "DE"); a region may be null.
  var legoCom: [String: BSRegionPrice?]?

  nonisolated enum CodingKeys: String, CodingKey {
    case number, numberVariant, availability, launchDate, exitDate
    case legoCom = "LEGOCom"
  }

  /// "75316-1", from the number and its variant.
  var catalogNumber: String? {
    guard let number, !number.isEmpty else { return nil }
    return "\(number)-\(numberVariant ?? 1)"
  }
}

nonisolated struct BSRegionPrice: Decodable, Sendable {
  var retailPrice: Double?
  var dateFirstAvailable: String?
  var dateLastAvailable: String?
}
