import TaliCore
import UIKit

/// Knowing when the page's tiles have really been drawn again. The tiled page layer draws its tiles
/// on background threads, each in its own time; on an older iPad, with writing under shapes drawn
/// into them, that can take well over half a second. Whatever stands in for the page meanwhile (a
/// picture of part of it, the carried selection, a held picture of the screen) used to go after a
/// fixed wait, and the page showed blank or half drawn, or with old pieces left in it (the owner's
/// videos, 28 Nov 2026). Now each tile says when it's drawn, and a wait is over once every part of
/// its area that's on screen has been drawn since it began.
struct TileWait {
  let id: Int
  /// The layer's generation when the wait began: only tiles drawn at it or later count.
  let generation: Int
  /// What's still to be drawn, in page units.
  var left: [CGRect]
  let done: () -> Void
}

extension NoteCanvas.Coordinator {
  /// The longest a wait lasts, whatever the tiles do (a tile scrolled off before it was drawn).
  static let tileWaitLongest: TimeInterval = 2
  /// A drawn tile fades in (`PagesLayer.fadeDuration`): what stands in for it waits that long more.
  static let tileFade: TimeInterval = 0.1

  /// Tiles report to the coordinator, on the main thread.
  func installTileReports() {
    guard let pages else { return }
    pages.pages.tileDrawn = { [weak self] rect, generation in
      DispatchQueue.main.async { [weak self] in self?.tileDrawn(rect, generation) }
    }
    // Always called on the main thread (only the notebook asks for tiles to be drawn again).
    pages.pages.invalidated = { [weak self] r in MainActor.assumeIsolated { self?.pageInvalidated(r) } }
  }

  /// Tiles were asked to draw again under [r] (nil: everywhere).
  private func pageInvalidated(_ r: CGRect?) {
    guard let pages else { return }
    let world = CGRect(origin: .zero, size: pages.worldSize)
    let area = (r?.insetBy(dx: -1, dy: -1) ?? world).intersection(world)
    if !area.isNull, area.width > 0, area.height > 0 {
      tileDirty.append((rect: area, generation: pages.pages.generation))
      // Kept short: many small changes become one area.
      if tileDirty.count > 48 {
        let all = tileDirty.dropFirst().reduce(tileDirty[0].rect) { $0.union($1.rect) }
        tileDirty = [(rect: all, generation: pages.pages.generation)]
      }
    }
    // A picture of the page made before this is out of date.
    zoomBackdropStale()
  }

  /// Runs [done] once the tiles under [area] (page units; nil: the whole screen) that are on screen
  /// now have been drawn as the page is now, and have faded in.
  func whenTilesDrawn(_ area: CGRect?, _ done: @escaping () -> Void) {
    guard let canvas, let pages else { return done() }
    let z = max(canvas.zoomScale, 0.01)
    let seen = CGRect(x: canvas.bounds.minX / z, y: canvas.bounds.minY / z, width: canvas.bounds.width / z, height: canvas.bounds.height / z)
    let world = CGRect(origin: .zero, size: pages.worldSize)
    let r = (area?.insetBy(dx: -4, dy: -4) ?? seen).intersection(seen).intersection(world)
    guard !r.isNull, r.width >= 1, r.height >= 1 else { return done() }
    // Only what's really waiting to be drawn: tiles nobody asked for again are never drawn again.
    let left = tileDirty.map { $0.rect.intersection(r) }.filter { !$0.isNull && $0.width >= 0.5 && $0.height >= 0.5 }
    guard !left.isEmpty else { return done() }
    tileWaitCount += 1
    let id = tileWaitCount
    tileWaits.append(TileWait(id: id, generation: pages.pages.generation, left: left, done: done))
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.tileWaitLongest) { [weak self] in self?.finishTileWait(id) }
  }

  private func tileDrawn(_ rect: CGRect, _ generation: Int) {
    if !tileDirty.isEmpty {
      tileDirty = tileDirty.flatMap { d in generation >= d.generation ? Self.subtract(rect, from: d.rect).map { (rect: $0, generation: d.generation) } : [d] }
    }
    guard !tileWaits.isEmpty else { return }
    var finished: [Int] = []
    for i in tileWaits.indices where generation >= tileWaits[i].generation {
      tileWaits[i].left = tileWaits[i].left.flatMap { Self.subtract(rect, from: $0) }
      if tileWaits[i].left.isEmpty { finished.append(tileWaits[i].id) }
    }
    for id in finished {
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.tileFade) { [weak self] in self?.finishTileWait(id) }
    }
  }

  private func finishTileWait(_ id: Int) {
    guard let i = tileWaits.firstIndex(where: { $0.id == id }) else { return }
    tileWaits.remove(at: i).done()
  }

  /// [a] with [b] taken out: up to four rectangles. Slivers under half a unit don't count.
  static func subtract(_ b: CGRect, from a: CGRect) -> [CGRect] {
    let i = a.intersection(b)
    guard !i.isNull, i.width > 0, i.height > 0 else { return [a] }
    var out: [CGRect] = []
    if i.minY > a.minY { out.append(CGRect(x: a.minX, y: a.minY, width: a.width, height: i.minY - a.minY)) }
    if i.maxY < a.maxY { out.append(CGRect(x: a.minX, y: i.maxY, width: a.width, height: a.maxY - i.maxY)) }
    if i.minX > a.minX { out.append(CGRect(x: a.minX, y: i.minY, width: i.minX - a.minX, height: i.height)) }
    if i.maxX < a.maxX { out.append(CGRect(x: i.maxX, y: i.minY, width: a.maxX - i.maxX, height: i.height)) }
    return out.filter { $0.width >= 0.5 && $0.height >= 0.5 }
  }
}
