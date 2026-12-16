#if os(iOS)
import NextBagKit
import SwiftUI
import UIKit

/// The system camera, for photographing pieces. SwiftUI has no camera view
/// of its own, so this wraps `UIImagePickerController`. Screens use it
/// through `PhotoInput` and `.photoInput`, which present it.
struct CameraPicker: UIViewControllerRepresentable {
  /// Pixels across the longest edge of the photo handed back.
  var maxEdge = ImageDownscaler.storageEdge
  /// Called with the photo as a JPEG, shortly after the camera closes.
  var onCapture: (Data) -> Void
  /// Called after a photo or a cancel, to close the camera.
  var onFinish: () -> Void

  static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.cameraCaptureMode = .photo
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
    context.coordinator.parent = self
  }

  func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    var parent: CameraPicker

    init(parent: CameraPicker) { self.parent = parent }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
      let image = info[.originalImage] as? UIImage
      // Close the camera at once; the photo is encoded off the main thread.
      parent.onFinish()
      guard let image else { return }
      let onCapture = parent.onCapture
      let maxEdge = parent.maxEdge
      Task {
        if let data = await Self.encode(image, maxEdge: maxEdge) { onCapture(data) }
      }
    }

    /// A camera photo is 12 MP or more: encoding it at full size on the main
    /// thread stalls the screen. This shrinks it to `maxEdge`, upright.
    @concurrent
    nonisolated private static func encode(_ image: UIImage, maxEdge: Int) async -> Data? {
      guard let full = image.jpegData(compressionQuality: 0.9) else { return nil }
      return ImageDownscaler.jpeg(from: full, maxEdge: maxEdge) ?? full
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      parent.onFinish()
    }
  }
}
#endif
