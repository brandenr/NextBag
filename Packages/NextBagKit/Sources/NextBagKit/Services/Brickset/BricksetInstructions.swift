import Foundation

/// Instruction booklets (PDFs) for a set from Brickset's API (v3), which
/// needs the user's own free API key from a Brickset account. Uses
/// `getInstructions2`, which takes a set number ("75316-1") rather than
/// Brickset's own set ID, so one request finds the booklets.
nonisolated struct BricksetInstructions: InstructionsProvider {
  var client: BricksetClient

  init(apiKey: String, http: any HTTPClient) {
    client = BricksetClient(apiKey: apiKey, http: http)
  }

  func booklets(forSet setNumber: String) async throws -> [InstructionBooklet] {
    guard let number = SetDetailsDraft.catalogSetNumber(setNumber) else { throw ServiceError.notFound }
    let request = try client.makeRequest(method: "getInstructions2", query: [URLQueryItem(name: "setNumber", value: number)])
    let response = try await client.send(request, as: BSInstructionsResponse.self)
    return Self.booklets(from: response.instructions ?? [])
  }

  // MARK: Helpers

  /// Booklets in Brickset's order, skipping entries without a usable link.
  /// Plain-http links are moved to https, which app transport security needs.
  static func booklets(from items: [BSInstruction]) -> [InstructionBooklet] {
    var seen = Set<URL>()
    var booklets: [InstructionBooklet] = []
    for item in items {
      guard let raw = item.url?.trimmingCharacters(in: .whitespacesAndNewlines),
            var components = URLComponents(string: raw),
            let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https"
      else { continue }
      components.scheme = "https"
      guard let url = components.url, seen.insert(url).inserted else { continue }
      let description = item.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let title = description.isEmpty ? "Booklet \(booklets.count + 1)" : description
      booklets.append(InstructionBooklet(title: title, pdfURL: url))
    }
    return booklets
  }
}

// Brickset's JSON. Its instruction fields are "URL" and "description".

nonisolated struct BSInstructionsResponse: BricksetResponse {
  var status: String
  var message: String?
  var matches: Int?
  var instructions: [BSInstruction]?
}

nonisolated struct BSInstruction: Decodable, Sendable {
  var url: String?
  var description: String?

  nonisolated enum CodingKeys: String, CodingKey {
    case url = "URL"
    case description
  }
}
