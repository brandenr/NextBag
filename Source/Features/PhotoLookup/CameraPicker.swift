#if os(iOS)
import SwiftUI
import UIKit

/// The system camera, for photographing pieces. SwiftUI has no camera view
/// of its own, so this wraps `UIImagePickerController`.
struct CameraPicker: UIViewControllerRepresentable {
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

  @MainActor
  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    var parent: CameraPicker

    init(parent: CameraPicker) { self.parent = parent }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
      if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
        parent.onCapture(data)
      }
      parent.onFinish()
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      parent.onFinish()
    }
  }
}
#endif
