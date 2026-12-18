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

  /// The list as text, or an empty string when there are no sets to list. Every set
  /// gets the first link `storeLinks` gives it (LEGO.com in the US), on its
  /// own line so a message app shows it as a link.
  public static func shareText<Item: WishlistSortable>(for items: [Item], storeLinks: any StoreLinkProvider) -> String {
    let blocks = WishlistOrganizer.sections(for: items, order: .priority).compactMap { section -> String? in
      let setLines = section.items.flatMap { lines(for: $0, storeLinks: storeLinks) }
      guard !setLines.isEmpty else { return nil }
      return ([section.title] + setLines).joined(separator: "\n")
    }
    guard !blocks.isEmpty else { return "" }
    return ([title] + blocks).joined(separator: "\n\n")
  }

  /// A set's line, then its store link when it has one. Nothing for an
  /// entry with neither a number nor a name. The number is the box number
  /// shown in the app ("75316"), so a rare "-2" variant reads back as "-1".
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
