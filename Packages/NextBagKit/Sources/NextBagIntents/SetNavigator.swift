import Foundation
import NextBagKit
import Observation
import SwiftData

/// Carries "open this set" from Siri, Shortcuts or a Spotlight tap to the
/// window, which shows the set and then clears the request. One per app,
/// handed to the intents at launch and to the views through the environment.
@MainActor
@Observable
public final class SetNavigator {
  /// The set to show next, until a window shows it.
  public private(set) var requestedSet: PersistentIdentifier?

  public init() {}

  public func open(_ id: PersistentIdentifier) {
    requestedSet = id
  }

  /// Called by the window that showed the set.
  public func clearRequest() {
    requestedSet = nil
  }
}
