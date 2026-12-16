import SpriteKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Settings for the shake-to-spill bricks.
enum BrickSpillSettings {
  /// `@AppStorage` key for whether spills are on. On by default.
  static let enabledKey = "brickSpillEnabled"
}

/// What the Spill Bricks command calls in the focused window.
struct BrickSpillAction {
  /// False while spills are off in Settings or Reduce Motion is on.
  var isAvailable: Bool
  var spill: @MainActor () -> Void

  @MainActor func perform() {
    if isAvailable { spill() }
  }
}

extension FocusedValues {
  @Entry var brickSpill: BrickSpillAction?
}

/// View > Spill Bricks (Shift-Command-B): the way to spill on a Mac, and
/// on an iPad with a keyboard.
struct BrickSpillCommands: Commands {
  @FocusedValue(\.brickSpill) private var spill

  var body: some Commands {
    CommandGroup(after: .toolbar) {
      Button("Spill Bricks") { spill?.perform() }
        .keyboardShortcut("b", modifiers: [.command, .shift])
        .disabled(spill?.isAvailable != true)
    }
  }
}

extension View {
  /// Pours bricks over the view when the device is shaken, or when Spill
  /// Bricks is chosen. Tip the device and they slide and fall off that
  /// edge; lay it flat and they stay to be pushed and flicked. While bricks
  /// are out they take touches; they tidy away when they've all fallen
  /// off, after a while untouched, or with Clear Bricks.
  ///
  /// Apply once per window, at its root, inside the environment that
  /// carries the app's `BrickMotionMonitor`. Off with Reduce Motion, or
  /// when the user turns it off in Settings.
  func brickSpill() -> some View {
    modifier(BrickSpillModifier())
  }
}

private struct BrickSpillModifier: ViewModifier {
  @Environment(BrickMotionMonitor.self) private var motion: BrickMotionMonitor?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(BrickSpillSettings.enabledKey) private var isEnabled = true
  /// The bricks on screen; `nil` when there are none.
  @State private var scene: BrickSpillScene?
  /// This window's registration with the shared motion monitor.
  @State private var windowID = UUID()
  @State private var spills = 0

  private var canSpill: Bool { isEnabled && !reduceMotion }

  private var hasSensor: Bool { motion?.isAvailable == true }

  private var sensorNeeds: BrickMotionMonitor.Needs {
    guard scenePhase == .active, hasSensor else { return .none }
    return BrickMotionMonitor.Needs(shakes: canSpill, gravity: scene != nil)
  }

  func body(content: Content) -> some View {
    content
      .overlay {
        if let scene {
          BrickSpillOverlay(scene: scene, usesSensor: hasSensor) { scene.clear() }
            .transition(.opacity)
        }
      }
      .focusedSceneValue(\.brickSpill, BrickSpillAction(isAvailable: canSpill) { spill() })
      .onChange(of: sensorNeeds, initial: true) { _, needs in
        motion?.setNeeds(needs, for: windowID)
      }
      .onChange(of: motion?.shakes) {
        if sensorNeeds.shakes { spill() }
      }
      .onChange(of: canSpill) { _, canSpill in
        if !canSpill { scene?.clear() }
      }
      .onAppear { motion?.setNeeds(sensorNeeds, for: windowID) }
      .onDisappear { motion?.setNeeds(.none, for: windowID) }
      .sensoryFeedback(.impact(weight: .heavy), trigger: spills)
  }

  private func spill() {
    guard canSpill else { return }
    let spillScene = self.scene ?? makeScene()
    if self.scene == nil {
      withAnimation(BrickMotion.fade) { self.scene = spillScene }
    }
    spillScene.spill()
    spills += 1
  }

  private func makeScene() -> BrickSpillScene {
    let scene = BrickSpillScene(size: CGSize(width: 1, height: 1))
    scene.motion = motion
    scene.onEmpty = { [weak scene] in
      // Removes the overlay, so the app takes touches again.
      if self.scene === scene {
        withAnimation(BrickMotion.fade) { self.scene = nil }
      }
    }
    return scene
  }
}

/// The spill scene over the whole window, with a button to clear it.
private struct BrickSpillOverlay: View {
  let scene: BrickSpillScene
  let usesSensor: Bool
  let clear: @MainActor () -> Void

  var body: some View {
    DuoPostureReader { context in
      BrickSpillCanvas(scene: scene, gravityMode: gravityMode(for: context.posture))
    }
    .ignoresSafeArea()
    .accessibilityHidden(true)
    .overlay(alignment: .bottom) {
      Button("Clear Bricks", systemImage: "xmark") { clear() }
        .buttonStyle(.brick(.charcoal))
        .keyboardShortcut(.cancelAction)
        .accessibilityAction(.escape) { clear() }
        .padding()
    }
  }

  private func gravityMode(for posture: DuoPosture) -> BrickSpillScene.GravityMode {
    // Standing in tabletop posture, the lower half lies flat whatever the
    // sensor says, so bricks fall down the upright half and stop there.
    if case .tabletop(let hinge) = posture { return .tabletop(hingeMidY: hinge.midY) }
    return usesSensor ? .sensor : .resting
  }
}

#if os(iOS)
private struct BrickSpillCanvas: UIViewRepresentable {
  let scene: BrickSpillScene
  let gravityMode: BrickSpillScene.GravityMode

  func makeUIView(context: Context) -> SKView {
    let view = SKView()
    view.allowsTransparency = true
    view.isOpaque = false
    view.backgroundColor = .clear
    view.isMultipleTouchEnabled = true
    view.ignoresSiblingOrder = true
    scene.gravityMode = gravityMode
    view.presentScene(scene)
    return view
  }

  func updateUIView(_ view: SKView, context: Context) {
    scene.gravityMode = gravityMode
    if view.scene !== scene { view.presentScene(scene) }
  }
}
#elseif os(macOS)
private struct BrickSpillCanvas: NSViewRepresentable {
  let scene: BrickSpillScene
  let gravityMode: BrickSpillScene.GravityMode

  func makeNSView(context: Context) -> SKView {
    let view = SKView()
    view.allowsTransparency = true
    view.ignoresSiblingOrder = true
    scene.gravityMode = gravityMode
    view.presentScene(scene)
    return view
  }

  func updateNSView(_ view: SKView, context: Context) {
    scene.gravityMode = gravityMode
    if view.scene !== scene { view.presentScene(scene) }
  }
}
#endif
