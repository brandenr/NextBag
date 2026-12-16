import SwiftUI

/// How an iPhone Duo is being held. Other iPhones, iPads and Macs report
/// `.standard`.
///
/// Worked out from three things (see `resolve`): the hinge status, which
/// fold is active (the hinge region the system reserves, as a vertical or
/// horizontal strip), and the window's shape.
nonisolated enum DuoPosture: Equatable, Sendable {
  /// No hinge: lay out by size class and width as usual.
  case standard
  /// Closed, on the cover display, held upright.
  case cover
  /// Closed, cover display in landscape: standing on a table like a tent.
  /// Glanceable, hands-free layouts.
  case tented
  /// Part open with a vertical fold, held like a book: two side-by-side pages.
  case book(hinge: CGRect)
  /// Part open with a horizontal fold, standing like a laptop: the upper half
  /// faces you and the lower half lies flat.
  case tabletop(hinge: CGRect)
  /// Fully open and flat: one large canvas, edge to edge across the hinge.
  case flat

  /// The hinge strip to keep content out of, while one is active.
  var hinge: CGRect? {
    switch self {
    case .book(let hinge), .tabletop(let hinge): hinge
    default: nil
    }
  }

  /// A short name for accessibility and diagnostics.
  var name: String {
    switch self {
    case .standard: String(localized: "Standard")
    case .cover: String(localized: "Closed")
    case .tented: String(localized: "Tented")
    case .book: String(localized: "Book")
    case .tabletop: String(localized: "Tabletop")
    case .flat: String(localized: "Open flat")
    }
  }

  /// - Parameters:
  ///   - hinge: The hinge status, `.unavailable` without a hinge.
  ///   - activeFolds: Frames of the active fold regions, in the same space
  ///     as `windowSize`.
  ///   - windowSize: The size of the area being laid out.
  static func resolve(hinge: HingeStatus, activeFolds: [CGRect], windowSize: CGSize) -> DuoPosture {
    let horizontalFold = activeFolds.first { $0.width > $0.height }
    let verticalFold = activeFolds.first { $0.height > $0.width }
    switch hinge {
    case .closed:
      return windowSize.width > windowSize.height ? .tented : .cover
    case .fullyOpen:
      // Open flat, the fold isn't active and content runs across it.
      return .flat
    case .partiallyOpen, .unavailable:
      // Without a status, an active fold still means a Duo mid-fold, so
      // trust the fold.
      if let horizontalFold { return .tabletop(hinge: horizontalFold) }
      if let verticalFold { return .book(hinge: verticalFold) }
      return hinge == .partiallyOpen ? .flat : .standard
    }
  }
}

/// The hinge's fold state, mirrored from UIKit's `UIHinge.Status`
/// (iOS 27.1) so layouts and tests don't need availability checks.
nonisolated enum HingeStatus: Equatable, Sendable {
  /// No hinge, an older system, or a Mac.
  case unavailable
  case closed
  case partiallyOpen
  case fullyOpen
}
