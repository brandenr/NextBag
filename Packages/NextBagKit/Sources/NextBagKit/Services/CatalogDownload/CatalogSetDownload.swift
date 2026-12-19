import Foundation

/// Every LEGO set in Rebrickable's catalog, from the files Rebrickable
/// publishes for download (no API key needed): `sets.csv.gz` and, for
/// naming each set's top-level theme, `themes.csv.gz`. Used to show every
/// set in Spotlight (issue 46). Sets without pieces (books, gear) are left
/// out, as Find a Set does.
public nonisolated struct CatalogSetDownload: Sendable {
  public nonisolated enum Outcome: Equatable, Sendable {
    /// The sets file hasn't changed since `version`.
    case unchanged
    /// The whole list, and the file's version to pass next time.
    case updated(sets: [CatalogSet], version: String)
  }

  static let setsURL = URL(string: "https://cdn.rebrickable.com/media/downloads/sets.csv.gz")!
  static let themesURL = URL(string: "https://cdn.rebrickable.com/media/downloads/themes.csv.gz")!

  private let http: any HTTPClient

  public init(http: any HTTPClient) {
    self.http = http
  }

  /// Downloads the list unless the sets file is still the one with
  /// `version` (its Last-Modified date or ETag), so an unchanged week costs
  /// one small request and no parsing. Parses off the caller's actor.
  @concurrent
  public func fetch(ifChangedFrom version: String?) async throws -> Outcome {
    var request = URLRequest(url: Self.setsURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
    if let version, !version.isEmpty {
      request.setValue(version, forHTTPHeaderField: version.hasPrefix("\"") || version.hasPrefix("W/") ? "If-None-Match" : "If-Modified-Since")
    }
    let setsFile: Data
    let response: HTTPURLResponse
    do {
      (setsFile, response) = try await http.send(request)
    } catch ServiceError.badResponse(statusCode: 304) {
      return .unchanged
    }
    let newVersion = response.value(forHTTPHeaderField: "Last-Modified") ?? response.value(forHTTPHeaderField: "ETag") ?? ""
    if let version, !newVersion.isEmpty, newVersion == version { return .unchanged }

    let themesRequest = URLRequest(url: Self.themesURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
    let (themesFile, _) = try await http.send(themesRequest)
    let sets = try Self.parse(sets: Gzip.decompressIfNeeded(setsFile), themes: Gzip.decompressIfNeeded(themesFile))
    return .updated(sets: sets, version: newVersion)
  }

  /// The sets in the two CSV files, with top-level theme names.
  static func parse(sets setsCSV: Data, themes themesCSV: Data) throws -> [CatalogSet] {
    let themes = CSVReader.records(themesCSV).compactMap { record -> RBTheme? in
      guard let id = record["id"].flatMap(Int.init), let name = record["name"] else { return nil }
      return RBTheme(id: id, parentId: record["parent_id"].flatMap(Int.init), name: name)
    }
    let themeNames = RebrickableCatalog.topLevelThemeNames(themes)
    let records = CSVReader.records(setsCSV)
    guard let first = records.first, first["set_num"] != nil, first["name"] != nil else {
      throw ServiceError.unreadableResponse
    }
    return records.compactMap { record in
      guard let number = record["set_num"], !number.isEmpty, let name = record["name"],
            let pieces = record["num_parts"].flatMap(Int.init), pieces > 0
      else { return nil }
      return CatalogSet(
        setNumber: number,
        name: name,
        theme: record["theme_id"].flatMap(Int.init).flatMap { themeNames[$0] } ?? "",
        year: record["year"].flatMap(Int.init),
        pieceCount: pieces,
        imageURL: record["img_url"].flatMap { $0.isEmpty ? nil : URL(string: $0) }
      )
    }
  }
}
