// swift-tools-version: 6.2
import PackageDescription

/// The app's models and services, shared by the app and any later target
/// (a widget extension, say). The settings match the app target's: Swift 6,
/// main-actor default isolation and approachable concurrency.
let package = Package(
  name: "NextBagKit",
  defaultLocalization: "en",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "NextBagKit", targets: ["NextBagKit"]),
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
  ]
)
