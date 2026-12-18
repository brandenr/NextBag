import NextBagKit
import SwiftUI

/// A catalog set's picture and facts: name, number, theme, pieces and year.
struct CatalogSetSummarySection: View {
  let catalogSet: CatalogSet

  var body: some View {
    Section {
      CatalogThumbnail(url: catalogSet.imageURL, edge: 220)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
      SetFactRows(
        name: catalogSet.name,
        setNumber: SetDetailsDraft.cleanedSetNumber(catalogSet.setNumber),
        theme: catalogSet.theme,
        pieceCount: catalogSet.pieceCount
      )
      LabeledContent("Year") {
        if let year = catalogSet.year {
          Text(String(year)).monospacedDigit()
        } else {
          Text("Unknown").foregroundStyle(BrickPalette.inkSecondary)
        }
      }
    } header: {
      Text("Set")
    }
  }
}

/// Whether the collection has a catalog set, with Add to Collection when it
/// doesn't (Got It when the set is on the wishlist) and Open Your Set when
/// it does.
struct CatalogSetCollectionSection: View {
  /// The collection's copy of the set, if it has one.
  let ownedSet: LegoSet?
  /// Whether the wishlist has the set, so adding it moves it off the list.
  let isWished: Bool
  /// Counts adds; each change bursts bricks around the status.
  let adds: Int
  let onAdd: () -> Void
  /// Nil leaves Open Your Set out.
  let onOpen: ((LegoSet) -> Void)?

  var body: some View {
    Section {
      // One row for both states, so the burst plays as the set is added.
      HStack {
        if ownedSet != nil {
          BrickTag("In your sets", color: .yellow)
        } else {
          Group {
            if isWished {
              Text("On your wishlist, not in your sets yet.")
            } else {
              Text("Not in your sets yet.")
            }
          }
          .font(.callout)
          .foregroundStyle(BrickPalette.inkSecondary)
        }
        Spacer(minLength: 0)
      }
      .brickBurst(trigger: adds)

      if let ownedSet {
        if let onOpen {
          Button("Open Your Set", systemImage: "arrow.forward.circle") { onOpen(ownedSet) }
            .buttonStyle(.brick(.blue))
            .padding(.vertical, 4)
        }
      } else if isWished {
        Button("Got It", systemImage: "gift", action: onAdd)
          .buttonStyle(.brick(.green))
          .padding(.vertical, 4)
          .accessibilityHint("Adds the set to your sets and takes it off your wishlist")
      } else {
        Button("Add to Collection", systemImage: "plus", action: onAdd)
          .buttonStyle(.brick(.green))
          .padding(.vertical, 4)
      }
    } header: {
      Text("Your Collection")
    }
  }
}

/// Whether the set is on the wishlist, with Add, Edit and Remove.
struct CatalogSetWishlistSection: View {
  /// The wishlist's entry for the set, if it has one.
  let entry: WishlistItem?
  let onAdd: () -> Void
  let onEdit: (WishlistItem) -> Void
  let onRemove: (WishlistItem) -> Void

  var body: some View {
    Section {
      if let entry {
        HStack {
          WishlistPriorityTag(priority: entry.priority)
          Spacer(minLength: 0)
        }
        let note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
          Text(note)
            .font(.callout)
            .foregroundStyle(BrickPalette.inkSecondary)
        }
        Button("Edit Wishlist Note", systemImage: "square.and.pencil") { onEdit(entry) }
        Button("Remove from Wishlist", systemImage: "star.slash", role: .destructive) { onRemove(entry) }
      } else {
        Button("Add to Wishlist", systemImage: "star", action: onAdd)
          .buttonStyle(.brick(.yellow))
          .padding(.vertical, 4)
      }
    } header: {
      Text("Wishlist")
    }
  }
}
