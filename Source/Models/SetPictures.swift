import Foundation
import OSLog
import SwiftData

/// What a set's photo shows. Read from the caption, so telling the kinds
/// apart needs no new stored property (and no CloudKit schema change).
enum SetPhotoRole: Sendable, Equatable {
  /// A photo the user took or picked.
  case own
  /// The catalog's picture of the set, fetched to fill a gap.
  case catalog
  /// The loose pieces photographed to find the set when it was added.
  case pieces
}

/// Which photo stands for a set on its card, and whether the set still
/// needs the catalog's picture. Pure, so it's tested without a store.
enum SetPictureRules {
  /// Captions the app writes on photos it adds itself.
  static let catalogCaption = "Catalog picture"
  static let piecesCaption = "Pieces photo"

  nonisolated static func role(ofCaption caption: String) -> SetPhotoRole {
    switch caption {
    case catalogCaption: .catalog
    case piecesCaption: .pieces
    default: .own
    }
  }

  /// The photo to show for a set, given its photos' roles newest first:
  /// the newest of the user's own, else the catalog picture, else the
  /// pieces photo. Nil when there are no photos.
  nonisolated static func coverIndex(roles: [SetPhotoRole]) -> Int? {
    // `min(by:)` keeps the first of equal ranks, which is the newest.
    roles.indices.min { rank(roles[$0]) < rank(roles[$1]) }
  }

  /// True when a catalog lookup could find the set and it has neither a
  /// photo of the user's own nor a catalog picture. A pieces photo alone
  /// doesn't count: loose bricks don't show what the set looks like.
  nonisolated static func needsCatalogPicture(setNumber: String, roles: [SetPhotoRole]) -> Bool {
    hasCatalogNumber(setNumber) && !roles.contains(.own) && !roles.contains(.catalog)
  }

  /// Set numbers have digits; a name typed in the number field ("Mixels")
  /// would only cost a lookup that can't succeed.
  nonisolated static func hasCatalogNumber(_ setNumber: String) -> Bool {
    setNumber.contains(where: \.isNumber)
  }

  private nonisolated static func rank(_ role: SetPhotoRole) -> Int {
    switch role {
    case .own: 0
    case .catalog: 1
    case .pieces: 2
    }
  }
}

extension SetPhoto {
  var role: SetPhotoRole { SetPictureRules.role(ofCaption: caption) }
}

extension LegoSet {
  /// The photo that stands for the set on cards and the Duo screens.
  var coverPhoto: SetPhoto? {
    let photos = sortedPhotos
    return SetPictureRules.coverIndex(roles: photos.map(\.role)).map { photos[$0] }
  }

  var needsCatalogPicture: Bool {
    SetPictureRules.needsCatalogPicture(setNumber: setNumber, roles: (photos ?? []).map(\.role))
  }
}

extension LegoSet: CatalogPictureTarget {
  func attachCatalogPicture(_ jpeg: Data) throws -> Bool {
    // Deleted here or on another device while the picture downloaded.
    guard !isDeleted, let modelContext else { return false }
    let photo = SetPhoto(imageData: jpeg, caption: SetPictureRules.catalogCaption)
    modelContext.insert(photo)
    photo.legoSet = self
    do {
      try modelContext.save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving a catalog picture failed: \(error.localizedDescription, privacy: .public)")
      // Take the unsaved picture back out, so a later save elsewhere
      // doesn't write it and the next fill tries this set again.
      modelContext.delete(photo)
      throw error
    }
    return true
  }
}
