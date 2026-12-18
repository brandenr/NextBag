import Foundation

/// The details a person can edit on a set, so add and edit share one form.
public nonisolated protocol SetDetailsEditable: AnyObject {
  var setNumber: String { get set }
  var name: String { get set }
  var theme: String { get set }
  var pieceCount: Int? { get set }
  var kind: SetKind { get set }
  /// Where the pieces are kept.
  var storageSpot: String { get set }
  /// How many numbered bags a new build has; 0 when not counted.
  var bagCount: Int { get }
  /// Changes the bag count, keeping the bags-done count in step.
  func setBagCount(_ count: Int)
  /// Forgets instructions found for the set's earlier number.
  func clearSavedInstructions()
}

public nonisolated extension SetDetailsEditable {
  var storageSpot: String {
    get { "" }
    set {}
  }

  var bagCount: Int { 0 }

  func setBagCount(_ count: Int) {}

  func clearSavedInstructions() {}
}

extension LegoSet: SetDetailsEditable {}

/// An edit to a set's details that isn't saved yet. Cancelling the form
/// throws it away; saving cleans it up and writes it to the set.
public nonisolated struct SetDetailsDraft: Equatable, Sendable {
  public var name = ""
  public var setNumber = ""
  public var theme = ""
  public var pieceCount: Int?
  /// Switching kinds never touches the set's saved rebuild progress.
  public var kind = SetKind.project
  public var storageSpot = ""
  /// Bags in a new build; nil when not counted. Kept when the kind changes,
  /// like the rebuild progress.
  public var bagCount: Int?

  public init(
    name: String = "",
    setNumber: String = "",
    theme: String = "",
    pieceCount: Int? = nil,
    kind: SetKind = .project,
    storageSpot: String = "",
    bagCount: Int? = nil
  ) {
    self.name = name
    self.setNumber = setNumber
    self.theme = theme
    self.pieceCount = pieceCount
    self.kind = kind
    self.storageSpot = storageSpot
    self.bagCount = bagCount
  }

  public init(_ set: some SetDetailsEditable) {
    self.init(
      name: set.name,
      setNumber: set.setNumber,
      theme: set.theme,
      pieceCount: set.pieceCount,
      kind: set.kind,
      storageSpot: set.storageSpot,
      bagCount: set.bagCount > 0 ? set.bagCount : nil
    )
  }

  /// Most bags a set can be given; real sets top out around 40.
  public static let maximumBags = 99

  /// A draft filled in from a catalog's details. The theme takes an
  /// existing theme's spelling when it differs only in case. The catalog
  /// doesn't know whether yours is still built, so `kind` is passed in.
  public init(_ catalogSet: CatalogSet, existingThemes: [String] = [], kind: SetKind = .project) {
    let theme = existingThemes.first { $0.caseInsensitiveCompare(catalogSet.theme) == .orderedSame } ?? catalogSet.theme
    self.init(
      name: catalogSet.name,
      setNumber: Self.cleanedSetNumber(catalogSet.setNumber),
      theme: theme,
      pieceCount: catalogSet.pieceCount,
      kind: kind
    )
  }

  /// The draft as it will be saved: text trimmed, catalog variant suffix
  /// dropped from the set number, and an impossible piece count cleared.
  public var cleaned: SetDetailsDraft {
    SetDetailsDraft(
      name: name.trimmingCharacters(in: .whitespacesAndNewlines),
      setNumber: Self.cleanedSetNumber(setNumber),
      theme: theme.trimmingCharacters(in: .whitespacesAndNewlines),
      pieceCount: pieceCount.flatMap { $0 > 0 ? $0 : nil },
      kind: kind,
      storageSpot: storageSpot.trimmingCharacters(in: .whitespacesAndNewlines),
      bagCount: bagCount.flatMap { $0 > 0 ? min($0, Self.maximumBags) : nil }
    )
  }

  /// A set needs a name; everything else can be filled in later.
  public var canSave: Bool { !cleaned.name.isEmpty }

  /// Whether saving would change the set.
  public func changes(_ set: some SetDetailsEditable) -> Bool {
    cleaned != SetDetailsDraft(set)
  }

  /// Writes the cleaned draft to the set. Given the draft the form opened
  /// with, writes only the fields the person changed, so a field changed
  /// meanwhile on another device or window isn't put back.
  public func apply(to set: some SetDetailsEditable, changedFrom original: SetDetailsDraft? = nil) {
    // A field counts as changed when its text in the form differs from what
    // the form opened with, before cleaning, so an edit that only cleans a
    // value (like "75316-1" to "75316") is still written.
    let cleaned = cleaned
    if original?.name != name { set.name = cleaned.name }
    if original?.setNumber != setNumber, set.setNumber != cleaned.setNumber {
      set.setNumber = cleaned.setNumber
      // Booklets found for the old number belong to another set.
      set.clearSavedInstructions()
    }
    if original?.theme != theme { set.theme = cleaned.theme }
    if original?.pieceCount != pieceCount { set.pieceCount = cleaned.pieceCount }
    if original?.kind != kind { set.kind = kind }
    if original?.storageSpot != storageSpot { set.storageSpot = cleaned.storageSpot }
    // The bag field only shows for a new build; a count left over from
    // trying that kind mustn't round a project's progress to whole bags.
    // Switching back to a new build also brings bags done in step with
    // progress changed while it was a project, even with the count unchanged.
    if kind.tracksBags, original?.bagCount != bagCount || original?.kind != kind {
      set.setBagCount(cleaned.bagCount ?? 0)
    }
  }

  /// Writes these values back exactly as they are, without cleaning. Used
  /// to put a set back the way it was when saving it fails.
  public func restore(_ set: some SetDetailsEditable) {
    set.name = name
    set.setNumber = setNumber
    set.theme = theme
    set.pieceCount = pieceCount
    // Only when it differs: a kind this build doesn't know reads as a project,
    // and writing that back would replace the stored kind.
    if set.kind != kind { set.kind = kind }
    set.storageSpot = storageSpot
    if set.bagCount != (bagCount ?? 0) { set.setBagCount(bagCount ?? 0) }
  }


  /// The name a set gets when it's added with only its number, such as
  /// "Set 21335". A catalog fill treats it as empty, so the real name replaces it.
  public static func placeholderName(forSetNumber setNumber: String) -> String {
    "Set \(cleanedSetNumber(setNumber))"
  }

  /// Set numbers are stored as LEGO prints them on the box ("75316"), so a
  /// catalog's variant suffix ("75316-1") is dropped. Text that isn't a set
  /// number, such as "Mixels", is kept as typed.
  public static func cleanedSetNumber(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let dash = trimmed.lastIndex(of: "-"), dash != trimmed.startIndex else { return trimmed }
    let base = trimmed[..<dash]
    let suffix = trimmed[trimmed.index(after: dash)...]
    guard !suffix.isEmpty, suffix.allSatisfy(\.isASCIINumber), base.allSatisfy(\.isASCIINumber) else { return trimmed }
    return String(base)
  }

  /// A set number as catalogs such as Brickset and BrickLink key it, with a
  /// variant suffix ("75316-1"). People usually type the box number, so one
  /// without a numeric suffix gets "-1" ("comcon012-1" keeps its own). Nil
  /// for text that can't be a set number (blank, spaces or a slash).
  public static func catalogSetNumber(_ raw: String) -> String? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(where: \.isWhitespace) else { return nil }
    if let dash = trimmed.lastIndex(of: "-"), dash != trimmed.startIndex {
      let suffix = trimmed[trimmed.index(after: dash)...]
      if !suffix.isEmpty, suffix.allSatisfy(\.isNumber) { return trimmed }
    }
    return "\(trimmed)-1"
  }

  /// Themes already in use, in name order and without repeats, for picking
  /// one instead of retyping it (and getting a second spelling).
  public static func themeChoices(from themes: [String]) -> [String] {
    var seen = Set<String>()
    return themes
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
      .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }
}

private nonisolated extension Character {
  var isASCIINumber: Bool { isASCII && isNumber }
}
