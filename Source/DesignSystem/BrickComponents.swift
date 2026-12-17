import NextBagKit
import SwiftUI

// MARK: - Button

/// A button drawn as a brick that sinks into its side while pressed, with a
/// light click on devices that have haptics.
struct BrickButtonStyle: ButtonStyle {
  var color: BrickColor = .red

  func makeBody(configuration: Configuration) -> some View {
    BrickButtonBody(configuration: configuration, color: color)
  }
}

private struct BrickButtonBody: View {
  let configuration: ButtonStyleConfiguration
  let color: BrickColor
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Disabled buttons turn into plain white bricks.
  private var shownColor: BrickColor { isEnabled ? color : .white }

  var body: some View {
    configuration.label
      .font(.brick(.headline))
      .foregroundStyle(shownColor.label)
      .padding(.horizontal, 18)
      .padding(.vertical, 10)
      .frame(minHeight: 44)
      .brickBackground(shownColor, isPressed: configuration.isPressed)
      .opacity(isEnabled ? 1 : 0.55)
      .contentShape(Rectangle())
      .animation(reduceMotion ? nil : BrickMotion.snap, value: configuration.isPressed)
      .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, isPressed in isPressed }
  }
}

extension ButtonStyle where Self == BrickButtonStyle {
  static var brick: BrickButtonStyle { BrickButtonStyle() }
  static func brick(_ color: BrickColor) -> BrickButtonStyle { BrickButtonStyle(color: color) }
}

// MARK: - Card

/// A colored brick with a smooth tile printed on its face, for set cards
/// and grouped content.
struct BrickCard<Content: View>: View {
  var color: BrickColor
  @ViewBuilder var content: Content

  var body: some View {
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(14)
      .background(BrickPalette.tile, in: RoundedRectangle(cornerRadius: BrickMetrics.cornerRadius - 2))
      .padding(6)
      .brickBackground(color)
  }
}

// MARK: - Tag

/// A small brick naming a theme or status. Theme tags take their color from
/// `BrickColor.forTheme`, so a theme looks the same everywhere. Studs follow
/// the tag's width, so a long name gets more studs rather than wider gaps.
/// Like `Text`, a literal title is localized and a `String` shows as is.
struct BrickTag: View {
  private let label: Text
  var color: BrickColor

  init(_ title: LocalizedStringKey, color: BrickColor) {
    label = Text(title)
    self.color = color
  }

  init<S: StringProtocol>(_ text: S, color: BrickColor) {
    label = Text(text)
    self.color = color
  }

  init(theme: String) {
    self.init(theme, color: .forTheme(theme))
  }

  var body: some View {
    label
      .font(.brick(.caption, weight: .bold))
      .foregroundStyle(color.label)
      .lineLimit(1)
      .padding(.horizontal, 10)
      .padding(.vertical, 3)
      .brickBackground(color)
  }
}

// MARK: - Progress

/// How many bricks of a progress bar are placed.
nonisolated enum BrickProgressMath {
  /// The longest label the bar shows. Its space is kept whatever the
  /// percent, so a changing number never pushes the sockets sideways.
  static let widestPercentLabel = "100%"

  /// The bar's percent label for a progress value.
  static func percentLabel(progress: Double) -> String {
    "\(percent(progress))%"
  }

  /// Rounds down so a bar shows full only once the set counts as rebuilt,
  /// but shows at least one brick once it counts as started. Uses the same
  /// thresholds as `BuildStatus`, so the bar and the status always agree.
  static func placedBricks(progress: Double, slots: Int) -> Int {
    guard slots > 0, progress.isFinite else { return 0 }
    switch BuildStatus(progress: progress) {
    case .notStarted: return 0
    case .complete: return slots
    // The small nudge keeps 5 of 7 bricks, stored as 0.71428…2, from
    // showing as 4, the same way `addingBrick` counts them.
    case .inProgress: return max(1, min(slots, Int((progress * Double(slots) + 0.0001).rounded(.down))))
    }
  }

  static func percent(_ progress: Double) -> Int {
    guard progress.isFinite else { return 0 }
    return Int((min(max(progress, 0), 1) * 100).rounded())
  }

  /// Progress with one more brick placed, snapped to whole bricks so the
  /// buttons and the bar always agree.
  static func addingBrick(to progress: Double, slots: Int) -> Double {
    guard slots > 0 else { return progress }
    let step = 1 / Double(slots)
    let whole = progress.isFinite ? max(progress, 0) : 0
    // The small nudge keeps 0.3, stored as 0.29999…, from counting as 2 bricks.
    let placed = (whole / step + 0.0001).rounded(.down)
    return min(1, (placed + 1) * step)
  }

  /// Progress with the top brick taken off, snapped to whole bricks.
  static func removingBrick(from progress: Double, slots: Int) -> Double {
    guard slots > 0 else { return progress }
    let step = 1 / Double(slots)
    let whole = progress.isFinite ? min(progress, 1) : 0
    let started = (whole / step - 0.0001).rounded(.up)
    return max(0, (started - 1) * step)
  }
}

/// Rebuild progress shown as bricks dropping into a row of sockets. New
/// bricks fall in one after another; removed ones lift out.
struct BrickProgressBar: View {
  var progress: Double
  var color: BrickColor = .green
  var slots = 10
  var showsPercent = true
  /// Lets VoiceOver users swipe up or down on the bar to add (true) or
  /// remove (false) a brick. Nil leaves the bar read-only.
  var onAdjust: ((_ addsBrick: Bool) -> Void)? = nil
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var placed: Int { BrickProgressMath.placedBricks(progress: progress, slots: slots) }

  var body: some View {
    adjustable(bar)
  }

  @ViewBuilder
  private func adjustable(_ content: some View) -> some View {
    if let onAdjust {
      content.accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: onAdjust(true)
        case .decrement: onAdjust(false)
        @unknown default: break
        }
      }
    } else {
      content
    }
  }

  private var bar: some View {
    // At accessibility text sizes the percent goes under the bricks, so
    // the bricks keep their width.
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
      : AnyLayout(HStackLayout(spacing: 10))
    return layout {
      HStack(spacing: 3) {
        ForEach(0..<slots, id: \.self) { index in
          // Every slot always holds its brick, drawn after (so in front of)
          // the socket; placing or removing one only animates its offset
          // and opacity. Inserting and removing the brick view instead left
          // some bricks popping in unanimated while others dropped later.
          ZStack {
            RoundedRectangle(cornerRadius: 4)
              .fill(BrickPalette.socket)
              .padding(.top, BrickMetrics.studHeight)
            BrickSurface(color: color, studCount: 1, cornerRadius: 4)
              .modifier(BrickSlotEffect(isPlaced: index < placed, reduceMotion: reduceMotion))
              .animation(reduceMotion ? BrickMotion.fade : BrickMotion.fill(index: index), value: index < placed)
          }
          .frame(height: 28)
        }
      }
      if showsPercent {
        // Sized for the widest label so a changing number never moves the sockets.
        Text(verbatim: BrickProgressMath.widestPercentLabel)
          .font(.brick(.subheadline))
          .monospacedDigit()
          .hidden()
          .overlay(alignment: .trailing) {
            Text(verbatim: BrickProgressMath.percentLabel(progress: progress))
              .font(.brick(.subheadline))
              .monospacedDigit()
              .foregroundStyle(BrickPalette.ink)
              .contentTransition(.numericText(value: progress))
              .animation(BrickMotion.fade, value: progress)
              .fixedSize()
          }
      }
    }
    .sensoryFeedback(.increase, trigger: placed) { old, new in new > old }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Rebuild progress")
    .accessibilityValue("\(BrickProgressMath.percent(progress)) percent")
  }
}

/// A progress-bar brick in its slot: in place when placed, otherwise lifted
/// above the socket and faded out, ready to drop in.
private struct BrickSlotEffect: ViewModifier {
  var isPlaced: Bool
  var reduceMotion: Bool

  func body(content: Content) -> some View {
    let pose = BrickSlotPose(isPlaced: isPlaced, reduceMotion: reduceMotion)
    content
      .offset(y: pose.lift)
      .opacity(pose.opacity)
      .accessibilityHidden(true)
  }
}

/// Where a progress-bar brick sits. Every slot keeps its brick mounted and
/// only these two values change, so every brick added in one tap animates
/// the same way: inserting and removing bricks made some pop in while
/// others dropped. The brick is drawn over its socket the whole time, so
/// lifting it never hides it behind the gray square.
struct BrickSlotPose: Equatable, Sendable {
  /// Points above the socket; negative is up.
  var lift: CGFloat
  var opacity: Double

  /// How far an unplaced brick floats above its socket.
  static let liftHeight: CGFloat = 28

  init(isPlaced: Bool, reduceMotion: Bool) {
    // With Reduce Motion on, bricks fade in place instead of dropping.
    lift = isPlaced || reduceMotion ? 0 : -Self.liftHeight
    opacity = isPlaced ? 1 : 0
  }
}

#Preview("Theme tags") {
  VStack(alignment: .leading, spacing: 16) {
    ForEach(["City", "Creator", "Star Wars", "Marvel Super Heroes", "DC Comics Super Heroes"], id: \.self) { theme in
      BrickTag(theme: theme)
    }
    BrickTag("DC Comics Super Heroes", color: .yellow)
      .dynamicTypeSize(.accessibility2)
  }
  .padding()
  .background(BrickPalette.baseplate)
}
