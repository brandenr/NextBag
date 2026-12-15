import SwiftUI

/// Timing for brick animations. Every animated brick view reads
/// `accessibilityReduceMotion` and swaps movement for a fade when it's on;
/// haptics still play, since they don't move anything on screen.
enum BrickMotion {
  /// A brick clicking into place: quick, with a small overshoot.
  static let snap = Animation.spring(duration: 0.3, bounce: 0.45)
  /// Bricks filling a progress bar, one after another.
  static func fill(index: Int) -> Animation {
    .spring(duration: 0.4, bounce: 0.4).delay(Double(index) * 0.045)
  }
  /// What Reduce Motion uses instead of movement.
  static let fade = Animation.easeInOut(duration: 0.2)
  /// Panes moving when an iPhone Duo changes posture.
  static let posture = Animation.spring(duration: 0.45, bounce: 0.2)
}

extension AnyTransition {
  /// A brick falls in from above and lifts back out.
  static var brickDrop: AnyTransition {
    .asymmetric(
      insertion: .modifier(active: BrickDropEffect(offset: -36, opacity: 0), identity: BrickDropEffect(offset: 0, opacity: 1)),
      removal: .modifier(active: BrickDropEffect(offset: -18, opacity: 0), identity: BrickDropEffect(offset: 0, opacity: 1))
    )
  }

  /// `brickDrop`, or a plain fade when Reduce Motion is on.
  static func brickDrop(reduceMotion: Bool) -> AnyTransition {
    reduceMotion ? .opacity : .brickDrop
  }
}

private struct BrickDropEffect: ViewModifier {
  var offset: CGFloat
  var opacity: Double

  func body(content: Content) -> some View {
    content.offset(y: offset).opacity(opacity)
  }
}
