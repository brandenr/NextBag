import Testing
@testable import NextBag

struct BoxNumberReaderTests {
  @Test(arguments: [
    ("75192", "75192"),
    ("Set 10294-1 Titanic", "10294-1"),
    ("10497-12", "10497-12"),
    // A three-digit variant isn't one: the number stands alone.
    ("10497-123", "10497"),
    ("1234567", "1234567"),
    ("abc31120def", "31120"),
    ("12-3456", "3456"),
    ("1948", "1948"),
    // Ages, piece counts and years are skipped for the real number.
    ("18+ 75192", "75192"),
    ("9+ 1234pcs 60337", "60337"),
    ("2024 42115", "42115"),
  ])
  func findsTheSetNumber(text: String, expected: String) {
    #expect(BoxNumberReader.setNumber(in: text) == expected)
  }

  @Test(arguments: [
    "",
    "© 2023 LEGO",
    "12345678",
    "+12345",
    "123456+",
    "1234 pieces",
    "75192\u{00A0}pcs",
    "4321 PZ",
    "123",
  ])
  func findsNothing(text: String) {
    #expect(BoxNumberReader.setNumber(in: text) == nil)
  }

  @Test func readsLinesInOrder() {
    #expect(BoxNumberReader.setNumber(inLines: ["Ages 9+", "LEGO", "21318", "10497"]) == "21318")
    #expect(BoxNumberReader.setNumber(inLines: ["Ages 9+", "2024"]) == nil)
  }
}
