import SwiftData
import SwiftUI

/// The Settings section that fills in set pictures from the catalog, with
/// progress while it runs and a summary when it's done.
struct CatalogPictureSection: View {
  @Environment(CatalogPictureBackfill.self) private var backfill: CatalogPictureBackfill?
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @Environment(\.services) private var services
  @Query private var sets: [LegoSet]

  private var missingCount: Int { CatalogPictureBackfill.missingCount(in: sets) }
  private var hasKey: Bool { settings?.hasRebrickableKey ?? true }

  var body: some View {
    Section {
      if let backfill {
        if case .running(let done, let total) = backfill.phase {
          HStack(spacing: 14) {
            BrickBuildingIndicator()
            ProgressView(value: Double(done), total: Double(max(total, 1))) {
              Text("Fetching pictures")
                .font(.brick(.subheadline, weight: .bold))
            } currentValueLabel: {
              Text("\(done) of \(total)")
                .monospacedDigit()
            }
            .tint(BrickColor.blue.fill)
          }
          .accessibilityElement(children: .combine)
          Button("Stop", systemImage: "stop.fill", role: .cancel) { backfill.cancel() }
        } else {
          Button("Fill Missing Pictures", systemImage: "photo.stack") {
            backfill.start(sets, source: CatalogPictureFetcher(catalog: services.catalog))
          }
          .buttonStyle(.brick(.blue))
          .disabled(missingCount == 0 || !hasKey)
          .padding(.vertical, 4)
          if let message = CatalogPictureBackfill.message(for: backfill.phase) {
            Text(message)
              .font(.footnote)
              .foregroundStyle(BrickPalette.inkSecondary)
          }
        }
      }
    } header: {
      Text("Set Pictures")
    } footer: {
      Text(footer)
    }
  }

  private var footer: String {
    guard hasKey else { return "Add your Rebrickable key above to fetch pictures of your sets." }
    let count = missingCount == 0
      ? "Every set with a number has a picture."
      : missingCount == 1 ? "1 set has no picture yet." : "\(missingCount) sets have no picture yet."
    return count + " Each picture comes from Rebrickable, about one set a second, and is saved with the set's photos, where you can delete it. Your own photos always show first."
  }
}
