import Foundation

/// Where one set's build stands, as plain values: what the set page's status
/// line, Siri and Spotlight say about it. Built from a `LegoSet` in the app,
/// from values in tests. Sortable like the set list, so "the set worked on
/// last" means the same everywhere.
public nonisolated struct SetProgressSummary: SetSortable, Equatable, Sendable {
  public var setNumber: String
  public var name: String
  public var theme: String
  public var kind: SetKind
  public var buildProgress: Double
  public var bagsDone: Int
  public var bagCount: Int
  public var dateAdded: Date
  public var lastWorkedOn: Date?

  public init(
    name: String,
    kind: SetKind,
    progress: Double,
    bagsDone: Int = 0,
    bagCount: Int = 0,
    setNumber: String = "",
    theme: String = "",
    dateAdded: Date = .distantPast,
    lastWorkedOn: Date? = nil
  ) {
    self.setNumber = setNumber
    self.name = name
    self.theme = theme
    self.kind = kind
    self.buildProgress = progress
    self.bagsDone = bagsDone
    self.bagCount = bagCount
    self.dateAdded = dateAdded
    self.lastWorkedOn = lastWorkedOn
  }

  /// Whether progress moves bag by bag: a new build with its bags counted.
  public var tracksBags: Bool { kind.tracksBags && bagCount > 0 }

  /// Where the build stands; nil for a built set, which has nothing to build.
  public var stage: BuildStatus? { SetOrganizer.stage(of: self) }

  /// A few words for the set page and Spotlight: "Bag 3 of 8", "In progress"
  /// or "Still built".
  public var statusTitle: String {
    guard kind.tracksProgress else { return kind.statusTitle }
    if tracksBags {
      return bagsDone >= bagCount
        ? String(localized: "All bags built", bundle: .module)
        : String(localized: "Bag \(bagsDone + 1) of \(bagCount)", bundle: .module)
    }
    return BuildStatus(progress: buildProgress).title
  }

  /// One sentence about the build, for Siri.
  public var spokenProgress: String {
    guard kind.tracksProgress else { return String(localized: "It's still built.", bundle: .module) }
    if tracksBags {
      return bagsDone >= bagCount
        ? String(localized: "All \(bagCount) bags are built.", bundle: .module)
        : String(localized: "Next up is bag \(bagsDone + 1) of \(bagCount).", bundle: .module)
    }
    switch BuildStatus(progress: buildProgress) {
    case .notStarted: return String(localized: "It hasn't been started.", bundle: .module)
    case .complete: return String(localized: "It's fully rebuilt.", bundle: .module)
    case .inProgress: return String(localized: "It's \(BuildStatus.percent(buildProgress))% rebuilt.", bundle: .module)
    }
  }

  /// The answer to "What am I building?": the set worked on most recently
  /// among those under way, and how many others are under way too.
  public static func currentBuildAnswer(_ sets: [SetProgressSummary]) -> String {
    let underway = SetOrganizer.recentlyWorkedOn(sets.filter { $0.stage == .inProgress })
    guard let latest = underway.first else {
      let waiting = SetOrganizer.count(sets, status: .notStarted)
      return waiting > 0
        ? String(localized: "Nothing's under way right now. \(waiting) sets are waiting to be started.", bundle: .module)
        : String(localized: "Nothing's under way right now.", bundle: .module)
    }
    var answer = String(localized: "You're building \(latest.name). \(latest.spokenProgress)", bundle: .module)
    if underway.count > 1 {
      answer += " " + String(localized: "\(underway.count - 1) more sets are under way.", bundle: .module)
    }
    return answer
  }
}

public nonisolated extension BuildStatus {
  /// Progress as a whole percent from 0 to 100, as the progress bar shows it.
  static func percent(_ progress: Double) -> Int {
    guard progress.isFinite else { return 0 }
    return Int((min(max(progress, 0), 1) * 100).rounded())
  }
}

public extension LegoSet {
  /// Where this set's build stands, as plain values.
  var progressSummary: SetProgressSummary {
    SetProgressSummary(
      name: name,
      kind: kind,
      progress: buildProgress,
      bagsDone: bagsDone,
      bagCount: bagCount,
      setNumber: setNumber,
      theme: theme,
      dateAdded: dateAdded,
      lastWorkedOn: lastWorkedOn
    )
  }
}
