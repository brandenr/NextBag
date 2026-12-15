import PhotosUI
import SwiftData
import SwiftUI

struct SetDetailView: View {
  @Environment(\.modelContext) private var modelContext
  @Bindable var set: LegoSet
  @State private var pickedPhotos: [PhotosPickerItem] = []
  @State private var photoError: String?

  private var sortedPhotos: [SetPhoto] {
    set.photos.sorted { $0.dateTaken > $1.dateTaken }
  }

  var body: some View {
    Form {
      Section("Set") {
        TextField("Name", text: $set.name)
        TextField("Set number", text: $set.setNumber)
        TextField("Theme", text: $set.theme)
        TextField("Pieces", value: $set.pieceCount, format: .number)
      }

      Section("Rebuild progress") {
        HStack {
          Slider(value: $set.buildProgress, in: 0...1, step: 0.05) {
            Text("Progress")
          }
          Text(set.buildProgress, format: .percent.precision(.fractionLength(0)))
            .monospacedDigit()
            .frame(minWidth: 48, alignment: .trailing)
        }
        LabeledContent("Status", value: BuildStatus(progress: set.buildProgress).rawValue)
      }

      Section("Notes") {
        TextField("Missing pieces, bags done, where it's stored…", text: $set.notes, axis: .vertical)
          .lineLimit(3...8)
      }

      Section {
        if sortedPhotos.isEmpty {
          Text("No photos yet.")
            .foregroundStyle(.secondary)
        } else {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
            ForEach(sortedPhotos) { photo in
              PhotoThumbnail(photo: photo)
                .contextMenu {
                  Button("Delete Photo", systemImage: "trash", role: .destructive) {
                    modelContext.delete(photo)
                  }
                }
            }
          }
        }
        PhotosPicker(selection: $pickedPhotos, maxSelectionCount: 10, matching: .images) {
          Label("Add Photos", systemImage: "photo.badge.plus")
        }
        if let photoError {
          Text(photoError)
            .foregroundStyle(.red)
            .font(.footnote)
        }
      } header: {
        Text("Photos")
      }
    }
    .formStyle(.grouped)
    .navigationTitle(set.name)
    .onChange(of: pickedPhotos) { _, items in
      guard !items.isEmpty else { return }
      Task { await addPhotos(items) }
    }
    .onDisappear(perform: trimText)
  }

  private func addPhotos(_ items: [PhotosPickerItem]) async {
    pickedPhotos = []
    photoError = nil
    var failures = 0
    for item in items {
      do {
        if let data = try await item.loadTransferable(type: Data.self) {
          let photo = SetPhoto(imageData: data)
          modelContext.insert(photo)
          photo.legoSet = set
        } else {
          failures += 1
        }
      } catch {
        failures += 1
      }
    }
    if failures > 0 {
      photoError = failures == 1 ? "One photo couldn't be loaded." : "\(failures) photos couldn't be loaded."
    }
  }

  private func trimText() {
    set.name = set.name.trimmingCharacters(in: .whitespacesAndNewlines)
    set.setNumber = set.setNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    set.theme = set.theme.trimmingCharacters(in: .whitespacesAndNewlines)
    set.notes = set.notes.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

private struct PhotoThumbnail: View {
  let photo: SetPhoto

  var body: some View {
    Group {
      if let image = Image(data: photo.imageData) {
        image
          .resizable()
          .scaledToFill()
      } else {
        Image(systemName: "photo")
          .foregroundStyle(.secondary)
      }
    }
    .frame(width: 110, height: 110)
    .clipShape(.rect(cornerRadius: 10))
    .accessibilityLabel(photo.caption.isEmpty ? "Set photo" : photo.caption)
  }
}
