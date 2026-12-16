import SwiftUI

/// Shared measurements for drawn bricks, in points.
enum BrickMetrics {
  /// How far studs rise above a brick's face.
  static let studHeight: CGFloat = 6
  /// Distance between stud centers when a brick fits studs to its width.
  static let studPitch: CGFloat = 28
  /// A stud's width as a share of the distance between studs. Real bricks
  /// sit near 0.6, which leaves a clear gap between neighbors.
  static let studWidthRatio: CGFloat = 0.55
  /// Widest a single stud is drawn when a set number of studs shares a
  /// brick's width, so a wide brick with few studs keeps round-looking ones.
  static let maximumStudWidth: CGFloat = 18
  /// Height of the shaded side under the face of a resting brick.
  static let sideDepth: CGFloat = 6
  /// How far a pressed brick sinks toward its side.
  static let pressDepth: CGFloat = 4
  static let cornerRadius: CGFloat = 8
}

extension Font {
  /// Chunky rounded type that scales with Dynamic Type.
  static func brick(_ style: Font.TextStyle, weight: Font.Weight = .heavy) -> Font {
    .system(style, design: .rounded, weight: weight)
  }
}

/// A brick seen from the front: studs on top, a face, and a darker side
/// below the face. Content placed on it should leave
/// `BrickMetrics.studHeight` above and `BrickMetrics.sideDepth` below,
/// which `brickBackground` does for you.
struct BrickSurface: View {
  var color: BrickColor
  /// `nil` fits as many studs as the width holds at `BrickMetrics.studPitch`,
  /// like a real brick. A number spreads exactly that many across the width.
  var studCount: Int? = nil
  /// Sinks the face into its side, for pressed buttons.
  var isPressed = false
  var cornerRadius: CGFloat = BrickMetrics.cornerRadius
  /// Colors outside the palette, such as a set's own parts. Overrides `color`.
  var finish: BrickFinish? = nil

  var body: some View {
    Canvas { context, size in
      let fill = finish?.fill ?? color.fill
      let shade = finish?.shade ?? color.shade
      let sink = isPressed ? BrickMetrics.pressDepth : 0
      let faceHeight = max(0, size.height - BrickMetrics.studHeight - BrickMetrics.sideDepth)
      let face = CGRect(x: 0, y: BrickMetrics.studHeight + sink, width: size.width, height: faceHeight)
      let side = face.offsetBy(dx: 0, dy: BrickMetrics.sideDepth - sink)
      let corners = CGSize(width: cornerRadius, height: cornerRadius)

      context.fill(Path(roundedRect: side, cornerSize: corners), with: .color(shade))

      for stud in BrickGeometry.studRects(width: size.width, top: sink, count: studCount) {
        let studCorners = CGSize(width: stud.width * 0.3, height: stud.width * 0.3)
        context.fill(Path(roundedRect: stud.offsetBy(dx: 0, dy: 1.5), cornerSize: studCorners), with: .color(shade))
        context.fill(Path(roundedRect: stud, cornerSize: studCorners), with: .color(fill))
        let shine = CGRect(x: stud.minX + stud.width * 0.2, y: stud.minY + 1.5, width: stud.width * 0.3, height: 1.5)
        context.fill(Path(roundedRect: shine, cornerSize: CGSize(width: 0.75, height: 0.75)), with: .color(.white.opacity(0.45)))
      }

      context.fill(Path(roundedRect: face, cornerSize: corners), with: .color(fill))
      let highlight = CGRect(x: face.minX + cornerRadius, y: face.minY + 2, width: max(0, face.width - cornerRadius * 2), height: 2)
      context.fill(Path(roundedRect: highlight, cornerSize: CGSize(width: 1, height: 1)), with: .color(.white.opacity(0.28)))
    }
    .accessibilityHidden(true)
  }
}

/// A face and side color for a brick drawn outside `BrickColor`.
struct BrickFinish: Hashable, Sendable {
  var fill: Color
  var shade: Color
}

extension BrickSurface {
  /// A brick in any colors, such as one of a set's own parts.
  init(finish: BrickFinish, studCount: Int?, cornerRadius: CGFloat = BrickMetrics.cornerRadius) {
    self.init(color: .white, studCount: studCount, cornerRadius: cornerRadius, finish: finish)
  }
}

/// Layout math for drawn bricks, kept apart from the views so it can be tested.
enum BrickGeometry {
  /// Where studs go on a brick of the given width. Studs overlap the face
  /// a little so no seam shows between them.
  ///
  /// With `count` set, exactly that many studs share the width evenly, for
  /// bricks drawn at a fixed size. With `count` `nil`, studs keep one size
  /// and one pitch whatever the width, and the row sits centered, so a wide
  /// brick gains studs instead of stretching two far apart.
  nonisolated static func studRects(width: CGFloat, top: CGFloat, count: Int?) -> [CGRect] {
    guard width > 0, width.isFinite else { return [] }
    let studs: Int
    let studPitch: CGFloat
    let firstCenter: CGFloat
    if let count {
      studs = max(1, count)
      studPitch = width / CGFloat(studs)
      firstCenter = studPitch / 2
    } else {
      studs = fittedStudCount(width: width)
      studPitch = BrickMetrics.studPitch
      // Center the row; a brick narrower than one pitch gets one middle stud.
      firstCenter = (width - studPitch * CGFloat(studs - 1)) / 2
    }
    let studWidth = min(
      studPitch * BrickMetrics.studWidthRatio,
      BrickMetrics.maximumStudWidth,
      width * BrickMetrics.studWidthRatio
    )
    return (0..<studs).map { index in
      let centerX = firstCenter + studPitch * CGFloat(index)
      return CGRect(x: centerX - studWidth / 2, y: top, width: studWidth, height: BrickMetrics.studHeight + 2)
    }
  }

  /// How many studs a brick of the given width holds at
  /// `BrickMetrics.studPitch`, never fewer than one.
  nonisolated static func fittedStudCount(width: CGFloat) -> Int {
    guard width.isFinite, width > 0 else { return 1 }
    // The cap keeps an absurd width from overflowing `Int`.
    return max(1, Int(min(width / BrickMetrics.studPitch, 10_000).rounded(.down)))
  }
}

extension View {
  /// Puts the view on a drawn brick, padded clear of the studs and side.
  func brickBackground(_ color: BrickColor, studCount: Int? = nil, isPressed: Bool = false) -> some View {
    padding(.top, BrickMetrics.studHeight + (isPressed ? BrickMetrics.pressDepth : 0))
      .padding(.bottom, BrickMetrics.sideDepth - (isPressed ? BrickMetrics.pressDepth : 0))
      .background(BrickSurface(color: color, studCount: studCount, isPressed: isPressed))
  }
}
