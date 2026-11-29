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

  enum Activity: String { case pen, scroll, zoom, idle }

  private var link: CADisplayLink?
  private var last: CFTimeInterval = 0
  private var frames = 0
  private var dropped = 0
  private var worst: CFTimeInterval = 0
  private var windowStart: CFTimeInterval = 0
  private var bodies = 0
  private var seen: [Activity: CFTimeInterval] = [:]

  func start() {
    guard Self.enabled, link == nil else { return }
    let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
    // Ask for the screen's full rate (120 Hz on a ProMotion iPad), as writing and scrolling get.
    let most = Float(UIScreen.main.maximumFramesPerSecond)
    l.preferredFrameRateRange = CAFrameRateRange(minimum: most, maximum: most, preferred: most)
    l.add(to: .main, forMode: .common)
    link = l
    Self.log.notice("FrameMeter on, \(Int(most)) Hz, cameraFix=\(Self.cameraFix ? "on" : "off")")
  }

  /// Something is happening now (the line names what happened most recently, within half a second).
  func note(_ what: Activity) { seen[what] = CACurrentMediaTime() }

  /// The notebook screen was rebuilt.
  func body() {
    if link == nil { start() }
    bodies += 1
  }

  func flipCameraFix() {
    Self.cameraFix.toggle()
    Self.log.notice("FrameMeter cameraFix=\(Self.cameraFix ? "on" : "off")")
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
      frames = 0
      dropped = 0
      worst = 0
      bodies = 0
      windowStart = now
    }
  }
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
