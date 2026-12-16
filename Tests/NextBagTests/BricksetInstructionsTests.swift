import Foundation
import Testing
@testable import NextBag

struct BricksetInstructionsTests {
  private let path = "/api/v3.asmx/getInstructions2"

  private func key(_ setNumber: String, apiKey: String = "k") -> String {
    "\(path)?apiKey=\(apiKey)&setNumber=\(setNumber)"
  }

  @Test func asksForTheBoxNumberWithItsVariant() async throws {
    let http = FakeHTTPClient([key("75316-1", apiKey: "secret"): [.init(status: 200, body: #"{"status":"success","matches":0,"instructions":[]}"#)]])
    _ = try await BricksetInstructions(apiKey: "secret", http: http).booklets(forSet: " 75316 ")

    let request = try #require(http.requests.first)
    let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
    #expect(components.scheme == "https")
    #expect(components.host == "brickset.com")
    #expect(components.path == path)
    #expect(components.queryItems?.first { $0.name == "apiKey" }?.value == "secret")
    #expect(components.queryItems?.first { $0.name == "setNumber" }?.value == "75316-1")
  }

  @Test(arguments: [("75316", "75316-1"), ("6038-2", "6038-2"), (" 10230-1 ", "10230-1"), ("abc-x", "abc-x-1")])
  func setNumbersGetAVariant(raw: String, expected: String) {
    #expect(BricksetInstructions.bricksetSetNumber(raw) == expected)
  }

  @Test func blankOrOddNumbersAreNotFound() async {
    let instructions = BricksetInstructions(apiKey: "k", http: FakeHTTPClient([:]))
    #expect(BricksetInstructions.bricksetSetNumber("  ") == nil)
    await #expect(throws: ServiceError.notFound) { try await instructions.booklets(forSet: "") }
    await #expect(throws: ServiceError.notFound) { try await instructions.booklets(forSet: "a/b") }
  }

  @Test func readsBookletsInOrder() async throws {
    let body = """
    {"status":"success","matches":3,"instructions":[
      {"URL":"https://www.lego.com/biassets/bi/6186436.pdf","description":"BI 3004/64+4 - 75316 V39 1/2"},
      {"URL":"http://www.lego.com/biassets/bi/6186437.pdf","description":""},
      {"URL":"https://www.lego.com/biassets/bi/6186436.pdf","description":"Repeat"},
      {"URL":"not a link","description":"Broken"}
    ]}
    """
    let http = FakeHTTPClient([key("75316-1"): [.init(status: 200, body: body)]])
    let booklets = try await BricksetInstructions(apiKey: "k", http: http).booklets(forSet: "75316")

    #expect(booklets.count == 2)
    #expect(booklets.first?.title == "BI 3004/64+4 - 75316 V39 1/2")
    #expect(booklets.first?.pdfURL.absoluteString == "https://www.lego.com/biassets/bi/6186436.pdf")
    // A missing description gets a numbered title, and http moves to https.
    #expect(booklets.last?.title == "Booklet 2")
    #expect(booklets.last?.pdfURL.absoluteString == "https://www.lego.com/biassets/bi/6186437.pdf")
  }

  @Test func noBookletsIsAnEmptyList() async throws {
    let http = FakeHTTPClient([key("10230-1"): [.init(status: 200, body: #"{"status":"success","matches":0,"instructions":[]}"#)]])
    let booklets = try await BricksetInstructions(apiKey: "k", http: http).booklets(forSet: "10230")
    #expect(booklets.isEmpty)
  }

  @Test func aRejectedKeyReadsAsMissing() async {
    let http = FakeHTTPClient([key("75316-1", apiKey: "bad"): [.init(status: 200, body: #"{"status":"error","message":"Invalid API key"}"#)]])
    await #expect(throws: ServiceError.notConfigured(feature: "Brickset key")) {
      try await BricksetInstructions(apiKey: "bad", http: http).booklets(forSet: "75316")
    }
  }

  @Test func otherErrorsMapToServiceErrors() async {
    #expect(BricksetInstructions.error(forMessage: "API limit exceeded") == .badResponse(statusCode: 429))
    #expect(BricksetInstructions.error(forMessage: "Something odd") == .unreadableResponse)
    #expect(BricksetInstructions.error(forMessage: nil) == .unreadableResponse)

    let garbled = FakeHTTPClient([key("75316-1"): [.init(status: 200, body: "<html>")]])
    await #expect(throws: ServiceError.unreadableResponse) {
      try await BricksetInstructions(apiKey: "k", http: garbled).booklets(forSet: "75316")
    }
    let serverError = FakeHTTPClient([key("75316-1"): [.init(status: 500, body: "{}")]])
    await #expect(throws: ServiceError.badResponse(statusCode: 500)) {
      try await BricksetInstructions(apiKey: "k", http: serverError).booklets(forSet: "75316")
    }
  }

  @Test func liveServicesUseBricksetOnlyWithAKey() async {
    await #expect(throws: ServiceError.notConfigured(feature: "Instructions")) {
      try await AppServices.live(rebrickableKey: "", bricksetKey: "  ").instructions.booklets(forSet: "75316")
    }
    #expect(AppServices.live(rebrickableKey: "", bricksetKey: "abc").instructions is BricksetInstructions)
  }
}

private struct FixedInstructions: InstructionsProvider {
  var result: Result<[InstructionBooklet], ServiceError>

  func booklets(forSet setNumber: String) async throws -> [InstructionBooklet] {
    try result.get()
  }
}

@MainActor
struct InstructionsLookupTests {
  private let booklet = InstructionBooklet(title: "Book 1", pdfURL: URL(string: "https://example.com/1.pdf")!)

  @Test func loadedBookletsBelongToTheirSetNumber() async {
    let lookup = InstructionsLookup()
    await lookup.load(setNumber: "75316", from: FixedInstructions(result: .success([booklet])))
    #expect(lookup.currentPhase(for: "75316") == .loaded([booklet]))
    #expect(lookup.currentPhase(for: "10230") == .idle)
  }

  @Test func noBookletsAndMissingKeysSaySo() async {
    let lookup = InstructionsLookup()
    await lookup.load(setNumber: "75316", from: FixedInstructions(result: .success([])))
    #expect(lookup.phase == .failed("Brickset has no instructions for this set yet."))
    await lookup.load(setNumber: "75316", from: FixedInstructions(result: .failure(.notConfigured(feature: "Brickset key"))))
    #expect(lookup.phase == .needsKey)
    await lookup.load(setNumber: "75316", from: FixedInstructions(result: .failure(.badResponse(statusCode: 429))))
    #expect(lookup.phase == .failed(InstructionsLookup.describe(ServiceError.badResponse(statusCode: 429))))
  }
}
