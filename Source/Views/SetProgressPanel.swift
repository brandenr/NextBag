import SwiftData
import SwiftUI

/// A set's rebuild progress as a brick card: bricks fill the bar, the
/// buttons place or remove one brick at a time, and finishing the rebuild
/// sets off a brick burst. Shared by the detail screen and the iPhone Duo
/// tented and tabletop layouts. A built set has no rebuild, so it shows
/// that it's still built instead, and its saved progress is left alone.
struct SetProgressPanel: View {
  @Bindable var set: LegoSet
  /// Fine control in 5% steps, for screens with room for it.
  var showsSlider = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var completions = 0

  /// One brick per 10%, matching the bar and the buttons.
  static let slots = 10

  private var color: BrickColor { .forTheme(set.theme) }
  private var status: BuildStatus { BuildStatus(progress: set.buildProgress) }

  var body: some View {
    BrickCard(color: color) {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          if !set.theme.isEmpty {
            BrickTag(theme: set.theme)
          }
          Spacer()
          Text(set.kind == .built ? SetKind.built.statusTitle : status.rawValue)
            .font(.brick(.subheadline, weight: .bold))
            .foregroundStyle(BrickPalette.inkSecondary)
        }

        if set.kind == .built {
          builtNote
        } else {
          rebuildControls
        }
      }
    }
    .brickBurst(trigger: completions)
    .onChange(of: set.buildProgress) { oldValue, newValue in
      // Celebrate crossing into "Rebuilt", not every change while there.
      if set.kind == .project, BuildStatus(progress: oldValue) != .complete, BuildStatus(progress: newValue) == .complete {
        completions += 1
      }
    }
    // A new identity per set, so switching to a rebuilt set doesn't read as
    // finishing it.
    .id(set.persistentModelID)
  }

  private var builtNote: some View {
    VStack(alignment: .leading, spacing: 6) {
      Label("Still built, nothing to rebuild", systemImage: "checkmark.seal.fill")
        .font(.brick(.headline))
        .foregroundStyle(BrickPalette.ink)
      Text("To track a rebuild, tap Edit and make it a Project Set.")
        .font(.footnote)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
  }

  @ViewBuilder
  private var rebuildControls: some View {
    BrickProgressBar(progress: set.buildProgress, color: color, slots: Self.slots) { addsBrick in
      if addsBrick {
        step(to: BrickProgressMath.addingBrick(to: set.buildProgress, slots: Self.slots))
      } else {
        step(to: BrickProgressMath.removingBrick(from: set.buildProgress, slots: Self.slots))
      }
    }

    HStack(spacing: 12) {
      Button {
        step(to: BrickProgressMath.removingBrick(from: set.buildProgress, slots: Self.slots))
      } label: {
        Label("Remove", systemImage: "minus")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.brick(.white))
      .disabled(set.buildProgress <= 0)

      Button {
        step(to: BrickProgressMath.addingBrick(to: set.buildProgress, slots: Self.slots))
      } label: {
        Label("Add brick", systemImage: "plus")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.brick(.green))
      .disabled(status == .complete)
    }

    if showsSlider {
      Slider(value: $set.buildProgress, in: 0...1, step: 0.05) {
        Text("Progress")
      }
      .tint(color.fill)
    }
  }

  private func step(to progress: Double) {
    withAnimation(reduceMotion ? BrickMotion.fade : BrickMotion.snap) {
      set.buildProgress = progress
    }
  }
}
