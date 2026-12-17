import AppIntents
import Foundation
import NextBagKit
import OSLog

/// A catalog set the collection doesn't have, as Visual Intelligence shows
/// it. Its ID is the catalog's set number ("75192-1"); tapping it opens the
/// set's catalog page (`OpenCatalogSetIntent`).
public struct CatalogSetEntity: AppEntity {
  public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Catalog Set")
  public static let defaultQuery = CatalogSetEntityQuery()

  public let id: String

  @Property(title: "Name")
  public var name: String

  @Property(title: "Theme")
  public var theme: String

  /// A small JPEG of the catalog picture. Nil when it couldn't be fetched in time.
  public var thumbnail: Data?

  /// "#75192 · Star Wars · 2017", or whichever of these the set has.
  public let detailLine: String

  public init(_ set: CatalogSet, thumbnail: Data? = nil) {
    id = set.setNumber
    detailLine = set.detailLine
    self.thumbnail = thumbnail
    self.name = set.name
    self.theme = set.theme
  }

  public var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(
      title: "\(name)",
      subtitle: "\(detailLine)",
      image: thumbnail.map { DisplayRepresentation.Image(data: $0) }
        ?? DisplayRepresentation.Image(systemName: "shippingbox")
    )
  }
}

/// Finds catalog sets again by set number, for an intent that was handed
/// one. Without the catalog (no key, offline) the set still opens, named by
/// its number.
public struct CatalogSetEntityQuery: EntityQuery {
  @Dependency private var serviceSettings: ServiceSettings

  public init() {}

  @MainActor
  public func entities(for identifiers: [CatalogSetEntity.ID]) async throws -> [CatalogSetEntity] {
    let catalog = serviceSettings.services.catalog
    var entities: [CatalogSetEntity] = []
    for number in identifiers {
      do {
        entities.append(CatalogSetEntity(try await catalog.set(number: number)))
      } catch {
        Logger(subsystem: "com.goplaysoftware.nextbag", category: "Intents")
          .notice("A catalog set couldn't be looked up again: \(error.localizedDescription, privacy: .public)")
        entities.append(CatalogSetEntity(CatalogSet(
          setNumber: number,
          name: SetDetailsDraft.placeholderName(forSetNumber: number),
          theme: ""
        )))
      }
    }
    return entities
  }
}

/// A piece Visual Intelligence's image looked like. Its ID is the part
/// number; tapping it shows which owned sets have it (`OpenPieceIntent`).
public struct PieceEntity: AppEntity {
  public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Piece")
  public static let defaultQuery = PieceEntityQuery()

  public let id: String

  @Property(title: "Name")
  public var name: String

  /// A small JPEG of the part's picture. Nil when it couldn't be fetched in time.
  public var thumbnail: Data?

  public init(partNumber: String, name: String, thumbnail: Data? = nil) {
    id = partNumber
    self.thumbnail = thumbnail
    self.name = name
  }

  public init(_ item: RecognizedItem, thumbnail: Data? = nil) {
    self.init(partNumber: item.itemID, name: item.name, thumbnail: thumbnail)
  }

  public var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(
      title: "\(name)",
      subtitle: "Part \(id) · Find it in your sets",
      image: thumbnail.map { DisplayRepresentation.Image(data: $0) }
        ?? DisplayRepresentation.Image(systemName: "puzzlepiece")
    )
  }
}

/// Finds pieces again by part number. Only the number is needed to search
/// for one, so it stands in for the name.
public struct PieceEntityQuery: EntityQuery {
  public init() {}

  public func entities(for identifiers: [PieceEntity.ID]) async throws -> [PieceEntity] {
    identifiers.map { PieceEntity(partNumber: $0, name: $0) }
  }
}

/// Opens a catalog set's page in Next Bag, as from Find a Set. Visual
/// Intelligence runs it when someone taps a catalog set.
public struct OpenCatalogSetIntent: OpenIntent {
  public static let title: LocalizedStringResource = "Open Catalog Set"
  public static let description = IntentDescription("Shows a set from the LEGO catalog in Next Bag, owned or not.")

  @Parameter(title: "Set")
  public var target: CatalogSetEntity

  @Dependency private var navigator: SetNavigator

  public init() {}

  public init(target: CatalogSetEntity) {
    self.target = target
  }

  @MainActor
  public func perform() async throws -> some IntentResult {
    navigator.show(.catalogSet(number: target.id))
    return .result()
  }
}

/// Shows which owned sets have a piece, in Piece Finder. Visual
/// Intelligence runs it when someone taps a piece.
public struct OpenPieceIntent: OpenIntent {
  public static let title: LocalizedStringResource = "Find a Piece's Set"
  public static let description = IntentDescription("Shows which of your sets have a piece, by its part number.")

  @Parameter(title: "Piece")
  public var target: PieceEntity

  @Dependency private var navigator: SetNavigator

  public init() {}

  public init(target: PieceEntity) {
    self.target = target
  }

  @MainActor
  public func perform() async throws -> some IntentResult {
    navigator.show(.piece(partNumber: target.id))
    return .result()
  }
}
