import SwiftUI
#if os(iOS)
import UIKit
#endif

/// What a posture-aware screen needs to lay itself out.
struct DuoLayoutContext: Equatable, Sendable {
  var posture: DuoPosture
  var size: CGSize

  /// Where a two-pane screen's panes go. Never puts content under the hinge.
  var panes: DuoPanes { DuoPanes(posture: posture, size: size) }
}

/// Frames for a primary pane (the collection) and an optional secondary
/// pane (the selected set), in the reader's space.
struct DuoPanes: Equatable, Sendable {
  var primary: CGRect
  /// `nil` when there's only room for one pane.
  var secondary: CGRect?

  /// Widths below this show one pane, as on a regular iPhone.
  static let twoPaneMinimumWidth: CGFloat = 700
  /// A pane narrower than this isn't usable, so a hinge that leaves less
  /// on one side is ignored.
  static let minimumPaneLength: CGFloat = 160

  nonisolated init(primary: CGRect, secondary: CGRect?) {
    self.primary = primary
    self.secondary = secondary
  }

  nonisolated init(posture: DuoPosture, size: CGSize) {
    let whole = CGRect(origin: .zero, size: size)
    switch posture {
    case .book(let hinge)
      where hinge.minX >= DuoPanes.minimumPaneLength && size.width - hinge.maxX >= DuoPanes.minimumPaneLength:
      // One page each side of the fold.
      self.init(
        primary: CGRect(x: 0, y: 0, width: hinge.minX, height: size.height),
        secondary: CGRect(x: hinge.maxX, y: 0, width: size.width - hinge.maxX, height: size.height)
      )
    case .tabletop(let hinge)
      where hinge.minY >= DuoPanes.minimumPaneLength && size.height - hinge.maxY >= DuoPanes.minimumPaneLength:
      // The upright half shows; the flat half takes touches and catches bricks.
      self.init(
        primary: CGRect(x: 0, y: 0, width: size.width, height: hinge.minY),
        secondary: CGRect(x: 0, y: hinge.maxY, width: size.width, height: size.height - hinge.maxY)
      )
    case .book(let hinge):
      // Too little room on one side for a page: use the bigger side alone.
      let left = CGRect(x: 0, y: 0, width: hinge.minX, height: size.height)
      let right = CGRect(x: hinge.maxX, y: 0, width: size.width - hinge.maxX, height: size.height)
      self.init(primary: left.width >= right.width ? left : right, secondary: nil)
    case .tabletop(let hinge):
      let top = CGRect(x: 0, y: 0, width: size.width, height: hinge.minY)
      let bottom = CGRect(x: 0, y: hinge.maxY, width: size.width, height: size.height - hinge.maxY)
      self.init(primary: top.height >= bottom.height ? top : bottom, secondary: nil)
    case .cover, .tented:
      self.init(primary: whole, secondary: nil)
    default:
      // Open flat, iPad and Mac: a sidebar-style split once there's room.
      guard size.width >= DuoPanes.twoPaneMinimumWidth else {
        self.init(primary: whole, secondary: nil)
        return
      }
      let secondaryWidth = min(max(size.width * 0.42, 320), 480)
      self.init(
        primary: CGRect(x: 0, y: 0, width: size.width - secondaryWidth, height: size.height),
        secondary: CGRect(x: size.width - secondaryWidth, y: 0, width: secondaryWidth, height: size.height)
      )
    }
  }
}

extension EnvironmentValues {
  /// Forces a posture, for previews and UI tests. `nil` reads the device.
  @Entry var duoPostureOverride: DuoPosture? = nil
}

/// Gives its content the current posture and size, and re-lays it out with
/// a spring when the Duo folds, opens or stands up.
struct DuoPostureReader<Content: View>: View {
  @ViewBuilder var content: (DuoLayoutContext) -> Content
  @Environment(\.duoPostureOverride) private var postureOverride
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hinge: HingeStatus = .unavailable
  /// The area's size with the keyboard ignored. The keyboard shrinks the
  /// layout area but doesn't change how the phone is held, so the posture
  /// comes from this. Without it, raising the keyboard on the closed cover
  /// screen read as landscape and switched to the tented screen.
  @State private var keyboardFreeSize: CGSize?

  var body: some View {
    GeometryReader { proxy in
      let posture = postureOverride
        ?? DuoPosture.resolve(hinge: hinge, activeFolds: activeFolds(proxy), windowSize: keyboardFreeSize ?? proxy.size)
      content(DuoLayoutContext(posture: posture, size: proxy.size))
        .animation(reduceMotion ? BrickMotion.fade : BrickMotion.posture, value: posture)
    }
    .background {
      GeometryReader { screen in
        Color.clear.onChange(of: screen.size, initial: true) { _, size in keyboardFreeSize = size }
      }
      .ignoresSafeArea(.keyboard)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
    #if os(iOS)
    // Fold regions alone don't always trigger layout; hinge updates do.
    .background(HingeStatusReader { hinge = $0 }.allowsHitTesting(false).accessibilityHidden(true))
    #endif
  }

  private func activeFolds(_ proxy: GeometryProxy) -> [CGRect] {
    #if os(iOS)
    if #available(iOS 27.1, *) {
      return proxy.reservedRegions(kind: .division).filter(\.isActive).map(\.frame)
    }
    #endif
    return []
  }
}

/// Places a primary and an optional secondary pane around the hinge.
struct DuoSplitView<Primary: View, Secondary: View>: View {
  var context: DuoLayoutContext
  @ViewBuilder var primary: Primary
  @ViewBuilder var secondary: Secondary

  var body: some View {
    let panes = context.panes
    ZStack(alignment: .topLeading) {
      Color.clear
      primary
        .frame(width: panes.primary.width, height: panes.primary.height)
        .offset(x: panes.primary.minX, y: panes.primary.minY)
      if let secondaryFrame = panes.secondary {
        secondary
          .frame(width: secondaryFrame.width, height: secondaryFrame.height)
          .offset(x: secondaryFrame.minX, y: secondaryFrame.minY)
          .transition(.opacity)
      }
    }
    .frame(width: context.size.width, height: context.size.height, alignment: .topLeading)
  }
}

#if os(iOS)
/// Zero-size UIKit host for a `UIHingeInteraction`, which SwiftUI has no
/// equivalent for. Same approach as ChoresBoard's `HingePosture`.
private struct HingeStatusReader: UIViewRepresentable {
  let onChange: @MainActor (HingeStatus) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange) }

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    if #available(iOS 27.1, *) {
      let coordinator = context.coordinator
      view.addInteraction(UIHingeInteraction { _, update in
        coordinator.report(HingeStatus(update.hinge?.status))
      })
    } else {
      context.coordinator.report(.unavailable)
    }
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    context.coordinator.onChange = onChange
  }

  @MainActor
  final class Coordinator {
    var onChange: @MainActor (HingeStatus) -> Void
    private var last: HingeStatus?

    init(onChange: @escaping @MainActor (HingeStatus) -> Void) { self.onChange = onChange }

    /// Forwards only real changes; hinge updates also fire for angle moves
    /// that leave the status unchanged.
    func report(_ status: HingeStatus) {
      guard status != last else { return }
      last = status
      // Deferred (a main-actor task runs after the current turn) so the first
      // report doesn't change SwiftUI state while the view graph is still
      // being built.
      Task { @MainActor [onChange] in onChange(status) }
    }
  }
}

@available(iOS 27.1, *)
extension HingeStatus {
  init(_ status: UIHinge.Status?) {
    switch status {
    case .closed?: self = .closed
    case .partiallyOpen?: self = .partiallyOpen
    case .fullyOpen?: self = .fullyOpen
    default: self = .unavailable
    }
  }
}
#endif
