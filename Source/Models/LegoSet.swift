import Foundation
import SwiftData

/// One set Branden owns, plus where its rebuild stands.
@Model
final class LegoSet {
  /// LEGO's set number without the variant suffix, such as "70708". Empty when unknown.
  var setNumber: String
  var name: String
  var theme: String
  var pieceCount: Int?
  /// Rebuild progress from 0 (still in pieces) to 1 (fully rebuilt).
  var buildProgress: Double
  var notes: String
  var dateAdded: Date

  @Relationship(deleteRule: .cascade, inverse: \SetPhoto.legoSet)
  var photos: [SetPhoto] = []

  init(
    setNumber: String,
    name: String,
    theme: String,
    pieceCount: Int? = nil,
    buildProgress: Double = 0,
    notes: String = "",
    dateAdded: Date = .now
  ) {
    self.setNumber = setNumber
    self.name = name
    self.theme = theme
    self.pieceCount = pieceCount
    self.buildProgress = buildProgress
    self.notes = notes
    self.dateAdded = dateAdded
  }
}

extension LegoSet: SetSortable {}

/// A photo of a set, a chunk of one, or a printed piece.
@Model
final class SetPhoto {
  @Attribute(.externalStorage)
  var imageData: Data
  var caption: String
  var dateTaken: Date
  var legoSet: LegoSet?

  init(imageData: Data, caption: String = "", dateTaken: Date = .now) {
    self.imageData = imageData
    self.caption = caption
    self.dateTaken = dateTaken
  }
}
