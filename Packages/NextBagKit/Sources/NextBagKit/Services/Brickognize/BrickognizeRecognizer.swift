import Foundation

/// Identifies parts, sets and minifigures in a photo with Brickognize's free
/// API (no key). Sends the photo to its general `/predict/` endpoint, which
/// answers with candidates of every kind, best first.
nonisolated struct BrickognizeRecognizer: PartRecognizer {
  var http: any HTTPClient
  var endpoint = URL(string: "https://api.brickognize.com/predict/")!
  /// Matches below this are noise and are dropped.
  var minimumConfidence = 0.05

  init(http: any HTTPClient) {
    self.http = http
  }

  func recognize(imageData: Data) async throws -> [RecognizedItem] {
    let boundary = "NextBag-\(UUID().uuidString)"
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.timeoutInterval = 30
    request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.httpBody = Self.multipartBody(imageData: imageData, boundary: boundary)

    let (data, _) = try await http.send(request)
    let response: PredictResponse
    do {
      response = try JSONDecoder().decode(PredictResponse.self, from: data)
    } catch {
      throw ServiceError.unreadableResponse
    }
    return response.items
      .filter { $0.score >= minimumConfidence }
      .sorted { $0.score > $1.score }
      .map { item in
        RecognizedItem(
          kind: Self.kind(item.type),
          itemID: item.id,
          name: item.name,
          imageURL: item.imgURL.flatMap(URL.init(string:)),
          confidence: min(max(item.score, 0), 1)
        )
      }
  }

  /// The photo as the one `query_image` field of a multipart form.
  static func multipartBody(imageData: Data, boundary: String) -> Data {
    var body = Data()
    body.append(Data("--\(boundary)\r\n".utf8))
    body.append(Data("Content-Disposition: form-data; name=\"query_image\"; filename=\"photo.jpg\"\r\n".utf8))
    body.append(Data("Content-Type: image/jpeg\r\n\r\n".utf8))
    body.append(imageData)
    body.append(Data("\r\n--\(boundary)--\r\n".utf8))
    return body
  }

  static func kind(_ type: String?) -> RecognizedItem.Kind {
    switch type?.lowercased() {
    case "part": .part
    case "set": .set
    case "fig", "minifig", "minifigure": .minifigure
    default: .other
    }
  }

  private nonisolated struct PredictResponse: Decodable {
    var items: [Item]
  }

  private nonisolated struct Item: Decodable {
    var id: String
    var name: String
    var imgURL: String?
    var type: String?
    var score: Double

    nonisolated enum CodingKeys: String, CodingKey {
      case id, name, type, score
      case imgURL = "img_url"
    }
  }
}
