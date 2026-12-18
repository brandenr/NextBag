import NextBagKit
import SwiftUI

/// Where a service's API key is entered. Shown from Settings and from any
/// screen that needs the key, such as a photo lookup or a set's instructions.
struct ServiceKeyForm: View {
  let service: ServiceKey
  @Environment(ServiceSettings.self) private var settings: ServiceSettings?
  @State private var key = ""
  @State private var status: LocalizedStringResource?

  init(_ service: ServiceKey) {
    self.service = service
  }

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
          .disabled(trimmedKey.isEmpty || trimmedKey == settings?.key(for: service))
        if settings?.hasKey(service) == true {
          Button("Remove Key", role: .destructive, action: remove)
        }
        if let status {
          Text(status)
            .font(.footnote)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      } header: {
        Text(service.serviceName)
      } footer: {
        Text(service.explanation)
      }

      Section {
        Link(destination: service.signUpURL) {
          Text(service.linkTitle)
        }
      } footer: {
        if let note = service.linkNote {
          Text(note)
        }
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background(BrickPalette.baseplate)
    .navigationTitle(Text(service.formTitle))
    .onAppear { key = settings?.key(for: service) ?? "" }
  }

  private func save() {
    guard let settings else { return }
    let saved = settings.setKey(trimmedKey, for: service)
    status = saved ? "Key saved." : "Key in use, but it couldn't be saved to the Keychain, so you'll need to enter it again next launch."
  }

  private func remove() {
    if settings?.setKey("", for: service) == true {
      key = ""
      status = "Key removed."
    } else {
      status = "The key couldn't be removed from the Keychain. Try again."
    }
  }
}

/// What the key form and Settings say about each service.
extension ServiceKey {
  /// The Settings row that opens the form.
  var rowTitle: LocalizedStringResource {
    switch self {
    case .rebrickable: "Rebrickable Key"
    case .brickset: "Brickset Key"
    }
  }

  var formTitle: LocalizedStringResource {
    switch self {
    case .rebrickable: "Catalog Key"
    case .brickset: "Instructions & Prices Key"
    }
  }

  /// The service's own name.
  var serviceName: LocalizedStringResource {
    switch self {
    case .rebrickable: "Rebrickable"
    case .brickset: "Brickset"
    }
  }

  var explanation: LocalizedStringResource {
    switch self {
    case .rebrickable:
      "Set details and finding sets from photographed pieces come from Rebrickable, which needs a free API key. Sign in at rebrickable.com, open your account settings, choose API, and generate a key. The key syncs to your other devices through iCloud Keychain."
    case .brickset:
      "Instruction booklets and LEGO.com retail prices come from Brickset, which needs a free API key. Sign in at brickset.com and request a key; the API page below explains how. The key is kept in the Keychain on this device and syncs to your other devices through iCloud Keychain."
    }
  }

  var linkTitle: LocalizedStringResource {
    switch self {
    case .rebrickable: "Open Rebrickable"
    case .brickset: "Open Brickset"
    }
  }

  /// Where the user gets a key.
  var signUpURL: URL {
    switch self {
    case .rebrickable: URL(string: "https://rebrickable.com/api/")!
    case .brickset: URL(string: "https://brickset.com/article/52664/api-version-3-documentation")!
    }
  }

  /// A line under the link, where there's more to say.
  var linkNote: LocalizedStringResource? {
    switch self {
    case .rebrickable: "Recognizing pieces in a photo uses Brickognize, which needs no key."
    case .brickset: nil
    }
  }
}

#Preview {
  NavigationStack {
    ServiceKeyForm(.rebrickable)
  }
  .environment(ServiceSettings())
}
