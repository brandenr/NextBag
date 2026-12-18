import Foundation
import NextBagKit
import OSLog

/// Gives a set just added from its catalog page the picture that page
/// showed, so it has a cover at once instead of waiting for Fill Missing
/// Details in Settings.
enum CatalogSetPicture {
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Catalog")

  /// Downloads the catalog set's picture and saves it with `target`, as long
  /// as the target is still that set (its number may have been changed in
  /// the add form, or while the picture downloaded) and still needs a
  /// picture. Returns whether it was saved. A failure is only logged: the set
  /// is saved either way, and Fill Missing Details can try again later.
  @discardableResult
  static func attach(_ catalogSet: CatalogSet, to target: some CatalogPictureTarget, using source: CatalogPictureFetcher) async -> Bool {
    guard wants(catalogSet, target) else { return false }
    do {
      let jpeg = try await source.picture(for: catalogSet)
      guard wants(catalogSet, target) else { return false }
      return try target.attachCatalogPicture(jpeg)
    } catch {
      logger.error("Catalog picture for an added set failed: \(error.localizedDescription, privacy: .public)")
      return false
    }
  }

  /// Starts `attach` with a fetcher for the app's services, for a set or
  /// wishlist entry just saved; the save doesn't wait for the picture.
  static func startAttaching(
    _ catalogSet: CatalogSet,
    to target: some CatalogPictureTarget,
    services: AppServices,
    maxEdge: Int = CatalogPictureFetcher.pictureEdge
  ) {
    let source = CatalogPictureFetcher(catalog: services.catalog, http: services.http, maxEdge: maxEdge)
    Task {
      await attach(catalogSet, to: target, using: source)
    }
  }

  /// Whether the target still wants this set's picture. A target deleted
  /// meanwhile (a wishlist entry moved by Got It or removed while its
  /// picture downloaded) is checked first, before any of its properties.
  private static func wants(_ catalogSet: CatalogSet, _ target: some CatalogPictureTarget) -> Bool {
    !target.isGone && OwnedSetMatcher.isSameSet(target.setNumber, catalogSet.setNumber) && target.needsCatalogPicture
  }
}
