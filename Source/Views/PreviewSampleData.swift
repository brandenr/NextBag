import SwiftData
import SwiftUI

/// A few of Branden's sets at different stages, in an in-memory store, for
/// previews.
@MainActor
enum PreviewSampleData {
  static func container() -> ModelContainer {
    let schema = Schema([LegoSet.self, SetPhoto.self])
    let container: ModelContainer
    do {
      container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    } catch {
      fatalError("Could not open the preview store: \(error)")
    }
    for set in sampleSets() {
      container.mainContext.insert(set)
    }
    return container
  }

  private static func sampleSets() -> [LegoSet] {
    [
      LegoSet(setNumber: "71040", name: "The Disney Castle", theme: "Disney", pieceCount: 4080, buildProgress: 0.6),
      LegoSet(setNumber: "76178", name: "Daily Bugle", theme: "Marvel Super Heroes", buildProgress: 0.3),
      LegoSet(setNumber: "71006", name: "The Simpsons House", theme: "The Simpsons", buildProgress: 1),
      LegoSet(setNumber: "75360", name: "Yoda's Jedi Starfighter", theme: "Star Wars"),
      LegoSet(setNumber: "21129", name: "The Mushroom Island", theme: "Minecraft", buildProgress: 0.85),
      LegoSet(setNumber: "21314", name: "TRON: Legacy", theme: "Ideas", buildProgress: 0.1),
    ]
  }
}
