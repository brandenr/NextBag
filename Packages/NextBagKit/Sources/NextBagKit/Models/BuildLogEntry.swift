import Foundation
import SwiftData

/// One dated entry in a set's build log: what got done in a session, with
/// an optional photo. Cascade-deletes with its set.
@Model
public final class BuildLogEntry {
  public var loggedAt: Date = Date.now
  public var note: String = ""
  /// A photo from the session, stored downscaled like set photos.
  @Attribute(.externalStorage)
  public var imageData: Data?
  public var legoSet: LegoSet?

  public init(note: String, imageData: Data? = nil, loggedAt: Date = .now) {
    self.note = note
    self.imageData = imageData
    self.loggedAt = loggedAt
  }
}
