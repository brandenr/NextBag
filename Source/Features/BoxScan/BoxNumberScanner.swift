import Foundation
import NextBagKit
import SwiftUI

#if os(iOS)
import UIKit
import VisionKit
#endif

/// Finds a set number in text read off a box. Box fronts print the number
/// large, usually four to six digits, next to age and piece-count text, so
/// this skips numbers that sit beside "+" (ages), "pcs" or a year range.
nonisolated enum BoxNumberReader {
  /// The most likely set number in one line of text, or nil.
  static func setNumber(in text: String) -> String? {
    let cleaned = text.replacingOccurrences(of: "\u{00A0}", with: " ")
    // Four to seven digits with an optional "-1" style variant, not running
    // on into another digit or a "+".
    let candidate = #/(\d{4,7})(?:-(\d{1,2}))?(?![\d+])/#
    for match in cleaned.matches(of: candidate) {
      let (_, digits, suffix) = match.output
      // Nor running on from one: a match whose start follows a digit or "+"
      // is the tail of a longer number or an age. Only the variant's digits
      // follow its own "-", and they're too short to start a set number, so
      // skipping the whole match loses nothing.
      if digits.startIndex > cleaned.startIndex,
         String(cleaned[cleaned.index(before: digits.startIndex)]).wholeMatch(of: #/[\d+]/#) != nil { continue }
      let after = cleaned[digits.endIndex...].trimmingCharacters(in: .whitespaces).lowercased()
      if after.hasPrefix("pcs") || after.hasPrefix("pieces") || after.hasPrefix("pz") || after.hasPrefix("+") { continue }
      let number = String(digits)
      // Years printed on boxes ("2024") aren't set numbers often enough to trust.
      if number.count == 4, let year = Int(number), (1949...2100).contains(year) { continue }
      if let suffix {
        return "\(number)-\(suffix)"
      }
      return number
    }
    return nil
  }

  /// The first set number found across several lines, in reading order.
  static func setNumber(inLines lines: [String]) -> String? {
    lines.lazy.compactMap { setNumber(in: $0) }.first
  }
}

/// A full-screen camera that reads a set number off a box and returns it,
/// or nil when cancelled. Only on devices with Live Text scanning.
struct BoxNumberScanner {
  var onFinish: (String?) -> Void

  static var isAvailable: Bool {
    #if os(iOS)
    DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    #else
    false
    #endif
  }
}

#if os(iOS)
extension BoxNumberScanner: View {
  var body: some View {
    NavigationStack {
      BoxScannerRepresentable(onFound: onFinish)
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
          Text("Point the camera at the set number on the box")
            .font(.brick(.subheadline, weight: .bold))
            .padding(12)
            .background(.thinMaterial, in: .capsule)
            .padding(.bottom, 32)
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { onFinish(nil) }
          }
        }
    }
  }
}

private struct BoxScannerRepresentable: UIViewControllerRepresentable {
  var onFound: (String?) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

  func makeUIViewController(context: Context) -> DataScannerViewController {
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.text()],
      qualityLevel: .balanced,
      recognizesMultipleItems: true,
      isHighFrameRateTrackingEnabled: false,
      isHighlightingEnabled: true
    )
    scanner.delegate = context.coordinator
    return scanner
  }

  func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
    context.coordinator.onFound = onFound
    guard !scanner.isScanning, !context.coordinator.started else { return }
    context.coordinator.started = true
    do {
      try scanner.startScanning()
    } catch {
      // Not during the view update: closing the cover changes state.
      let coordinator = context.coordinator
      Task { coordinator.finish(nil) }
    }
  }

  static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
    scanner.stopScanning()
  }

  final class Coordinator: NSObject, DataScannerViewControllerDelegate {
    var onFound: (String?) -> Void
    var started = false
    private var finished = false

    init(onFound: @escaping (String?) -> Void) {
      self.onFound = onFound
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [VisionKit.RecognizedItem], allItems: [VisionKit.RecognizedItem]) {
      check(allItems)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [VisionKit.RecognizedItem], allItems: [VisionKit.RecognizedItem]) {
      check(allItems)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: VisionKit.RecognizedItem) {
      check([item])
    }

    private func check(_ items: [VisionKit.RecognizedItem]) {
      guard !finished else { return }
      let lines = items.compactMap { (item: VisionKit.RecognizedItem) -> String? in
        if case .text(let text) = item { return text.transcript }
        return nil
      }
      guard let number = BoxNumberReader.setNumber(inLines: lines) else { return }
      finish(number)
    }

    /// Reports once, so a number seen in several frames isn't sent twice.
    func finish(_ number: String?) {
      guard !finished else { return }
      finished = true
      onFound(number)
    }
  }
}
#endif
