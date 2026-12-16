import Foundation
import SwiftData

// CloudKit-backed SwiftData rules: every stored property is optional or has a
// default, every relationship is optional, and nothing is `.unique`. Break one
// and the synced store fails to load (the app then opens a local-only store).

/// One owned set, plus where its rebuild stands.
@Model
final class LegoSet {
  /// LEGO's set number without the variant suffix, such as "70708". Empty when unknown.
  var setNumber: String = ""
  var name: String = ""
  var theme: String = ""
  var pieceCount: Int?
  /// Rebuild progress from 0 (still in pieces) to 1 (fully rebuilt). Kept
  /// while the set is a built set, so switching it back restores it.
  var buildProgress: Double = 0
  /// `SetKind`'s raw value. Read and write it through `kind`.
  var kindRawValue: String = SetKind.project.rawValue
  var notes: String = ""
  var dateAdded: Date = Date.now
  /// Set only on rows created from the owned-set list, so copies that two
  /// devices seeded before they synced can be merged. Nil for sets added by hand.
  var seedKey: String?

  @Relationship(deleteRule: .cascade, inverse: \SetPhoto.legoSet)
  var photos: [SetPhoto]? = []

  init(
    setNumber: String,
    name: String,
    theme: String,
    pieceCount: Int? = nil,
    buildProgress: Double = 0,
    kind: SetKind = .project,
    notes: String = "",
    dateAdded: Date = .now,
    seedKey: String? = nil
  ) {
    self.setNumber = setNumber
    self.name = name
    self.theme = theme
    self.pieceCount = pieceCount
    self.buildProgress = buildProgress
    self.kindRawValue = kind.rawValue
    self.notes = notes
    self.dateAdded = dateAdded
    self.seedKey = seedKey
  }

  /// A project set tracks its rebuild; a built set was still built when added.
  var kind: SetKind {
    get { SetKind(storedValue: kindRawValue) }
    set { kindRawValue = newValue.rawValue }
  }

  /// Photos newest first. Use this rather than `photos`, which CloudKit requires to be optional.
  var sortedPhotos: [SetPhoto] {
    (photos ?? []).sorted { $0.dateTaken > $1.dateTaken }
  }
}

extension LegoSet: SetSortable {}

/// A photo of a set, a chunk of one, or a printed piece. Stored outside the
/// database file, which CloudKit uploads as an asset in the user's iCloud storage.
@Model
final class SetPhoto {
  @Attribute(.externalStorage)
  var imageData: Data = Data()
  var caption: String = ""
  var dateTaken: Date = Date.now
  var legoSet: LegoSet?

  init(imageData: Data, caption: String = "", dateTaken: Date = .now) {
    self.imageData = imageData
    self.caption = caption
    self.dateTaken = dateTaken
  }
}
