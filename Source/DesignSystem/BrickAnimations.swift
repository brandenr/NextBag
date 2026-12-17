import SwiftUI

// MARK: - Stack

/// The collection as a growing stack. Adding a set drops a new brick on top
/// that lands with a squash and a click; removing one shortens the stack.
struct BrickStackView: View {
  var count: Int
  var maximumVisible = 7
  /// How far a new brick falls. On an iPhone Duo in tabletop posture, pass
  /// the height of the upper half so the brick falls across the hinge.
  var dropDistance: CGFloat = 140
  var brickWidth: CGFloat = 84
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var drops = 0
  @State private var landings = 0

  private var visible: Int { min(count, maximumVisible) }

  var body: some View {
    // Copied out: the animator's content closure is Sendable.
    let reduceMotion = reduceMotion
    // Negative spacing tucks each brick's studs under the brick above.
    VStack(spacing: -BrickMetrics.studHeight) {
      if visible > 0 {
        brick(level: visible - 1)
          .keyframeAnimator(initialValue: DropFrame(), trigger: drops) { content, frame in
            content
              .scaleEffect(x: reduceMotion ? 1 : 2 - frame.squash, y: reduceMotion ? 1 : frame.squash, anchor: .bottom)
              .offset(y: reduceMotion ? 0 : frame.offset)
          } keyframes: { _ in
            KeyframeTrack(\.offset) {
              MoveKeyframe(-dropDistance)
              // Starts slow and speeds up, like something falling.
              CubicKeyframe(0, duration: 0.32, startVelocity: 0, endVelocity: dropDistance * 6)
            }
            KeyframeTrack(\.squash) {
              MoveKeyframe(1)
              LinearKeyframe(1, duration: 0.32)
              CubicKeyframe(0.8, duration: 0.05)
              SpringKeyframe(1, duration: 0.35, spring: .bouncy)
            }
          }
          .transition(.brickDrop(reduceMotion: reduceMotion))
      }
      ForEach((0..<max(0, visible - 1)).reversed(), id: \.self) { level in
        brick(level: level)
      }
    }
    .animation(reduceMotion ? BrickMotion.fade : BrickMotion.snap, value: visible)
    .onChange(of: count) { oldCount, newCount in
      if newCount > oldCount { drops += 1 }
    }
    .task(id: drops) {
      guard drops > 0 else { return }
      // Click when the brick lands, not when it starts falling.
      if !reduceMotion { try? await Task.sleep(for: .milliseconds(320)) }
      guard !Task.isCancelled else { return }
      landings += 1
    }
    .sensoryFeedback(.impact(weight: .medium), trigger: landings)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(count) sets")
  }

  /// `level` counts up from the bottom of what's visible. Colors and the
  /// slight sideways wobble follow the brick's place in the whole
  /// collection, so bricks keep their look as the stack scrolls.
  private func brick(level: Int) -> some View {
    let position = count - visible + level
    return BrickSurface(color: BrickColor.playful[position % BrickColor.playful.count], studCount: 3)
      .frame(width: brickWidth, height: 30)
      .offset(x: BrickStackView.wobble[position % BrickStackView.wobble.count])
  }

  private static let wobble: [CGFloat] = [-5, 4, -2, 6, -4, 2, 0]
}

private struct DropFrame {
  var offset: CGFloat = 0
  /// Vertical scale; width grows by the same amount it shrinks.
  var squash: CGFloat = 1
}

// MARK: - Burst

extension View {
  /// Bursts small bricks out from behind the view whenever `trigger`
  /// changes, with a success tap. Used when a photo is saved. With Reduce
  /// Motion on, a check mark fades in and out instead.
  func brickBurst<Trigger: Equatable>(trigger: Trigger) -> some View {
    modifier(BrickBurst(trigger: trigger))
  }
}

private struct BrickBurst<Trigger: Equatable>: ViewModifier {
  var trigger: Trigger
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .overlay {
        KeyframeAnimator(initialValue: BurstFrame(), trigger: trigger) { frame in
          BurstPieces(frame: frame, reduceMotion: reduceMotion)
        } keyframes: { _ in
          KeyframeTrack(\.spread) {
            MoveKeyframe(0)
            CubicKeyframe(1, duration: 0.55, startVelocity: 4, endVelocity: 0)
          }
          // Both the resting and the finished state are invisible.
          KeyframeTrack(\.opacity) {
            MoveKeyframe(1)
            LinearKeyframe(1, duration: 0.3)
            LinearKeyframe(0, duration: 0.25)
          }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
      .sensoryFeedback(.success, trigger: trigger)
  }
}

private struct BurstFrame {
  var spread: Double = 0
  var opacity: Double = 0
}

private struct BurstPieces: View {
  var frame: BurstFrame
  var reduceMotion: Bool
  private static let pieceCount = 8

  var body: some View {
    if reduceMotion {
      Image(systemName: "checkmark.circle.fill")
        .font(.brick(.title))
        .foregroundStyle(BrickColor.green.fill)
        .opacity(frame.opacity)
    } else {
      ZStack {
        ForEach(0..<BurstPieces.pieceCount, id: \.self) { index in
          let angle = Double(index) / Double(BurstPieces.pieceCount) * 2 * .pi
          let distance = 70 * frame.spread
          BrickSurface(color: BrickColor.playful[index % BrickColor.playful.count], studCount: 1, cornerRadius: 3)
            .frame(width: 16, height: 14)
            .rotationEffect(.degrees(frame.spread * (index.isMultiple(of: 2) ? 200 : -160)))
            .offset(x: cos(angle) * distance, y: sin(angle) * distance - 20 * frame.spread)
        }
      }
      .opacity(frame.opacity)
    }
  }
}

// MARK: - Working indicator

/// Three bricks stacking over and over while the app is busy, such as
/// while looking up a set's parts.
struct BrickBuildingIndicator: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    PhaseAnimator([0, 1, 2, 3]) { placed in
      VStack(spacing: -BrickMetrics.studHeight) {
        ForEach((0..<3).reversed(), id: \.self) { level in
          BrickSurface(color: BrickColor.playful[level], studCount: 2, cornerRadius: 4)
            .frame(width: 40, height: 20)
            .opacity(level < placed ? 1 : 0)
            .offset(y: level < placed || reduceMotion ? 0 : -16)
        }
      }
    } animation: { placed in
      if placed == 0 { return .easeOut(duration: 0.25) }
      return reduceMotion ? BrickMotion.fade : BrickMotion.snap
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Working")
  }
}
