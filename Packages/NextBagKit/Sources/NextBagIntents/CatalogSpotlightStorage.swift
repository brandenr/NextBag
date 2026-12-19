import AppIntents
import CoreSpotlight
import Foundation
import NextBagKit
import OSLog

/// Where `CatalogSpotlightIndexer` keeps its `CatalogSpotlightList`, read
/// and written off the main actor (it holds the whole catalog). Unreadable
/// counts as none, which reindexes from scratch.
public nonisolated struct CatalogSpotlightStore: Sendable {
  /// In the caches folder, not backed up: Spotlight's index isn't restored
  /// with a backup either, so a restored device starts both from scratch.
  public static let live = CatalogSpotlightStore(
    file: URL.cachesDirectory.appending(path: "CatalogSpotlight.json", directoryHint: .notDirectory)
  )

  let file: URL

  public init(file: URL) {
    self.file = file
  }

  /// Whether a list is saved, so catalog items may be in Spotlight.
  var exists: Bool { FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) }

  @concurrent
  func load() async -> CatalogSpotlightList? {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
    do {
      return try JSONDecoder().decode(CatalogSpotlightList.self, from: Data(contentsOf: file))
    } catch {
      Self.logger.error("The saved catalog list couldn't be read: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }

  @concurrent
  func save(_ list: CatalogSpotlightList) async {
    do {
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(list).write(to: file, options: .atomic)
    } catch {
      Self.logger.error("The catalog list couldn't be saved: \(error.localizedDescription, privacy: .public)")
    }
  }

  @concurrent
  func remove() async {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
    do {
      try FileManager.default.removeItem(at: file)
    } catch {
      Self.logger.error("The catalog list couldn't be removed: \(error.localizedDescription, privacy: .public)")
    }
  }

  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Spotlight")
}

/// Writes catalog sets to Spotlight. A protocol so tests can watch the writes.
public nonisolated protocol CatalogSpotlightWriter: Sendable {
  func index(_ sets: [CatalogSet]) async throws
  func remove(_ setNumbers: [String]) async throws
  func removeAll() async throws
}

/// Writes catalog sets to the device's Spotlight index as `CatalogSetEntity`
/// items, in batches so a first run of tens of thousands stays manageable.
public nonisolated struct LiveCatalogSpotlightWriter: CatalogSpotlightWriter {
  private let batchSize = 1_000

  public init() {}

  @concurrent
  public func index(_ sets: [CatalogSet]) async throws {
    guard CSSearchableIndex.isIndexingAvailable() else { return }
    let index = CSSearchableIndex.default()
    for start in stride(from: 0, to: sets.count, by: batchSize) {
      try Task.checkCancellation()
      let batch = sets[start..<min(start + batchSize, sets.count)].map { CatalogSetEntity($0) }
      try await index.indexAppEntities(batch)
    }
  }

  @concurrent
  public func remove(_ setNumbers: [String]) async throws {
    guard CSSearchableIndex.isIndexingAvailable() else { return }
    try await CSSearchableIndex.default().deleteAppEntities(identifiedBy: setNumbers, ofType: CatalogSetEntity.self)
  }

  @concurrent
  public func removeAll() async throws {
    guard CSSearchableIndex.isIndexingAvailable() else { return }
    try await CSSearchableIndex.default().deleteAppEntities(ofType: CatalogSetEntity.self)
  }
}
