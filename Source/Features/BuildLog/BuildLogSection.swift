import Foundation
import OSLog
import PhotosUI
import SwiftData
import SwiftUI

/// The set page's build log: dated notes, each with an optional photo, so
/// you can see what you did last time you sat down with the set.
///
/// Place it inside a `Form`; it adds one section. Adding an entry calls
/// `onAdd`, and the page presents `BuildLogComposer` itself, never from
/// inside this section, because a sheet presented from a form row closes as
/// soon as the row redraws.
struct BuildLogSection: View {
  @Bindable var set: LegoSet
  var onAdd: () -> Void
  @Environment(\.modelContext) private var modelContext
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?

  /// Entries shown before "Show all".
  static let collapsedCount = 3
  @State private var showsAll = false

  var body: some View {
    Section {
      let entries = set.sortedLogEntries.filter { pendingDeletes?.isHidden($0.persistentModelID) != true }
      if entries.isEmpty {
        Text("No sessions logged yet.")
          .foregroundStyle(BrickPalette.inkSecondary)
      } else {
        ForEach(showsAll ? entries : Array(entries.prefix(Self.collapsedCount))) { entry in
          BuildLogRow(entry: entry)
            .contextMenu {
              Button("Delete Entry", systemImage: "trash", role: .destructive) { delete(entry) }
            }
        }
        .onDelete { offsets in
          let shown = showsAll ? entries : Array(entries.prefix(Self.collapsedCount))
          offsets.map { shown[$0] }.forEach(delete)
        }
        if entries.count > Self.collapsedCount {
          Button(showsAll ? "Show Fewer" : "Show All \(entries.count)") { showsAll.toggle() }
            .buttonStyle(.borderless)
        }
      }
      Button("Log a Session", systemImage: "square.and.pencil", action: onAdd)
        .buttonStyle(.brick(.yellow))
        .padding(.vertical, 4)
    } header: {
      Text("Build Log")
    } footer: {
      if let last = set.lastWorkedOn {
        Text("Last worked on \(last.formatted(.relative(presentation: .named))).")
      }
    }
  }

  /// Hides the entry with Undo offered for a few seconds, then deletes it.
  private func delete(_ entry: BuildLogEntry) {
    guard let pendingDeletes else {
      modelContext.deleteAndSave([entry], describing: "a build log entry")
      return
    }
    pendingDeletes.schedule("Entry deleted", hiding: [entry.persistentModelID]) {
      modelContext.deleteAndSave([entry], describing: "a build log entry")
    }
  }
}

private struct BuildLogRow: View {
  let entry: BuildLogEntry

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      if entry.imageData != nil {
        // Decoded small and off the main actor, like set photos: decoding
        // each full-size photo here stalled the set page as it opened.
        StoredImage(id: entry.persistentModelID, thumbnailEdge: 56, cornerRadius: 8) { entry.imageData }
          .frame(width: 56, height: 56)
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(entry.loggedAt, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
          .font(.brick(.caption, weight: .bold))
          .foregroundStyle(BrickPalette.inkSecondary)
        if !entry.note.isEmpty {
          Text(entry.note)
            .foregroundStyle(BrickPalette.ink)
        } else if entry.imageData != nil {
          Text("Photo")
            .foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
  }
}

/// Writes a new build log entry: a note and an optional photo. Saving also
/// marks the set as worked on now, for the "Recently worked on" sort.
struct BuildLogComposer: View {
  let set: LegoSet
  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss
  @Environment(\.displayScale) private var displayScale
  @State private var note = ""
  @State private var pickedPhoto: PhotosPickerItem?
  @State private var photoData: Data?
  /// The picked photo decoded once for the preview. Decoding `photoData`
  /// in the body redid it on every keystroke in the note.
  @State private var preview: Image?
  @State private var isLoadingPhoto = false
  @State private var errorMessage: String?

  private var canSave: Bool {
    !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || photoData != nil
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("What did you do?") {
          TextField("Finished bag 3, sorted the gray pieces…", text: $note, axis: .vertical)
            .lineLimit(3...10)
        }
        Section {
          if photoData != nil, let preview {
            preview
              .resizable()
              .scaledToFit()
              .frame(maxHeight: 220)
              .clipShape(.rect(cornerRadius: 10))
          }
          HStack(spacing: 14) {
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
              Label(photoData == nil ? "Add Photo" : "Change Photo", systemImage: "photo.badge.plus")
            }
            .buttonStyle(.brick(.blue))
            // One photo at a time: a second pick or a remove during a load
            // would be undone when the load finishes.
            .disabled(isLoadingPhoto)
            if photoData != nil {
              Button("Remove", systemImage: "xmark", role: .destructive) {
                photoData = nil
                preview = nil
              }
                .buttonStyle(.borderless)
                .disabled(isLoadingPhoto)
            }
            if isLoadingPhoto { BrickBuildingIndicator() }
          }
          .padding(.vertical, 4)
        } header: {
          Text("Photo")
        }
        if let errorMessage {
          Text(errorMessage)
            .foregroundStyle(BrickPalette.danger)
            .font(.footnote)
        }
      }
      .formStyle(.grouped)
      .navigationTitle("Log a Session")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save)
            .disabled(!canSave || isLoadingPhoto)
        }
      }
      .onChange(of: pickedPhoto) { _, item in
        guard let item else { return }
        Task { await load(item) }
      }
    }
  }

  private func load(_ item: PhotosPickerItem) async {
    isLoadingPhoto = true
    defer {
      isLoadingPhoto = false
      pickedPhoto = nil
    }
    errorMessage = nil
    if let data = try? await item.loadTransferable(type: Data.self),
       let prepared = await Self.preparedForStorage(data) {
      photoData = prepared.jpeg
      preview = Image(decorative: prepared.preview.cgImage, scale: displayScale)
    } else {
      errorMessage = "That photo couldn't be loaded."
    }
  }

  private struct PreparedPhoto: Sendable {
    var jpeg: Data
    var preview: DecodedImage
  }

  /// The photo shrunk for storage, and a small copy for the preview, both
  /// made off the main actor.
  @concurrent
  nonisolated private static func preparedForStorage(_ data: Data) async -> PreparedPhoto? {
    guard let jpeg = ImageDownscaler.jpeg(from: data, maxEdge: ImageDownscaler.storageEdge),
          let preview = ImageDownscaler.image(from: jpeg, maxEdge: previewEdge) else { return nil }
    return PreparedPhoto(jpeg: jpeg, preview: DecodedImage(preview))
  }

  /// Pixels along the preview's longest edge: 220 points tall at up to 3x.
  private nonisolated static let previewEdge = 660

  private func save() {
    guard !set.isDeleted, set.modelContext != nil else {
      dismiss()
      return
    }
    let entry = BuildLogEntry(note: note.trimmingCharacters(in: .whitespacesAndNewlines), imageData: photoData)
    modelContext.insert(entry)
    entry.legoSet = set
    let previous = set.lastWorkedOn
    set.markWorkedOn(entry.loggedAt)
    do {
      try modelContext.save()
      dismiss()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving a build log entry failed: \(error.localizedDescription, privacy: .public)")
      modelContext.delete(entry)
      set.lastWorkedOn = previous
      errorMessage = "The entry couldn't be saved. Try again."
    }
  }
}
