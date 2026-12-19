import NextBagKit
import SwiftData
import SwiftUI

/// App settings: the Rebrickable and Brickset keys that set lookups and
/// instructions need, filling in set pictures from the catalog, every set
/// in Spotlight, iCloud sync, and the brick spill toy.
struct SettingsView: View {
  /// False in the Mac's Settings window, which closes like any window.
  var showsDoneButton = true
  @Environment(\.dismiss) private var dismiss
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @Environment(SyncMonitor.self) private var syncMonitor: SyncMonitor?
  @AppStorage(SettingsKey.brickSpillEnabled) private var spillEnabled = true
  @AppStorage(SettingsKey.brickSpillOnShake) private var spillsOnShake = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          ForEach(ServiceKey.allCases) { service in
            NavigationLink {
              ServiceKeyForm(service)
            } label: {
              LabeledContent {
                Text(settings?.hasKey(service) == true ? "Saved" : "Not Set")
              } label: {
                Text(service.rowTitle)
              }
            }
          }
        } header: {
          Text("Catalog")
        } footer: {
          Text("Building instructions and LEGO.com prices come from Brickset, which needs a free API key from brickset.com. Keys are kept in the Keychain on this device and sync through iCloud Keychain.")
        }

        CatalogPictureSection()

        SpotlightCatalogSection()

        if let activity = syncMonitor?.status {
          Section {
            LabeledContent("Status", value: Self.title(for: activity.state))
          } header: {
            Text("iCloud")
          } footer: {
            Text(Self.explanation(for: activity.state))
          }
        }

        Section {
          Toggle(spillToggleTitle, isOn: $spillEnabled)
          #if os(iOS)
          Toggle("Shake to Spill Random Bricks", isOn: $spillsOnShake)
            .disabled(!spillEnabled)
          #endif
        } header: {
          Text("Play")
        } footer: {
          Text(spillFooter)
        }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .background(BrickPalette.baseplate)
      .navigationTitle("Settings")
      .toolbar {
        if showsDoneButton {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") { dismiss() }
          }
        }
      }
    }
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 360)
    #endif
  }

  private static func title(for state: SyncActivity.State) -> String {
    switch state {
    case .off: String(localized: "Off")
    case .waiting: String(localized: "Waiting")
    case .syncing: String(localized: "Syncing…")
    case .upToDate: String(localized: "Up to date")
    case .failed: String(localized: "Will try again")
    }
  }

  private static func explanation(for state: SyncActivity.State) -> LocalizedStringResource {
    switch state {
    case .off:
      "Your sets are saved on this device only. Sync needs the app's iCloud setup and an Apple Account signed in to iCloud."
    case .waiting, .syncing, .upToDate:
      "Sets, progress and photos sync through your iCloud account to your other devices."
    case .failed:
      "The last sync didn't finish. Check that you're signed in to iCloud and have storage free. Your sets are safe on this device."
    }
  }

  private var spillToggleTitle: LocalizedStringKey { "Spill Bricks" }

  private var spillFooter: LocalizedStringResource {
    #if os(macOS)
    "Right-click a set and choose Spill Bricks to tip its bricks onto the window, in the set's own colors when a Rebrickable key is saved. Drag them around and fling them. Off while Reduce Motion is on."
    #else
    "Touch and hold a set and choose Spill Bricks to tip its bricks onto the screen, in the set's own colors when a Rebrickable key is saved. With Shake to Spill on, a shake tips out a random handful. Tilt to roll them, and drag or flick them with your finger. Held upright, they fall away. Off while Reduce Motion is on."
    #endif
  }
}

#Preview(traits: .sampleData) {
  SettingsView()
    .environment(ServiceSettings())
    .environment(CatalogPictureBackfill())
}
