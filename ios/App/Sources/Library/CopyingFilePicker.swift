import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The system file picker in copy mode (`asCopy: true`), for files she adds (+ › File, a notebook's
/// PDF). SwiftUI's `.fileImporter` opens files in place, which leaves the reading to us and asks
/// every storage app (Google Drive, OneDrive, Dropbox) to support opening in place; in copy mode the
/// picker itself has the storage app download the file and hands over a finished local copy, the
/// way Files, Mail and most apps take files from cloud storage. A friend's Google Drive kept loading
/// in the picker from `.fileImporter` while iCloud and the iPad worked (9 Dec 2026).
extension View {
  func copyingFilePicker(isPresented: Binding<Bool>, types: [UTType], multiple: Bool, onPick: @escaping ([URL]) -> Void) -> some View {
    background(CopyingFilePicker(isPresented: isPresented, types: types, multiple: multiple, onPick: onPick))
  }
}

private struct CopyingFilePicker: UIViewRepresentable {
  @Binding var isPresented: Bool
  let types: [UTType]
  let multiple: Bool
  let onPick: ([URL]) -> Void

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeUIView(context: Context) -> UIView {
    let v = UIView()
    v.isUserInteractionEnabled = false
    return v
  }

  func updateUIView(_ view: UIView, context: Context) {
    let c = context.coordinator
    c.parent = self
    guard isPresented, c.shown == nil else { return }
    // Presented on the next turn of the run loop, from whatever is on top (a card, a sheet).
    Task { @MainActor in
      guard c.shown == nil, let top = TopController.find(from: view) else {
        if c.shown == nil { isPresented = false }
        return
      }
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
      picker.allowsMultipleSelection = multiple
      picker.delegate = c
      c.shown = picker
      top.present(picker, animated: true)
    }
  }

  @MainActor final class Coordinator: NSObject, UIDocumentPickerDelegate {
    var parent: CopyingFilePicker?
    weak var shown: UIDocumentPickerViewController?

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
      finish(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
      finish([])
    }

    private func finish(_ urls: [URL]) {
      shown = nil
      parent?.isPresented = false
      if !urls.isEmpty { parent?.onPick(urls) }
    }
  }
}

/// The system's save screen for a backup file, put up straight from UIKit over whatever is on top,
/// as the picker above is. SwiftUI's `.fileExporter` on the library and the `.fileImporter`s of the
/// cards over it got in each other's way, and the save screen never came up.
@MainActor
final class SaveScreen: NSObject, UIDocumentPickerDelegate {
  private static var shown: SaveScreen?
  private let file: URL
  private let done: (Result<URL, Error>) -> Void

  private init(file: URL, done: @escaping (Result<URL, Error>) -> Void) {
    self.file = file
    self.done = done
  }

  /// Asks where to put [data], named [name]; [done] gets the file where she put it.
  static func show(_ data: Data, name: String, done: @escaping (Result<URL, Error>) -> Void) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let file = folder.appendingPathComponent(name)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try data.write(to: file)
    } catch {
      return done(.failure(error))
    }
    let screen = SaveScreen(file: file, done: done)
    shown = screen
    Task { @MainActor in
      // Something may still be coming or going (a card, a sheet), or the app may be in the background:
      // it waits for a screen it can go over.
      for _ in 0..<50 {
        if let top = TopController.find(), top.viewIfLoaded?.window != nil, !top.isBeingPresented, top.transitionCoordinator == nil {
          let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
          picker.delegate = screen
          top.present(picker, animated: true)
          return
        }
        try? await Task.sleep(for: .seconds(0.2))
      }
      screen.finish(.failure(CocoaError(.fileWriteUnknown)))
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(urls.first.map { .success($0) } ?? .failure(CocoaError(.userCancelled)))
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(.failure(CocoaError(.userCancelled))) }

  private func finish(_ r: Result<URL, Error>) {
    guard Self.shown === self else { return }
    Self.shown = nil
    done(r)
    try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
  }
}

/// What's on top of everything on screen, to put a system screen over.
@MainActor
private enum TopController {
  static func find(from view: UIView? = nil) -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = view?.window ?? scenes.compactMap(\.keyWindow).first
    var top = window?.rootViewController
    while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
    return top
  }
}
