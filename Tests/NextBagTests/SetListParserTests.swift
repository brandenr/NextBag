import Foundation
import Testing
@testable import NextBag

struct SetListParserTests {
  @Test func aFileAddedToPastedTextIsReadOnItsOwn() {
    let csv = "year;set_num;name;num_parts\n2021;75316-1;Mandalorian Starfighter;544"
    let combined = SetListParser.combined("10497", with: csv)
    let sets = SetListParser.parse(combined)
    #expect(sets.map(\.setNumber) == ["10497-1", "75316-1"])
    #expect(sets.last?.name == "Mandalorian Starfighter")
    // Into an empty list, the file goes in as it is.
    #expect(SetListParser.combined("", with: csv) == csv)
  }

  @Test func readsOneNumberPerLineWithVariants() {
    let sets = SetListParser.parse("75316\n10230-1\n  6038-2  \n")
    #expect(sets.map(\.setNumber) == ["75316-1", "10230-1", "6038-2"])
    #expect(sets.allSatisfy { $0.name == nil })
  }

  @Test func readsSeveralNumbersOnALineOfOnlyNumbers() {
    let sets = SetListParser.parse("75316, 10230 42115;21318\n75316,10497")
    #expect(sets.map(\.setNumber) == ["75316-1", "10230-1", "42115-1", "21318-1", "10497-1"])
  }

  @Test func takesNamesFromBesideTheNumber() {
    let text = """
    75316 Mandalorian Starfighter
    • 10497 - Galaxy Explorer
    Lighthouse Point (21335)
    42115: Lamborghini Sián FKP 37 (2020), 3696 pieces
    """
    let sets = SetListParser.parse(text)
    #expect(sets == [
      ParsedSet(setNumber: "75316-1", name: "Mandalorian Starfighter"),
      ParsedSet(setNumber: "10497-1", name: "Galaxy Explorer"),
      ParsedSet(setNumber: "21335-1", name: "Lighthouse Point"),
      // Only the first number on a line with words counts, so the year and
      // the piece count aren't read as sets.
      ParsedSet(setNumber: "42115-1", name: "Lamborghini Sián FKP 37 (2020), 3696 pieces"),
    ])
  }

  @Test func skipsLinesThatAreOnlyWebLinks() {
    let text = "• Grandma's castle\n  https://www.lego.com/en-us/search?q=Castle%202024\n• 75316 Mandalorian Starfighter"
    #expect(SetListParser.parse(text).map(\.setNumber) == ["75316-1"])
  }

  @Test func dropsRepeatsButKeepsALaterName() {
    let sets = SetListParser.parse("75316\n10230\n75316-1 Mandalorian Starfighter\n75316 Other name")
    #expect(sets == [
      ParsedSet(setNumber: "75316-1", name: "Mandalorian Starfighter"),
      ParsedSet(setNumber: "10230-1", name: nil),
    ])
  }

  @Test func ignoresNumbersTooShortTooLongOrInsideWords() {
    let sets = SetListParser.parse("12 99\n12345678\nBI3004 abc75316\n2x 75316")
    #expect(sets.map(\.setNumber) == ["75316-1"])
  }

  @Test func readsARebrickableExport() {
    let csv = """
    Set Number,Quantity,Includes Spares,Inventory ver
    75316-1,1,True,1
    10230-1,2,True,1
    75316-1,1,True,1
    """
    let sets = SetListParser.parse(csv)
    #expect(sets.map(\.setNumber) == ["75316-1", "10230-1"])
  }

  @Test func readsTheSetColumnAndNameColumnOfACSV() {
    let csv = """
    \u{FEFF}year;set_num;name;num_parts
    2021;75316-1;"Mandalorian Starfighter";544
    2005;10179;"Millennium Falcon; UCS";5195
    2020;;"No number";10
    """
    let sets = SetListParser.parse(csv)
    #expect(sets == [
      ParsedSet(setNumber: "75316-1", name: "Mandalorian Starfighter"),
      ParsedSet(setNumber: "10179-1", name: "Millennium Falcon; UCS"),
    ])
  }

  @Test func splitsQuotedCSVCells() {
    #expect(SetListParser.splitCSVLine(#"a,"b, c","say ""hi""",,"#, delimiter: ",") == ["a", "b, c", #"say "hi""#, "", ""])
  }

  @Test func emptyTextHasNoSets() {
    #expect(SetListParser.parse("").isEmpty)
    #expect(SetListParser.parse("\n  \nNo numbers here").isEmpty)
  }

  @Test func normalizesOneNumber() {
    #expect(SetListParser.normalizedSetNumber("75316") == "75316-1")
    #expect(SetListParser.normalizedSetNumber("#6038-2") == "6038-2")
    #expect(SetListParser.normalizedSetNumber("hello") == nil)
  }
}
