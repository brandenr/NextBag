import PhotosUI
import SwiftData
import SwiftUI

struct SetDetailView: View {
  @Environment(\.modelContext) private var modelContext
  @Bindable var set: LegoSet
  @State private var pickedPhotos: [PhotosPickerItem] = []
  @State private var photoError: String?
  @State private var isLoadingPhotos = false
  /// Counts saves, so each one sets off a brick burst.
  @State private var photoSaves = 0
  @State private var isEditingDetails = false

  private var sortedPhotos: [SetPhoto] { self.set.sortedPhotos }

  var body: some View {
    Form {
      Section {
        SetProgressPanel(set: set)
          .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
          .listRowBackground(Color.clear)
      }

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
        Button("Edit Details", systemImage: "pencil") { isEditingDetails = true }
      } header: {
        Text("Set")
      }

      Section("Notes") {
        TextField("Missing pieces, bags done, where it's stored…", text: $set.notes, axis: .vertical)
          .lineLimit(3...8)
      }

      Section {
        if sortedPhotos.isEmpty {
          Text("No photos yet.")
            .foregroundStyle(BrickPalette.inkSecondary)
        } else {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
            ForEach(sortedPhotos) { photo in
              SetPhotoImage(photo: photo)
                .frame(width: 110, height: 110)
                .contextMenu {
                  Button("Delete Photo", systemImage: "trash", role: .destructive) {
                    modelContext.delete(photo)
                  }
                }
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
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background(BrickPalette.baseplate)
    .navigationTitle(set.name)
    .onChange(of: pickedPhotos) { _, items in
      guard !items.isEmpty else { return }
      Task { await addPhotos(items) }
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("Edit") { isEditingDetails = true }
      }
    }
    .sheet(isPresented: $isEditingDetails) {
      SetEditorView(mode: .edit(set))
    }
    .onDisappear(perform: trimNotes)
  }

  private func addPhotos(_ items: [PhotosPickerItem]) async {
    pickedPhotos = []
    photoError = nil
    isLoadingPhotos = true
    defer { isLoadingPhotos = false }
    var failures = 0
    var saved = 0
    for item in items {
      do {
        if let data = try await item.loadTransferable(type: Data.self) {
          let photo = SetPhoto(imageData: data)
          modelContext.insert(photo)
          photo.legoSet = set
          saved += 1
        } else {
          failures += 1
        }
      } catch {
        failures += 1
      }
    }
    if saved > 0 { photoSaves += 1 }
    if failures > 0 {
      photoError = failures == 1 ? "One photo couldn't be loaded." : "\(failures) photos couldn't be loaded."
    }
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
}
