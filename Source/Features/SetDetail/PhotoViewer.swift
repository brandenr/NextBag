import NextBagKit
import SwiftData
import SwiftUI

/// One set photo, full size: pinch or double-tap to zoom, drag to look
/// around while zoomed. Also where a photo is made the set's cover.
struct PhotoViewer: View {
  let photo: SetPhoto
  /// Whether the photo is the set's chosen cover, as the set decides it.
  var isCover: Bool
  var onToggleCover: () -> Void
  var onDelete: () -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var zoom: CGFloat = 1
  @State private var settledZoom: CGFloat = 1
  @State private var offset: CGSize = .zero
  @State private var settledOffset: CGSize = .zero

  private static let maximumZoom: CGFloat = 5
  private static let doubleTapZoom: CGFloat = 2.5

  var body: some View {
    NavigationStack {
      SetPhotoImage(photo: photo, contentMode: .fit)
        .scaleEffect(zoom)
        .offset(offset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(magnify.simultaneously(with: pan))
        .onTapGesture(count: 2) {
          setZoom(zoom > 1 ? 1 : Self.doubleTapZoom)
        }
        .padding()
        .background(BrickPalette.baseplate)
        .navigationTitle(isCover ? "Cover Photo" : "Photo")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
          }
          ToolbarItemGroup(placement: .primaryAction) {
            Button(
              isCover ? "Stop Using as Cover" : "Use as Cover",
              systemImage: isCover ? "star.fill" : "star",
              action: onToggleCover
            )
            .help(isCover ? "Go back to showing the newest photo on the set's card" : "Show this photo on the set's card")
            Button("Delete Photo", systemImage: "trash", role: .destructive, action: onDelete)
          }
        }
    }
    #if os(macOS)
    .frame(minWidth: 520, minHeight: 420)
    #endif
  }

  private var magnify: some Gesture {
    MagnifyGesture()
      .onChanged { value in
        zoom = min(max(settledZoom * value.magnification, 1), Self.maximumZoom)
      }
      .onEnded { _ in
        if zoom <= 1 { setZoom(1) } else { settledZoom = zoom }
      }
  }

  private var pan: some Gesture {
    DragGesture()
      .onChanged { value in
        guard settledZoom > 1 else { return }
        offset = CGSize(
          width: settledOffset.width + value.translation.width,
          height: settledOffset.height + value.translation.height
        )
      }
      .onEnded { _ in settledOffset = offset }
  }

  private func setZoom(_ newZoom: CGFloat) {
    let clamped = min(max(newZoom, 1), Self.maximumZoom)
    withAnimation(reduceMotion ? nil : BrickMotion.snap) {
      zoom = clamped
      settledZoom = clamped
      if clamped == 1 {
        offset = .zero
        settledOffset = .zero
      }
    }
  }
}

extension View {
  /// Shows a photo over everything on iPhone and iPad, and in a sheet on a Mac.
  func photoViewer<Viewer: View>(
    item: Binding<SetPhoto?>,
    @ViewBuilder content: @escaping (SetPhoto) -> Viewer
  ) -> some View {
    #if os(iOS)
    fullScreenCover(item: item, content: content)
    #else
    sheet(item: item, content: content)
    #endif
  }
}
