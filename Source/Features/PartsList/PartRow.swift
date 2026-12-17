import NextBagKit
import SwiftUI

/// One part: its picture, name, color and quantity, and, when the list
/// marks missing pieces, how many are missing.
struct PartRow: View {
  let line: PartsListLine
  /// Nil for a read-only list, which has no missing counts.
  let missing: Int?
  let onChange: ((Int) -> Void)?

  private var details: String {
    var parts: [String] = []
    if let color = line.part.color, !color.isEmpty { parts.append(color) }
    parts.append("\(line.part.quantity) in the set")
    parts.append(line.part.partNumber)
    return parts.joined(separator: " · ")
  }

  var body: some View {
    HStack(spacing: 12) {
      CatalogThumbnail(url: line.part.imageURL, placeholder: "puzzlepiece", edge: 44)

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

      if let missing, let onChange {
        MissingCountControl(count: missing, quantity: line.part.quantity, onChange: onChange)
      }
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
