import Foundation
import Testing
@testable import NextBag
@testable import NextBagKit

struct PhotoInputTests {
  /// Records what a screen would be handed.
  private final class Recorder {
    var starts = 0
    var photos: [Data] = []
    var finished: [PhotoInput.Summary] = []
    /// Photos after which the screen stops the batch (1-based).
    var stopAt: Int?

    var handler: PhotoInput.Handler {
      PhotoInput.Handler(
        onStart: { self.starts += 1 },
        onPhoto: { data in
          self.photos.append(data)
          return self.photos.count == self.stopAt ? .stop : .used
        },
        onFinish: { self.finished.append($0) }
      )
    }
  }

  private func loaders(_ items: [Data?]) -> [PhotoInput.Loader] {
    items.map { item -> PhotoInput.Loader in { item } }
  }

  @Test func atLeastOnePhotoCanBePicked() {
    #expect(PhotoInput().maxSelectionCount == 1)
    #expect(PhotoInput(maxSelectionCount: 0).maxSelectionCount == 1)
    #expect(PhotoInput(maxSelectionCount: 10).maxSelectionCount == 10)
  }

  @Test func cameraShotsTakeTheStoredSizeUnlessToldOtherwise() {
    #expect(PhotoInput().cameraEdge == ImageDownscaler.storageEdge)
    #expect(PhotoInput(maxEdge: ImageDownscaler.recognitionEdge).cameraEdge == ImageDownscaler.recognitionEdge)
  }

  @Test func handsOverEachPhotoInOrderAndCountsFailures() async {
    let input = PhotoInput(maxSelectionCount: 10)
    let recorder = Recorder()
    let first = Data("first".utf8), second = Data("second".utf8)

    let summary = await input.run(loaders([first, nil, second]), handler: recorder.handler)

    #expect(recorder.photos == [first, second])
    #expect(summary == PhotoInput.Summary(used: 2, failed: 1))
    #expect(recorder.starts == 1)
    #expect(recorder.finished == [summary])
    #expect(input.lastSummary == summary)
    #expect(input.loadFailed)
    #expect(!input.isLoading)
  }

  @Test func theScreenCanStopTheRest() async {
    let input = PhotoInput(maxSelectionCount: 10)
    let recorder = Recorder()
    recorder.stopAt = 1

    let summary = await input.run(loaders([Data("a".utf8), Data("b".utf8), nil]), handler: recorder.handler)

    #expect(recorder.photos.count == 1)
    #expect(summary == PhotoInput.Summary(used: 0, failed: 0))
    #expect(recorder.finished == [summary])
  }

  @Test func aLoadCancelledBeforeItBeginsChangesNothing() async {
    let input = PhotoInput(maxSelectionCount: 10)
    let recorder = Recorder()
    let photos = loaders([Data("a".utf8)])
    let task = Task { @MainActor in
      await input.run(photos, handler: recorder.handler)
    }
    task.cancel()

    let summary = await task.value

    #expect(summary == PhotoInput.Summary())
    #expect(recorder.photos.isEmpty)
    #expect(recorder.starts == 0)
    #expect(recorder.finished.isEmpty)
    #expect(!input.isLoading)
  }

  @Test func shrinksLibraryPhotosToTheMaximumEdge() async throws {
    let input = PhotoInput(maxEdge: 64)
    let recorder = Recorder()

    await input.run(loaders([TestImages.png(width: 300, height: 150)]), handler: recorder.handler)

    let photo = try #require(recorder.photos.first)
    let size = try #require(TestImages.pixelSize(of: photo))
    #expect(size.width == 64)
    #expect(size.height == 32)
  }

  @Test func somethingThatIsNotAnImageFailsWhenShrinking() async {
    let input = PhotoInput(maxEdge: 64)
    let recorder = Recorder()

    let summary = await input.run(loaders([Data("not an image".utf8)]), handler: recorder.handler)

    #expect(recorder.photos.isEmpty)
    #expect(summary.failed == 1)
  }

  @Test func cameraShotsAreNotShrunkAgain() async {
    let input = PhotoInput(maxEdge: 64)
    let recorder = Recorder()
    let shot = Data("already sized".utf8)

    await input.run(loaders([shot]), resizes: false, handler: recorder.handler)

    #expect(recorder.photos == [shot])
  }

  @Test func aCancelledLoadDeliversNothing() async {
    let input = PhotoInput()
    let recorder = Recorder()
    let handler = recorder.handler
    let load = Task { await input.run(loaders([Data("late".utf8)]), handler: handler) }
    load.cancel()

    _ = await load.value

    #expect(recorder.photos.isEmpty)
    #expect(recorder.finished.isEmpty)
  }

  @Test func aNewPickStartsWithNoFailureShowing() async {
    let input = PhotoInput()
    let recorder = Recorder()
    await input.run(loaders([nil]), handler: recorder.handler)
    #expect(input.loadFailed)

    await input.run(loaders([Data("ok".utf8)]), handler: recorder.handler)

    #expect(!input.loadFailed)
  }
}
