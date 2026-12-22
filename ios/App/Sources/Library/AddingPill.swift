import Observation
import SwiftUI
import TaliCore

/// What the library's + is adding (Android's `LibraryViewModel.Adding`): words, whether it's still
/// going or went wrong, and what was made (for "Added …" and Open). One job at a time.
@MainActor @Observable
final class AddingModel {
  struct State: Equatable {
    var words: String
    var busy: Bool
    var failed = false
    var added: String?
    /// A second, quieter line ("Tap to undo") when tapping the pill does something.
    var detail: String?
    /// A notebook changed on two devices kept both versions: stays until she closes it.
    var conflict = false
  }

  private(set) var state: State?
  @ObservationIgnored private var job: Task<Void, Never>?
  /// What tapping the pill does, while [state] has a [State.detail] saying so.
  @ObservationIgnored private(set) var onTap: (() -> Void)?

  func dismiss() {
    state = nil
    onTap = nil
  }

  /// A message with something to do on a tap (a notebook moved: tap to undo), gone after a few seconds.
  func offer(_ words: String, detail: String, onTap: @escaping () -> Void) {
    guard job == nil else { return }
    let shown = State(words: words, busy: false, detail: detail)
    self.onTap = onTap
    withAnimation(.easeOut(duration: 0.2)) { state = shown }
    Task {
      try? await Task.sleep(for: .seconds(5))
      if state == shown {
        withAnimation(.easeOut(duration: 0.16)) { state = nil }
        self.onTap = nil
      }
    }
  }

  /// The pill was tapped: does what it offered, once.
  func tapped() {
    guard let action = onTap else { return }
    onTap = nil
    withAnimation(.easeOut(duration: 0.16)) { state = nil }
    action()
  }

  /// A short message in the pill (her notebook restored): gone after a few seconds.
  func say(_ words: String, failed: Bool = false) {
    guard job == nil else { return }
    let shown = State(words: words, busy: false, failed: failed)
    withAnimation(.easeOut(duration: 0.2)) { state = shown }
    Task {
      try? await Task.sleep(for: .seconds(failed ? 6 : 3.5))
      if state == shown { withAnimation(.easeOut(duration: 0.16)) { state = nil } }
    }
  }

  /// Files picked with + › File: each PDF an item of its own, pictures picked together one Picture item.
  func addFiles(_ urls: [URL], folder: String? = nil, into lib: Library) {
    let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
    let decks = urls.filter(Incoming.isPresentation)
    let pictures = urls.filter { $0.pathExtension.lowercased() != "pdf" && !Incoming.isPresentation($0) }
    run {
      var last: NotebookMeta?
      for url in decks {
        let name = url.deletingPathExtension().lastPathComponent
        self.state = State(words: L("adding_n", name), busy: true)
        do {
          last = try await lib.importSlides(url, folder: folder) { done, total in self.state = State(words: L("adding_n_slide_n_of_n", name, done, total), busy: true) }
        } catch Library.ImportError.message(let m) {
          self.state = State(words: m, busy: false, failed: true)
          if decks.count == 1 && pdfs.isEmpty && pictures.isEmpty { return nil }
        } catch {
          self.state = State(words: L("couldn_t_open_that_file"), busy: false, failed: true)
        }
      }
      for url in pdfs {
        let name = url.deletingPathExtension().lastPathComponent
        self.state = State(words: L("adding_n", name), busy: true)
        do {
          last = try await lib.importPDF(url, folder: folder) { done, total in self.state = State(words: L("adding_n_page_n_of_n", name, done, total), busy: true) }
        } catch Library.ImportError.message(let m) {
          self.state = State(words: m, busy: false, failed: true)
          if pdfs.count == 1 && pictures.isEmpty { return nil }
        } catch {
          self.state = State(words: L("couldn_t_open_that_file"), busy: false, failed: true)
        }
      }
      if !pictures.isEmpty {
        self.state = State(words: L("adding_pictures"), busy: true)
        last = await lib.importPictures(pictures, folder: folder) ?? last
      }
      return last
    }
  }

  /// Photos from + › Photo or the camera: one Picture item, a picture on each page.
  func addPhotos(_ data: [Data], folder: String?, into lib: Library) {
    guard !data.isEmpty else { return }
    run {
      self.state = State(words: L("adding_pictures"), busy: true)
      return await lib.importPictures(data: data, folder: folder)
    }
  }

  private func run(_ block: @escaping @MainActor () async -> NotebookMeta?) {
    guard job == nil else { return }
    job = Task {
      let made = await block()
      if let made {
        state = State(words: L("added_n", made.title), busy: false, added: made.id)
      } else if state?.busy == true {
        state = State(words: L("that_didn_t_work_try_again"), busy: false, failed: true)
      }
      job = nil
      let shown = state
      try? await Task.sleep(for: .seconds(shown?.added != nil ? 9 : 6))
      if state == shown { withAnimation(.easeOut(duration: 0.16)) { state = nil } }
    }
  }
}

/// The pill at the bottom of the library while something is added: progress, then "Added …" with
/// Open, or what went wrong (Android's `AddingPill`).
struct AddingPill: View {
  var adding: AddingModel
  /// A phone, whose side menu (where a running backup shows) is folded away: it shows here instead.
  var phone = false
  var onOpen: (String) -> Void
  @Environment(\.tali) private var c
  @Environment(Library.self) private var lib

  /// What's being added, else backup conflicts she hasn't been told about yet.
  private var shown: AddingModel.State? {
    if let a = adding.state { return a }
    if phone, let line = BackupJobs.shared.line { return .init(words: line, busy: true) }
    guard let words = BackupCard.conflictWords(lib.conflicts) else { return nil }
    let one = lib.conflicts.count == 1 ? lib.conflicts[0].id : nil
    return .init(words: words, busy: false, added: lib.notebooks.contains { $0.id == one } ? one : nil, conflict: true)
  }

  private func close(_ a: AddingModel.State) { if a.conflict { lib.conflictsSeen() } else { adding.dismiss() } }

  var body: some View {
    ZStack {
      if let a = shown {
        HStack(spacing: 0) {
          Image(systemName: a.failed ? "exclamationmark.circle" : a.conflict ? "doc.on.doc" : (a.busy ? "arrow.down.circle" : "checkmark.circle"))
            .font(.system(size: 18)).foregroundStyle(a.failed ? c.danger : c.accent)
          Spacer().frame(width: 10)
          VStack(alignment: .leading, spacing: 1) {
            Text(a.words).font(TaliType.labelLarge).foregroundStyle(a.failed ? c.danger : c.ink).lineLimit(a.conflict ? 7 : a.failed ? 4 : 2)
              .fixedSize(horizontal: false, vertical: a.conflict)
              .accessibilityIdentifier("adding-words")
            if let detail = a.detail { Text(detail).font(TaliType.bodySmall).foregroundStyle(c.accent) }
          }
          Spacer().frame(width: 8)
          if let id = a.added {
            Button(L("open")) {
              close(a)
              onOpen(id)
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityIdentifier("adding-open")
          }
          if a.added == nil && !a.busy || a.conflict {
            Button { withAnimation(.easeOut(duration: 0.16)) { close(a) } } label: {
              Image(systemName: "xmark").font(.system(size: 15)).foregroundStyle(c.inkMuted).frame(width: 36, height: 36)
            }
            .buttonStyle(PressStyle(scale: 0.9))
            .accessibilityLabel(L("close"))
            .accessibilityIdentifier("adding-close")
          } else if a.busy {
            Spacer().frame(width: 8)
          }
        }
        .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 8)
        .frame(minHeight: 40)
        .cloudSurface(radius: 20)
        // A tap does what the pill offers (undo a move).
        .contentShape(Rectangle())
        .onTapGesture { adding.tapped() }
        .accessibilityAddTraits(a.detail != nil ? .isButton : [])
        .frame(maxWidth: 560)
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 24)).animation(Ease.outStrong(duration: 0.26)), removal: .opacity.animation(.easeOut(duration: 0.16))))
      }
    }
    .animation(.easeOut(duration: 0.16), value: shown)
    .padding(.horizontal, 16)
    .padding(.bottom, 24)
  }
}
