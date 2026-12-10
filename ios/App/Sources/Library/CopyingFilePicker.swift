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
      guard c.shown == nil, let top = Self.topController(from: view) else {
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

  @MainActor private static func topController(from view: UIView) -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = view.window ?? scenes.compactMap(\.keyWindow).first
    var top = window?.rootViewController
    while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
    return top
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
