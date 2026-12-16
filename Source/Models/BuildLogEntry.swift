import Foundation
import SwiftData

/// One dated entry in a set's build log: what got done in a session, with
/// an optional photo. Cascade-deletes with its set.
@Model
final class BuildLogEntry {
  var loggedAt: Date = Date.now
  var note: String = ""
  /// A photo from the session, stored downscaled like set photos.
  @Attribute(.externalStorage)
  var imageData: Data?
  var legoSet: LegoSet?

  init(note: String, imageData: Data? = nil, loggedAt: Date = .now) {
    self.note = note
    self.imageData = imageData
    self.loggedAt = loggedAt
  }
}
