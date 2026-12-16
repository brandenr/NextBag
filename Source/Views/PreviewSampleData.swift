import SwiftData
import SwiftUI

/// A few sample sets at different stages, one still built, in an in-memory store, for previews.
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
