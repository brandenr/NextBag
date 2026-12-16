import Foundation
import OSLog
import SwiftData

/// What a set's photo shows. Read from the caption, so telling the kinds
/// apart needs no new stored property (and no CloudKit schema change). A
/// photo picked as the cover keeps its role: the cover mark is a prefix.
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
  /// Marks the photo the user picked as the set's cover. It leads the
  /// caption, so it reads well to VoiceOver and keeps any role after it.
  static let coverCaption = "Cover photo"
  private static let coverSeparator = " · "

  nonisolated static func role(ofCaption caption: String) -> SetPhotoRole {
    switch withoutCoverMark(caption) {
    case catalogCaption: .catalog
    case piecesCaption: .pieces
    default: .own
    }
  }

  /// True for a photo the user picked as the set's cover.
  nonisolated static func isCover(caption: String) -> Bool {
    caption == coverCaption || caption.hasPrefix(coverCaption + coverSeparator)
  }

  /// The caption with the cover mark added or taken off, keeping the rest:
  /// "Catalog picture" becomes "Cover photo · Catalog picture" and back.
  nonisolated static func caption(_ caption: String, markedAsCover: Bool) -> String {
    let base = withoutCoverMark(caption)
    guard markedAsCover else { return base }
    return base.isEmpty ? coverCaption : coverCaption + coverSeparator + base
  }

  private nonisolated static func withoutCoverMark(_ caption: String) -> String {
    if caption == coverCaption { return "" }
    let prefix = coverCaption + coverSeparator
    return caption.hasPrefix(prefix) ? String(caption.dropFirst(prefix.count)) : caption
  }

  /// The photo to show for a set, given its photos' roles newest first:
  /// the newest of the user's own, else the catalog picture, else the
  /// pieces photo. Nil when there are no photos.
  nonisolated static func coverIndex(roles: [SetPhotoRole]) -> Int? {
    // `min(by:)` keeps the first of equal ranks, which is the newest.
    roles.indices.min { rank(roles[$0]) < rank(roles[$1]) }
  }

  /// The photo the user picked as the cover, else the one `coverIndex(roles:)`
  /// picks. `captions` are the photos' captions, newest first.
  nonisolated static func coverIndex(captions: [String]) -> Int? {
    captions.firstIndex(where: isCover(caption:)) ?? coverIndex(roles: captions.map(role(ofCaption:)))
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
  /// The user picked this photo as the set's cover.
  var isChosenCover: Bool { SetPictureRules.isCover(caption: caption) }
}

extension LegoSet {
  /// The photo that stands for the set on cards and the Duo screens.
  var coverPhoto: SetPhoto? {
    let photos = sortedPhotos
    return SetPictureRules.coverIndex(captions: photos.map(\.caption)).map { photos[$0] }
  }

  /// Whether the photo is the cover the user picked. When two devices each
  /// picked one before syncing, only the one that wins (the newest) counts,
  /// so a badge never shows on a photo the card doesn't use.
  func isChosenCover(_ photo: SetPhoto) -> Bool {
    photo.isChosenCover && coverPhoto == photo
  }

  /// Makes the photo the set's cover, or with nil goes back to the newest
  /// photo. Only marks captions; the caller saves.
  func chooseCover(_ chosen: SetPhoto?) {
    for photo in photos ?? [] {
      let marked = SetPictureRules.caption(photo.caption, markedAsCover: photo == chosen)
      if marked != photo.caption { photo.caption = marked }
    }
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
