import AppIntents
import Foundation
import OSLog
import SwiftData

/// Lets the app's package of App Intents types (the set entity, its query
/// and these intents) be found by the app, which lists it in its own
/// `AppIntentsPackage`.
public nonisolated struct NextBagKitIntentsPackage: AppIntentsPackage {}

/// Why a Siri or Shortcuts action couldn't finish.
public nonisolated enum SetIntentError: Error, CustomLocalizedStringResourceConvertible {
  /// The set was deleted, or the shortcut points at a set from another install.
  case setNotFound
  case saveFailed

  public var localizedStringResource: LocalizedStringResource {
    switch self {
    case .setNotFound: "That set isn't in Next Bag anymore."
    case .saveFailed: "Next Bag couldn't save that change. Try again in the app."
    }
  }
}

/// Opens a set's page in Next Bag. Spotlight runs it when someone taps a set.
public nonisolated struct OpenSetIntent: OpenIntent {
  public static let title: LocalizedStringResource = "Open Set"
  public static let description = IntentDescription("Opens a set's page in Next Bag.")

  @Parameter(title: "Set")
  public var target: SetEntity

  @Dependency private var container: ModelContainer
  @Dependency private var navigator: SetNavigator

  public init() {}

  public init(target: SetEntity) {
    self.target = target
  }

  public static var parameterSummary: some ParameterSummary {
    Summary("Open \(\.$target)")
  }

  @MainActor
  public func perform() async throws -> some IntentResult {
    guard let set = try SetEntityQuery.set(withID: target.id, in: container.mainContext) else {
      throw SetIntentError.setNotFound
    }
    navigator.open(set.persistentModelID)
    return .result()
  }
}

/// Marks the next bag of a new build as built: "Add a bag to the Millennium
/// Falcon in Next Bag".
public nonisolated struct AddBagIntent: AppIntent {
  public static let title: LocalizedStringResource = "Add a Bag"
  public static let description = IntentDescription("Marks the next numbered bag of a new build as built.")

  @Parameter(title: "Set")
  public var target: SetEntity

  @Dependency private var container: ModelContainer

  public init() {}

  public init(target: SetEntity) {
    self.target = target
  }

  public static var parameterSummary: some ParameterSummary {
    Summary("Add a bag to \(\.$target)")
  }

  @MainActor
  public func perform() async throws -> some IntentResult & ProvidesDialog {
    let context = container.mainContext
    guard let set = try SetEntityQuery.set(withID: target.id, in: context) else {
      throw SetIntentError.setNotFound
    }
    let outcome = set.addNextBag()
    if case .added = outcome {
      do {
        try context.save()
      } catch {
        Logger(subsystem: "com.goplaysoftware.nextbag", category: "Intents")
          .error("Saving a bag from Siri failed: \(error.localizedDescription, privacy: .public)")
        context.rollback()
        throw SetIntentError.saveFailed
      }
    }
    return .result(dialog: "\(outcome.answer(setName: set.name))")
  }
}

/// Answers "What am I building in Next Bag?" with the set worked on most
/// recently and where it stands.
public nonisolated struct CurrentBuildIntent: AppIntent {
  public static let title: LocalizedStringResource = "What Am I Building"
  public static let description = IntentDescription("Tells you which set you worked on last and where its build stands.")

  @Dependency private var container: ModelContainer

  public init() {}

  @MainActor
  public func perform() async throws -> some IntentResult & ProvidesDialog {
    let sets = try SetEntityQuery.allSets(in: container.mainContext)
    let answer = SetProgressSummary.currentBuildAnswer(sets.map(\.progressSummary))
    return .result(dialog: "\(answer)")
  }
}

/// What adding a bag did.
public nonisolated enum AddBagOutcome: Equatable, Sendable {
  /// Bag `done` of `count` is now built.
  case added(done: Int, count: Int)
  /// Every bag was built already.
  case allBuilt(count: Int)
  /// The set isn't a new build with its bags counted.
  case notTrackingBags

  /// What Siri says about it.
  public func answer(setName: String) -> String {
    switch self {
    case .added(let done, let count) where done >= count:
      String(localized: "That was the last bag. \(setName) is built!", bundle: .module)
    case .added(let done, let count):
      String(localized: "Bag \(done) of \(count) is built on \(setName).", bundle: .module)
    case .allBuilt(let count):
      String(localized: "All \(count) bags of \(setName) are built already.", bundle: .module)
    case .notTrackingBags:
      String(localized: "\(setName) isn't tracked bag by bag. You can update its progress in Next Bag.", bundle: .module)
    }
  }
}

public extension LegoSet {
  /// Marks the next bag built, if the set is a new build with bags left.
  /// The caller saves.
  func addNextBag(now: Date = .now) -> AddBagOutcome {
    guard tracksBags else { return .notTrackingBags }
    guard bagsDone < bagCount else { return .allBuilt(count: bagCount) }
    setBagsDone(bagsDone + 1, now: now)
    return .added(done: bagsDone, count: bagCount)
  }
}
