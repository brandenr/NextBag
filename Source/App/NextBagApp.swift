import AppIntents
import NextBagIntents
import NextBagKit
import OSLog
import SwiftData
import SwiftUI

@main
struct NextBagApp: App {
  @Environment(\.scenePhase) private var scenePhase
  private let store: Store
  @State private var serviceSettings: ServiceSettings
  @State private var motionMonitor = BrickMotionMonitor()
  /// App-wide so a picture fill keeps going after Settings closes.
  @State private var pictureBackfill = CatalogPictureBackfill()
  /// LEGO.com prices, cached for a week and shared by every set page and the wishlist.
  @State private var retailPrices = RetailPriceLookup()
  @State private var syncMonitor: SyncMonitor
  /// Takes what Siri, Shortcuts, Spotlight and Visual Intelligence open to the window.
  @State private var setNavigator: SetNavigator
  private let spotlightIndexer: SetSpotlightIndexer?
  /// Every LEGO set in Spotlight, when that's on in Settings.
  @State private var catalogSpotlight: CatalogSpotlightIndexer?
  private let wishlistMerger: WishlistSyncMerger

  init() {
    let store = Self.openStore()
    self.store = store
    _syncMonitor = State(initialValue: SyncMonitor(isEnabled: store.syncsWithICloud))
    let navigator = SetNavigator()
    _setNavigator = State(initialValue: navigator)
    // Visual Intelligence looks pictures up with the same services as the app.
    let settings = ServiceSettings()
    _serviceSettings = State(initialValue: settings)
    AppDependencyManager.shared.add(dependency: store.container)
    AppDependencyManager.shared.add(dependency: navigator)
    AppDependencyManager.shared.add(dependency: settings)
    let merger = WishlistSyncMerger(context: store.container.mainContext)
    merger.start()
    wishlistMerger = merger
    // UI tests use a throwaway store that Spotlight must never show.
    if UITestingLaunch.isActive {
      spotlightIndexer = nil
      _catalogSpotlight = State(initialValue: nil)
    } else {
      let catalog = CatalogSpotlightIndexer(container: store.container)
      let indexer = SetSpotlightIndexer(container: store.container) {
        // Siri learns new set names for the phrases from the same change.
        NextBagShortcuts.updateAppShortcutParameters()
        // A set added or removed leaves or rejoins the catalog's part of Spotlight.
        catalog.ownedSetsChanged()
      }
      indexer.start()
      // The catalog starts when the scene first becomes active.
      spotlightIndexer = indexer
      _catalogSpotlight = State(initialValue: catalog)
    }
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
        // Inside the environment below, which it reads services and the motion monitor from.
        .brickSpill()
        .environment(\.services, serviceSettings.services)
        .environment(serviceSettings)
        .environment(motionMonitor)
        .environment(pictureBackfill)
        .environment(syncMonitor)
        .environment(setNavigator)
        .environment(retailPrices)
        .environment(catalogSpotlight)
    }
    .modelContainer(store.container)
    .commands { CollectionCommands() }
    .onChange(of: scenePhase) { _, phase in
      guard phase == .active else { return }
      // Sets that early builds seeded on two devices before their first sync
      // arrive as duplicates.
      SeedImporter.mergeSeededDuplicates(store.container.mainContext)
      // So can wishlist sets added on two devices before they synced.
      Wishlist.mergeDuplicates(store.container.mainContext)
      // Sets changed by builds before schema version 5 have only the text lists.
      LegoSet.syncTypedLists(in: store.container.mainContext)
      // A key entered on another device arrives through iCloud Keychain.
      serviceSettings.reloadFromKeychain()
      // A long-lived session still gets the weekly check of every set.
      catalogSpotlight?.start()
    }

    #if os(macOS)
    Settings {
      SettingsView(showsDoneButton: false)
        .environment(\.services, serviceSettings.services)
        .environment(serviceSettings)
        .environment(pictureBackfill)
        .environment(syncMonitor)
        .environment(catalogSpotlight)
    }
    .modelContainer(store.container)
    #endif
  }

  private struct Store {
    let container: ModelContainer
    let syncsWithICloud: Bool
  }

  /// Syncs through the CloudKit container named in the entitlements, using the
  /// private database of the signed-in Apple ID. Builds without the iCloud
  /// entitlement (CI, unsigned test runs) fall back to local-only storage,
  /// and the sync status says so.
  private static func openStore() -> Store {
    if UITestingLaunch.isActive {
      // Never falls back to the real store: a UI test must not touch the
      // person's sets or iCloud.
      do {
        return Store(container: try UITestingLaunch.makeContainer(), syncsWithICloud: false)
      } catch {
        fatalError("Could not open the UI test store: \(error.localizedDescription)")
      }
    }
    if let container = openContainer(cloudKitDatabase: .automatic) {
      return Store(container: container, syncsWithICloud: true)
    }
    if let container = openContainer(cloudKitDatabase: .none) {
      return Store(container: container, syncsWithICloud: false)
    }
    fatalError("Could not open the local store")
  }

  /// Opens through the migration plan. If the plan can't open a store made
  /// before it existed, opens the same models without it, so a launch never
  /// fails over the plan alone.
  private static func openContainer(cloudKitDatabase: ModelConfiguration.CloudKitDatabase) -> ModelContainer? {
    let schema = NextBagStore.schema
    let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: cloudKitDatabase)
    let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
    do {
      return try ModelContainer(for: schema, migrationPlan: NextBagMigrationPlan.self, configurations: configuration)
    } catch {
      logger.error("Store failed to open with the migration plan: \(error.localizedDescription, privacy: .public)")
    }
    do {
      return try ModelContainer(for: schema, configurations: configuration)
    } catch {
      logger.error("Store failed to open: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }
}
