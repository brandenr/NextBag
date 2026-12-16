import Foundation
import OSLog
import SwiftData
import SwiftUI

/// A set's parts list for its page: loads the list from the catalog when
/// asked, shows it grouped (parts, then stickers, then printed parts) and
/// lets the user mark how many of each piece are missing, saved on
/// `LegoSet.missingParts`.
///
/// Place it inside a `Form` or `List`. It adds a "Parts List" section and
/// one section per group, so modifiers belong on the form, not on this view.
struct SetPartsSection: View {
  let set: LegoSet

  @Environment(\.modelContext) private var modelContext
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @State private var loader = SetPartsLoader()
  @State private var missingOnly = false
  @State private var saveFailed = false

  init(set: LegoSet) {
    self.set = set
  }

  /// The settings' services pick up a key added while the page is open.
  private var currentServices: AppServices { serviceSettings?.services ?? services }

  /// The loader holds something for this set's current number.
  private var isCurrent: Bool { loader.isShowing(setNumber: set.setNumber) }

  private var hasSetNumber: Bool {
    !set.setNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    summarySection
    if isCurrent, loader.phase == .loaded {
      let missing = set.missingParts
      let groups = PartsListRules.groups(for: loader.parts, missing: missing, missingOnly: missingOnly)
      if groups.isEmpty {
        Section {
          Text("No pieces are marked missing.")
            .font(.callout)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      ForEach(groups) { group in
        Section {
          ForEach(group.lines) { line in
            PartRow(line: line, missing: missing.count(for: line.key)) { count in
              setMissing(count, for: line)
            }
          }
        } header: {
          HStack {
            Text(group.kind.title)
            Spacer()
            Text(group.pieceCount == 1 ? "1 piece" : "\(group.pieceCount) pieces")
              .monospacedDigit()
          }
        }
      }
    }
  }

  private var summarySection: some View {
    Section {
      if isCurrent {
        switch loader.phase {
        case .idle:
          loadPrompt
        case .loading:
          HStack(spacing: 14) {
            BrickBuildingIndicator()
            Text("Loading the parts list…")
              .font(.brick(.subheadline, weight: .semibold))
              .foregroundStyle(BrickPalette.ink)
          }
          .padding(.vertical, 6)
        case .loaded:
          let missingPieces = PartsListRules.missingPieces(in: loader.parts, missing: set.missingParts)
          Text(PartsListRules.summary(missingPieces: missingPieces))
            .font(.brick(.headline))
            .foregroundStyle(missingPieces > 0 ? BrickPalette.danger : BrickPalette.ink)
            .contentTransition(.numericText(value: Double(missingPieces)))
          Toggle("Show missing only", isOn: $missingOnly)
        case .failed:
          if let message = loader.message {
            Text(message)
              .font(.callout)
              .foregroundStyle(BrickPalette.inkSecondary)
          }
          if loader.needsCatalogKey {
            NavigationLink("Add Rebrickable Key") { RebrickableKeyForm() }
          }
          if hasSetNumber {
            Button("Try Again", systemImage: "arrow.clockwise", action: load)
              .buttonStyle(.brick(.yellow))
              .padding(.vertical, 4)
          }
        }
      } else {
        loadPrompt
      }
      if saveFailed {
        Text("The missing pieces couldn't be saved. Try again.")
          .font(.footnote)
          .foregroundStyle(BrickPalette.danger)
      }
    } header: {
      Text("Parts List")
    }
  }

  @ViewBuilder
  private var loadPrompt: some View {
    let marked = set.missingParts.totalPieces
    if marked > 0 {
      Text(PartsListRules.summary(missingPieces: marked))
        .font(.brick(.headline))
        .foregroundStyle(BrickPalette.danger)
    }
    if hasSetNumber {
      Text("See every piece in the set, stickers and printed parts too, and mark the ones that are missing.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
      Button("Load parts list", systemImage: "list.bullet.rectangle", action: load)
        .buttonStyle(.brick(.blue))
        .padding(.vertical, 4)
    } else {
      Text("Add the set's number to look up its parts.")
        .font(.callout)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
  }

  private func load() {
    let number = set.setNumber
    let catalog = currentServices.catalog
    missingOnly = false
    Task { await loader.load(setNumber: number, catalog: catalog) }
  }

  private func setMissing(_ count: Int, for line: PartsListLine) {
    let before = set.missingParts
    var missing = before
    missing.setCount(PartsListRules.clamped(count, quantity: line.part.quantity), for: line.key)
    guard missing != before else { return }
    set.missingParts = missing
    do {
      try modelContext.save()
      saveFailed = false
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving missing pieces failed: \(error.localizedDescription, privacy: .public)")
      // Only this change: a rollback would also throw away the page's
      // unsaved notes.
      set.missingParts = before
      saveFailed = true
    }
  }
}

/// One part: its picture, name, color and quantity, and how many are missing.
private struct PartRow: View {
  let line: PartsListLine
  let missing: Int
  let onChange: (Int) -> Void

  private var details: String {
    var parts: [String] = []
    if let color = line.part.color, !color.isEmpty { parts.append(color) }
    parts.append("\(line.part.quantity) in the set")
    parts.append(line.part.partNumber)
    return parts.joined(separator: " · ")
  }

  var body: some View {
    HStack(spacing: 12) {
      AsyncImage(url: line.part.imageURL) { image in
        image.resizable().aspectRatio(contentMode: .fit)
      } placeholder: {
        Image(systemName: "puzzlepiece")
          .foregroundStyle(BrickPalette.inkSecondary)
      }
      .frame(width: 44, height: 44)
      .background(BrickPalette.tile, in: .rect(cornerRadius: 6))
      .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 3) {
        Text(line.part.name)
          .font(.brick(.subheadline, weight: .semibold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
        HStack(spacing: 6) {
          if let rgb = PartsListRules.rgb(fromHex: line.part.colorHex) {
            Circle()
              .fill(Color(rgb: rgb))
              .opacity(line.part.isTransparent ? 0.55 : 1)
              .overlay(Circle().strokeBorder(BrickPalette.inkSecondary.opacity(0.5), lineWidth: 0.5))
              .frame(width: 10, height: 10)
              .accessibilityHidden(true)
          }
          Text(details)
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
            .lineLimit(2)
        }
      }
      .accessibilityElement(children: .combine)

      Spacer(minLength: 0)

      MissingCountControl(count: missing, quantity: line.part.quantity, onChange: onChange)
    }
    .padding(.vertical, 2)
  }
}

/// Minus and plus buttons around how many of a part are missing. Borderless,
/// since buttons that share a form row with the default style all fire
/// together.
private struct MissingCountControl: View {
  let count: Int
  let quantity: Int
  let onChange: (Int) -> Void

  var body: some View {
    HStack(spacing: 4) {
      Button { onChange(count - 1) } label: {
        Image(systemName: "minus.circle")
          .font(.title2)
      }
      .disabled(count <= 0)

      VStack(spacing: 0) {
        Text("\(count)")
          .font(.brick(.headline))
          .monospacedDigit()
          .foregroundStyle(count > 0 ? BrickPalette.danger : BrickPalette.inkSecondary)
        Text("missing")
          .font(.caption2)
          .foregroundStyle(BrickPalette.inkSecondary)
      }
      .frame(minWidth: 44)

      Button { onChange(count + 1) } label: {
        Image(systemName: "plus.circle")
          .font(.title2)
      }
      .disabled(count >= quantity)
    }
    .buttonStyle(.borderless)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Missing")
    .accessibilityValue("\(count) of \(quantity)")
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: if count < quantity { onChange(count + 1) }
      case .decrement: if count > 0 { onChange(count - 1) }
      @unknown default: break
      }
    }
  }
}
