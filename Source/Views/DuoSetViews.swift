import SwiftData
import SwiftUI

/// iPhone Duo closed and standing in landscape like a tent: one rebuild,
/// readable across the table, with one big button to place the next brick.
struct TentedSetView: View {
  let set: LegoSet?

  var body: some View {
    Group {
      if let set {
        HStack(alignment: .center, spacing: 20) {
          VStack(alignment: .leading, spacing: 10) {
            Text(set.name)
              .font(.brick(.largeTitle))
              .foregroundStyle(BrickPalette.ink)
              .lineLimit(2)
              .minimumScaleFactor(0.5)
            SetProgressPanel(set: set, showsSlider: false)
          }
          if let photo = set.sortedPhotos.first, let image = Image(data: photo.imageData) {
            image
              .resizable()
              .scaledToFill()
              .frame(maxWidth: 220, maxHeight: .infinity)
              .clipShape(.rect(cornerRadius: BrickMetrics.cornerRadius))
              .accessibilityHidden(true)
          }
        }
        .padding(20)
      } else {
        ContentUnavailableView("No Rebuilds Yet", systemImage: "square.stack.3d.up", description: Text("Open the phone to add a set."))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(BrickPalette.baseplate)
  }
}

/// iPhone Duo part open with a horizontal fold, standing like a laptop. The
/// upright half shows the set, the half lying flat holds the controls, and
/// nothing sits on the hinge.
struct TabletopSetView: View {
  let set: LegoSet
  let context: DuoLayoutContext
  /// Sets to switch to, in the order the menu lists them.
  let choices: [LegoSet]
  @Binding var selection: LegoSet?

  var body: some View {
    DuoSplitView(context: context) {
      VStack(alignment: .leading, spacing: 12) {
        Text(set.name)
          .font(.brick(.title))
          .foregroundStyle(BrickPalette.ink)
          .lineLimit(2)
          .minimumScaleFactor(0.6)
        if let photo = set.sortedPhotos.first, let image = Image(data: photo.imageData) {
          image
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: BrickMetrics.cornerRadius))
            .accessibilityHidden(true)
        } else {
          Spacer(minLength: 0)
        }
      }
      .padding(20)
    } secondary: {
      ScrollView {
        VStack(spacing: 16) {
          SetProgressPanel(set: set)
          Menu {
            Picker("Set", selection: $selection) {
              ForEach(choices) { choice in
                Text(choice.name).tag(Optional(choice))
              }
            }
          } label: {
            Label("Switch Set", systemImage: "arrow.left.arrow.right")
          }
          .menuStyle(.button)
          .buttonStyle(.brick(.yellow))
        }
        .padding(20)
      }
    }
    .background(BrickPalette.baseplate)
  }
}
