import Foundation

/// What a store link opens: the store's own search, or the set's own page.
public nonisolated enum StoreLinkKind: String, Sendable, Hashable {
  case search
  case productPage
}

/// One store's link to one set, built from the set's number (or its name
/// when it has none). The app only opens it; it never reads store pages.
public nonisolated struct StoreLink: Sendable, Hashable, Identifiable {
  /// The store's stable id ("amazon"), from its `StoreLinkTemplate`.
  public let storeID: String
  /// The store's name as shown on its button ("Amazon").
  public let storeName: String
  public let url: URL
  public let kind: StoreLinkKind

  public var id: String { storeID }

  public init(storeID: String, storeName: String, url: URL, kind: StoreLinkKind) {
    self.storeID = storeID
    self.storeName = storeName
    self.url = url
    self.kind = kind
  }
}

/// How one store finds a set: a page and the query parameter that takes the
/// set. Adding a store, or a country's list, is one entry.
public nonisolated struct StoreLinkTemplate: Sendable, Hashable, Identifiable {
  public nonisolated enum Lookup: Sendable, Hashable {
    /// The store's search for the set number. `addsBrand` puts "LEGO" in
    /// front, for stores that sell more than LEGO.
    case search(parameter: String, addsBrand: Bool = true)
    /// A catalog page for the full set number with its variant ("75316-1").
    case catalogItem(parameter: String)
  }

  public let id: String
  public let name: String
  /// The page the set is added to as a query item. Any query it already has
  /// is kept.
  public let page: URL
  public let lookup: Lookup

  public init(id: String, name: String, page: URL, lookup: Lookup) {
    self.id = id
    self.name = name
    self.page = page
    self.lookup = lookup
  }

  /// The link for a set, or nil when the set gives this store nothing to
  /// look for (a catalog page needs a number; a search takes the name
  /// when there's no number).
  public func link(setNumber: String, name: String) -> StoreLink? {
    guard let term = term(setNumber: setNumber, name: name),
          var components = URLComponents(url: page, resolvingAgainstBaseURL: false)
    else { return nil }
    components.percentEncodedQueryItems = (components.percentEncodedQueryItems ?? [])
      + [URLQueryItem(name: parameter, value: Self.encoded(term))]
    guard let url = components.url else { return nil }
    return StoreLink(storeID: id, storeName: self.name, url: url, kind: kind)
  }

  private var parameter: String {
    switch lookup {
    case .search(let parameter, _), .catalogItem(let parameter): parameter
    }
  }

  private var kind: StoreLinkKind {
    switch lookup {
    case .search: .search
    case .catalogItem: .productPage
    }
  }

  /// What the store is asked for: the set number without a catalog variant
  /// for a search ("75316"), with one for a catalog page ("75316-1").
  private func term(setNumber: String, name: String) -> String? {
    let number = setNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    let bareNumber = SetDetailsDraft.cleanedSetNumber(number)
    switch lookup {
    case .search(_, let addsBrand):
      let query = bareNumber.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : bareNumber
      guard !query.isEmpty else { return nil }
      return addsBrand ? "LEGO \(query)" : query
    case .catalogItem:
      guard !number.isEmpty else { return nil }
      // A number that already names its variant keeps it; the rest are the first.
      return bareNumber != number ? number : "\(number)-1"
    }
  }

  /// Unreserved URL characters only, so a name with "&", "+", "#" or
  /// accents can't end the query early or change its meaning.
  private static let unreserved = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
  )

  static func encoded(_ term: String) -> String {
    term.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
  }
}

public nonisolated extension StoreLinkTemplate {
  /// The stores linked in the United States, in the order they show.
  static let unitedStates: [StoreLinkTemplate] = [
    StoreLinkTemplate(id: "lego", name: "LEGO.com", page: URL(string: "https://www.lego.com/en-us/search")!, lookup: .search(parameter: "q", addsBrand: false)),
    StoreLinkTemplate(id: "amazon", name: "Amazon", page: URL(string: "https://www.amazon.com/s")!, lookup: .search(parameter: "k")),
    StoreLinkTemplate(id: "walmart", name: "Walmart", page: URL(string: "https://www.walmart.com/search")!, lookup: .search(parameter: "q")),
    StoreLinkTemplate(id: "target", name: "Target", page: URL(string: "https://www.target.com/s")!, lookup: .search(parameter: "searchTerm")),
    StoreLinkTemplate(id: "bricklink", name: "BrickLink", page: URL(string: "https://www.bricklink.com/v2/catalog/catalogitem.page")!, lookup: .catalogItem(parameter: "S")),
  ]
}

/// Store links built from a list of store templates, with no network and
/// no key. Issue 29's deal source can replace a store's search link with
/// its product page behind the same protocol.
public nonisolated struct StoreSearchLinks: StoreLinkProvider {
  public var stores: [StoreLinkTemplate]

  public init(stores: [StoreLinkTemplate] = StoreLinkTemplate.unitedStates) {
    self.stores = stores
  }

  public func links(forSetNumber setNumber: String, name: String) -> [StoreLink] {
    stores.compactMap { $0.link(setNumber: setNumber, name: name) }
  }
}
