import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

struct BrickognizeRecognizerTests {
  private let body = """
  {
    "listing_id": "abc",
    "bounding_box": {"left": 0, "upper": 0, "right": 10, "lower": 10, "image_width": 10, "image_height": 10, "score": 0.9},
    "items": [
      {"id": "3069bpr0090", "name": "Tile 1 x 2 with print", "img_url": "https://example.com/t.png", "category": "Tile, Decorated", "type": "part", "score": 0.62, "external_sites": []},
      {"id": "75316-1", "name": "Mandalorian Starfighter", "img_url": null, "type": "set", "score": 0.91},
      {"id": "3001", "name": "Brick 2 x 4", "type": "part", "score": 0.01}
    ]
  }
  """

  @Test func sendsThePhotoAndReadsMatchesBestFirst() async throws {
    let http = FakeHTTPClient(["/predict": [.init(status: 200, body: body)]])
    let items = try await BrickognizeRecognizer(http: http).recognize(imageData: Data([1, 2, 3]))

    #expect(items.map(\.itemID) == ["75316-1", "3069bpr0090"])
    #expect(items.map(\.kind) == [.set, .part])
    #expect(items[1].imageURL == URL(string: "https://example.com/t.png"))

    let request = try #require(http.requests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://api.brickognize.com/predict/")
    #expect(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
    let sent = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    #expect(sent.contains("name=\"query_image\""))
  }

  @Test func unreadableAnswersSaySo() async {
    let http = FakeHTTPClient(["/predict": [.init(status: 200, body: "not json")]])
    await #expect(throws: ServiceError.unreadableResponse) {
      try await BrickognizeRecognizer(http: http).recognize(imageData: Data())
    }
  }

  @Test(arguments: [("part", RecognizedItem.Kind.part), ("set", .set), ("fig", .minifigure), ("sticker", .other)])
  func kindsMap(type: String, kind: RecognizedItem.Kind) {
    #expect(BrickognizeRecognizer.kind(type) == kind)
  }
}
