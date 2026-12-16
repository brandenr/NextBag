import SwiftData
import SwiftUI

/// The collection as cards with pictures, for screens with room beside the
/// list. Picking a card opens the set.
struct SetGridView: View {
  /// Already sorted and filtered the way the list shows them.
  let sets: [LegoSet]
  var onSelect: (LegoSet) -> Void

  var body: some View {
    ScrollView {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 16)], spacing: 16) {
        ForEach(sets) { set in
          Button { onSelect(set) } label: {
            SetCard(set: set)
          }
          .buttonStyle(.plain)
          .accessibilityHint("Opens the set")
          .contextMenu {
            SpillBricksButton(source: SpillSource(set))
          }
        }
      }
      .padding()
    }
    .background(BrickPalette.baseplate)
  }
}

/// One set as a brick card: its cover picture, name and where its rebuild stands.
private struct SetCard: View {
  let set: LegoSet

  private static let pictureHeight: CGFloat = 130

  var body: some View {
    BrickCard(color: .forTheme(set.theme)) {
      VStack(alignment: .leading, spacing: 8) {
        picture
          .frame(maxWidth: .infinity)
          .frame(height: Self.pictureHeight)
          .accessibilityHidden(true)
        Text(set.name)
          .font(.brick(.headline, weight: .bold))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2, reservesSpace: true)
          .multilineTextAlignment(.leading)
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
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder
  private var picture: some View {
    if let cover = set.coverPhoto {
      // A catalog picture is a product shot on white: show all of it.
      SetPhotoImage(photo: cover, contentMode: cover.role == .catalog ? .fit : .fill, thumbnailEdge: Self.pictureHeight * 1.6)
        .background(BrickPalette.socket, in: .rect(cornerRadius: BrickMetrics.cornerRadius))
    } else {
      let color = BrickColor.forTheme(set.theme)
      BrickSurface(color: color, studCount: 4, cornerRadius: BrickMetrics.cornerRadius - 2)
        .overlay {
          Image(systemName: "shippingbox.fill")
            .font(.system(size: 36, weight: .bold))
            .foregroundStyle(color.label)
            .padding(.top, BrickMetrics.studHeight)
        }
    }
  }
}

#Preview {
  let container = PreviewSampleData.container()
  NavigationStack {
    if let sets = try? container.mainContext.fetch(FetchDescriptor<LegoSet>()) {
      SetGridView(sets: sets) { _ in }
    }
  }
  .modelContainer(container)
}
