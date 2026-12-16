import SwiftUI

/// What the collection's menu commands call in the focused window.
struct CollectionActions {
  var addSet: @MainActor () -> Void

  @MainActor func performAddSet() {
    addSet()
  }
}

extension FocusedValues {
  @Entry var collectionActions: CollectionActions?
}

/// File > Add Set (Command-N), on a Mac and on an iPad with a keyboard.
/// Takes the place of New Window, since the app works in one window.
struct CollectionCommands: Commands {
  @FocusedValue(\.collectionActions) private var actions

  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Button("Add Set…") { actions?.performAddSet() }
        .keyboardShortcut("n")
        .disabled(actions == nil)
    }
  }
}
