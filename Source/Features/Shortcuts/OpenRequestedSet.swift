import NextBagIntents
import NextBagKit
import SwiftData
import SwiftUI

/// Shows what Siri, Shortcuts, Spotlight or Visual Intelligence asked for:
/// an owned set's page once the window's sets include it (on a cold launch
/// they load a moment later), or a sheet for a catalog set, a piece or a
/// picture's matches.
struct OpenRequestedSet: ViewModifier {
  @Environment(SetNavigator.self) private var navigator: SetNavigator?
  let sets: [LegoSet]
  @Binding var selection: LegoSet?
  @State private var sheet: RequestSheet?

  func body(content: Content) -> some View {
    content
      .onChange(of: navigator?.request, initial: true) { showRequest() }
      .onChange(of: sets.count) { showRequest() }
      .sheet(item: $sheet) { sheet in
        switch sheet.request {
        case .catalogSet(let number):
          CatalogSetSheet(setNumber: number) { selection = $0 }
        case .piece(let partNumber):
          PieceFinderView(initialPartNumber: partNumber) { selection = $0 }
        case .photoMatches(let jpeg):
          PhotoMatchesView(imageData: jpeg) { selection = $0 }
        case .set:
          EmptyView()
        }
      }
  }

  private func showRequest() {
    guard let navigator, let request = navigator.request else { return }
    switch request {
    case .set(let id):
      guard let set = sets.first(where: { $0.persistentModelID == id }) else { return }
      sheet = nil
      selection = set
    case .catalogSet, .piece, .photoMatches:
      sheet = RequestSheet(request: request)
    }
    navigator.clearRequest()
  }
}

/// A request shown in a sheet. Each gets its own identity, so asking again
/// (another picture, say) replaces the sheet.
private struct RequestSheet: Identifiable {
  let id = UUID()
  let request: SetNavigator.Request
}

extension View {
  /// Opens what Siri, Shortcuts, Spotlight or Visual Intelligence ask for
  /// in this window.
  func opensRequestedSets(from sets: [LegoSet], selection: Binding<LegoSet?>) -> some View {
    modifier(OpenRequestedSet(sets: sets, selection: selection))
  }
}
