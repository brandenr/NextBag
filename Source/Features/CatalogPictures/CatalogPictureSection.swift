import NextBagKit
import SwiftData
import SwiftUI

/// The Settings section that fills in what sets are missing from the
/// catalogs (pictures, piece counts and other empty details from
/// Rebrickable, and instruction links from Brickset), with progress while it
/// runs and a summary when it's done.
struct CatalogPictureSection: View {
  @Environment(CatalogPictureBackfill.self) private var backfill: CatalogPictureBackfill?
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @Environment(\.services) private var services
  @Query private var sets: [LegoSet]

  private var hasKey: Bool { settings?.hasRebrickableKey ?? true }
  private var hasBricksetKey: Bool { settings?.hasBricksetKey ?? false }
  /// What the saved keys let a fill look up.
  private var available: CatalogNeeds {
    var needs: CatalogNeeds = []
    if hasKey { needs.formUnion([.picture, .details]) }
    if hasBricksetKey { needs.insert(.instructions) }
    return needs
  }
  private var missingCount: Int { backfill?.missingCount(in: sets, available: available) ?? 0 }
  /// Sets the catalogs had nothing more for lately, left until the next try.
  private var restingCount: Int { backfill?.memo.restingCount(in: sets, available: available) ?? 0 }
  private var currentServices: AppServices { settings?.services ?? services }

  var body: some View {
    // Walks every set's photos and details, so it's worked out once per
    // redraw; while a run is going the section redraws after every set.
    let missing = missingCount
    let resting = restingCount
    return Section {
      if let backfill {
        if case .running(let done, let total) = backfill.phase {
          HStack(spacing: 14) {
            BrickBuildingIndicator()
            ProgressView(value: Double(done), total: Double(max(total, 1))) {
              Text("Filling in sets")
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
          Button("Fill Missing Details", systemImage: "photo.stack") {
            let source = CatalogPictureFetcher(
              catalog: currentServices.catalog,
              instructions: hasBricksetKey ? currentServices.instructions : nil,
              http: currentServices.http
            )
            backfill.start(sets, source: source, available: available)
          }
          .buttonStyle(.brick(.blue))
          // A Brickset key alone still fills in instructions.
          .disabled(missing == 0 || available.isEmpty)
          .padding(.vertical, 4)
          if let message = CatalogPictureBackfill.message(for: backfill.phase, service: backfill.stoppedBy) {
            Text(message)
              .font(.footnote)
              .foregroundStyle(BrickPalette.inkSecondary)
          }
        }
      }
    } header: {
      Text("Fill In Sets")
    } footer: {
      Text(footer(missing: missing, resting: resting))
    }
  }

  private func footer(missing missingCount: Int, resting restingCount: Int) -> String {
    guard hasKey else {
      let noKey = String(localized: "Add your Rebrickable key above to fill in pictures, piece counts and other details of your sets.")
      guard hasBricksetKey else { return noKey }
      return noKey + " " + String(localized: "With your Brickset key, instruction links can be filled in now.")
    }
    let count: String? = switch (missingCount, restingCount) {
    case (0, 0): String(localized: "Every set with a number is filled in.")
    case (0, _): nil
    default: String(localized: "\(missingCount) sets have something missing.")
    }
    let resting = restingCount == 0
      ? nil
      : String(localized: "\(restingCount) sets the catalogs had nothing more for are skipped for up to a month.")
    let instructions = hasBricksetKey
      ? String(localized: "Instruction links come from Brickset.")
      : String(localized: "Add a Brickset key to fill in instructions too.")
    return [
      count,
      resting,
      String(localized: "Pictures, piece counts and empty names or themes come from Rebrickable, about one set a second. Only empty details are filled, so your own edits stay."),
      instructions,
      String(localized: "Pictures are saved with the set's photos, where you can delete them, and your own photos always show first."),
    ].compactMap(\.self).joined(separator: " ")
  }
}
