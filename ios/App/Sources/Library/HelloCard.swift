import StoreKit
import SwiftUI
import TaliCore
import UIKit

/// Counts the days the app is used and picks the calm moment to ask something (see `AskTimes` for how
/// long that takes): back in the library after a real while in a notebook, a beat later. Never as the
/// app opens, and not on a run that began by saying the app had closed unexpectedly.
@MainActor @Observable
final class Moments {
  static let shared = Moments()
  static let settle = 1.5
  /// How long in a notebook counts as having used it.
  private static let realWhile: TimeInterval = 60

  /// Goes up when she's back in the library after a real while in a notebook.
  private(set) var calm = 0
  /// Not on this run (the last one ended badly).
  @ObservationIgnored var quiet = ProcessInfo.processInfo.arguments.contains("-uitest")
  @ObservationIgnored private(set) var inNotebook = false
  @ObservationIgnored private var since = Date()
  @ObservationIgnored private var times: AskTimes = UserDefaults.standard.data(forKey: "askTimes").flatMap { try? JSONDecoder().decode(AskTimes.self, from: $0) } ?? AskTimes() {
    didSet { if times != oldValue { UserDefaults.standard.set(try? JSONEncoder().encode(times), forKey: "askTimes") } }
  }

  /// The app is on screen.
  func used() { times.used(on: AskTimes.day()) }

  func opened() {
    if !inNotebook { since = Date() }
    inNotebook = true
  }

  func closed() {
    guard inNotebook else { return }
    inNotebook = false
    guard Date().timeIntervalSince(since) >= Self.realWhile else { return }
    times.notebooks += 1
    calm += 1
  }

  enum Ask { case rating, hello }

  /// What to ask now, if anything; counted as asked.
  func ask() -> Ask? {
    guard !quiet, !inNotebook else { return nil }
    let today = AskTimes.day()
    if times.wantsHello(on: today) {
      times.helloDay = today
      return .hello
    }
    if times.wantsRating(on: today) {
      times.ratedDay = today
      return .rating
    }
    return nil
  }
}

/// A hello from Ariel, once, after some weeks of use: what would she like, what doesn't work, or just
/// hi, straight into an email.
struct HelloCard: View {
  var onClose: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    DialogCard(width: 480) {
      HStack(spacing: 14) {
        Image(systemName: "hand.wave.fill").font(.system(size: 22)).foregroundStyle(c.onAccent)
          .frame(width: 48, height: 48).background(Circle().fill(c.accentGradient)).accessibilityHidden(true)
        Text(L("hello_title")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      }
      Spacer().frame(height: 14)
      Text(L("hello_body")).font(TaliType.bodyMedium).foregroundStyle(c.inkMuted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
      Spacer().frame(height: 24)
      CardButtons {
        Button(L("hello_later"), action: onClose).buttonStyle(QuietButtonStyle()).accessibilityIdentifier("hello-later")
        Button(L("hello_contact")) {
          onClose()
          CrashReportSender.write(L("hello_subject"))
        }
        .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("hello-contact")
      }
    }
  }
}

/// What the library says and asks by itself: how a backup or restore she walked away from ended, the
/// rating and the hello.
struct LibraryNews: ViewModifier {
  /// Nothing else is open over the library.
  var free: Bool
  /// The card on screen already shows how a backup or restore went.
  var told: Bool
  var say: (_ words: String, _ failed: Bool) -> Void
  var hello: () -> Void
  @Environment(\.requestReview) private var requestReview
  private var jobs: BackupJobs { .shared }

  func body(content: Content) -> some View {
    content
      .onChange(of: jobs.finished) { _, f in
        if let f, !f.told, !told { say(f.note.words, f.note.failed) }
      }
      .task(id: Moments.shared.calm) {
        guard Moments.shared.calm > 0 else { return }
        try? await Task.sleep(for: .seconds(Moments.settle))
        guard !Task.isCancelled, free, !jobs.busy, UIApplication.shared.applicationState == .active else { return }
        switch Moments.shared.ask() {
        case .rating: requestReview()
        case .hello: hello()
        case nil: break
        }
      }
  }
}
