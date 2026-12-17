import Foundation

/// Where one set's build stands, as plain values: what the set page's status
/// line, Siri and Spotlight say about it. Built from a `LegoSet` in the app,
/// from values in tests.
public nonisolated struct SetProgressSummary: Equatable, Sendable {
  public var name: String
  public var kind: SetKind
  public var progress: Double
  public var bagsDone: Int
  public var bagCount: Int
  /// When the set was last worked on, or added if it never was.
  public var lastActivity: Date

  public init(name: String, kind: SetKind, progress: Double, bagsDone: Int = 0, bagCount: Int = 0, lastActivity: Date = .distantPast) {
    self.name = name
    self.kind = kind
    self.progress = progress
    self.bagsDone = bagsDone
    self.bagCount = bagCount
    self.lastActivity = lastActivity
  }

  /// Whether progress moves bag by bag: a new build with its bags counted.
  public var tracksBags: Bool { kind.tracksBags && bagCount > 0 }

  /// Where the build stands; nil for a built set, which has nothing to build.
  public var stage: BuildStatus? { kind.tracksProgress ? BuildStatus(progress: progress) : nil }

  /// A few words for the set page and Spotlight: "Bag 3 of 8", "In progress"
  /// or "Still built".
  public var statusTitle: String {
    guard kind.tracksProgress else { return kind.statusTitle }
    if tracksBags {
      return bagsDone >= bagCount
        ? String(localized: "All bags built", bundle: .module)
        : String(localized: "Bag \(bagsDone + 1) of \(bagCount)", bundle: .module)
    }
    return BuildStatus(progress: progress).title
  }

  /// One sentence about the build, for Siri.
  public var spokenProgress: String {
    guard kind.tracksProgress else { return String(localized: "It's still built.", bundle: .module) }
    if tracksBags {
      return bagsDone >= bagCount
        ? String(localized: "All \(bagCount) bags are built.", bundle: .module)
        : String(localized: "Next up is bag \(bagsDone + 1) of \(bagCount).", bundle: .module)
    }
    switch BuildStatus(progress: progress) {
    case .notStarted: return String(localized: "It hasn't been started.", bundle: .module)
    case .complete: return String(localized: "It's fully rebuilt.", bundle: .module)
    case .inProgress: return String(localized: "It's \(BuildStatus.percent(progress))% rebuilt.", bundle: .module)
    }
  }

  /// The answer to "What am I building?": the set worked on most recently
  /// among those under way, and how many others are under way too.
  public static func currentBuildAnswer(_ sets: [SetProgressSummary]) -> String {
    let underway = sets
      .filter { $0.stage == .inProgress }
      .sorted { $0.lastActivity == $1.lastActivity
        ? $0.name.localizedStandardCompare($1.name) == .orderedAscending
        : $0.lastActivity > $1.lastActivity }
    guard let latest = underway.first else {
      let waiting = sets.count { $0.stage == .notStarted }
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
      lastActivity: SetOrganizer.lastActivity(of: self)
    )
  }
}
