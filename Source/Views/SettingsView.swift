import SwiftData
import SwiftUI

/// App settings: the Rebrickable key that set lookups need, filling in set
/// pictures from the catalog, and the brick spill toy.
struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @AppStorage(BrickSpillSettings.enabledKey) private var spillEnabled = true

  var body: some View {
    NavigationStack {
      Form {
        Section("Catalog") {
          NavigationLink {
            RebrickableKeyForm()
          } label: {
            LabeledContent("Rebrickable Key", value: settings?.hasRebrickableKey == true ? "Saved" : "Not Set")
          }
        }

        CatalogPictureSection()

        Section {
          Toggle(spillToggleTitle, isOn: $spillEnabled)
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
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 360)
    #endif
  }

  private var spillToggleTitle: String {
    #if os(macOS)
    "Spill Bricks"
    #else
    "Shake to Spill Bricks"
    #endif
  }

  private var spillFooter: String {
    #if os(macOS)
    "Choose View > Spill Bricks to tip a handful of bricks onto the window. Drag them around and fling them. Off while Reduce Motion is on."
    #else
    "Shake your device to tip a handful of bricks onto the screen. Tilt to roll them, and drag or flick them with your finger. Held upright, they fall away. Off while Reduce Motion is on."
    #endif
  }
}

/// Where the Rebrickable API key is entered. Shown from Settings and from
/// a photo lookup that needs it.
struct RebrickableKeyForm: View {
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @State private var key = ""
  @State private var status: String?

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

#Preview {
  SettingsView()
    .environment(ServiceSettings())
    .environment(CatalogPictureBackfill())
    .modelContainer(PreviewSampleData.container())
}
