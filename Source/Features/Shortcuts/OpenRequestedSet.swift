import NextBagIntents
import NextBagKit
import SwiftData
import SwiftUI

/// Shows the set that Siri, Shortcuts or a Spotlight tap asked for, once
/// the window's sets include it (on a cold launch they load a moment later).
struct OpenRequestedSet: ViewModifier {
  @Environment(SetNavigator.self) private var navigator: SetNavigator?
  let sets: [LegoSet]
  @Binding var selection: LegoSet?

  func body(content: Content) -> some View {
    content
      .onChange(of: navigator?.requestedSet, initial: true) { showRequestedSet() }
      .onChange(of: sets.count) { showRequestedSet() }
  }

  private func showRequestedSet() {
    guard let navigator, let id = navigator.requestedSet,
      let set = sets.first(where: { $0.persistentModelID == id })
    else { return }
    selection = set
    navigator.clearRequest()
  }
}

extension View {
  /// Opens sets that Siri, Shortcuts or Spotlight ask for in this window.
  func opensRequestedSets(from sets: [LegoSet], selection: Binding<LegoSet?>) -> some View {
    modifier(OpenRequestedSet(sets: sets, selection: selection))
  }
}
