// swift-tools-version: 6.2
import PackageDescription

/// The app's models and services, shared by the app and any later target
/// (a widget extension, say). NextBagKit's settings match the app target's:
/// Swift 6, main-actor default isolation and approachable concurrency.
let package = Package(
  name: "NextBagKit",
  defaultLocalization: "en",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    // One product, so the app links both modules through the one package
    // reference it already has.
    .library(name: "NextBagKit", targets: ["NextBagKit", "NextBagIntents"]),
  ],
  targets: [
    .target(
      name: "NextBagKit",
      resources: [.process("Resources")],
      swiftSettings: [
        .swiftLanguageMode(.v6),
        .defaultIsolation(MainActor.self),
        .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
        .enableUpcomingFeature("InferIsolatedConformances"),
        .enableUpcomingFeature("MemberImportVisibility"),
      ]
    ),
    // Siri, Shortcuts and Spotlight. Kept apart because App Intents types
    // (their @Parameter, @Property and @Dependency wrappers) need to be
    // nonisolated, which main-actor default isolation would fight; the
    // parts that touch the store are marked @MainActor instead.
    .target(
      name: "NextBagIntents",
      dependencies: ["NextBagKit"],
      swiftSettings: [
        .swiftLanguageMode(.v6),
        .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
        .enableUpcomingFeature("MemberImportVisibility"),
      ]
    ),
  ]
)
