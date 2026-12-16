import Foundation

/// How a set is being built: rebuilt from loose pieces (tracked in percent),
/// built new from its numbered bags (tracked bag by bag), or still built when
/// it was added (no progress to track).
///
/// Stored on `LegoSet` as its raw value, so a kind added in a later version
/// syncs as plain text and reads as a project set on an older build.
public nonisolated enum SetKind: String, CaseIterable, Identifiable, Sendable {
  /// Being rebuilt, or rebuilt already. Keeps its progress.
  case project
  /// A new set built from its numbered bags. Tracks "Bag 3 of 8".
  case newBuild
  /// Still built when it was added, so there's nothing to rebuild.
  case built

  public var id: Self { self }

  /// The kind's name in the editor and the list filter.
  public var title: String {
    switch self {
    case .project: String(localized: "Project Set", bundle: .module)
    case .newBuild: String(localized: "New Build", bundle: .module)
    case .built: String(localized: "Built Set", bundle: .module)
    }
  }

  /// Where the set stands, shown in place of a progress bar for built sets.
  public var statusTitle: String {
    switch self {
    case .project: String(localized: "Rebuilding", bundle: .module)
    case .newBuild: String(localized: "Building", bundle: .module)
    case .built: String(localized: "Still built", bundle: .module)
    }
  }

  /// A line explaining the kind under the editor's picker.
  public var explanation: String {
    switch self {
    case .project: String(localized: "A set you're rebuilding from loose pieces. It tracks progress in percent.", bundle: .module)
    case .newBuild: String(localized: "A new set you're building from its numbered bags. It tracks which bag you're on.", bundle: .module)
    case .built: String(localized: "A set that's still built, so it has no rebuild progress. Any progress it had is kept if you switch it back.", bundle: .module)
    }
  }

  /// Whether the set has build progress to show and count. A built set doesn't.
  public var tracksProgress: Bool { self != .built }

  /// Whether progress moves bag by bag rather than in percent.
  public var tracksBags: Bool { self == .newBuild }

  /// Text from the store, with anything unknown read as a project set.
  public init(storedValue: String) {
    self = SetKind(rawValue: storedValue) ?? .project
  }
}

/// Which kinds of set the list shows.
public nonisolated enum SetKindFilter: String, CaseIterable, Identifiable, Sendable {
  case all
  case project
  case newBuild
  case built

  public var id: Self { self }

  public var title: String {
    switch self {
    case .all: String(localized: "All Sets", bundle: .module)
    case .project: String(localized: "Project Sets", bundle: .module)
    case .newBuild: String(localized: "New Builds", bundle: .module)
    case .built: String(localized: "Built Sets", bundle: .module)
    }
  }

  /// The one kind this filter keeps, or nil when it keeps every kind.
  public var kind: SetKind? {
    switch self {
    case .all: nil
    case .project: .project
    case .newBuild: .newBuild
    case .built: .built
    }
  }

  public func includes(_ kind: SetKind) -> Bool {
    self.kind.map { $0 == kind } ?? true
  }
}
