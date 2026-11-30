import Foundation
import Observation
import OSLog
import QuartzCore
import SwiftUI
import UIKit

/// A frame meter for finding what makes the notebook choppy, read live from Windows over USB
/// (`pymobiledevice3 syslog live`, filter "FrameMeter"). Every second it logs one line: frames shown,
/// frames dropped (late by more than half a frame), the worst frame, what was happening (pen,
/// scroll, zoom, idle) and how many times the notebook screen was rebuilt (`NotebookView.body`).
/// Test builds only: it keeps a display link running, so switch [enabled] off before a release.
@MainActor
final class FrameMeter: NSObject {
  static let shared = FrameMeter()
  static let enabled = true
  private static let log = Logger(subsystem: "com.tali.notes", category: "FrameMeter")

  /// The zoom and page fix: on, they live in [CameraState] and only the chips and strip read them;
  /// off, the whole notebook screen is rebuilt every frame the page moves (as before). Held on the
  /// zoom chip for a second, it flips.
  static var cameraFix = true

  enum Activity: String { case pen, scroll, zoom, move, idle }

  private var link: CADisplayLink?
  private var last: CFTimeInterval = 0
  private var frames = 0
  private var dropped = 0
  private var worst: CFTimeInterval = 0
  private var windowStart: CFTimeInterval = 0
  private var bodies = 0
  /// Every rebuild of the notebook screen since the app started (the touch log compares them).
  private(set) var rebuilds = 0
  private var seen: [Activity: CFTimeInterval] = [:]

  func start() {
    guard Self.enabled, link == nil else { return }
    let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
    // Ask for the screen's full rate (120 Hz on a ProMotion iPad), as writing and scrolling get.
    let most = Float(UIScreen.main.maximumFramesPerSecond)
    l.preferredFrameRateRange = CAFrameRateRange(minimum: most, maximum: most, preferred: most)
    l.add(to: .main, forMode: .common)
    link = l
    // Every touch that reaches the window, and the view it lands on: for taps on the notebook's
    // buttons that don't seem to register (the owner, 29 Nov 2026).
    if let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first {
      window.addGestureRecognizer(TouchSpy())
    }
    Self.log.notice("FrameMeter on, \(Int(most)) Hz, cameraFix=\(Self.cameraFix ? "on" : "off", privacy: .public)")
  }

  /// Something is happening now (the line names what happened most recently, within half a second).
  func note(_ what: Activity) { seen[what] = CACurrentMediaTime() }

  /// The notebook screen was rebuilt.
  func body() {
    if link == nil { start() }
    bodies += 1
    rebuilds += 1
  }

  private var work: [String: (total: CFTimeInterval, most: CFTimeInterval)] = [:]
  private var tiles = 0
  private var tileDraw: CFTimeInterval = 0
  private var tileDrawMost: CFTimeInterval = 0
  private var tileWaitMost: CFTimeInterval = 0

  /// Main-thread work called [label] that began at [since] has just finished.
  func noteWork(_ label: String, since: CFTimeInterval) {
    let d = CACurrentMediaTime() - since
    let w = work[label] ?? (0, 0)
    work[label] = (w.total + d, max(w.most, d))
  }

  /// A page tile was drawn in [draw] seconds, [wait] after it was asked for.
  func noteTile(draw: CFTimeInterval, wait: CFTimeInterval) {
    tiles += 1
    tileDraw += draw
    tileDrawMost = max(tileDrawMost, draw)
    tileWaitMost = max(tileWaitMost, wait)
  }

  private var callers: [String: Int] = [:]

  /// [label] was called; who called it is logged (the first two callers each second).
  func noteCaller(_ label: String) {
    guard Self.enabled else { return }
    let n = callers[label, default: 0]
    callers[label] = n + 1
    if n < 2 {
      let who = Thread.callStackSymbols.dropFirst(2).prefix(4).map { line in
        line.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).prefix(1).joined()
      }.joined(separator: " < ")
      Self.log.notice("FrameMeter caller \(label, privacy: .public): \(who, privacy: .public)")
    }
  }

  /// Something worth a line of its own (how long a pick-up took, say).
  func event(_ what: String) {
    guard Self.enabled else { return }
    Self.log.notice("FrameMeter event \(what, privacy: .public)")
  }

  /// A button's press began or ended, or its action ran.
  func button(_ what: String) {
    guard Self.enabled else { return }
    Self.log.notice("FrameMeter button \(what, privacy: .public)")
  }

  func flipCameraFix() {
    Self.cameraFix.toggle()
    Self.log.notice("FrameMeter cameraFix=\(Self.cameraFix ? "on" : "off", privacy: .public)")
  }

  @objc private func tick(_ l: CADisplayLink) {
    let now = l.timestamp
    let budget = l.targetTimestamp - l.timestamp
    if last > 0 {
      let gap = now - last
      frames += 1
      if gap > budget * 1.5 { dropped += Int((gap / max(budget, 0.001)).rounded()) - 1 }
      worst = max(worst, gap)
    } else {
      windowStart = now
    }
    last = now
    if now - windowStart >= 1 {
      let recent = seen.filter { now - $0.value < 0.5 }.max { $0.value < $1.value }?.key ?? .idle
      Self.log.notice(
        "FrameMeter \(recent.rawValue, privacy: .public) frames=\(self.frames) dropped=\(self.dropped) worst=\(Int(self.worst * 1000))ms rebuilds=\(self.bodies) fix=\(Self.cameraFix ? "on" : "off", privacy: .public)")
      if !work.isEmpty || tiles > 0 {
        let w = work.map { "\($0.key)=\(Int($0.value.total * 1000))ms(max \(Int($0.value.most * 1000)))" }.joined(separator: " ")
        let t = tiles > 0 ? "tiles=\(tiles) draw=avg \(Int(tileDraw / Double(tiles) * 1000))ms max \(Int(tileDrawMost * 1000))ms wait-max=\(Int(tileWaitMost * 1000))ms" : ""
        Self.log.notice("FrameMeter work \(w, privacy: .public) \(t, privacy: .public)")
      }
      if !callers.isEmpty { Self.log.notice("FrameMeter calls \(self.callers.map { "\($0.key)=\($0.value)" }.joined(separator: " "), privacy: .public)") }
      callers = [:]
      work = [:]
      tiles = 0
      tileDraw = 0
      tileDrawMost = 0
      tileWaitMost = 0
      frames = 0
      dropped = 0
      worst = 0
      bodies = 0
      windowStart = now
    }
  }
}

/// Logs each touch down and up in the window (where, finger or pen, which view it hit, and how many
/// times the notebook screen was rebuilt meanwhile), never taking a touch from anything.
private final class TouchSpy: UIGestureRecognizer, UIGestureRecognizerDelegate {
  private static let log = Logger(subsystem: "com.tali.notes", category: "FrameMeter")
  private var downAt: [ObjectIdentifier: (CFTimeInterval, Int)] = [:]

  init() {
    super.init(target: nil, action: nil)
    cancelsTouchesInView = false
    delaysTouchesBegan = false
    delaysTouchesEnded = false
    delegate = self
  }

  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
  override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
  override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

  private func describe(_ t: UITouch) -> String {
    let p = t.location(in: view)
    let hit = view?.hitTest(p, with: nil)
    let kind = t.type == .pencil ? "pen" : "finger"
    return "\(kind) at \(Int(p.x)),\(Int(p.y)) on \(hit.map { String(describing: type(of: $0)) } ?? "nothing")"
  }

  /// Everything above the touched view that can hold a touch back from it: gesture recognizers that
  /// delay touches, and scroll views that delay their content's touches. Plus whether the status bar
  /// is hidden (iOS then holds back touches near the top edge, in case it's a system swipe).
  private func delayers(_ t: UITouch) -> String {
    var out: [String] = []
    var v = view?.hitTest(t.location(in: view), with: nil)
    while let cur = v {
      for g in cur.gestureRecognizers ?? [] where g.isEnabled && (g.delaysTouchesBegan || g.delaysTouchesEnded) && !(g is TouchSpy) {
        out.append("\(type(of: g))[\(g.delaysTouchesBegan ? "began" : "")\(g.delaysTouchesEnded ? "+ended" : "")]@\(type(of: cur))")
      }
      if let sv = cur as? UIScrollView, sv.delaysContentTouches { out.append("scroll@\(type(of: cur))") }
      v = cur.superview
    }
    let hidden = (view?.window?.windowScene?.statusBarManager?.isStatusBarHidden ?? false) ? "statusbar-hidden" : "statusbar-shown"
    return (out.isEmpty ? "none" : out.joined(separator: ",")) + " " + hidden
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    for t in touches {
      downAt[ObjectIdentifier(t)] = (CACurrentMediaTime(), FrameMeter.shared.rebuilds)
      Self.log.notice("FrameMeter touch down \(self.describe(t), privacy: .public) delayers=\(self.delayers(t), privacy: .public)")
    }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { up(touches, "up") }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { up(touches, "CANCELLED") }

  private func up(_ touches: Set<UITouch>, _ how: String) {
    for t in touches {
      let start = downAt.removeValue(forKey: ObjectIdentifier(t))
      let held = start.map { Int((CACurrentMediaTime() - $0.0) * 1000) } ?? -1
      let rebuilt = start.map { FrameMeter.shared.rebuilds - $0.1 } ?? -1
      Self.log.notice("FrameMeter touch \(how, privacy: .public) \(self.describe(t), privacy: .public) held=\(held)ms rebuilds-while-held=\(rebuilt)")
    }
    if downAt.isEmpty { state = .failed }
  }

  override func reset() { downAt.removeAll() }
}

/// The page in view and the zoom, which change every frame the page moves: read only by the small
/// views that show them, so the notebook screen isn't rebuilt each frame (with the fix on).
@MainActor @Observable
final class CameraState {
  var page = 0
  var zoom: CGFloat = 1
}

/// Reads [camera] in its own body, so only it is redrawn when the page or zoom changes.
struct CameraReader<Content: View>: View {
  let camera: CameraState
  @ViewBuilder let content: (Int, CGFloat) -> Content
  var body: some View { content(camera.page, camera.zoom) }
}
