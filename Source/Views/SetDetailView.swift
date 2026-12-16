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
  @State private var isLoggingSession = false
  @State private var openBooklet: InstructionBooklet?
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
            buildLogSection
          }
          form {
            photosSection
            instructionsSection
            SetPartsSection(set: set)
          }
        }
      } else {
        form {
          progressSection
          detailsSection
          notesSection
          buildLogSection
          photosSection
          instructionsSection
          SetPartsSection(set: set)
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
    .sheet(isPresented: $isLoggingSession) {
      BuildLogComposer(set: set)
    }
    .instructionsViewer(booklet: $openBooklet)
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
      if set.kind.tracksBags {
        LabeledContent("Bags") {
          if set.bagCount > 0 {
            Text("\(set.bagsDone) of \(set.bagCount) done").monospacedDigit()
          } else {
            Text("Not counted").foregroundStyle(BrickPalette.inkSecondary)
          }
        }
      }
      if !set.storageSpot.isEmpty {
        LabeledContent("Stored in", value: set.storageSpot)
      }
    } header: {
      Text("Set")
    }
  }

  private var notesSection: some View {
    Section("Notes") {
      TextField("Anything else about this set…", text: $set.notes, axis: .vertical)
        .lineLimit(3...8)
    }
  }

  private var buildLogSection: some View {
    BuildLogSection(set: set) { isLoggingSession = true }
  }

  private var instructionsSection: some View {
    InstructionsSection(
      setNumber: set.setNumber,
      saved: set.savedBooklets,
      onFound: { saveBooklets($0, forSetNumber: $1) },
      onOpen: { openBooklet = $0 }
    )
  }

  /// Keeps booklets a lookup found, so they show next time without one.
  private func saveBooklets(_ booklets: [InstructionBooklet], forSetNumber number: String) {
    guard isSetStillHere, !booklets.isEmpty else { return }
    // The number was changed while the lookup ran: these are another set's.
    guard OwnedSetMatcher.normalized(number) == OwnedSetMatcher.normalized(set.setNumber) else { return }
    let rawBefore = set.instructionsRaw
    let checkedBefore = set.instructionsCheckedAt
    set.savedBooklets = booklets
    set.instructionsCheckedAt = .now
    do {
      try modelContext.save()
    } catch {
      Logger(subsystem: "com.goplaysoftware.nextbag", category: "Store")
        .error("Saving instructions failed: \(error.localizedDescription, privacy: .public)")
      // Put back only these fields: a rollback would also throw away notes
      // typed on this page that aren't saved yet.
      set.instructionsRaw = rawBefore
      set.instructionsCheckedAt = checkedBefore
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
    var saved = 0
    var saveFailed = false
    for item in items {
      do {
        // Stored downscaled: a full-size camera photo is several MB that
        // every device would download through iCloud.
        if let data = try await item.loadTransferable(type: Data.self),
           let stored = await Self.preparedForStorage(data) {
          // Saved before the next photo loads, so it has its lasting ID
          // while it's on screen. Nil when the set was deleted meanwhile.
          do {
            guard try set.addPhoto(stored) != nil else { break }
            saved += 1
          } catch {
            saveFailed = true
            break
          }
        } else {
          failures += 1
        }
      } catch {
        failures += 1
      }
    }
    // One brick burst for the batch.
    if saved > 0 { photoSaves += 1 }
    if saveFailed {
      photoError = "The photos couldn't be saved. Try again."
    } else if failures > 0 {
      reportPhotoFailures(failures)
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
