import AppIntents
import NextBagIntents
import NextBagKit

/// Lists the package's intents, so the system finds the set entity, its
/// query and the actions that live in NextBagKit.
nonisolated struct NextBagAppIntentsPackage: AppIntentsPackage {
  static var includedPackages: [any AppIntentsPackage.Type] {
    [NextBagIntentsPackage.self]
  }
}

/// The phrases Siri and Spotlight offer without any setup. Set names in the
/// phrases come from `SetEntityQuery.suggestedEntities()`, refreshed by
/// `updateAppShortcutParameters()` whenever Spotlight's index changes.
nonisolated struct NextBagShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: AddBagIntent(),
      phrases: [
        "Add a bag to \(\.$target) in \(.applicationName)",
        "Mark a bag built on \(\.$target) in \(.applicationName)",
        "Add a bag in \(.applicationName)",
      ],
      shortTitle: "Add a Bag",
      systemImageName: "shippingbox"
    )
    AppShortcut(
      intent: CurrentBuildIntent(),
      phrases: [
        "What am I building in \(.applicationName)",
        "What's my current build in \(.applicationName)",
      ],
      shortTitle: "Current Build",
      systemImageName: "hammer"
    )
    AppShortcut(
      intent: OpenSetIntent(),
      phrases: [
        "Open \(\.$target) in \(.applicationName)",
        "Show \(\.$target) in \(.applicationName)",
      ],
      shortTitle: "Open Set",
      systemImageName: "square.stack.3d.up"
    )
    AppShortcut(
      intent: FindCatalogSetIntent(),
      phrases: [
        "Find a set in \(.applicationName)",
        "Search for a set in \(.applicationName)",
      ],
      shortTitle: "Find a Set",
      systemImageName: "magnifyingglass"
    )
  }
}
