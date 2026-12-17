import SwiftUI

/// A set page's sections: one form, or two side by side when there's room
/// for two readable columns (iPad, Mac). Shared by the owned set page and
/// the catalog set page so both switch layouts the same way.
///
/// Put the page's modifiers (title, sheets, toolbar) on this view.
struct SetPageColumns<Leading: View, Trailing: View>: View {
  @ViewBuilder var leading: Leading
  @ViewBuilder var trailing: Trailing

  @State private var isWide = false

  var body: some View {
    Group {
      if isWide {
        HStack(alignment: .top, spacing: 0) {
          form { leading }
          form { trailing }
        }
      } else {
        form {
          leading
          trailing
        }
      }
    }
    .onGeometryChange(for: Bool.self) { $0.size.width >= SetPageLayout.twoColumnWidth } action: { isWide = $0 }
    .background(BrickPalette.baseplate)
  }

  private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    Form { content() }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
  }
}

nonisolated enum SetPageLayout {
  /// Room for two readable columns side by side.
  static let twoColumnWidth: CGFloat = 720
}
