import AppIntents
import Foundation
import NextBagKit
import OSLog
import SwiftData

/// Finds sets for Siri, Shortcuts and Spotlight in the app's store, which
/// the app hands over at launch (`AppDependencyManager`).
public struct SetEntityQuery: EntityStringQuery {
  @Dependency private var container: ModelContainer

  public init() {}

  @MainActor
  public func entities(for identifiers: [SetEntity.ID]) async throws -> [SetEntity] {
    let wanted = Set(identifiers)
    return try Self.allSets(in: container.mainContext)
      .compactMap { SetEntity($0) }
      .filter { wanted.contains($0.id) }
  }

  @MainActor
  public func entities(matching string: String) async throws -> [SetEntity] {
    let sets = try Self.allSets(in: container.mainContext)
    return Self.recentFirst(SetOrganizer.search(sets, query: string)).compactMap { SetEntity($0) }
  }

  /// Every set, the ones worked on most recently first.
  @MainActor
  public func suggestedEntities() async throws -> [SetEntity] {
    Self.recentFirst(try Self.allSets(in: container.mainContext)).compactMap { SetEntity($0) }
  }

  // MARK: Store access, shared with the intents

  /// The saved set with this ID, or nil when it was deleted (or the ID is
  /// from another install).
  @MainActor
  static func set(withID id: SetEntity.ID, in context: ModelContext) throws -> LegoSet? {
    guard let persistentID = SetEntityID.persistentID(from: id) else { return nil }
    return try allSets(in: context).first { $0.persistentModelID == persistentID }
  }

  @MainActor
  static func allSets(in context: ModelContext) throws -> [LegoSet] {
    do {
      return try context.fetch(FetchDescriptor<LegoSet>()).filter { !$0.isDeleted }
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Intents")
        .error("Sets couldn't be read for Siri or Spotlight: \(error.localizedDescription, privacy: .public)")
      throw error
    }
  }

  @MainActor
  static func recentFirst(_ sets: [LegoSet]) -> [LegoSet] {
    SetOrganizer.sections(for: sets, order: .recentlyWorkedOn).flatMap(\.items)
  }
}
