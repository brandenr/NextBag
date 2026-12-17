import Foundation
import NextBagKit
import OSLog
import SwiftData

/// How the UI tests launch the app: with a fresh in-memory store holding a
/// few made-up sets, no iCloud, so every run starts the same. Only in Debug
/// builds; a release build ignores the launch argument.
enum UITestingLaunch {
  static let argument = "-UITesting"

  /// Sets the UI tests find by name.
  static let fixtures: [(name: String, number: String, theme: String, progress: Double, kind: SetKind)] = [
    ("Galaxy Rover", "90001", "Space", 0.3, .project),
    ("Harbor Lighthouse", "90002", "Town", 0, .project),
    ("Castle Gate", "90003", "Castle", 0, .built),
  ]

  static var isActive: Bool {
    #if DEBUG
    return ProcessInfo.processInfo.arguments.contains(argument)
    #else
    return false
    #endif
  }

  /// An in-memory store with the fixture sets. Throws rather than falling
  /// back, so a UI-test launch never opens the real store or iCloud.
  static func makeContainer() throws -> ModelContainer {
    let schema = NextBagStore.schema
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    let container = try ModelContainer(for: schema, configurations: configuration)
    let context = container.mainContext
    for fixture in fixtures {
      context.insert(LegoSet(
        setNumber: fixture.number,
        name: fixture.name,
        theme: fixture.theme,
        buildProgress: fixture.progress,
        kind: fixture.kind
      ))
    }
    do {
      try context.save()
    } catch {
      context.rollback()
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("UI test sets failed to save: \(error.localizedDescription, privacy: .public)")
      throw error
    }
    return container
  }
}
