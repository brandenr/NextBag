import NextBagKit
import SwiftUI

/// The collection as a stack of bricks with its totals. Adding a set drops
/// a brick on top.
struct CollectionHeader: View {
  let setCount: Int
  let counts: CollectionCounts
  /// How iCloud sync stands, when there's something to say.
  let syncSummary: String?
  /// Tapping a count shows just those sets.
  var onFilter: (SetKindFilter) -> Void

  var body: some View {
    HStack(alignment: .bottom, spacing: 16) {
      BrickStackView(count: setCount, maximumVisible: 4, dropDistance: 90, brickWidth: 64)
      VStack(alignment: .leading, spacing: 4) {
        filterButton(.all, hint: "Shows all sets") {
          Text("\(setCount) sets")
            .font(.brick(.title2))
            .foregroundStyle(BrickPalette.ink)
        }
        filterButton(.project, hint: "Shows only Project Sets") {
          Text(counts.rebuildSummary)
            .font(.brick(.subheadline, weight: .semibold))
            .foregroundStyle(BrickPalette.inkSecondary)
        }
        if let newBuildSummary = counts.newBuildSummary {
          filterButton(.newBuild, hint: "Shows only New Builds") {
            Text(newBuildSummary)
              .font(.brick(.subheadline, weight: .semibold))
              .foregroundStyle(BrickPalette.inkSecondary)
          }
        }
        if let builtSummary = counts.builtSummary {
          filterButton(.built, hint: "Shows only Built Sets") {
            Text(builtSummary)
              .font(.brick(.subheadline, weight: .semibold))
              .foregroundStyle(BrickPalette.inkSecondary)
          }
        }
        if let syncSummary {
          Label(syncSummary, systemImage: "icloud")
            .font(.caption)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      .multilineTextAlignment(.leading)
      Spacer(minLength: 0)
    }
    .padding(.vertical, 6)
  }

  /// Plain style, so each count takes only its own taps: buttons sharing
  /// a list row with the default style all fire together.
  private func filterButton<Label: View>(_ filter: SetKindFilter, hint: LocalizedStringKey, @ViewBuilder label: () -> Label) -> some View {
    Button { onFilter(filter) } label: { label() }
      .buttonStyle(.plain)
      .accessibilityHint(hint)
  }
}

/// A list section's title (the theme's brick when sorted by theme) and count.
struct SectionHeader: View {
  let title: String
  let count: Int
  /// Theme sections get the theme's brick, so the color matches the rows.
  let isTheme: Bool

  var body: some View {
    HStack(spacing: 8) {
      if isTheme {
        BrickTag(theme: title)
      } else {
        Text(title)
          .font(.brick(.subheadline))
          .foregroundStyle(BrickPalette.ink)
      }
      Text("\(count)")
        .font(.brick(.subheadline, weight: .bold))
        .monospacedDigit()
        .foregroundStyle(BrickPalette.inkSecondary)
    }
    .textCase(nil)
    .accessibilityElement(children: .combine)
  }
}

/// One set in the list: thumbnail, name, progress and number.
struct SetRow: View {
  let set: LegoSet
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    // At accessibility text sizes the picture goes above, leaving the name the full width.
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    layout {
      SetThumbnail(set: set)
      details
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
    // For the UI tests, which find a row by its set's name.
    .accessibilityIdentifier("SetRow-\(set.name)")
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(set.name)
          .font(.brick(.headline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
        Spacer()
        if SetOrganizer.stage(of: set) == .complete {
          Image(systemName: "checkmark.seal.fill")
            .foregroundStyle(BrickColor.green.fill)
            .accessibilityLabel("Rebuilt")
        }
      }
      if !set.kind.tracksProgress {
        BrickTag(set.kind.statusTitle, color: .charcoal)
      } else {
        BrickProgressBar(progress: set.buildProgress, color: .forTheme(set.theme), slots: SetProgressPanel.slots)
      }
      Text(set.setNumber.isEmpty ? "Set number unknown" : "#\(set.setNumber)")
        .font(.caption)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
  }
}
