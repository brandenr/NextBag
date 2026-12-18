import NextBagKit
import SwiftUI

/// "Where to Buy" on a set page: a brick button for each store that opens
/// the set there, so prices are checked on the store's own
/// site. Left out when the set gives no store anything to look for.
struct StoreLinksSection: View {
  let setNumber: String
  let name: String

  @Environment(\.services) private var services

  var body: some View {
    let links = services.storeLinks.links(forSetNumber: setNumber, name: name)
    if !links.isEmpty {
      Section {
        // Brick-styled buttons, so a tap opens only the store it lands on.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
          ForEach(links) { link in
            StoreLinkButton(link: link)
              .buttonStyle(.brick(.blue))
          }
        }
        .padding(.vertical, 4)
      } header: {
        Text("Where to Buy")
      } footer: {
        Text("Each store opens its own site or app, so you can check its price and stock there.")
      }
    }
  }
}

/// "Where to Buy" as a menu, for a row's context menu.
struct StoreLinksMenu: View {
  let setNumber: String
  let name: String

  @Environment(\.services) private var services

  var body: some View {
    let links = services.storeLinks.links(forSetNumber: setNumber, name: name)
    if !links.isEmpty {
      Menu("Where to Buy", systemImage: "cart") {
        ForEach(links) { link in
          StoreLinkButton(link: link)
        }
      }
    }
  }
}

/// Opens one store link through the environment's `openURL`, so the system
/// picks the browser or the store's own app.
struct StoreLinkButton: View {
  let link: StoreLink

  @Environment(\.openURL) private var openURL

  var body: some View {
    Button {
      openURL(link.url)
    } label: {
      // Store names are brand names, shown as they are.
      Label(link.storeName, systemImage: link.kind == .search ? "magnifyingglass" : "arrow.up.right.square")
        .frame(maxWidth: .infinity)
    }
    .accessibilityAddTraits(.isLink)
    .accessibilityHint(hint)
    .help(hint)
  }

  private var hint: String {
    switch link.kind {
    case .search: String(localized: "Searches \(link.storeName) for this set")
    case .productPage: String(localized: "Opens this set's page on \(link.storeName)")
    }
  }
}

#Preview(traits: .sampleData) {
  Form {
    StoreLinksSection(setNumber: "75316-1", name: "Mandalorian Starfighter")
  }
  .formStyle(.grouped)
}
