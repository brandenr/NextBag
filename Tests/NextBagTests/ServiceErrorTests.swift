import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

/// Answers every request with the HTTP status named by the URL's last path
/// component ("https://stub.invalid/status/429"), so `URLSession`'s own
/// mapping can be tested without going online.
private final nonisolated class StatusStubProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let url = request.url, let status = Int(url.lastPathComponent),
          let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
    else {
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data("{}".utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite struct ServiceErrorTests {
  @Test(arguments: [
    (200, nil), (204, nil),
    (401, ServiceError.unauthorized), (403, .unauthorized),
    (404, .notFound), (429, .rateLimited),
    (500, .badResponse(statusCode: 500)), (302, .badResponse(statusCode: 302)),
  ] as [(Int, ServiceError?)])
  func httpStatusesMapToNamedErrors(status: Int, expected: ServiceError?) {
    #expect(ServiceError(httpStatus: status) == expected)
  }

  @Test func urlSessionThrowsTheNamedErrors() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StatusStubProtocol.self]
    let session = URLSession(configuration: configuration)
    func send(_ status: Int) async throws {
      _ = try await session.send(URLRequest(url: URL(string: "https://stub.invalid/status/\(status)")!))
    }
    try await send(200)
    await #expect(throws: ServiceError.unauthorized) { try await send(401) }
    await #expect(throws: ServiceError.unauthorized) { try await send(403) }
    await #expect(throws: ServiceError.notFound) { try await send(404) }
    await #expect(throws: ServiceError.rateLimited) { try await send(429) }
    await #expect(throws: ServiceError.badResponse(statusCode: 503)) { try await send(503) }
  }

  @Test func fakeClientThrowsTheSameErrors() async {
    let http = FakeHTTPClient(["/limited": [.init(status: 429, body: "{}")], "/refused": [.init(status: 403, body: "{}")]])
    await #expect(throws: ServiceError.rateLimited) { try await http.send(URLRequest(url: URL(string: "https://x.invalid/limited")!)) }
    await #expect(throws: ServiceError.unauthorized) { try await http.send(URLRequest(url: URL(string: "https://x.invalid/refused")!)) }
    await #expect(throws: ServiceError.notFound) { try await http.send(URLRequest(url: URL(string: "https://x.invalid/missing")!)) }
  }

  @Test(arguments: [
    (ServiceError.notConfigured(feature: "Set catalog"), ServiceFailure.needsKey),
    (ServiceError.rateLimited, .busy),
    (ServiceError.notFound, .notFound),
    (ServiceError.unauthorized, .other),
    (ServiceError.badResponse(statusCode: 500), .other),
    (ServiceError.unreadableResponse, .other),
  ] as [(ServiceError, ServiceFailure)])
  func serviceErrorsMapToFailures(error: ServiceError, expected: ServiceFailure) {
    #expect(ServiceFailure(error) == expected)
  }

  @Test func otherErrorsMapToFailures() {
    #expect(ServiceFailure(CancellationError()) == .cancelled)
    #expect(ServiceFailure(URLError(.cancelled)) == .cancelled)
    #expect(ServiceFailure(URLError(.notConnectedToInternet)) == .offline)
    #expect(ServiceFailure(URLError(.cannotFindHost)) == .offline)
    #expect(ServiceFailure(URLError(.timedOut)) == .unreachable)
    #expect(ServiceFailure(URLError(.timedOut)).isConnectionProblem)
    #expect(!ServiceFailure(ServiceError.notFound).isConnectionProblem)
    #expect(ServiceFailure(CocoaError(.fileReadUnknown)) == .other)
  }

  /// Each feature keeps its own words for a shared failure.
  @Test func loadersKeepTheirOwnWording() {
    #expect(SetPartsLoader.describe(ServiceError.rateLimited) == "Rebrickable is busy. Try again in a minute.")
    #expect(SetPartsLoader.describe(ServiceError.notFound) == "Rebrickable has no parts list for this set number.")
    #expect(SetPartsLoader.describe(CancellationError()) == "The parts list didn't finish loading. Try again.")
    #expect(SetPartsLoader.describe(URLError(.timedOut)) == "Couldn't reach Rebrickable. Check your connection and try again.")
    #expect(InstructionsLookup.describe(ServiceError.rateLimited) == "Brickset's daily limit for your key is used up. Try again tomorrow.")
    #expect(InstructionsLookup.describe(ServiceError.notConfigured(feature: "Brickset key")) == "Add or check your Brickset key in Settings to find instructions.")
    #expect(InstructionsLookup.describe(ServiceError.badResponse(statusCode: 500)) == "The instructions couldn't be loaded this time. Try again.")
    #expect(PhotoSetLookup.describe(ServiceError.rateLimited) == "The lookup service is busy. Try again in a minute.")
    #expect(PhotoSetLookup.describe(URLError(.notConnectedToInternet)) == "Couldn't reach the lookup service. Check your connection and try again.")
    #expect(PhotoSetLookup.describe(ServiceError.unreadableResponse) == "The lookup didn't work this time. Try again.")
    #expect(InstructionsViewer.describe(ServiceError.notFound) == "The booklet is no longer at its link.")
  }

  @Test func aRefusedBricksetKeyReadsAsMissing() async {
    let http = FakeHTTPClient(["/api/v3.asmx/getInstructions2?apiKey=k&setNumber=75316-1": [.init(status: 403, body: "{}")]])
    await #expect(throws: ServiceError.notConfigured(feature: "Brickset key")) {
      try await BricksetInstructions(apiKey: "k", http: http).booklets(forSet: "75316")
    }
  }
}
