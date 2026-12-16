import Foundation

/// The details a person can edit on a set, so add and edit share one form.
protocol SetDetailsEditable: AnyObject {
  var setNumber: String { get set }
  var name: String { get set }
  var theme: String { get set }
  var pieceCount: Int? { get set }
  var kind: SetKind { get set }
}

extension LegoSet: SetDetailsEditable {}

/// An edit to a set's details that isn't saved yet. Cancelling the form
/// throws it away; saving cleans it up and writes it to the set.
struct SetDetailsDraft: Equatable, Sendable {
  var name = ""
  var setNumber = ""
  var theme = ""
  var pieceCount: Int?
  /// Switching kinds never touches the set's saved rebuild progress.
  var kind = SetKind.project

  init(name: String = "", setNumber: String = "", theme: String = "", pieceCount: Int? = nil, kind: SetKind = .project) {
    self.name = name
    self.setNumber = setNumber
    self.theme = theme
    self.pieceCount = pieceCount
    self.kind = kind
  }

  init(_ set: some SetDetailsEditable) {
    self.init(name: set.name, setNumber: set.setNumber, theme: set.theme, pieceCount: set.pieceCount, kind: set.kind)
  }

  /// A draft filled in from a catalog's details. The theme takes an
  /// existing theme's spelling when it differs only in case. The catalog
  /// doesn't know whether yours is still built, so `kind` is passed in.
  init(_ catalogSet: CatalogSet, existingThemes: [String] = [], kind: SetKind = .project) {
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
  var cleaned: SetDetailsDraft {
    SetDetailsDraft(
      name: name.trimmingCharacters(in: .whitespacesAndNewlines),
      setNumber: Self.cleanedSetNumber(setNumber),
      theme: theme.trimmingCharacters(in: .whitespacesAndNewlines),
      pieceCount: pieceCount.flatMap { $0 > 0 ? $0 : nil },
      kind: kind
    )
  }

  /// A set needs a name; everything else can be filled in later.
  var canSave: Bool { !cleaned.name.isEmpty }

  /// Whether saving would change the set.
  func changes(_ set: some SetDetailsEditable) -> Bool {
    cleaned != SetDetailsDraft(set)
  }

  /// Writes the cleaned draft to the set. Given the draft the form opened
  /// with, writes only the fields the person changed, so a field changed
  /// meanwhile on another device or window isn't put back.
  func apply(to set: some SetDetailsEditable, changedFrom original: SetDetailsDraft? = nil) {
    // A field counts as changed when its text in the form differs from what
    // the form opened with, before cleaning, so an edit that only cleans a
    // value (like "75316-1" to "75316") is still written.
    let cleaned = cleaned
    if original?.name != name { set.name = cleaned.name }
    if original?.setNumber != setNumber { set.setNumber = cleaned.setNumber }
    if original?.theme != theme { set.theme = cleaned.theme }
    if original?.pieceCount != pieceCount { set.pieceCount = cleaned.pieceCount }
    if original?.kind != kind { set.kind = kind }
  }

  /// Writes these values back exactly as they are, without cleaning. Used
  /// to put a set back the way it was when saving it fails.
  func restore(_ set: some SetDetailsEditable) {
    set.name = name
    set.setNumber = setNumber
    set.theme = theme
    set.pieceCount = pieceCount
    // Only when it differs: a kind this build doesn't know reads as a project,
    // and writing that back would replace the stored kind.
    if set.kind != kind { set.kind = kind }
  }


  /// Set numbers are stored as LEGO prints them on the box ("75316"), so a
  /// catalog's variant suffix ("75316-1") is dropped. Text that isn't a set
  /// number, such as "Mixels", is kept as typed.
  static func cleanedSetNumber(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let dash = trimmed.lastIndex(of: "-"), dash != trimmed.startIndex else { return trimmed }
    let base = trimmed[..<dash]
    let suffix = trimmed[trimmed.index(after: dash)...]
    guard !suffix.isEmpty, suffix.allSatisfy(\.isASCIINumber), base.allSatisfy(\.isASCIINumber) else { return trimmed }
    return String(base)
  }

  /// Themes already in use, in name order and without repeats, for picking
  /// one instead of retyping it (and getting a second spelling).
  static func themeChoices(from themes: [String]) -> [String] {
    var seen = Set<String>()
    return themes
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
      .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }
}

private extension Character {
  var isASCIINumber: Bool { isASCII && isNumber }
}
