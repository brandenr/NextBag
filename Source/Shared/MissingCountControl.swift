import SwiftUI

/// Minus and plus buttons around how many of something (a part, a
/// minifigure) are missing, from none to `quantity`. Borderless, since
/// buttons that share a form row with the default style all fire together.
struct MissingCountControl: View {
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
