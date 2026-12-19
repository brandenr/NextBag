import CoreGraphics
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import NextBag
@testable import NextBagKit

/// Store behavior checked against a real (in-memory) SwiftData store.
struct StoreTests {
  private func makeContainer() throws -> ModelContainer {
    let schema = NextBagStore.schema
    return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])

  @Test func addingPhotosSavesEachWithTheSet() throws {
    let container = try makeContainer()
    let context = container.mainContext
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad")
    context.insert(set)
    try context.save()

    let first = try #require(try set.addPhoto(jpeg))
    let second = try #require(try set.addPhoto(jpeg, caption: "Bag 1"))

    #expect(!context.hasChanges)
    #expect(set.photos?.count == 2)
    #expect(first.legoSet === set && second.legoSet === set)
    #expect(try context.fetchCount(FetchDescriptor<SetPhoto>()) == 2)
  }

  @Test func addingAPhotoToADeletedSetDoesNothing() throws {
    let container = try makeContainer()
    let context = container.mainContext
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad")
    context.insert(set)
    try context.save()
    // Marked deleted, as when the set goes while a photo loads.
    context.delete(set)

    #expect(try set.addPhoto(jpeg) == nil)
    #expect(try context.fetchCount(FetchDescriptor<SetPhoto>()) == 0)
  }

  @Test func seededDuplicatesMergeIntoTheCopyWithTheMostWork() throws {
    let container = try makeContainer()
    let context = container.mainContext
    let older = LegoSet(setNumber: "21129", name: "The Mushroom Island", theme: "Minecraft", buildProgress: 0.2)
    older.seedKey = "21129"
    older.notes = "Missing a red mushroom"
    older.dateAdded = Date(timeIntervalSince1970: 100)
    older.storageSpot = "Bin 4"
    var missing = MissingParts()
    missing.setCount(2, for: .init(partNumber: "3001", color: "Red"))
    older.missingParts = missing
    var figures = MissingMinifigures()
    figures.setCount(1, for: "fig-000123")
    older.missingMinifigures = figures
    let busier = LegoSet(setNumber: "21129", name: "The Mushroom Island", theme: "Minecraft", buildProgress: 0.6)
    busier.seedKey = "21129"
    busier.dateAdded = Date(timeIntervalSince1970: 200)
    let unrelated = LegoSet(setNumber: "21126", name: "The Wither", theme: "Minecraft")
    unrelated.seedKey = "21126"
    for set in [older, busier, unrelated] { context.insert(set) }
    try context.save()
    _ = try older.addPhoto(jpeg)

    SeedImporter.mergeSeededDuplicates(context)

    let remaining = try context.fetch(FetchDescriptor<LegoSet>())
    #expect(remaining.count == 2)
    let kept = try #require(remaining.first { $0.setNumber == "21129" })
    #expect(kept.buildProgress == 0.6)
    #expect(kept.photos?.count == 1)
    #expect(kept.notes.contains("Missing a red mushroom"))
    // Details typed only on the removed copy move over too.
    #expect(kept.storageSpot == "Bin 4")
    #expect(kept.missingParts.totalPieces == 2)
    #expect(kept.missingMinifigures.count(for: "fig-000123") == 1)
  }

  @Test func catalogFillOnlyFillsEmptyDetails() throws {
    let container = try makeContainer()
    let context = container.mainContext
    let set = LegoSet(setNumber: "75316", name: "My Starfighter", theme: "")
    context.insert(set)
    try context.save()
    #expect(set.catalogNeeds.contains(.details))
    #expect(set.catalogNeeds.contains(.instructions))

    let booklet = InstructionBooklet(title: "Book 1", pdfURL: URL(string: "https://example.com/1.pdf")!)
    let fill = CatalogFill(
      details: CatalogSet(setNumber: "75316-1", name: "Mandalorian Starfighter", theme: "Star Wars", year: 2021, pieceCount: 544, imageURL: nil),
      booklets: [booklet]
    )
    #expect(try set.applyCatalogFill(fill))

    #expect(set.name == "My Starfighter")
    #expect(set.theme == "Star Wars")
    #expect(set.pieceCount == 544)
    #expect(set.savedBooklets == [booklet])
    #expect(set.instructionsCheckedAt != nil)
    #expect(!set.catalogNeeds.contains(.details))
    #expect(!set.catalogNeeds.contains(.instructions))
    #expect(!context.hasChanges)
  }

  @Test func aFillReplacesTheNameAnImportGaveASetWithoutDetails() throws {
    let container = try makeContainer()
    let context = container.mainContext
    let set = LegoSet(setNumber: "21335", name: SetDetailsDraft.placeholderName(forSetNumber: "21335-1"), theme: "Ideas", pieceCount: 2065)
    context.insert(set)
    try context.save()
    #expect(set.name == "Set 21335")
    #expect(set.catalogNeeds.contains(.details))

    let details = CatalogSet(setNumber: "21335-1", name: "Motorized Lighthouse", theme: "Ideas", pieceCount: 2065)
    #expect(try set.applyCatalogFill(CatalogFill(details: details)))
    #expect(set.name == "Motorized Lighthouse")
    #expect(!set.catalogNeeds.contains(.details))
  }

  @Test func checkingForInstructionsWithNoneFoundIsRemembered() throws {
    let container = try makeContainer()
    let context = container.mainContext
    let set = LegoSet(setNumber: "6038", name: "Wolfpack Renegades", theme: "Castle", pieceCount: 75)
    context.insert(set)
    try context.save()

    #expect(try !set.applyCatalogFill(CatalogFill(booklets: [])))
    #expect(!set.catalogNeeds.contains(.instructions))
    #expect(set.savedBooklets.isEmpty)
  }
}

struct BookletListTests {
  @Test func roundTripsAndSkipsUnsafeLinks() throws {
    let booklets = [
      InstructionBooklet(title: "Book\t1", pdfURL: try #require(URL(string: "https://example.com/a.pdf"))),
      InstructionBooklet(title: "Book 2", pdfURL: try #require(URL(string: "https://example.com/b.pdf"))),
    ]
    let decoded = InstructionBooklet.decodeList(InstructionBooklet.encodeList(booklets))
    #expect(decoded.map(\.title) == ["Book 1", "Book 2"])
    #expect(InstructionBooklet.decodeList("Old\thttp://example.com/c.pdf\nbroken").isEmpty)
  }
}

/// Text and controls stay readable in light and dark mode (WCAG AA, 4.5:1).
struct ContrastTests {
  private static func luminance(_ rgb: UInt32) -> Double {
    func channel(_ shift: UInt32) -> Double {
      let value = Double((rgb >> shift) & 0xFF) / 255
      return value <= 0.039_28 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
  }

  static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
    let (lighter, darker) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
    return (lighter + 0.05) / (darker + 0.05)
  }

  @Test(arguments: BrickColor.allCases)
  func brickLabelsReadOnTheirFace(color: BrickColor) {
    #expect(Self.contrast(color.rgb, color.labelRGB) >= 4.5)
  }

  @Test func textReadsOnPagesAndPanelsInBothModes() {
    let text = [BrickPalette.Values.ink, BrickPalette.Values.inkSecondary, BrickPalette.Values.danger]
    let backgrounds = [BrickPalette.Values.baseplate, BrickPalette.Values.tile]
    for foreground in text {
      for background in backgrounds {
        #expect(Self.contrast(foreground.light, background.light) >= 4.5)
        #expect(Self.contrast(foreground.dark, background.dark) >= 4.5)
      }
    }
  }
}

/// Views render at the largest text sizes and in dark mode.
struct AppearanceRenderingTests {
  private func renderedHeight(_ view: some View, width: CGFloat = 320) -> Int? {
    let renderer = ImageRenderer(content: view.frame(width: width))
    renderer.scale = 1
    return renderer.cgImage?.height
  }

  @Test func progressBarMovesThePercentUnderTheBricksAtAccessibilitySizes() throws {
    let bar = BrickProgressBar(progress: 0.4, color: .blue)
    let regular = try #require(renderedHeight(bar.environment(\.dynamicTypeSize, .large)))
    let huge = try #require(renderedHeight(bar.environment(\.dynamicTypeSize, .accessibility5)))
    #expect(huge > regular)
  }

  @Test(arguments: [ColorScheme.light, .dark])
  func brickPiecesRenderInEachMode(scheme: ColorScheme) {
    let view = VStack {
      BrickTag(theme: "Star Wars")
      BrickTag("DC Comics Super Heroes", color: .yellow)
      BrickProgressBar(progress: 1, color: .green)
      BrickProgressBar(progress: 0, color: .charcoal, showsPercent: false)
    }
    .padding()
    .background(BrickPalette.baseplate)
    .environment(\.colorScheme, scheme)
    .environment(\.dynamicTypeSize, .accessibility3)
    #expect((renderedHeight(view) ?? 0) > 0)
  }
}
