import Foundation
import OSLog
import SwiftData

/// What a set's photo shows. Read from the caption, so telling the kinds
/// apart needs no new stored property (and no CloudKit schema change). A
/// photo picked as the cover keeps its role: the cover mark is a prefix.
public nonisolated enum SetPhotoRole: Sendable, Equatable {
  /// A photo the user took or picked.
  case own
  /// The catalog's picture of the set, fetched to fill a gap.
  case catalog
  /// The loose pieces photographed to find the set when it was added.
  case pieces
}

/// Which photo stands for a set on its card, and whether the set still
/// needs the catalog's picture. Pure, so it's tested without a store.
public nonisolated enum SetPictureRules {
  /// Captions the app writes on photos it adds itself.
  public static let catalogCaption = "Catalog picture"
  public static let piecesCaption = "Pieces photo"
  /// Marks the photo the user picked as the set's cover. It leads the
  /// caption, so it reads well to VoiceOver and keeps any role after it.
  public static let coverCaption = "Cover photo"
  private static let coverSeparator = " · "

  public static func role(ofCaption caption: String) -> SetPhotoRole {
    switch withoutCoverMark(caption) {
    case catalogCaption: .catalog
    case piecesCaption: .pieces
    default: .own
    }
  }

  /// True for a photo the user picked as the set's cover.
  public static func isCover(caption: String) -> Bool {
    caption == coverCaption || caption.hasPrefix(coverCaption + coverSeparator)
  }

  /// The caption with the cover mark added or taken off, keeping the rest:
  /// "Catalog picture" becomes "Cover photo · Catalog picture" and back.
  public static func caption(_ caption: String, markedAsCover: Bool) -> String {
    let base = withoutCoverMark(caption)
    guard markedAsCover else { return base }
    return base.isEmpty ? coverCaption : coverCaption + coverSeparator + base
  }

  private static func withoutCoverMark(_ caption: String) -> String {
    if caption == coverCaption { return "" }
    let prefix = coverCaption + coverSeparator
    return caption.hasPrefix(prefix) ? String(caption.dropFirst(prefix.count)) : caption
  }

  /// The photo to show for a set, given its photos' roles newest first:
  /// the newest of the user's own, else the catalog picture, else the
  /// pieces photo. Nil when there are no photos.
  public static func coverIndex(roles: [SetPhotoRole]) -> Int? {
    // `min(by:)` keeps the first of equal ranks, which is the newest.
    roles.indices.min { rank(roles[$0]) < rank(roles[$1]) }
  }

  /// The photo the user picked as the cover, else the one `coverIndex(roles:)`
  /// picks. `captions` are the photos' captions, newest first.
  public static func coverIndex(captions: [String]) -> Int? {
    captions.firstIndex(where: isCover(caption:)) ?? coverIndex(roles: captions.map(role(ofCaption:)))
  }

  /// True when a catalog lookup could find the set and it has neither a
  /// photo of the user's own nor a catalog picture. A pieces photo alone
  /// doesn't count: loose bricks don't show what the set looks like.
  public static func needsCatalogPicture(setNumber: String, roles: [SetPhotoRole]) -> Bool {
    hasCatalogNumber(setNumber) && !roles.contains(.own) && !roles.contains(.catalog)
  }

  /// Set numbers have digits; a name typed in the number field ("Mixels")
  /// would only cost a lookup that can't succeed.
  public static func hasCatalogNumber(_ setNumber: String) -> Bool {
    setNumber.contains(where: \.isNumber)
  }

  private static func rank(_ role: SetPhotoRole) -> Int {
    switch role {
    case .own: 0
    case .catalog: 1
    case .pieces: 2
    }
  }
}

public extension SetPhoto {
  var role: SetPhotoRole { SetPictureRules.role(ofCaption: caption) }
  /// The user picked this photo as the set's cover.
  var isChosenCover: Bool { SetPictureRules.isCover(caption: caption) }
}

public extension LegoSet {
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
  /// Pictures for sets without one, details where the piece count, name or
  /// theme is empty, and instructions not yet looked up.
  public var catalogNeeds: CatalogNeeds {
    guard SetPictureRules.hasCatalogNumber(setNumber) else { return [] }
    var needs: CatalogNeeds = []
    if needsCatalogPicture { needs.insert(.picture) }
    if (pieceCount ?? 0) <= 0 || needsCatalogName || theme.trimmingCharacters(in: .whitespaces).isEmpty {
      needs.insert(.details)
    }
    if instructionsCheckedAt == nil { needs.insert(.instructions) }
    return needs
  }

  /// An empty name, or the "Set 21335" stand-in an import gives a set
  /// it couldn't look up, so a later fill puts the real name in.
  private var needsCatalogName: Bool {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    return trimmed.isEmpty || trimmed == SetDetailsDraft.placeholderName(forSetNumber: setNumber)
  }

  /// Fills only what's still empty, so your own edits stay as they are.
  public func applyCatalogFill(_ fill: CatalogFill) throws -> Bool {
    guard !isDeleted, let modelContext else { return false }
    // Kept to put back on a failed save. A rollback would also throw away
    // edits made elsewhere in the app that aren't saved yet.
    let before = (pieceCount, name, theme, instructionsRaw, instructionsCheckedAt)
    func restore() {
      (pieceCount, name, theme, instructionsRaw, instructionsCheckedAt) = before
      syncInstructionBooklets()
    }
    var changed = false
    if let details = fill.details {
      if (pieceCount ?? 0) <= 0, let pieces = details.pieceCount, pieces > 0 {
        pieceCount = pieces
        changed = true
      }
      if needsCatalogName, !details.name.isEmpty {
        name = details.name
        changed = true
      }
      if theme.trimmingCharacters(in: .whitespaces).isEmpty, !details.theme.isEmpty {
        theme = details.theme
        changed = true
      }
    }
    if let booklets = fill.booklets {
      if instructionsRaw.isEmpty, !booklets.isEmpty {
        savedBooklets = booklets
        changed = true
      }
      instructionsCheckedAt = .now
    }
    if let picture = fill.picture, needsCatalogPicture {
      // Saves the details too.
      do {
        return try attachCatalogPicture(picture) || changed
      } catch {
        restore()
        throw error
      }
    }
    guard modelContext.hasChanges else { return changed }
    do {
      try modelContext.save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving catalog details failed: \(error.localizedDescription, privacy: .public)")
      restore()
      throw error
    }
    return changed
  }

  public func attachCatalogPicture(_ jpeg: Data) throws -> Bool {
    try addPhoto(jpeg, caption: SetPictureRules.catalogCaption) != nil
  }

  /// Saves a photo (already downscaled) with the set, so it has its lasting
  /// ID at once: Undo deletes hide photos by ID. Nil when the set was
  /// deleted, here or on another device, while the photo loaded. Throws when
  /// the save fails, after taking the unsaved photo back out, so a later
  /// save elsewhere doesn't write it.
  @discardableResult
  public func addPhoto(_ jpeg: Data, caption: String = "") throws -> SetPhoto? {
    guard !isDeleted, let modelContext else { return nil }
    let photo = SetPhoto(imageData: jpeg, caption: caption)
    modelContext.insert(photo)
    photo.legoSet = self
    do {
      try modelContext.save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving a photo failed: \(error.localizedDescription, privacy: .public)")
      modelContext.delete(photo)
      throw error
    }
    return photo
  }

  /// Makes the photo the cover, or stops using it as the cover when it is
  /// one, and saves. Throws when the save fails, after rolling back.
  public func toggleCover(_ photo: SetPhoto) throws {
    chooseCover(isChosenCover(photo) ? nil : photo)
    guard let modelContext else { return }
    do {
      try modelContext.save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving the cover photo failed: \(error.localizedDescription, privacy: .public)")
      modelContext.rollback()
      throw error
    }
  }
}
