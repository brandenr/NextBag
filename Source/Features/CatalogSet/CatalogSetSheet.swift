import NextBagKit
import OSLog
import SwiftData
import SwiftUI

/// A catalog set's page in a sheet of its own, for a set opened by its
/// number from outside the app (Visual Intelligence). Shows the page at
/// once and fills in the catalog's details when they arrive.
struct CatalogSetSheet: View {
  private static let logger = Logger(subsystem: "com.goplaysoftware.nextbag", category: "Catalog")

  let setNumber: String
  /// Called with the collection's copy of the set, after which the sheet closes.
  var onOpenOwned: ((LegoSet) -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.services) private var services
  @Environment(ServiceSettings.self) private var serviceSettings: ServiceSettings?
  @State private var catalogSet: CatalogSet

  init(setNumber: String, onOpenOwned: ((LegoSet) -> Void)? = nil) {
    self.setNumber = setNumber
    self.onOpenOwned = onOpenOwned
    _catalogSet = State(initialValue: CatalogSet(
      setNumber: setNumber,
      name: SetDetailsDraft.placeholderName(forSetNumber: setNumber),
      theme: ""
    ))
  }

  var body: some View {
    NavigationStack {
      CatalogSetView(catalogSet: catalogSet, onOpenOwned: onOpenOwned.map { open in
        { set in
          open(set)
          dismiss()
        }
      })
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    // Rerun once a key is added or changed.
    .task(id: serviceSettings?.rebrickableKey) {
      let catalog = (serviceSettings?.services ?? services).catalog
      // Without the catalog the page still shows its instructions and
      // parts sections, which say what they need.
      do {
        catalogSet = try await catalog.set(number: setNumber)
      } catch is CancellationError {
        return
      } catch {
        Self.logger.error("Couldn't load set \(setNumber, privacy: .public): \(error.localizedDescription, privacy: .public)")
      }
    }
    .undoToastInSheet()
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 520)
    #endif
  }
}
