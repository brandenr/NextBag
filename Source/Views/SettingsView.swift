import SwiftData
import SwiftUI

/// App settings: the Rebrickable key that set lookups need, and filling in
/// set pictures from the catalog.
struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        RebrickableKeySections()
        CatalogPictureSection()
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
}

/// The Rebrickable key on its own page, for a lookup that needs it.
struct RebrickableKeyForm: View {
  var body: some View {
    Form {
      RebrickableKeySections()
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background(BrickPalette.baseplate)
    .navigationTitle("Catalog Key")
  }
}

/// Where the Rebrickable API key is entered, as form sections, so Settings
/// and the key page share them.
struct RebrickableKeySections: View {
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @State private var key = ""
  @State private var status: String?

  private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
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
