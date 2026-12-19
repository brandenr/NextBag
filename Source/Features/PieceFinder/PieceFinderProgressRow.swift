import SwiftUI

/// The piece finder's busy row: how many owned sets it has checked so far.
/// The first search reads every set's parts list, so it says that takes a while.
struct PieceFinderProgressRow: View {
  let checked: Int
  /// Zero until the search knows how many sets it will check.
  let total: Int

  var body: some View {
    HStack(spacing: 14) {
      BrickBuildingIndicator()
      VStack(alignment: .leading, spacing: 4) {
        Group {
          if total > 0 {
            Text("Looking through your sets… \(checked) of \(total)")
              .monospacedDigit()
          } else {
            Text("Looking through your sets…")
          }
        }
        .font(.brick(.subheadline, weight: .semibold))
        .foregroundStyle(BrickPalette.ink)
        if total > 0 {
          Text("The first search reads each set's parts list, so it takes a while. Later ones are quick.")
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
    }
    .padding(.vertical, 6)
  }
}

#Preview {
  Form {
    PieceFinderProgressRow(checked: 12, total: 48)
    PieceFinderProgressRow(checked: 0, total: 0)
  }
}
