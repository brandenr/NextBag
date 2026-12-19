import Foundation
import NextBagKit
import Observation
import SwiftData

/// Carries "show this" from Siri, Shortcuts, a Spotlight tap or Visual
/// Intelligence to the window, which shows it and then clears the request.
/// One per app, handed to the intents at launch and to the views through
/// the environment.
@MainActor
@Observable
public final class SetNavigator {
  /// What a window is asked to show.
  public enum Request: Equatable, Sendable {
    /// A set in the collection: its page.
    case set(PersistentIdentifier)
    /// A catalog set the collection may not have: its catalog page.
    case catalogSet(number: String)
    /// Which owned sets have this part: Piece Finder, searched for it.
    case piece(partNumber: String)
    /// Every set a photo could be from (Visual Intelligence's More Results).
    case photoMatches(jpeg: Data)
    /// Find a Set, searching the catalog for this text.
    case catalogSearch(text: String)
  }

  /// The next thing to show, until a window shows it.
  public private(set) var request: Request?

  public init() {}

  /// The set to show next, when the request is for an owned set.
  public var requestedSet: PersistentIdentifier? {
    if case .set(let id) = request { id } else { nil }
  }

  public func open(_ id: PersistentIdentifier) {
    request = .set(id)
  }

  public func show(_ request: Request) {
    self.request = request
  }

  /// Called by the window that showed the request.
  public func clearRequest() {
    request = nil
  }
}
