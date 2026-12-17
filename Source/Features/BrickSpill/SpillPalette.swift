import CoreGraphics
import Foundation
import NextBagKit

// Which bricks a spill pours: shapes and colors taken from one set's parts
// list, so spilling a set looks like tipping out its bags. Pure, so it can
// be tested without SpriteKit or the network.

/// A brick shape that can spill, seen from the side.
struct SpillShape: Hashable, Sendable {
  enum Profile: String, Hashable, Sendable {
    /// Full height, studs on top.
    case brick
    /// A third of a brick's height, studs on top.
    case plate
    /// Plate height with a smooth top.
    case tile
  }

  var profile: Profile
  /// Studs along the side that shows: the part's longer side.
  var studs: Int

  /// Stud counts that are drawn; others round to the nearest.
  static let drawnStudCounts = [1, 2, 3, 4, 6]

  init(profile: Profile, studs: Int) {
    self.profile = profile
    self.studs = Self.drawnStudCounts.min { abs($0 - studs) < abs($1 - studs) } ?? 2
  }

  /// Drawn size in points, studs included.
  var size: CGSize {
    let width = CGFloat(studs) * 20 + 4
    return switch profile {
    case .brick: CGSize(width: width, height: 30)
    case .plate: CGSize(width: width, height: 20)
    case .tile: CGSize(width: width, height: 14)
    }
  }

  /// Whether studs are drawn on top.
  var hasStuds: Bool { profile != .tile }

  var cornerRadius: CGFloat { studs == 1 ? 4 : 5 }

  /// The shape that collides: the body without its studs, which poke out
  /// above it the way they rest on a real brick's underside.
  var bodySize: CGSize {
    hasStuds ? CGSize(width: size.width, height: size.height - BrickMetrics.studHeight) : size
  }

  var bodyCenter: CGPoint {
    hasStuds ? CGPoint(x: 0, y: -BrickMetrics.studHeight / 2) : .zero
  }

  /// Part families drawn as full-height bricks.
  private static let brickFamilies = ["brick", "slope", "wedge"]

  /// A shape from a part's name, like "Brick 1 x 4", "Plate 2 x 2" or
  /// "Tile 1 x 2 Grille". `nil` for other families (wheels, tyres, pins,
  /// figures) and for parts without a size in their name, which don't read
  /// as bricks when spilled.
  static func parse(partName name: String) -> SpillShape? {
    let lowered = name.lowercased()
    let profile: Profile
    if lowered.hasPrefix("tile") {
      profile = .tile
    } else if lowered.hasPrefix("plate") {
      profile = .plate
    } else if brickFamilies.contains(where: { lowered.hasPrefix($0) }) {
      profile = .brick
    } else {
      return nil
    }
    guard let studs = longerSide(in: lowered) else { return nil }
    return SpillShape(profile: profile, studs: studs)
  }

  /// The larger of the first "N x M" dimensions in a part's name.
  private static func longerSide(in name: String) -> Int? {
    let words = name.split(whereSeparator: { $0 == " " })
    for index in words.indices.dropFirst().dropLast() where words[index] == "x" {
      if let first = Int(words[index - 1]), let second = Int(words[index + 1]), first > 0, second > 0 {
        return max(first, second)
      }
    }
    return nil
  }
}

/// How a spilled brick is colored.
struct SpillColor: Hashable, Sendable {
  /// 0xRRGGBB.
  var rgb: UInt32
  var isTranslucent = false

  /// Reads a hex color like "C91A09" or "#c91a09".
  init?(hex: String, isTranslucent: Bool = false) {
    var digits = hex.trimmingCharacters(in: .whitespaces)
    if digits.hasPrefix("#") { digits.removeFirst() }
    guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
    rgb = value
    self.isTranslucent = isTranslucent
  }

  init(rgb: UInt32, isTranslucent: Bool = false) {
    self.rgb = rgb
    self.isTranslucent = isTranslucent
  }

  /// The darker side under the face: each channel at 72%.
  var shadeRGB: UInt32 {
    let channels = [(rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF].map { UInt32((Double($0) * 0.72).rounded()) }
    return channels[0] << 16 | channels[1] << 8 | channels[2]
  }
}

/// One kind of brick in a spill, and how often it turns up.
struct SpillPiece: Hashable, Sendable {
  var shape: SpillShape
  var color: SpillColor
  var weight: Int

  /// Most common first; every field breaks ties, so the same parts list
  /// always keeps the same pieces.
  fileprivate var sortKey: (Int, UInt32, Int, String, Int) {
    (weight, color.rgb, shape.studs, shape.profile.rawValue, color.isTranslucent ? 1 : 0)
  }
}

/// The bricks a spill draws from.
struct SpillPalette: Equatable, Sendable {
  var pieces: [SpillPiece]

  /// Most distinct pieces kept, so a big set doesn't draw hundreds of textures.
  static let maximumPieces = 40

  /// The set's own bricks, plates and tiles in their colors, weighted by how
  /// many it has. Stickers, figures and parts without a size are left out.
  /// `nil` when nothing in the list can be drawn.
  static func from(parts: [CatalogPart]) -> SpillPalette? {
    var weights: [SpillPiece: Int] = [:]
    for part in parts where part.kind == .brick || part.kind == .printed {
      guard let shape = SpillShape.parse(partName: part.name),
            let hex = part.colorHex,
            let color = SpillColor(hex: hex, isTranslucent: part.isTransparent)
      else { continue }
      weights[SpillPiece(shape: shape, color: color, weight: 0), default: 0] += max(1, part.quantity)
    }
    let pieces = weights
      .map { SpillPiece(shape: $0.key.shape, color: $0.key.color, weight: $0.value) }
      .sorted { $0.sortKey > $1.sortKey }
      .prefix(maximumPieces)
    return pieces.isEmpty ? nil : SpillPalette(pieces: Array(pieces))
  }

  /// For a set without a parts list: its theme's color, with white and dark
  /// bricks mixed in, in everyday shapes.
  static func fallback(themeColor: BrickColor) -> SpillPalette {
    let colors: [(SpillColor, Int)] = [
      (SpillColor(rgb: themeColor.rgb), 4),
      (SpillColor(rgb: BrickColor.white.rgb), 1),
      (SpillColor(rgb: BrickColor.charcoal.rgb), 1),
    ]
    let shapes: [SpillShape] = [
      SpillShape(profile: .brick, studs: 2),
      SpillShape(profile: .brick, studs: 4),
      SpillShape(profile: .brick, studs: 1),
      SpillShape(profile: .plate, studs: 2),
      SpillShape(profile: .plate, studs: 4),
      SpillShape(profile: .tile, studs: 2),
    ]
    return SpillPalette(pieces: colors.flatMap { color, weight in
      shapes.map { SpillPiece(shape: $0, color: color, weight: weight) }
    })
  }

  /// A random handful in the app's bright colors, for a shake.
  static let playful = SpillPalette(pieces: BrickColor.playful.flatMap { color in
    [
      SpillShape(profile: .brick, studs: 1),
      SpillShape(profile: .brick, studs: 2),
      SpillShape(profile: .brick, studs: 3),
      SpillShape(profile: .brick, studs: 4),
      SpillShape(profile: .plate, studs: 2),
      SpillShape(profile: .plate, studs: 4),
      SpillShape(profile: .tile, studs: 2),
    ].map { SpillPiece(shape: $0, color: SpillColor(rgb: color.rgb), weight: 1) }
  })

  /// A piece chosen at random, more common ones more often. `roll` is in 0..<1.
  func piece(at roll: Double) -> SpillPiece? {
    let total = pieces.reduce(0) { $0 + max(0, $1.weight) }
    guard total > 0 else { return pieces.first }
    var remaining = Int((min(max(roll, 0), 0.999_999) * Double(total)).rounded(.down))
    for piece in pieces where piece.weight > 0 {
      if remaining < piece.weight { return piece }
      remaining -= piece.weight
    }
    return pieces.last
  }
}
