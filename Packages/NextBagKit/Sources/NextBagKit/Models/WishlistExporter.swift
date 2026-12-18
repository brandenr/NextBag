import Foundation

/// The wishlist as plain text to share with family or friends as gift ideas
/// (issue 31): a title, then the sets grouped by priority, most wanted
/// first, each with one store link. Needs no shared iCloud collection.
///
/// Each set's line reads like the importer's lines ("75316 Mandalorian
/// Starfighter"), so the list can also be pasted into Add Sets.
public nonisolated enum WishlistExporter {
  /// The shared list's title, also used for the share sheet's subject.
  public static var title: String {
    String(localized: "My LEGO Wishlist", bundle: .module)
  }

  /// The list as text, or an empty string when there are no sets. Every set
  /// gets the first link `storeLinks` gives it (LEGO.com in the US), on its
  /// own line so a message app shows it as a link.
  public static func shareText<Item: WishlistSortable>(for items: [Item], storeLinks: any StoreLinkProvider) -> String {
    let sections = WishlistOrganizer.sections(for: items, order: .priority)
    guard !sections.isEmpty else { return "" }
    let blocks = sections.map { section in
      ([section.title] + section.items.flatMap { lines(for: $0, storeLinks: storeLinks) })
        .joined(separator: "\n")
    }
    return ([title] + blocks).joined(separator: "\n\n")
  }

  /// A set's line, then its store link when it has one. Nothing for an
  /// entry with neither a number nor a name.
  static func lines(for item: some WishlistSortable, storeLinks: any StoreLinkProvider) -> [String] {
    let number = SetDetailsDraft.cleanedSetNumber(item.setNumber)
    let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let label = [number, name].filter { !$0.isEmpty }.joined(separator: " ")
    guard !label.isEmpty else { return [] }
    let setLine = "• \(label)"
    guard let link = storeLinks.links(forSetNumber: item.setNumber, name: item.name).first else { return [setLine] }
    return [setLine, "  \(link.url.absoluteString)"]
  }
}
