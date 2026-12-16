import Foundation
import SwiftUI

extension InstructionBooklet: Identifiable {
  var id: URL { pdfURL }
}

/// The set page's instructions: find the set's booklets on Brickset, then
/// open one to read it in the app.
///
/// Place it inside a `Form` or `List`; it adds one section, so modifiers
/// belong on the form. Opening a booklet calls `onOpen`, and the page shows
/// the reader with `.instructionsViewer(booklet:)` on its form or screen,
/// never from inside this section: a sheet presented from a form row closes
/// as soon as the row redraws. Without `onOpen`, a booklet opens in the
/// system's browser.
struct InstructionsSection: View {
  let setNumber: String
  /// Booklets already saved with the set. They show without a lookup or key.
  var saved: [InstructionBooklet]
  var onOpen: ((InstructionBooklet) -> Void)?
  /// Called with what a lookup found, so the page can save it with the set.
  /// Gets the booklets found and the set number they were found for, so a
  /// lookup that finishes after the number changed can be ignored.
  var onFound: (([InstructionBooklet], String) -> Void)?

  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(\.openURL) private var openURL
  @State private var lookup = InstructionsLookup()

  init(
    setNumber: String,
    saved: [InstructionBooklet] = [],
    onFound: (([InstructionBooklet], String) -> Void)? = nil,
    onOpen: ((InstructionBooklet) -> Void)? = nil
  ) {
    self.setNumber = setNumber
    self.saved = saved
    self.onFound = onFound
    self.onOpen = onOpen
  }

  /// The settings' services pick up a key added while the page is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }
  private var trimmedNumber: String { setNumber.trimmingCharacters(in: .whitespacesAndNewlines) }
  /// Known to have no key. Without the settings (previews), the lookup finds out.
  private var lacksKey: Bool { serviceSettings?.hasBricksetKey == false }

  var body: some View {
    Section {
      if !saved.isEmpty, case .idle = lookup.currentPhase(for: trimmedNumber) {
        bookletRows(saved)
      } else if lacksKey {
        needsKeyMessage
      } else if trimmedNumber.isEmpty {
        Text("Add the set's number to find its instructions.")
          .font(.callout)
          .foregroundStyle(BrickPalette.inkSecondary)
      } else {
        content
      }
    } header: {
      Text("Instructions")
    }
  }

  @ViewBuilder
  private var content: some View {
    switch lookup.currentPhase(for: trimmedNumber) {
    case .idle:
      findButton(title: "Find Instructions")
    case .loading:
      HStack(spacing: 14) {
        BrickBuildingIndicator()
        Text("Looking on Brickset…")
          .font(.brick(.subheadline, weight: .semibold))
          .foregroundStyle(BrickPalette.ink)
      }
      .padding(.vertical, 6)
    case .loaded(let booklets):
      bookletRows(booklets)
    case .failed(let message):
      Text(message)
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      findButton(title: "Try Again")
    case .needsKey:
      Text("Brickset turned down the key. Check your Brickset key in Settings.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      NavigationLink("Check Brickset Key") { BricksetKeyForm() }
      findButton(title: "Try Again")
    }
  }

  private func bookletRows(_ booklets: [InstructionBooklet]) -> some View {
    ForEach(booklets) { booklet in
      Button { open(booklet) } label: {
        BookletRow(booklet: booklet)
      }
      .buttonStyle(.plain)
    }
  }

  @ViewBuilder
  private var needsKeyMessage: some View {
    Text("Add a Brickset key in Settings to find this set's instructions.")
      .font(.callout)
      .foregroundStyle(BrickPalette.inkSecondary)
    NavigationLink("Add Brickset Key") { BricksetKeyForm() }
  }

  private func findButton(title: LocalizedStringKey) -> some View {
    Button(title, systemImage: "book.pages") {
      let provider = currentServices.instructions
      let number = trimmedNumber
      Task {
        await lookup.load(setNumber: number, from: provider)
        if case .loaded(let booklets) = lookup.currentPhase(for: number) {
          onFound?(booklets, number)
        }
      }
    }
    .buttonStyle(.brick(.blue))
    .padding(.vertical, 4)
  }

  private func open(_ booklet: InstructionBooklet) {
    if let onOpen {
      onOpen(booklet)
    } else {
      openURL(booklet.pdfURL)
    }
  }
}

private struct BookletRow: View {
  let booklet: InstructionBooklet

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "doc.richtext")
        .font(.title3)
        .foregroundStyle(BrickColor.blue.fill)
        .accessibilityHidden(true)
      Text(booklet.title)
        .font(.brick(.subheadline, weight: .bold))
        .foregroundStyle(BrickPalette.ink)
        .multilineTextAlignment(.leading)
        .lineLimit(2)
      Spacer(minLength: 0)
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(BrickPalette.inkSecondary)
        .accessibilityHidden(true)
    }
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
    .accessibilityHint("Opens the booklet")
  }
}

extension View {
  /// Shows a booklet in the in-app reader while `booklet` is set. Put it on
  /// the page's form or screen, not on a row.
  func instructionsViewer(booklet: Binding<InstructionBooklet?>) -> some View {
    sheet(item: booklet) { booklet in
      InstructionsViewer(booklet: booklet)
    }
  }
}

#Preview {
  Form {
    InstructionsSection(setNumber: "75316")
  }
  .formStyle(.grouped)
}
