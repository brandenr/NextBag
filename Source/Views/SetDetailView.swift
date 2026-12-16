import OSLog
import PhotosUI
import SwiftData
import SwiftUI

struct SetDetailView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(PendingDeletes.self) private var pendingDeletes: PendingDeletes?
  @Bindable var set: LegoSet
  @State private var pickedPhotos: [PhotosPickerItem] = []
  @State private var photoError: String?
  @State private var isLoadingPhotos = false
  /// Counts saves, so each one sets off a brick burst.
  @State private var photoSaves = 0
  @State private var isEditingDetails = false
  @State private var viewingPhoto: SetPhoto?
  /// Wide enough for the photos to get their own column, as on an iPad or Mac.
  @State private var isWide = false

  /// Room for two readable columns side by side.
  nonisolated private static let twoColumnWidth: CGFloat = 720
  private static let photoEdge: CGFloat = 110

  /// Newest first, leaving out photos waiting to be deleted.
  private var shownPhotos: [SetPhoto] {
    self.set.sortedPhotos.filter { pendingDeletes?.isHidden($0.persistentModelID) != true }
  }

  var body: some View {
    Group {
      if isWide {
        HStack(alignment: .top, spacing: 0) {
          form {
            progressSection
            detailsSection
            notesSection
          }
          form {
            photosSection
          }
        }
      } else {
        form {
          progressSection
          detailsSection
          notesSection
          photosSection
        }
      }
    }
    .onGeometryChange(for: Bool.self) { $0.size.width >= Self.twoColumnWidth } action: { isWide = $0 }
    .background(BrickPalette.baseplate)
    .navigationTitle(set.name)
    .onChange(of: pickedPhotos) { _, items in
      guard !items.isEmpty else { return }
      Task { await addPhotos(items) }
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("Edit", systemImage: "pencil") { isEditingDetails = true }
          .help("Edit the set's name, number, theme and kind")
      }
    }
    .sheet(isPresented: $isEditingDetails) {
      SetEditorView(mode: .edit(set))
    }
    .photoViewer(item: $viewingPhoto) { photo in
      PhotoViewer(photo: photo, isCover: set.isChosenCover(photo), onToggleCover: { toggleCover(photo) }) {
        viewingPhoto = nil
        delete(photo)
      }
    }
    .onDisappear(perform: trimNotes)
  }

  private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    Form { content() }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
  }

  private var progressSection: some View {
    Section {
      SetProgressPanel(set: set)
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
        .listRowBackground(Color.clear)
    }
  }

  private var detailsSection: some View {
    Section {
      LabeledContent("Name", value: set.name)
      LabeledContent("Set number") {
        if set.setNumber.isEmpty {
          Text("Unknown").foregroundStyle(BrickPalette.inkSecondary)
        } else {
          Text(set.setNumber).monospacedDigit()
        }
      }
      LabeledContent("Theme") {
        if set.theme.isEmpty {
          Text("None").foregroundStyle(BrickPalette.inkSecondary)
        } else {
          BrickTag(theme: set.theme)
        }
      }
      LabeledContent("Pieces") {
        if let pieceCount = set.pieceCount {
          Text(pieceCount, format: .number).monospacedDigit()
        } else {
          Text("Unknown").foregroundStyle(BrickPalette.inkSecondary)
        }
      }
      LabeledContent("Kind", value: set.kind.title)
    } header: {
      Text("Set")
    }
  }

  private var notesSection: some View {
    Section("Notes") {
      TextField("Missing pieces, bags done, where it's stored…", text: $set.notes, axis: .vertical)
        .lineLimit(3...8)
    }
  }

  private var photosSection: some View {
    Section {
      let photos = shownPhotos
      if photos.isEmpty {
        Text("No photos yet.")
          .foregroundStyle(BrickPalette.inkSecondary)
      } else {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.photoEdge), spacing: 8)], spacing: 8) {
          ForEach(photos) { photo in
            photoTile(photo)
          }
        }
      }
      HStack(spacing: 14) {
        PhotosPicker(selection: $pickedPhotos, maxSelectionCount: 10, matching: .images) {
          Label("Add Photos", systemImage: "photo.badge.plus")
        }
        .buttonStyle(.brick(.blue))
        .disabled(isLoadingPhotos)
        .brickBurst(trigger: photoSaves)
        if isLoadingPhotos {
          BrickBuildingIndicator()
        }
      }
      .padding(.vertical, 4)
      if let photoError {
        Text(photoError)
          .foregroundStyle(BrickPalette.danger)
          .font(.footnote)
      }
    } header: {
      Text("Photos")
    } footer: {
      if !shownPhotos.isEmpty {
        Text("Tap a photo to see it full size, or to make it the set's cover.")
      }
    }
  }

  private func photoTile(_ photo: SetPhoto) -> some View {
    // Plain style, so a tap opens only this photo: buttons sharing a form
    // row with the default style all fire together.
    Button { viewingPhoto = photo } label: {
      SetPhotoImage(photo: photo, thumbnailEdge: Self.photoEdge)
        .frame(width: Self.photoEdge, height: Self.photoEdge)
        .overlay(alignment: .topLeading) {
          if set.isChosenCover(photo) {
            BrickTag("Cover", color: .yellow)
              .padding(6)
              .accessibilityHidden(true)
          }
        }
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityHint("Shows the photo full size")
    .contextMenu {
      let isCover = set.isChosenCover(photo)
      Button(isCover ? "Stop Using as Cover" : "Use as Cover", systemImage: isCover ? "star.slash" : "star") {
        toggleCover(photo)
      }
      Button("Delete Photo", systemImage: "trash", role: .destructive) { delete(photo) }
    }
  }

  private func toggleCover(_ photo: SetPhoto) {
    set.chooseCover(set.isChosenCover(photo) ? nil : photo)
    do {
      try modelContext.save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving the cover photo failed: \(error.localizedDescription, privacy: .public)")
      modelContext.rollback()
      photoError = "The cover couldn't be saved. Try again."
    }
  }

  /// Hides the photo with Undo offered for a few seconds, then deletes it.
  private func delete(_ photo: SetPhoto) {
    guard let pendingDeletes else {
      modelContext.deleteAndSave([photo], describing: "a photo")
      return
    }
    pendingDeletes.schedule("Photo deleted", hiding: [photo.persistentModelID]) {
      modelContext.deleteAndSave([photo], describing: "a photo")
    }
  }

  private func addPhotos(_ items: [PhotosPickerItem]) async {
    pickedPhotos = []
    photoError = nil
    isLoadingPhotos = true
    defer { isLoadingPhotos = false }
    var failures = 0
    var added: [SetPhoto] = []
    for item in items {
      do {
        // Stored downscaled: a full-size camera photo is several MB that
        // every device would download through iCloud.
        if let data = try await item.loadTransferable(type: Data.self),
           let stored = await Self.preparedForStorage(data) {
          guard isSetStillHere else { break }
          let photo = SetPhoto(imageData: stored)
          modelContext.insert(photo)
          photo.legoSet = set
          added.append(photo)
        } else {
          failures += 1
        }
      } catch {
        failures += 1
      }
    }
    if failures > 0 { reportPhotoFailures(failures) }
    guard !added.isEmpty else { return }
    // Deleted (here, or on another device) while photos loaded: drop the
    // photos rather than save them onto a set that's gone.
    guard isSetStillHere else {
      for photo in added { modelContext.delete(photo) }
      return
    }
    // Saved now so each photo has its lasting ID before it can be deleted
    // with Undo, which hides photos by ID.
    do {
      try modelContext.save()
      photoSaves += 1
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving photos failed: \(error.localizedDescription, privacy: .public)")
      for photo in added { modelContext.delete(photo) }
      photoError = "The photos couldn't be saved. Try again."
    }
  }

  /// A saved delete detaches the set rather than marking it deleted.
  private var isSetStillHere: Bool { !set.isDeleted && set.modelContext != nil }

  private func reportPhotoFailures(_ failures: Int) {
    photoError = failures == 1 ? "One photo couldn't be loaded." : "\(failures) photos couldn't be loaded."
  }

  @concurrent
  nonisolated private static func preparedForStorage(_ data: Data) async -> Data? {
    ImageDownscaler.jpeg(from: data, maxEdge: ImageDownscaler.storageEdge)
  }

  private func trimNotes() {
    // The set may have been deleted while it was on screen.
    guard !set.isDeleted else { return }
    let trimmed = set.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed != set.notes { set.notes = trimmed }
  }
}

#Preview {
  let container = PreviewSampleData.container()
  NavigationStack {
    if let set = try? container.mainContext.fetch(FetchDescriptor<LegoSet>()).first {
      SetDetailView(set: set)
    }
  }
  .modelContainer(container)
  .environment(PendingDeletes())
}
