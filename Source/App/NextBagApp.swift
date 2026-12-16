import OSLog
import SwiftData
import SwiftUI

@main
struct NextBagApp: App {
  @Environment(\.scenePhase) private var scenePhase
  private let container = NextBagApp.makeContainer()
  @State private var serviceSettings = ServiceSettings()
  @State private var motionMonitor = BrickMotionMonitor()
  /// App-wide so a picture fill keeps going after Settings closes.
  @State private var pictureBackfill = CatalogPictureBackfill()

  var body: some Scene {
    WindowGroup {
      ContentView()
        // Inside the environment below, which it reads the motion monitor from.
        .brickSpill()
        .environment(\.services, serviceSettings.services)
        .environment(serviceSettings)
        .environment(motionMonitor)
        .environment(pictureBackfill)
    }
    .modelContainer(container)
    .commands { BrickSpillCommands() }
    .onChange(of: scenePhase) { _, phase in
      // Sets that early builds seeded on two devices before their first sync
      // arrive as duplicates.
      if phase == .active { SeedImporter.mergeSeededDuplicates(container.mainContext) }
    }
  }

  /// Syncs through the CloudKit container named in the entitlements, using the
  /// private database of the signed-in Apple ID. Builds without the iCloud
  /// entitlement (CI, unsigned test runs) fall back to local-only storage.
  private static func makeContainer() -> ModelContainer {
    let schema = Schema([LegoSet.self, SetPhoto.self])
    do {
      return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .automatic))
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Synced store failed to open, using local storage: \(error.localizedDescription, privacy: .public)")
      do {
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none))
      } catch {
        fatalError("Could not open the local store: \(error)")
      }
    }
  }
}
