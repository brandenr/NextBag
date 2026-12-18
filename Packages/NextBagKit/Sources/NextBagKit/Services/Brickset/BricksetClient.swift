import Foundation

/// What every Brickset API (v3) call shares: the user's key, the request
/// shape, and how Brickset reports errors (HTTP 200 with a status and a
/// message). `BricksetInstructions` and `BricksetRetailPrices` each build
/// on one, so a fix to the request or the error mapping lands once.
nonisolated struct BricksetClient: Sendable {
  var apiKey: String
  var http: any HTTPClient
  /// Each method is a path under this, such as `getSets`.
  var baseURL = URL(string: "https://brickset.com/api/v3.asmx/")!

  init(apiKey: String, http: any HTTPClient) {
    self.apiKey = apiKey
    self.http = http
  }

  /// The request for one method. The key goes in the query, as Brickset
  /// asks; it is never logged.
  func makeRequest(method: String, query: [URLQueryItem]) throws -> URLRequest {
    let url = baseURL.appending(path: method)
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    components?.queryItems = [URLQueryItem(name: "apiKey", value: apiKey)] + query
    guard let url = components?.url else { throw ServiceError.notFound }
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  /// Sends a request and decodes Brickset's answer, turning a refused key
  /// into `.notConfigured` and an error status into its `ServiceError`.
  func send<Response: BricksetResponse>(_ request: URLRequest, as type: Response.Type) async throws -> Response {
    let data: Data
    do {
      data = try await http.send(request).0
    } catch ServiceError.unauthorized {
      throw ServiceError.notConfigured(feature: Self.keyFeature)
    }
    let response: Response
    do {
      response = try JSONDecoder().decode(Response.self, from: data)
    } catch {
      throw ServiceError.unreadableResponse
    }
    guard response.status.lowercased() == "success" else {
      throw Self.error(forMessage: response.message)
    }
    return response
  }

  /// The name a missing or refused Brickset key is reported under.
  static let keyFeature = "Brickset key"

  /// Brickset answers errors with HTTP 200 and a message, such as
  /// "Invalid API key" or "API limit exceeded".
  static func error(forMessage message: String?) -> ServiceError {
    let lowered = (message ?? "").lowercased()
    if lowered.contains("key") { return .notConfigured(feature: keyFeature) }
    if lowered.contains("limit") { return .rateLimited }
    if lowered.contains("not found") || lowered.contains("no set") { return .notFound }
    return .unreadableResponse
  }
}

/// The status and message every Brickset answer carries.
nonisolated protocol BricksetResponse: Decodable, Sendable {
  var status: String { get }
  var message: String? { get }
}
