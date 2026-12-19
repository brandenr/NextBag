import Foundation
import SwiftData
import Testing
@testable import NextBag
@testable import NextBagKit

/// The typed copies of a set's text lists (schema version 5, issue 38).
struct TypedListsTests {
  private let booklet = InstructionBooklet(title: "Book 1", pdfURL: URL(string: "https://example.com/1.pdf")!)

  @Test func missingPartsRoundTripThroughEntries() {
    var missing = MissingParts()
    missing.setCount(2, for: MissingParts.Key(partNumber: "3001", color: "Red"))
    missing.setCount(1, for: MissingParts.Key(partNumber: "3001", color: nil))
    #expect(missing.entries == [
      MissingPartCount(partNumber: "3001", color: "", count: 1),
      MissingPartCount(partNumber: "3001", color: "Red", count: 2),
    ])
    #expect(MissingParts(entries: missing.entries) == missing)
  }

  @Test func entriesSkipWhatTheTextWouldSkip() {
    let parts = MissingParts(entries: [
      MissingPartCount(partNumber: "", color: "Red", count: 1),
      MissingPartCount(partNumber: "3001", color: "Red", count: 0),
      MissingPartCount(partNumber: " 3002 ", color: "Blue", count: 1),
    ])
    #expect(parts.encoded == "3002\tBlue\t1")
  }

  @Test func theAccessorsWriteBothCopies() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars")
    var parts = MissingParts()
    parts.setCount(3, for: MissingParts.Key(partNumber: "3001", color: "Red"))
    set.missingParts = parts
    var figures = MissingMinifigures()
    figures.setCount(1, for: "fig-000123")
    set.missingMinifigures = figures
    set.savedBooklets = [booklet]

    #expect(set.missingPartList == [MissingPartCount(partNumber: "3001", color: "Red", count: 3)])
    #expect(set.missingMinifigureList == [MissingPartCount(partNumber: "fig-000123", color: "", count: 1)])
    #expect(set.instructionBooklets == [booklet])
    #expect(set.instructionsRaw == "Book 1\thttps://example.com/1.pdf")

    set.clearSavedInstructions()
    #expect(set.instructionBooklets == [])
  }

  /// Text an older build wrote, or one put back by a failed save, reaches
  /// the typed copy on the next sync.
  @Test func syncCopiesTextWrittenDirectly() {
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars")
    set.missingPartsRaw = "3001\tRed\t2"
    set.instructionsRaw = "Book 1\thttps://example.com/1.pdf"
    #expect(set.missingPartList == nil)

    set.syncTypedLists()
    #expect(set.missingPartList == [MissingPartCount(partNumber: "3001", color: "Red", count: 2)])
    #expect(set.missingMinifigureList == [])
    #expect(set.instructionBooklets == [booklet])
  }

  @Test func syncingAStoreFillsEverySetAndSaves() throws {
    let schema = NextBagStore.schema
    let container = try ModelContainer(
      for: schema,
      configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
    let context = container.mainContext
    let set = LegoSet(setNumber: "70708", name: "Hive Crawler", theme: "Galaxy Squad")
    context.insert(set)
    set.missingMinifiguresRaw = "fig-1\t\t2"
    try context.save()

    LegoSet.syncTypedLists(in: context)
    #expect(!context.hasChanges)
    #expect(set.missingMinifigureList == [MissingPartCount(partNumber: "fig-1", color: "", count: 2)])
    #expect(set.missingPartList == [])
  }

  @Test func savedSetStateRestoresTheTypedCopyToo() throws {
    let schema = NextBagStore.schema
    let container = try ModelContainer(
      for: schema,
      configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
    let set = LegoSet(setNumber: "75316", name: "Mandalorian Starfighter", theme: "Star Wars")
    container.mainContext.insert(set)
    set.savedBooklets = [booklet]
    let saved = SavedSetState(set)
    set.clearSavedInstructions()

    saved.restore()
    #expect(set.instructionBooklets == [booklet])
  }
}
