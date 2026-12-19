import Foundation
import SwiftData

// CloudKit-backed SwiftData rules: every stored property is optional or has a
// default, every relationship is optional, and nothing is `.unique`. Break one
// and the synced store fails to load (the app then opens a local-only store).

/// One owned set, plus where its rebuild stands.
@Model
public final class LegoSet {
  /// LEGO's set number without the variant suffix, such as "70708". Empty when unknown.
  public var setNumber: String = ""
  public var name: String = ""
  public var theme: String = ""
  public var pieceCount: Int?
  /// Rebuild progress from 0 (still in pieces) to 1 (fully rebuilt). Kept
  /// while the set is a built set, so switching it back restores it.
  public var buildProgress: Double = 0
  /// `SetKind`'s raw value. Read and write it through `kind`.
  public var kindRawValue: String = SetKind.project.rawValue
  public var notes: String = ""
  public var dateAdded: Date = Date.now
  /// Set only on rows created from the owned-set list, so copies that two
  /// devices seeded before they synced can be merged. Nil for sets added by hand.
  public var seedKey: String?
  /// How many numbered bags the set's instructions use; 0 when the set
  /// isn't tracked bag by bag. Added in schema version 2.
  public var bagCount: Int = 0
  /// How many of those bags are built. Read and write it through `setBagsDone`.
  public var bagsDone: Int = 0
  /// Where the set's pieces are kept, such as "Blue bin 3".
  public var storageSpot: String = ""
  /// When the rebuild last moved forward or the build log changed. Nil
  /// until then; the "Recently worked on" order falls back to `dateAdded`.
  public var lastWorkedOn: Date?
  /// `MissingParts` as text. Read and write it through `missingParts`, which
  /// keeps `missingPartList` in step.
  public var missingPartsRaw: String = ""
  /// `MissingMinifigures` as text. Read and write it through
  /// `missingMinifigures`. Added in schema version 4.
  public var missingMinifiguresRaw: String = ""
  /// Instruction booklets found for the set, one "title<TAB>link" a line.
  /// Read and write through `savedBooklets`.
  public var instructionsRaw: String = ""
  /// When instructions were last looked up, so a fill doesn't ask again
  /// for a set that has none. Nil means never.
  public var instructionsCheckedAt: Date?
  /// Typed copies of the three text lists above, added in schema version 5
  /// (issue 38). The accessors write both, but read the text: builds before
  /// version 5 still write only the text, so it's the copy every device
  /// agrees on. A later build reads these once every device writes them.
  /// See `syncTypedLists()`.
  public var missingPartList: [MissingPartCount]?
  public var missingMinifigureList: [MissingPartCount]?
  public var instructionBooklets: [InstructionBooklet]?

  @Relationship(deleteRule: .cascade, inverse: \SetPhoto.legoSet)
  public var photos: [SetPhoto]? = []

  @Relationship(deleteRule: .cascade, inverse: \BuildLogEntry.legoSet)
  public var logEntries: [BuildLogEntry]? = []

  public init(
    setNumber: String,
    name: String,
    theme: String,
    pieceCount: Int? = nil,
    buildProgress: Double = 0,
    kind: SetKind = .project,
    notes: String = "",
    dateAdded: Date = .now,
    seedKey: String? = nil
  ) {
    self.setNumber = setNumber
    self.name = name
    self.theme = theme
    self.pieceCount = pieceCount
    self.buildProgress = buildProgress
    self.kindRawValue = kind.rawValue
    self.notes = notes
    self.dateAdded = dateAdded
    self.seedKey = seedKey
  }

  /// A project set tracks its rebuild; a built set was still built when added.
  public var kind: SetKind {
    get { SetKind(storedValue: kindRawValue) }
    set { kindRawValue = newValue.rawValue }
  }

  /// The pieces the set is missing.
  public var missingParts: MissingParts {
    get { MissingParts(encoded: missingPartsRaw) }
    set {
      let encoded = newValue.encoded
      if encoded != missingPartsRaw { missingPartsRaw = encoded }
      setIfChanged(newValue.entries, at: \.missingPartList)
    }
  }

  /// The minifigures the set no longer has.
  public var missingMinifigures: MissingMinifigures {
    get { MissingMinifigures(encoded: missingMinifiguresRaw) }
    set {
      let encoded = newValue.encoded
      if encoded != missingMinifiguresRaw { missingMinifiguresRaw = encoded }
      setIfChanged(newValue.entries, at: \.missingMinifigureList)
    }
  }

  /// Whether progress moves bag by bag: a new build with its bags counted.
  public var tracksBags: Bool { kind.tracksBags && bagCount > 0 }

  /// Marks how many bags are built and moves the progress bar to match.
  public func setBagsDone(_ done: Int, now: Date = .now) {
    guard bagCount > 0 else { return }
    let clamped = min(max(done, 0), bagCount)
    bagsDone = clamped
    buildProgress = Double(clamped) / Double(bagCount)
    lastWorkedOn = now
  }

  /// Sets how many bags the set has (0 for not counted). A new count keeps the progress the set
  /// already had, rounded down to whole bags. Changing the count isn't
  /// building, so it leaves `lastWorkedOn` alone.
  /// Also called with the same count to bring bags done back in step with
  /// progress changed while the set was another kind.
  public func setBagCount(_ count: Int) {
    let count = max(count, 0)
    if count != bagCount { bagCount = count }
    guard count > 0 else {
      bagsDone = 0
      return
    }
    // A little slack so 0.3 of 10 bags (stored as 0.29999…) reads as 3.
    let whole = Int((buildProgress * Double(count) + 0.000_1).rounded(.down))
    bagsDone = min(max(whole, 0), count)
    buildProgress = Double(bagsDone) / Double(count)
  }

  /// Notes that the rebuild moved, for the "Recently worked on" order.
  public func markWorkedOn(_ now: Date = .now) {
    lastWorkedOn = now
  }

  /// Fills in what this copy of a set lacks from another copy that's about
  /// to be removed, so nothing typed on either is lost: where the pieces
  /// are kept, missing pieces and minifigures, saved instructions, bag
  /// count and when it was last worked on.
  public func takeDetailsMissing(from other: LegoSet) {
    if storageSpot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { storageSpot = other.storageSpot }
    let missing = missingParts.merged(with: other.missingParts)
    if missing != missingParts { missingParts = missing }
    let figures = missingMinifigures.merged(with: other.missingMinifigures)
    if figures != missingMinifigures { missingMinifigures = figures }
    if instructionsRaw.isEmpty, !other.instructionsRaw.isEmpty {
      instructionsRaw = other.instructionsRaw
      syncTypedLists()
      instructionsCheckedAt = other.instructionsCheckedAt
    } else if instructionsCheckedAt == nil {
      instructionsCheckedAt = other.instructionsCheckedAt
    }
    if kind.tracksBags, bagCount == 0, other.bagCount > 0 { setBagCount(other.bagCount) }
    if let theirs = other.lastWorkedOn, theirs > (lastWorkedOn ?? .distantPast) { lastWorkedOn = theirs }
  }

  /// Forgets booklets found for an earlier set number, so the right ones
  /// can be looked up for the new number.
  public func clearSavedInstructions() {
    if !instructionsRaw.isEmpty { instructionsRaw = "" }
    syncTypedLists()
    if instructionsCheckedAt != nil { instructionsCheckedAt = nil }
  }

  /// The instruction booklets saved with the set.
  public var savedBooklets: [InstructionBooklet] {
    get { InstructionBooklet.decodeList(instructionsRaw) }
    set {
      instructionsRaw = InstructionBooklet.encodeList(newValue)
      // From the text, which drops what it can't hold (an http link, say).
      setIfChanged(savedBooklets, at: \.instructionBooklets)
    }
  }

  /// Build log entries newest first.
  public var sortedLogEntries: [BuildLogEntry] {
    (logEntries ?? []).sorted { $0.loggedAt > $1.loggedAt }
  }

  /// Photos newest first. Use this rather than `photos`, which CloudKit requires to be optional.
  public var sortedPhotos: [SetPhoto] {
    (photos ?? []).sorted { $0.dateTaken > $1.dateTaken }
  }
}

extension LegoSet: SetSortable {}

/// A photo of a set, a chunk of one, or a printed piece. Stored outside the
/// database file, which CloudKit uploads as an asset in the user's iCloud storage.
@Model
public final class SetPhoto {
  @Attribute(.externalStorage)
  public var imageData: Data = Data()
  public var caption: String = ""
  public var dateTaken: Date = Date.now
  public var legoSet: LegoSet?

  public init(imageData: Data, caption: String = "", dateTaken: Date = .now) {
    self.imageData = imageData
    self.caption = caption
    self.dateTaken = dateTaken
  }
}
