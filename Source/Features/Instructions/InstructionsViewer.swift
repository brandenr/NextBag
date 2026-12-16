import Foundation
import NextBagKit
import PDFKit
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Reads one instruction booklet in the app: downloads the PDF, then shows
/// it page by page, with a share button for the booklet's link.
struct InstructionsViewer: View {
  let booklet: InstructionBooklet

  @Environment(\.services) private var services
  @Environment(\.dismiss) private var dismiss
  @State private var phase = Phase.loading

  private enum Phase {
    case loading
    case loaded(PDFDocument)
    case failed(String)
  }

  var body: some View {
    NavigationStack {
      Group {
        switch phase {
        case .loading:
          VStack(spacing: 16) {
            BrickBuildingIndicator()
            Text("Downloading the booklet…")
              .font(.brick(.subheadline, weight: .semibold))
              .foregroundStyle(BrickPalette.ink)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let document):
          PDFKitView(document: document)
            .ignoresSafeArea(edges: .bottom)
        case .failed(let message):
          ContentUnavailableView {
            Label("Couldn't Open the Booklet", systemImage: "doc.richtext")
          } description: {
            Text(message)
          } actions: {
            Button("Try Again") { Task { await load() } }
              .buttonStyle(.brick(.blue))
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .background(BrickPalette.baseplate)
      .navigationTitle(booklet.title)
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
          ShareLink(item: booklet.pdfURL)
        }
      }
    }
    #if os(macOS)
    .frame(minWidth: 600, idealWidth: 760, minHeight: 640, idealHeight: 860)
    #endif
    .task { await load() }
  }

  private func load() async {
    phase = .loading
    var request = URLRequest(url: booklet.pdfURL)
    // Booklets can run to tens of megabytes.
    request.timeoutInterval = 120
    do {
      let data = try await services.http.send(request).0
      guard let document = PDFDocument(data: data), document.pageCount > 0 else {
        phase = .failed(String(localized: "The download isn't a readable PDF. Try the share button to open it elsewhere."))
        return
      }
      phase = .loaded(document)
    } catch is CancellationError {
      return
    } catch let urlError as URLError where urlError.code == .cancelled {
      return
    } catch {
      phase = .failed(InstructionsViewer.describe(error))
    }
  }

  nonisolated static func describe(_ error: any Error) -> String {
    if let urlError = error as? URLError {
      return urlError.code == .timedOut
        ? String(localized: "The download took too long. Try again.")
        : String(localized: "Couldn't download the booklet. Check your connection and try again.")
    }
    if error as? ServiceError == .notFound {
      return String(localized: "The booklet is no longer at its link.")
    }
    return String(localized: "The booklet couldn't be downloaded. Try again.")
  }
}

/// PDFKit's page view, which scrolls, zooms and fits the page to the width.
#if os(macOS)
private struct PDFKitView: NSViewRepresentable {
  let document: PDFDocument

  func makeNSView(context: Context) -> PDFView {
    let view = PDFView()
    PDFKitView.configure(view)
    view.document = document
    return view
  }

  func updateNSView(_ view: PDFView, context: Context) {
    if view.document !== document { view.document = document }
  }
}
#else
private struct PDFKitView: UIViewRepresentable {
  let document: PDFDocument

  func makeUIView(context: Context) -> PDFView {
    let view = PDFView()
    PDFKitView.configure(view)
    view.document = document
    return view
  }

  func updateUIView(_ view: PDFView, context: Context) {
    if view.document !== document { view.document = document }
  }
}
#endif

extension PDFKitView {
  static func configure(_ view: PDFView) {
    view.autoScales = true
    view.displayMode = .singlePageContinuous
    view.displayDirection = .vertical
    view.displaysPageBreaks = true
  }
}
