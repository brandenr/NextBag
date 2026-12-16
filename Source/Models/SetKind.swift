import Foundation

/// How a set is being built: rebuilt from loose pieces (tracked in percent),
/// built new from its numbered bags (tracked bag by bag), or still built when
/// it was added (no progress to track).
///
/// Stored on `LegoSet` as its raw value, so a kind added in a later version
/// syncs as plain text and reads as a project set on an older build.
enum SetKind: String, CaseIterable, Identifiable, Sendable {
  /// Being rebuilt, or rebuilt already. Keeps its progress.
  case project
  /// A new set built from its numbered bags. Tracks "Bag 3 of 8".
  case newBuild
  /// Still built when it was added, so there's nothing to rebuild.
  case built

  var id: Self { self }

  /// The kind's name in the editor and the list filter.
  var title: String {
    switch self {
    case .project: "Project Set"
    case .newBuild: "New Build"
    case .built: "Built Set"
    }
  }

  /// Where the set stands, shown in place of a progress bar for built sets.
  var statusTitle: String {
    switch self {
    case .project: "Rebuilding"
    case .newBuild: "Building"
    case .built: "Still built"
    }
  }

  /// A line explaining the kind under the editor's picker.
  var explanation: String {
    switch self {
    case .project: "A set you're rebuilding from loose pieces. It tracks progress in percent."
    case .newBuild: "A new set you're building from its numbered bags. It tracks which bag you're on."
    case .built: "A set that's still built, so it has no rebuild progress. Any progress it had is kept if you switch it back."
    }
  }

  /// Whether the set has build progress to show and count. A built set doesn't.
  var tracksProgress: Bool { self != .built }

  /// Whether progress moves bag by bag rather than in percent.
  var tracksBags: Bool { self == .newBuild }

  /// Text from the store, with anything unknown read as a project set.
  init(storedValue: String) {
    self = SetKind(rawValue: storedValue) ?? .project
  }
}

/// Which kinds of set the list shows.
enum SetKindFilter: String, CaseIterable, Identifiable, Sendable {
  case all
  case project
  case newBuild
  case built

  var id: Self { self }

  var title: String {
    switch self {
    case .all: "All Sets"
    case .project: SetKind.project.title + "s"
    case .newBuild: SetKind.newBuild.title + "s"
    case .built: SetKind.built.title + "s"
    }
  }

  /// The one kind this filter keeps, or nil when it keeps every kind.
  var kind: SetKind? {
    switch self {
    case .all: nil
    case .project: .project
    case .newBuild: .newBuild
    case .built: .built
    }
  }

  func includes(_ kind: SetKind) -> Bool {
    self.kind.map { $0 == kind } ?? true
  }
}
