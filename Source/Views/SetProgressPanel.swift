import OSLog
import SwiftData
import SwiftUI

/// A set's rebuild progress as a brick card: bricks fill the bar, the
/// buttons place or remove one brick at a time, and finishing the rebuild
/// sets off a brick burst. Shared by the detail screen and the iPhone Duo
/// tented and tabletop layouts. A rebuild counts in percent, a new build
/// counts its numbered bags, and a built set has nothing to track, so it
/// shows that it's still built and its saved progress is left alone.
struct SetProgressPanel: View {
  @Bindable var set: LegoSet
  /// Fine control in 5% steps, for screens with room for it.
  var showsSlider = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var completions = 0
  @State private var pendingBags = 4
  /// The progress before the edits that haven't been saved yet, put back
  /// if saving them fails. Taps, bag steps and slider drags that overlap
  /// share it, so only the last one saves and a failure undoes them all.
  @State private var unsavedStart: Snapshot?
  /// Counts edits, so an earlier tap's finished animation leaves the save
  /// to the latest edit.
  @State private var editNumber = 0
  @Environment(\.modelContext) private var modelContext

  /// One brick per 10%, matching the bar and the buttons.
  static let slots = 10

  private var color: BrickColor { .forTheme(set.theme) }
  private var status: BuildStatus { BuildStatus(progress: set.buildProgress) }
  private var statusText: String {
    if !set.kind.tracksProgress { return set.kind.statusTitle }
    if set.tracksBags {
      return set.bagsDone >= set.bagCount ? "All bags built" : "Bag \(set.bagsDone + 1) of \(set.bagCount)"
    }
    return status.rawValue
  }

  var body: some View {
    BrickCard(color: color) {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          if !set.theme.isEmpty {
            BrickTag(theme: set.theme)
          }
          Spacer()
          Text(statusText)
            .font(.brick(.subheadline, weight: .bold))
            .foregroundStyle(BrickPalette.inkSecondary)
        }

        if !set.kind.tracksProgress {
          builtNote
        } else if set.kind.tracksBags {
          bagControls
        } else {
          rebuildControls
        }
      }
    }
    .brickBurst(trigger: completions)
    .onChange(of: set.buildProgress) { oldValue, newValue in
      // Celebrate crossing into "Rebuilt", not every change while there.
      if set.kind.tracksProgress, BuildStatus(progress: oldValue) != .complete, BuildStatus(progress: newValue) == .complete {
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
      Text("To track a rebuild, tap Edit and make it a Project Set or a New Build.")
        .font(.footnote)
        .foregroundStyle(BrickPalette.inkSecondary)
    }
  }

  /// A new build moves one numbered bag at a time. Until the bag count is
  /// known there's nothing to count against, so it asks for it.
  @ViewBuilder
  private var bagControls: some View {
    if set.bagCount > 0 {
      BrickProgressBar(progress: set.buildProgress, color: color, slots: min(set.bagCount, 20)) { addsBrick in
        stepBags(by: addsBrick ? 1 : -1)
      }
      .accessibilityValue("\(set.bagsDone) of \(set.bagCount) bags done")

      HStack(spacing: 12) {
        Button {
          stepBags(by: -1)
        } label: {
          Label("Undo bag", systemImage: "minus")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.brick(.white))
        .disabled(set.bagsDone <= 0)

        Button {
          stepBags(by: 1)
        } label: {
          Label("Bag done", systemImage: "checkmark")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.brick(.green))
        .disabled(set.bagsDone >= set.bagCount)
      }
    } else {
      VStack(alignment: .leading, spacing: 8) {
        Text("How many numbered bags does this set have?")
          .font(.brick(.headline))
          .foregroundStyle(BrickPalette.ink)
        Stepper("\(pendingBags) bags", value: $pendingBags, in: 1...SetDetailsDraft.maximumBags)
          .foregroundStyle(BrickPalette.ink)
        Button("Start counting bags", systemImage: "shippingbox") {
          let number = beginEdit()
          set.setBagCount(pendingBags)
          saveIfLatest(number)
        }
        .buttonStyle(.brick(.green))
      }
    }
  }

  private func stepBags(by delta: Int) {
    edit(marksWorkedOn: false) { set.setBagsDone(set.bagsDone + delta) }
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
      } onEditingChanged: { editing in
        if editing {
          beginEdit()
        } else {
          set.markWorkedOn()
          saveIfLatest(beginEdit())
        }
      }
      .tint(color.fill)
    }
  }

  private func step(to progress: Double) {
    edit(marksWorkedOn: true) { set.buildProgress = progress }
  }

  /// Animates a progress change and saves once the bricks land, so the
  /// save and the lists it refreshes don't share a frame with the drop.
  private func edit(marksWorkedOn: Bool, _ change: () -> Void) {
    let number = beginEdit()
    withAnimation(reduceMotion ? BrickMotion.fade : BrickMotion.snap) {
      change()
    } completion: {
      guard number == editNumber else { return }
      if marksWorkedOn { set.markWorkedOn() }
      saveIfLatest(number)
    }
  }

  /// Notes the state before the first unsaved edit, and numbers this edit.
  @discardableResult
  private func beginEdit() -> Int {
    if unsavedStart == nil { unsavedStart = Snapshot(set) }
    editNumber += 1
    return editNumber
  }

  /// Saves when no later edit is waiting to save, putting back the state
  /// from before all the unsaved edits if the save fails.
  private func saveIfLatest(_ number: Int) {
    guard number == editNumber else { return }
    save(restoring: unsavedStart)
    unsavedStart = nil
  }

  /// Saves the change; on failure puts back what it changed (when known),
  /// rather than rolling back the page's other unsaved edits.
  private func save(restoring before: Snapshot? = nil) {
    do {
      try modelContext.save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store").error("Couldn't save progress: \(error.localizedDescription, privacy: .public)")
      before?.restore(set)
    }
  }

  /// The progress fields a tap changes, to put back when saving fails.
  private struct Snapshot {
    let progress: Double
    let bagCount: Int
    let bagsDone: Int
    let lastWorkedOn: Date?

    init(_ set: LegoSet) {
      progress = set.buildProgress
      bagCount = set.bagCount
      bagsDone = set.bagsDone
      lastWorkedOn = set.lastWorkedOn
    }

    func restore(_ set: LegoSet) {
      set.buildProgress = progress
      set.bagCount = bagCount
      set.bagsDone = bagsDone
      set.lastWorkedOn = lastWorkedOn
    }
  }
}
