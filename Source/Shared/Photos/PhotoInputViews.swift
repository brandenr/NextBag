import PhotosUI
import SwiftUI

/// Opens the photo library for a `PhotoInput`: the single-photo picker when
/// it takes one photo, else the multi-select picker up to its limit. Style
/// it like any button.
struct PhotoLibraryButton: View {
  @Bindable var input: PhotoInput
  let title: LocalizedStringResource
  var systemImage = "photo"

  var body: some View {
    // Copied out: the picker's label closure is Sendable.
    let title = title
    let systemImage = systemImage
    if input.maxSelectionCount == 1 {
      PhotosPicker(selection: singleSelection, matching: .images) {
        Label { Text(title) } icon: { Image(systemName: systemImage) }
      }
    } else {
      PhotosPicker(selection: $input.pickerItems, maxSelectionCount: input.maxSelectionCount, matching: .images) {
        Label { Text(title) } icon: { Image(systemName: systemImage) }
      }
    }
  }

  /// The single-photo picker binds one item, which closes the picker on a tap.
  private var singleSelection: Binding<PhotosPickerItem?> {
    Binding(
      get: { input.pickerItems.first },
      set: { input.pickerItems = $0.map { [$0] } ?? [] }
    )
  }
}

/// "Take Photo" for a `PhotoInput`, shown only on iOS devices with a camera.
/// The screen's `.photoInput` presents the camera.
struct TakePhotoButton: View {
  let input: PhotoInput

  var body: some View {
    #if os(iOS)
    if CameraPicker.isAvailable {
      Button("Take Photo", systemImage: "camera") { input.takePhoto() }
    }
    #endif
  }
}

/// The usual pair of photo buttons: Take Photo (blue brick, where there's
/// a camera) beside the library button (yellow brick).
struct PhotoSourceButtons: View {
  let input: PhotoInput
  let libraryTitle: LocalizedStringResource

  var body: some View {
    HStack(spacing: 12) {
      TakePhotoButton(input: input)
        .buttonStyle(.brick(.blue))
      PhotoLibraryButton(input: input, title: libraryTitle)
        .buttonStyle(.brick(.yellow))
    }
  }
}

extension View {
  /// Loads what a `PhotoInput` picks and hands each photo to `onPhoto`, and
  /// on iOS presents its camera. Put it on the screen or form, never inside
  /// a form or list row: a full-screen view presented from a row closes as
  /// soon as the row redraws, which closed the camera the moment it opened.
  ///
  /// - Parameters:
  ///   - onStart: Called as a pick or shot starts loading.
  ///   - onPhoto: Called with each photo, in turn, on the main actor.
  ///   - onFinish: Called once the last photo has been handled.
  func photoInput(
    _ input: PhotoInput,
    onStart: @escaping @MainActor () -> Void = {},
    onPhoto: @escaping @MainActor (Data) async -> PhotoInput.Outcome,
    onFinish: @escaping @MainActor (PhotoInput.Summary) -> Void = { _ in }
  ) -> some View {
    modifier(PhotoInputModifier(
      input: input,
      handler: PhotoInput.Handler(onStart: onStart, onPhoto: onPhoto, onFinish: onFinish)
    ))
  }
}

private struct PhotoInputModifier: ViewModifier {
  @Bindable var input: PhotoInput
  let handler: PhotoInput.Handler

  func body(content: Content) -> some View {
    content
      .onChange(of: input.pickerItems) { _, items in
        guard !items.isEmpty else { return }
        input.loadPicked(items, handler: handler)
      }
      #if os(iOS)
      .fullScreenCover(isPresented: $input.isShowingCamera) {
        CameraPicker(maxEdge: input.cameraEdge) { data in
          input.deliverCameraPhoto(data, handler: handler)
        } onFinish: {
          input.isShowingCamera = false
        }
        .ignoresSafeArea()
      }
      #endif
  }
}
