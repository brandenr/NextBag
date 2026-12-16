import SwiftData
import SwiftUI

/// One in-memory store of sample sets, shared by every preview that uses
/// `.sampleData`: `#Preview(traits: .sampleData)`. A preview that needs a
/// set reads one with `@Previewable @Query`.
struct SampleData: PreviewModifier {
  static func makeSharedContext() async throws -> ModelContainer {
    try await MainActor.run { try makeContainer() }
  }

  func body(content: Content, context: ModelContainer) -> some View {
    content.modelContainer(context)
  }

  @MainActor
  private static func makeContainer() throws -> ModelContainer {
    let schema = NextBagStore.schema
    let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    for set in sampleSets() {
      container.mainContext.insert(set)
    }
    return container
  }

  /// A few sets at different stages, one still built.
  @MainActor
  private static func sampleSets() -> [LegoSet] {
    [
      LegoSet(setNumber: "75192", name: "Millennium Falcon", theme: "Star Wars", pieceCount: 7541, buildProgress: 0.6),
      LegoSet(setNumber: "76139", name: "1989 Batmobile", theme: "DC Comics Super Heroes", buildProgress: 0.3),
      LegoSet(setNumber: "10255", name: "Assembly Square", theme: "Creator Expert", buildProgress: 1),
      LegoSet(setNumber: "10497", name: "Galaxy Explorer", theme: "Icons"),
      LegoSet(setNumber: "21318", name: "Tree House", theme: "Ideas", buildProgress: 0.85),
      LegoSet(setNumber: "42115", name: "Lamborghini Sián FKP 37", theme: "Technic", buildProgress: 0.1),
      LegoSet(setNumber: "21324", name: "123 Sesame Street", theme: "Ideas", kind: .built),
    ]
  }
}

extension PreviewTrait where T == Preview.ViewTraits {
  /// The shared sample store; see `SampleData`.
  @MainActor static var sampleData: Self { .modifier(SampleData()) }
}
