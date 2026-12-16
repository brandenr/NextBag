import Foundation

/// Instruction booklets (PDFs) for a set from Brickset's API (v3), which
/// needs the user's own free API key from a Brickset account. Uses
/// `getInstructions2`, which takes a set number ("75316-1") rather than
/// Brickset's own set ID, so one request finds the booklets.
struct BricksetInstructions: InstructionsProvider {
  var apiKey: String
  var http: any HTTPClient
  var endpoint = URL(string: "https://brickset.com/api/v3.asmx/getInstructions2")!

  init(apiKey: String, http: any HTTPClient = URLSession.shared) {
    self.apiKey = apiKey
    self.http = http
  }

  func booklets(forSet setNumber: String) async throws -> [InstructionBooklet] {
    guard let number = Self.bricksetSetNumber(setNumber) else { throw ServiceError.notFound }
    let request = try makeRequest(for: number)

    let data: Data
    do {
      data = try await http.send(request).0
    } catch ServiceError.badResponse(statusCode: 401), ServiceError.badResponse(statusCode: 403) {
      throw ServiceError.notConfigured(feature: "Brickset key")
    }

    let response: BSInstructionsResponse
    do {
      response = try JSONDecoder().decode(BSInstructionsResponse.self, from: data)
    } catch {
      throw ServiceError.unreadableResponse
    }
    guard response.status.lowercased() == "success" else {
      throw Self.error(forMessage: response.message)
    }
    return Self.booklets(from: response.instructions ?? [])
  }

  // MARK: Helpers

  /// The request for one set. The key goes in the query, as Brickset asks;
  /// it is never logged.
  func makeRequest(for bricksetNumber: String) throws -> URLRequest {
    var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
    components?.queryItems = [
      URLQueryItem(name: "apiKey", value: apiKey),
      URLQueryItem(name: "setNumber", value: bricksetNumber),
    ]
    guard let url = components?.url else { throw ServiceError.notFound }
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  /// Brickset numbers carry a variant suffix ("75316-1"); people usually
  /// type the box number, so one without a suffix gets "-1". Nil for text
  /// that can't be a set number.
  static func bricksetSetNumber(_ raw: String) -> String? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(where: \.isWhitespace) else { return nil }
    if let dash = trimmed.lastIndex(of: "-"), dash != trimmed.startIndex {
      let suffix = trimmed[trimmed.index(after: dash)...]
      if !suffix.isEmpty, suffix.allSatisfy(\.isNumber) { return trimmed }
    }
    return "\(trimmed)-1"
  }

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

  /// Brickset answers errors with HTTP 200 and a message, such as
  /// "Invalid API key" or "API limit exceeded".
  static func error(forMessage message: String?) -> ServiceError {
    let lowered = (message ?? "").lowercased()
    if lowered.contains("key") { return .notConfigured(feature: "Brickset key") }
    if lowered.contains("limit") { return .badResponse(statusCode: 429) }
    if lowered.contains("not found") || lowered.contains("no set") { return .notFound }
    return .unreadableResponse
  }
}

// Brickset's JSON. Its instruction fields are "URL" and "description".

struct BSInstructionsResponse: Decodable, Sendable {
  var status: String
  var message: String?
  var matches: Int?
  var instructions: [BSInstruction]?
}

struct BSInstruction: Decodable, Sendable {
  var url: String?
  var description: String?

  enum CodingKeys: String, CodingKey {
    case url = "URL"
    case description
  }
}
