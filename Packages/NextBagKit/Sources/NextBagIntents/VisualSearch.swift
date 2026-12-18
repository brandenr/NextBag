import AppIntents
import CoreImage
import CoreVideo
import Foundation
import NextBagKit
import OSLog
import SwiftData

// Visual Intelligence is in the device SDKs only, not the simulator's, so
// CI compiles this part in its device build ("Build for iOS devices").
#if canImport(VisualIntelligence)
import VisualIntelligence

/// One result Next Bag offers in Visual Intelligence (the camera or a
/// screenshot): a set the collection has, a catalog set, or a piece.
@available(iOS 26, macOS 27, *)
@UnionValue
public enum VisualSearchResult: Sendable {
  case ownedSet(SetEntity)
  case catalogSet(CatalogSetEntity)
  case piece(PieceEntity)
}

/// Answers Visual Intelligence: what Next Bag sees in the picture. The
/// lookup itself is `VisualLookup` (shared with Photo Lookup through
/// `PhotoSetSearch`); this turns its matches into entities with pictures.
/// No network, no key or nothing recognized gives no results, quickly.
@available(iOS 26, macOS 27, *)
public struct VisualSearchQuery: IntentValueQuery {
  @Dependency private var container: ModelContainer
  @Dependency private var serviceSettings: ServiceSettings

  public init() {}

  @MainActor
  public func values(for input: SemanticContentDescriptor) async throws -> [VisualSearchResult] {
    guard let pixelBuffer = input.pixelBuffer,
      let upload = await VisualSearchImage.upload(from: pixelBuffer)
    else { return [] }

    let services = serviceSettings.services
    // Without the collection every match shows as a catalog set, which is
    // still worth offering.
    let owned: [LegoSet]
    do {
      owned = try SetEntityQuery.allSets(in: container.mainContext)
    } catch {
      VisualSearchLog.logger.error("Couldn't read the collection: \(error.localizedDescription, privacy: .public)")
      owned = []
    }
    let matches = await VisualLookup(search: PhotoSetSearch(services: services))
      .matches(upload: upload, ownedSetNumbers: Set(owned.map(\.setNumber)))
    let fetcher = CatalogPictureFetcher(
      catalog: services.catalog,
      http: services.http,
      maxEdge: SetEntity.thumbnailEdge
    )
    return await Self.results(for: matches, owned: owned, fetcher: fetcher)
  }

  /// The entities for the matches, in the same order, with thumbnails where
  /// they could be made in time. An owned match the collection can't find
  /// (it was just deleted, say) shows as a catalog set.
  @MainActor
  static func results(for matches: [VisualMatch], owned: [LegoSet], fetcher: CatalogPictureFetcher) async -> [VisualSearchResult] {
    enum Pending {
      case ownedSet(LegoSet, CatalogSet)
      case catalogSet(CatalogSet)
      case piece(RecognizedItem)
    }

    var shownOwned = Set<PersistentIdentifier>()
    var pending: [Pending] = []
    var sources: [VisualSearchThumbnails.Source] = []
    for match in matches {
      switch match {
      case .ownedSet(let catalogSet):
        if let set = OwnedSetMatcher.firstMatch(for: catalogSet.setNumber, in: owned, number: \.setNumber) {
          guard shownOwned.insert(set.persistentModelID).inserted else { continue }
          pending.append(.ownedSet(set, catalogSet))
          let cover = set.coverPhoto?.imageData
          sources.append(cover.map { .photo($0) } ?? .picture(catalogSet.imageURL))
        } else {
          pending.append(.catalogSet(catalogSet))
          sources.append(.picture(catalogSet.imageURL))
        }
      case .catalogSet(let catalogSet):
        pending.append(.catalogSet(catalogSet))
        sources.append(.picture(catalogSet.imageURL))
      case .piece(let item):
        pending.append(.piece(item))
        sources.append(.picture(item.imageURL))
      }
    }

    let thumbnails = await VisualSearchThumbnails.make(sources, fetcher: fetcher)
    return zip(pending, thumbnails).compactMap { item, thumbnail in
      switch item {
      case .ownedSet(let set, let catalogSet):
        SetEntity(set, thumbnail: thumbnail).map(VisualSearchResult.ownedSet)
          ?? .catalogSet(CatalogSetEntity(catalogSet, thumbnail: thumbnail))
      case .catalogSet(let catalogSet):
        .catalogSet(CatalogSetEntity(catalogSet, thumbnail: thumbnail))
      case .piece(let item):
        .piece(PieceEntity(item, thumbnail: thumbnail))
      }
    }
  }
}

/// Visual Intelligence's "More results": opens Next Bag on every set the
/// picture could be from.
@available(iOS 26, macOS 27, *)
@AppIntent(schema: .visualIntelligence.semanticContentSearch)
public struct ShowVisualSearchResultsIntent {
  public var semanticContent: SemanticContentDescriptor

  @Dependency private var navigator: SetNavigator

  public init() {}

  @MainActor
  public func perform() async throws -> some IntentResult {
    guard let pixelBuffer = semanticContent.pixelBuffer,
      let jpeg = await VisualSearchImage.upload(from: pixelBuffer)
    else { throw SetIntentError.pictureUnreadable }
    navigator.show(.photoMatches(jpeg: jpeg))
    return .result()
  }
}

/// Turns Visual Intelligence's captured frame into the JPEG the recognizer
/// takes.
public nonisolated enum VisualSearchImage {
  @concurrent
  public static func upload(from pixelBuffer: CVReadOnlyPixelBuffer) async -> Data? {
    pixelBuffer.withUnsafeBuffer { buffer -> Data? in
      let image = CIImage(cvPixelBuffer: buffer)
      guard let cgImage = CIContext().createCGImage(image, from: image.extent) else { return nil }
      return ImageDownscaler.jpeg(from: cgImage, maxEdge: ImageDownscaler.recognitionEdge)
    }
  }
}
#endif

/// Makes result thumbnails side by side, each within a time limit, since
/// Visual Intelligence waits on them. One that's slow or fails is nil.
nonisolated enum VisualSearchThumbnails {
  enum Source: Sendable {
    /// A photo from the collection, to shrink.
    case photo(Data)
    /// A catalog picture to download, if there is one.
    case picture(URL?)
  }

  static let limit: Duration = .seconds(3)

  static func make(_ sources: [Source], fetcher: CatalogPictureFetcher, limit: Duration = limit) async -> [Data?] {
    await withTaskGroup(of: (Int, Data?).self) { group in
      for (index, source) in sources.enumerated() {
        group.addTask {
          let made = await TimeLimit.runOrNil(limit) { await thumbnail(for: source, fetcher: fetcher) }
          return (index, made ?? nil)
        }
      }
      var thumbnails = [Data?](repeating: nil, count: sources.count)
      for await (index, thumbnail) in group {
        thumbnails[index] = thumbnail
      }
      return thumbnails
    }
  }

  @concurrent
  static func thumbnail(for source: Source, fetcher: CatalogPictureFetcher) async -> Data? {
    switch source {
    case .photo(let data):
      return SetEntity.thumbnailJPEG(from: data)
    case .picture(let url):
      guard let url else { return nil }
      do {
        return try await fetcher.picture(at: url)
      } catch is CancellationError {
        return nil
      } catch {
        VisualSearchLog.logger.error("Couldn't load a result's picture: \(error.localizedDescription, privacy: .public)")
        return nil
      }
    }
  }
}

nonisolated enum VisualSearchLog {
  static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Intents")
}
