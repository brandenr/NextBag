import AppIntents
import CoreSpotlight
import Foundation
import NextBagKit
import SwiftData
import UniformTypeIdentifiers

/// One owned set as Siri, Shortcuts and Spotlight see it. A snapshot: the
/// set itself stays in SwiftData, found again by `id` (`SetEntityID`).
public struct SetEntity: AppEntity, IndexedEntity {
  public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Set")
  public static let defaultQuery = SetEntityQuery()

  public let id: String

  @Property(title: "Name")
  public var name: String

  @Property(title: "Set Number")
  public var setNumber: String

  @Property(title: "Theme")
  public var theme: String

  @Property(title: "Progress")
  public var status: String

  /// A small JPEG of the set's cover photo, for Spotlight and Visual
  /// Intelligence. Nil in query results, which don't need one.
  public var thumbnail: Data?

  /// Thumbnails' longest side, in pixels.
  public nonisolated static let thumbnailEdge = 300

  /// A photo shrunk to a thumbnail. Run it off the main actor.
  public nonisolated static func thumbnailJPEG(from imageData: Data) -> Data? {
    ImageDownscaler.jpeg(from: imageData, maxEdge: thumbnailEdge)
  }

  public init(id: String, name: String, setNumber: String, theme: String, status: String, thumbnail: Data? = nil) {
    self.id = id
    self.thumbnail = thumbnail
    self.name = name
    self.setNumber = setNumber
    self.theme = theme
    self.status = status
  }

  /// The entity for a saved set; nil while its ID can't be written down.
  @MainActor
  public init?(_ set: LegoSet, thumbnail: Data? = nil) {
    guard let id = SetEntityID.string(for: set.persistentModelID) else { return nil }
    self.init(
      id: id,
      name: set.name,
      setNumber: set.setNumber,
      theme: set.theme,
      status: set.progressSummary.statusTitle,
      thumbnail: thumbnail
    )
  }

  /// "75192 · Star Wars", or whichever of the two the set has.
  public var detailLine: String {
    [setNumber, theme]
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .joined(separator: " · ")
  }

  public var displayRepresentation: DisplayRepresentation {
    let subtitle = [detailLine, status].filter { !$0.isEmpty }.joined(separator: " · ")
    return DisplayRepresentation(
      title: "\(name)",
      subtitle: "\(subtitle)",
      image: thumbnail.map { DisplayRepresentation.Image(data: $0) }
    )
  }

  /// What Spotlight shows and searches: the name, number, theme and progress.
  public var attributeSet: CSSearchableItemAttributeSet {
    let attributes = CSSearchableItemAttributeSet(contentType: .content)
    attributes.displayName = name
    attributes.title = name
    attributes.contentDescription = [detailLine, status].filter { !$0.isEmpty }.joined(separator: "\n")
    attributes.keywords = [setNumber, theme].filter { !$0.isEmpty }
    attributes.thumbnailData = thumbnail
    // Above catalog sets (`CatalogSetEntity`, 0), as far as Spotlight follows the hint.
    attributes.rankingHint = 1
    return attributes
  }
}
