import SwiftData
import SwiftUI

@main
struct BrickRebuildApp: App {
  var body: some Scene {
    WindowGroup {
      ContentView()
    }
    .modelContainer(for: [LegoSet.self, SetPhoto.self])
  }
}
