import SwiftData
import SwiftUI

/// App settings: the Rebrickable and Brickset keys that set lookups and
/// instructions need, filling in set pictures from the catalog, iCloud
/// sync, and the brick spill toy.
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
          NavigationLink {
            RebrickableKeyForm()
          } label: {
            LabeledContent("Rebrickable Key", value: settings?.hasRebrickableKey == true ? String(localized: "Saved") : String(localized: "Not Set"))
          }
          NavigationLink {
            BricksetKeyForm()
          } label: {
            LabeledContent("Brickset Key", value: settings?.hasBricksetKey == true ? String(localized: "Saved") : String(localized: "Not Set"))
          }
        } header: {
          Text("Catalog")
        } footer: {
          Text("Building instructions come from Brickset, which needs a free API key from brickset.com. Keys are kept in the Keychain on this device and sync through iCloud Keychain.")
        }

        CatalogPictureSection()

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

/// Where the Rebrickable API key is entered. Shown from Settings and from
/// a photo lookup that needs it.
struct RebrickableKeyForm: View {
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @State private var key = ""
  @State private var status: LocalizedStringResource?

  private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    Form {
      Section {
        SecureField("API key", text: $key, prompt: Text("Paste your key"))
          .autocorrectionDisabled()
          #if os(iOS)
          .textInputAutocapitalization(.never)
          #endif
        Button("Save Key", action: save)
          .disabled(trimmedKey.isEmpty || trimmedKey == settings?.rebrickableKey)
        if settings?.hasRebrickableKey == true {
          Button("Remove Key", role: .destructive) {
            if settings?.setRebrickableKey("") == true {
              key = ""
              status = "Key removed."
            } else {
              status = "The key couldn't be removed from the Keychain. Try again."
            }
          }
        }
        if let status {
          Text(status)
            .font(.footnote)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      } header: {
        Text("Rebrickable")
      } footer: {
        Text("Set details and finding sets from photographed pieces come from Rebrickable, which needs a free API key. Sign in at rebrickable.com, open your account settings, choose API, and generate a key. The key syncs to your other devices through iCloud Keychain.")
      }

      Section {
        Link("Open Rebrickable", destination: URL(string: "https://rebrickable.com/api/")!)
      } footer: {
        Text("Recognizing pieces in a photo uses Brickognize, which needs no key.")
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background(BrickPalette.baseplate)
    .navigationTitle("Catalog Key")
    .onAppear { key = settings?.rebrickableKey ?? "" }
  }

  private func save() {
    guard let settings else { return }
    let saved = settings.setRebrickableKey(trimmedKey)
    status = saved ? "Key saved." : "Key in use, but it couldn't be saved to the Keychain, so you'll need to enter it again next launch."
  }
}

/// Where the Brickset API key is entered, for instruction booklets. Shown
/// from Settings and from a set's instructions section.
struct BricksetKeyForm: View {
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @State private var key = ""
  @State private var status: LocalizedStringResource?

  private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    Form {
      Section {
        SecureField("API key", text: $key, prompt: Text("Paste your key"))
          .autocorrectionDisabled()
          #if os(iOS)
          .textInputAutocapitalization(.never)
          #endif
        Button("Save Key", action: save)
          .disabled(trimmedKey.isEmpty || trimmedKey == settings?.bricksetKey)
        if settings?.hasBricksetKey == true {
          Button("Remove Key", role: .destructive) {
            if settings?.setBricksetKey("") == true {
              key = ""
              status = "Key removed."
            } else {
              status = "The key couldn't be removed from the Keychain. Try again."
            }
          }
        }
        if let status {
          Text(status)
            .font(.footnote)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      } header: {
        Text("Brickset")
      } footer: {
        Text("Instruction booklets come from Brickset, which needs a free API key. Sign in at brickset.com and request a key; the API page below explains how. The key is kept in the Keychain on this device and syncs to your other devices through iCloud Keychain.")
      }

      Section {
        Link("Open Brickset", destination: URL(string: "https://brickset.com/article/52664/api-version-3-documentation")!)
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background(BrickPalette.baseplate)
    .navigationTitle("Instructions Key")
    .onAppear { key = settings?.bricksetKey ?? "" }
  }

  private func save() {
    guard let settings else { return }
    let saved = settings.setBricksetKey(trimmedKey)
    status = saved ? "Key saved." : "Key in use, but it couldn't be saved to the Keychain, so you'll need to enter it again next launch."
  }
}

#Preview(traits: .sampleData) {
  SettingsView()
    .environment(ServiceSettings())
    .environment(CatalogPictureBackfill())
}
