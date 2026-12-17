import NextBagKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// The toy-box look is drawn from scratch: original colors and shapes, no
// brick maker's logo, figures or artwork, so the app can ship as is.

/// A brick color. Faces stay the same in light and dark mode, the way real
/// plastic does; only the page around them changes.
enum BrickColor: String, CaseIterable, Identifiable, Sendable {
  case red, yellow, blue, green, orange, purple, white, charcoal

  var id: Self { self }

  /// The brick's face.
  var fill: Color { Color(rgb: values.fill) }

  /// The darker side shown under the face and around each stud.
  var shade: Color { Color(rgb: values.shade) }

  /// Text and icons placed on the face. Picked per color for contrast:
  /// dark on yellow, orange and white, white on the rest.
  var label: Color { Color(rgb: values.label) }

  /// The face as 0xRRGGBB, for drawing outside SwiftUI.
  var rgb: UInt32 { values.fill }
  /// The label color as 0xRRGGBB, for contrast checks.
  var labelRGB: UInt32 { values.label }

  private var values: (fill: UInt32, shade: UInt32, label: UInt32) {
    switch self {
    case .red:      (0xE3242B, 0xA3161C, 0xFFFFFF)
    case .yellow:   (0xFFC814, 0xC79500, 0x2A2100)
    case .blue:     (0x1E6FD9, 0x124C9C, 0xFFFFFF)
    case .green:    (0x137A35, 0x0C5726, 0xFFFFFF)
    case .orange:   (0xFF7F1F, 0xC2560A, 0x2A1400)
    case .purple:   (0x7B4FD6, 0x5634A0, 0xFFFFFF)
    case .white:    (0xF4F1EA, 0xC9C3B6, 0x23262B)
    // Light enough to stand out from dark mode's tiles (0x23262D), while
    // white text on it still passes WCAG AA.
    case .charcoal: (0x59616D, 0x3B4049, 0xFFFFFF)
    }
  }

  /// Bright colors used for stacks and progress, in the order they cycle.
  static let playful: [BrickColor] = [.red, .yellow, .blue, .green, .orange, .purple]

  /// A stable color for a theme name, so "Star Wars" gets the same brick on
  /// every launch and device. `String.hashValue` is seeded per process, so
  /// this uses its own FNV-1a hash instead. Names go through
  /// `SetOrganizer.displayTheme` first, so a row and its section header match.
  static func forTheme(_ theme: String) -> BrickColor {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in SetOrganizer.displayTheme(theme).lowercased().utf8 {
      hash ^= UInt64(byte)
      hash &*= 0x0000_0100_0000_01B3
    }
    return playful[Int(hash % UInt64(playful.count))]
  }
}

/// A color's light-mode and dark-mode values as 0xRRGGBB.
struct AppearancePair: Equatable, Sendable {
  let light: UInt32
  let dark: UInt32
}

/// Page, panel and text colors that follow light and dark mode.
enum BrickPalette {
  /// The raw values, so tests can check contrast in both modes.
  enum Values {
    static let baseplate = AppearancePair(light: 0xF6F3EC, dark: 0x15171C)
    static let tile = AppearancePair(light: 0xFFFFFF, dark: 0x23262D)
    static let socket = AppearancePair(light: 0xE4DFD3, dark: 0x2E323A)
    static let ink = AppearancePair(light: 0x1C1F24, dark: 0xF5F3EE)
    static let inkSecondary = AppearancePair(light: 0x5A606B, dark: 0xA9AFBA)
    static let danger = AppearancePair(light: 0xB3141B, dark: 0xFF7A7F)
  }

  /// The page behind everything, like a baseplate.
  static let baseplate = Color(Values.baseplate)
  /// Panels printed onto brick cards.
  static let tile = Color(Values.tile)
  /// Empty sockets in progress bars and stacks.
  static let socket = Color(Values.socket)
  static let ink = Color(Values.ink)
  static let inkSecondary = Color(Values.inkSecondary)
  /// Error text, readable on the page and on panels in both modes.
  static let danger = Color(Values.danger)
}

extension Color {
  /// A color from a 0xRRGGBB literal.
  init(rgb: UInt32) {
    self.init(
      red: Double((rgb >> 16) & 0xFF) / 255,
      green: Double((rgb >> 8) & 0xFF) / 255,
      blue: Double(rgb & 0xFF) / 255
    )
  }

  /// A color that switches with the system appearance.
  init(_ pair: AppearancePair) {
    self.init(light: pair.light, dark: pair.dark)
  }

  /// A color that switches with the system appearance.
  init(light: UInt32, dark: UInt32) {
    #if canImport(UIKit)
    self.init(uiColor: UIColor { traits in
      UIColor(Color(rgb: traits.userInterfaceStyle == .dark ? dark : light))
    })
    #elseif canImport(AppKit)
    self.init(nsColor: NSColor(name: nil) { appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      return NSColor(Color(rgb: isDark ? dark : light))
    })
    #endif
  }
}
