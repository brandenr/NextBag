import Foundation
@testable import NextBag
@testable import NextBagKit

/// Answers requests from a table of canned responses, and records them.
final nonisolated class FakeHTTPClient: HTTPClient, @unchecked Sendable {
  struct Reply {
    var status: Int
    var body: String
    /// Raw bytes to send instead of `body`, such as a gzip file.
    var data: Data?
    var headers: [String: String] = [:]
  }

  private let lock = NSLock()
  private var replies: [String: [Reply]]
  private var recorded: [URLRequest] = []

  /// - Parameter replies: Keyed by URL path without its trailing slash, plus
  ///   any query ("/api/v3/lego/parts?bricklink_id=3001").
  ///   A key with several replies hands them out in order, the last one repeating.
  init(_ replies: [String: [Reply]]) {
    self.replies = replies
  }

  var requests: [URLRequest] { lock.withLock { recorded } }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let url = request.url!
    var key = url.path(percentEncoded: false)
    if key.hasSuffix("/") { key.removeLast() }
    if let query = url.query(percentEncoded: false) { key += "?" + query }
    let reply: Reply = lock.withLock {
      recorded.append(request)
      guard var queue = replies[key], !queue.isEmpty else { return Reply(status: 404, body: "{}") }
      let next = queue.count > 1 ? queue.removeFirst() : queue[0]
      replies[key] = queue
      return next
    }
    let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!
    if let error = ServiceError(httpStatus: reply.status) { throw error }
    return (reply.data ?? Data(reply.body.utf8), response)
  }
}
