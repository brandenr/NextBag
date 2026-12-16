import SpriteKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Settings for spilling bricks.
enum BrickSpillSettings {
  /// `@AppStorage` key for whether spills are on. On by default.
  static let enabledKey = "brickSpillEnabled"
  /// `@AppStorage` key for whether shaking the device spills a random
  /// handful. Off by default, so the motion sensor stays off.
  static let shakeKey = "brickSpillOnShake"
}

/// Which set to spill: enough to look up its parts, and its theme for when
/// there's no parts list to go by.
struct SpillSource: Hashable, Sendable {
  var setNumber: String
  var theme: String
}

extension SpillSource {
  init(_ set: LegoSet) {
    self.init(setNumber: set.setNumber, theme: set.theme)
  }
}

/// Spills a set's bricks over the window. Read it from the environment;
/// it's `nil` outside `.brickSpill()`.
struct SpillBricksAction {
  /// False while spills are off in Settings or Reduce Motion is on.
  var isAvailable: Bool
  var spill: @MainActor (SpillSource) -> Void

  @MainActor func callAsFunction(_ source: SpillSource) {
    if isAvailable { spill(source) }
  }
}

extension EnvironmentValues {
  @Entry var spillBricks: SpillBricksAction? = nil
}

/// "Spill Bricks" for a set's context menu (long-press, or right-click on
/// a Mac). Shows nothing while spills are off or outside `.brickSpill()`.
struct SpillBricksButton: View {
  let source: SpillSource
  @Environment(\.spillBricks) private var spillBricks

  var body: some View {
    if let spillBricks, spillBricks.isAvailable {
      Button("Spill Bricks", systemImage: "square.stack.3d.down.right") { spillBricks(source) }
    }
  }
}

/// The bricks each set spills, looked up once per set. A set's own parts
/// list is used when the catalog has one; otherwise its theme's colors.
@MainActor
final class SpillPaletteLibrary {
  /// How long a spill waits for a parts list before using the theme's
  /// colors. A slower lookup keeps going, so the next spill gets the set's
  /// own bricks.
  static let lookupTimeout: Duration = .seconds(2)

  private var palettes: [String: SpillPalette] = [:]
  /// Lookups still running, so repeat spills share one request.
  private var lookups: [String: Task<Void, Never>] = [:]

  func palette(for source: SpillSource, catalog: any SetCatalog) async -> SpillPalette {
    let fallback = SpillPalette.fallback(themeColor: .forTheme(source.theme))
    let number = source.setNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !number.isEmpty else { return fallback }
    let key = number.lowercased()
    if lookups[key] == nil, palettes[key] == nil {
      startLookup(of: number, key: key, catalog: catalog)
    }
    let deadline = ContinuousClock.now + Self.lookupTimeout
    while ContinuousClock.now < deadline, !Task.isCancelled {
      if let palette = palettes[key] { return palette }
      // Finished without a usable list: no key, an error, or no bricks.
      // Nothing is kept, so a key added later is used next time.
      if lookups[key] == nil { return fallback }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return palettes[key] ?? fallback
  }

  private func startLookup(of setNumber: String, key: String, catalog: any SetCatalog) {
    lookups[key] = Task { [weak self] in
      let parts = try? await catalog.parts(inSet: setNumber)
      let palette = parts.flatMap(SpillPalette.from(parts:))
      guard let self else { return }
      if let palette { self.palettes[key] = palette }
      self.lookups[key] = nil
    }
  }
}

extension View {
  /// Lets a set spill its bricks over the view, from Spill Bricks in its
  /// context menu (see `SpillBricksButton`). The bricks take the set's own
  /// colors and shapes. Tip the device and they slide and fall off that
  /// edge; lay it flat and they stay to be pushed and flicked. While bricks
  /// are out they take touches; they tidy away when they've all fallen
  /// off, after a while untouched, or with Clear Bricks.
  ///
  /// With Shake to Spill on in Settings, shaking the device spills a random
  /// handful in the app's bright colors.
  ///
  /// Apply once per window, at its root, inside the environment that
  /// carries the app's services, `ServiceSettings` and
  /// `BrickMotionMonitor`. Off with Reduce Motion, or when the user turns
  /// it off in Settings.
  func brickSpill() -> some View {
    modifier(BrickSpillModifier())
  }
}

private struct BrickSpillModifier: ViewModifier {
  @Environment(BrickMotionMonitor.self) private var motion: BrickMotionMonitor?
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(BrickSpillSettings.enabledKey) private var isEnabled = true
  @AppStorage(BrickSpillSettings.shakeKey) private var spillsOnShake = false
  /// The bricks on screen; `nil` when there are none.
  @State private var scene: BrickSpillScene?
  /// This window's registration with the shared motion monitor.
  @State private var windowID = UUID()
  @State private var library = SpillPaletteLibrary()
  /// A spill waiting on its set's parts list.
  @State private var pendingSpill: Task<Void, Never>?
  @State private var spills = 0

  private var canSpill: Bool { isEnabled && !reduceMotion }

  private var hasSensor: Bool { motion?.isAvailable == true }

  /// The sensor runs only while the app is in front, and only to listen
  /// for shakes when that's turned on, or for tilt while bricks are out.
  private var sensorNeeds: BrickMotionMonitor.Needs {
    guard scenePhase == .active, hasSensor else { return .none }
    return BrickMotionMonitor.Needs(shakes: canSpill && spillsOnShake, gravity: scene != nil)
  }

  func body(content: Content) -> some View {
    content
      .overlay {
        if let scene {
          BrickSpillOverlay(scene: scene, usesSensor: hasSensor) { scene.clear() }
            .transition(.opacity)
        }
      }
      .environment(\.spillBricks, SpillBricksAction(isAvailable: canSpill) { spill($0) })
      .onChange(of: sensorNeeds, initial: true) { _, needs in
        motion?.setNeeds(needs, for: windowID)
      }
      .onChange(of: motion?.shakes) {
        if sensorNeeds.shakes { pour(.playful) }
      }
      .onChange(of: serviceSettings?.rebrickableKey) {
        // Palettes looked up with another key, or none, are dropped.
        library = SpillPaletteLibrary()
      }
      .onChange(of: canSpill) { _, canSpill in
        guard !canSpill else { return }
        pendingSpill?.cancel()
        scene?.clear()
      }
      .onAppear { motion?.setNeeds(sensorNeeds, for: windowID) }
      .onDisappear {
        pendingSpill?.cancel()
        motion?.setNeeds(.none, for: windowID)
      }
      .sensoryFeedback(.impact(weight: .heavy), trigger: spills)
  }

  private func spill(_ source: SpillSource) {
    guard canSpill else { return }
    let catalog = services.catalog
    pendingSpill?.cancel()
    pendingSpill = Task { @MainActor in
      let palette = await library.palette(for: source, catalog: catalog)
      // Cancelled when spills were turned off while the parts loaded.
      guard !Task.isCancelled else { return }
      pour(palette)
    }
  }

  private func pour(_ palette: SpillPalette) {
    guard canSpill else { return }
    let spillScene = self.scene ?? makeScene()
    if self.scene == nil {
      withAnimation(BrickMotion.fade) { self.scene = spillScene }
    }
    spillScene.spill(palette)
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
