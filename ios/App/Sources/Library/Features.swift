import SwiftUI

/// Settings › Tips and tricks (Android's `FeaturesCard`): the smaller things the app can do, each
/// with how to use it or turn it on, in the same card as the first-run tour. The same steps as
/// Android's, in the same order; Android's starred pens and S Pen button are Apple Pencil's here.
struct FeaturesCard: View {
  var onDone: () -> Void
  var body: some View {
    let first: [TourStep] = [
      TourStep(title: L("feat_circle_title"), body: L("feat_circle_body"), picture: AnyView(CircleSelectPicture())),
      TourStep(title: L("feat_box_title"), body: L("feat_box_body"), picture: AnyView(BoxPicture())),
      TourStep(title: L("feat_hold_title"), body: L("feat_hold_body"), picture: AnyView(HoldCirclePicture())),
      TourStep(title: L("feat_shapes_title"), body: L("feat_shapes_body"), picture: AnyView(ShapesPicture())),
      TourStep(title: L("feat_scribble_title"), body: L("feat_scribble_body"), picture: AnyView(ScribblePicture())),
      TourStep(title: L("feat_erases_title"), body: L("feat_erases_body"), picture: AnyView(ErasesPicture())),
      TourStep(title: L("feat_pencil_title"), body: L("feat_pencil_body"), picture: AnyView(DoubleTapPicture())),
    ]
    let rest: [TourStep] = [
      TourStep(title: L("feat_fingers_title"), body: L("feat_fingers_body"), picture: AnyView(FingersPicture())),
      TourStep(title: L("feat_record_title"), body: L("feat_record_body"), picture: AnyView(RecordPicture())),
      TourStep(title: L("feat_files_title"), body: L("feat_files_body"), picture: AnyView(FilesPicture())),
      TourStep(title: L("feat_fill_title"), body: L("feat_fill_body"), picture: AnyView(FillShapePicture())),
      TourStep(title: L("feat_shot_title"), body: L("feat_shot_body"), picture: AnyView(ShotPicture())),
      TourStep(title: L("feat_lock_title"), body: L("feat_lock_body"), picture: AnyView(LockPicture())),
      TourStep(title: L("feat_laser_title"), body: L("feat_laser_body"), picture: AnyView(LaserPicture())),
      TourStep(title: L("feat_pages_title"), body: L("feat_pages_body"), picture: AnyView(PagesPicture())),
      TourStep(title: L("feat_quick_title"), body: L("feat_quick_body"), picture: AnyView(QuickOpenPicture())),
      TourStep(title: L("feat_room_title"), body: L("feat_room_body"), picture: AnyView(RoomPicture())),
      TourStep(title: L("feat_star_title"), body: L("feat_star_body"), picture: AnyView(StarNotebookPicture())),
    ]
    StepsCard(steps: first + TourStep.switchBack + rest, finish: L("done"), heading: L("tips_and_tricks"), onDone: onDone)
  }
}

private let blue = Color(argb: 0xFF2F_6FE0)
private let red = Color(argb: 0xFFE5_484D)

/// A short word in a pill, as the app's badges and bubbles look.
private func pill(_ ctx: GraphicsContext, _ text: String, at: CGPoint, _ bg: Color, alpha: Double = 1) {
  let word = ctx.resolve(Text(text).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.white.opacity(alpha)))
  let size = word.measure(in: CGSize(width: 400, height: 40))
  let w = size.width + 18, h: CGFloat = 24
  ctx.fill(Path(roundedRect: CGRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h), cornerRadius: h / 2), with: .color(bg.opacity(alpha)))
  ctx.draw(word, at: at)
}

/// A fingertip: a soft round touch.
private func finger(_ ctx: GraphicsContext, _ at: CGPoint, _ c: TaliColors) {
  ctx.fill(circle(at, 17), with: .color(c.accent.opacity(0.18)))
  ctx.stroke(circle(at, 17), with: .color(c.accent.opacity(0.55)), lineWidth: 1.5)
}

/// A ring filling round [at] while something is held, [part] (0..1) of the way.
private func holdRing(_ ctx: GraphicsContext, _ at: CGPoint, _ part: Double, _ c: TaliColors) {
  var arc = Path()
  arc.addArc(center: at, radius: 21, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * part), clockwise: false)
  ctx.stroke(arc, with: .color(c.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
}

private func dashedRect(_ ctx: GraphicsContext, _ r: CGRect, _ c: TaliColors) {
  ctx.stroke(Path(r), with: .color(c.accent), style: StrokeStyle(lineWidth: 1.6, dash: [5, 4]))
}

private func triangle(_ ctx: GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ s: CGFloat, _ color: Color, _ width: CGFloat = 2.6) {
  var p = Path()
  p.move(to: CGPoint(x: cx - s, y: cy + s * 0.75))
  p.addLine(to: CGPoint(x: cx, y: cy - s * 0.85))
  p.addLine(to: CGPoint(x: cx + s, y: cy + s * 0.75))
  p.closeSubpath()
  ink(ctx, p, color, width)
}

/// A padlock, closed or with its shackle lifted by [open] (0..1).
private func padlock(_ ctx: GraphicsContext, _ at: CGPoint, _ c: TaliColors, open: Double) {
  ctx.fill(Path(roundedRect: CGRect(x: at.x - 16, y: at.y - 16, width: 32, height: 32), cornerRadius: 10), with: .color(.white))
  ctx.fill(Path(roundedRect: CGRect(x: at.x - 8, y: at.y - 2, width: 16, height: 12), cornerRadius: 2.5), with: .color(c.accent))
  let lift = 4 * open
  var shackle = Path()
  shackle.move(to: CGPoint(x: at.x - 5, y: at.y - 2 - lift))
  shackle.addLine(to: CGPoint(x: at.x - 5, y: at.y - 6 - lift))
  shackle.addCurve(
    to: CGPoint(x: at.x + 5, y: at.y - 6 - lift), control1: CGPoint(x: at.x - 5, y: at.y - 12 - lift), control2: CGPoint(x: at.x + 5, y: at.y - 12 - lift))
  shackle.addLine(to: CGPoint(x: at.x + 5, y: at.y - 2 - (open > 0.5 ? 4 + lift : 0)))
  ctx.stroke(shackle, with: .color(c.accent), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
}

private func card(_ ctx: GraphicsContext, _ r: CGRect, _ corner: CGFloat, _ edge: Color) {
  ctx.fill(Path(roundedRect: r, cornerRadius: corner), with: .color(.white))
  ctx.stroke(Path(roundedRect: r, cornerRadius: corner), with: .color(edge), lineWidth: 1)
}

private struct BoxPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.6, still: 0.9) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ink(ctx, partial(cursive(w * 0.3, w * 0.7, h * 0.62, 12, seed: 1), 1), c.ink, 2.4)
        let l = w * 0.24, r = w * 0.76, top = h * 0.42, b = h * 0.74
        dashedRect(ctx, CGRect(x: l, y: top, width: r - l, height: b - top), c)
        let menuY = h * 0.22
        let menu = Path(roundedRect: CGRect(x: w * 0.3, y: menuY - 16, width: w * 0.4, height: 32), cornerRadius: 14)
        ctx.fill(menu, with: .color(c.surface))
        ctx.stroke(menu, with: .color(c.line), lineWidth: 1)
        let btn = CGPoint(x: w * 0.56, y: menuY)
        if t >= 0.25 && t <= 0.38 { ctx.fill(circle(btn, 14), with: .color(c.accentSoft)) }
        ctx.stroke(Path(CGRect(x: btn.x - 6, y: btn.y - 6, width: 12, height: 12)), with: .color(c.ink), lineWidth: 1.8)
        for x in [w * 0.38, w * 0.47, w * 0.65] { ctx.fill(circle(CGPoint(x: x, y: menuY), 2.5), with: .color(c.inkFaint)) }
        let box = ease(phase(t, 0.4, 0.65))
        let g: CGFloat = 5
        let outline = [CGPoint(x: l + g, y: top + g), CGPoint(x: r - g, y: top + g), CGPoint(x: r - g, y: b - g), CGPoint(x: l + g, y: b - g), CGPoint(x: l + g, y: top + g)]
        if box > 0 { ink(ctx, partial(outline, box), blue, 2.6) }
      }
    }
  }
}

/// Android's starred pens and S Pen button, as Apple Pencil's double-tap: each one hops between
/// the pen and the eraser.
private struct DoubleTapPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.6, still: 0.7) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let erasing = t >= 0.5
        let top = h * 0.14
        for (i, x) in [w * 0.32, w * 0.68].enumerated() {
          if (i == 1) == erasing {
            ctx.fill(Path(roundedRect: CGRect(x: x - 18, y: top - 8, width: 36, height: 92), cornerRadius: 12), with: .color(c.accentSoft))
          }
          if i == 0 {
            card(ctx, CGRect(x: x - 8, y: top + 12, width: 16, height: 64), 4, c.line)
            ctx.fill(Path(CGRect(x: x - 8, y: top + 40, width: 16, height: 6)), with: .color(c.ink))
            var tip = Path()
            tip.move(to: CGPoint(x: x - 6, y: top + 12))
            tip.addLine(to: CGPoint(x: x, y: top))
            tip.addLine(to: CGPoint(x: x + 6, y: top + 12))
            tip.closeSubpath()
            ctx.fill(tip, with: .color(c.ink))
          } else {
            card(ctx, CGRect(x: x - 9, y: top + 18, width: 18, height: 58), 4, c.line)
            ctx.fill(Path(roundedRect: CGRect(x: x - 9, y: top + 4, width: 18, height: 18), cornerRadius: 5), with: .color(Color(argb: 0xFFF4_A7B9)))
          }
        }
        let tapped = t < 0.5 ? phase(t, 0.36, 0.48) : phase(t, 0.86, 0.98)
        pencil(ctx, c, y: h * 0.86, l: w * 0.16, r: w * 0.74, tapped: tapped)
      }
    }
  }
}

private struct FingersPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.4, still: 0.9) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ruledPage(ctx, size, c)
        let pts = cursive(w * 0.12, w * 0.88, h * 0.4, 13, seed: 3)
        if !(t >= 0.35 && t <= 0.72) { ink(ctx, partial(pts, t > 0.72 ? 1 : ease(phase(t, 0, 0.25))), c.ink, 2.4) }
        let y = h * 0.74
        if t >= 0.28 && t <= 0.4 { for x in [w * 0.42, w * 0.58] { finger(ctx, CGPoint(x: x, y: y), c) } }
        if t >= 0.66 && t <= 0.78 { for x in [w * 0.34, w * 0.5, w * 0.66] { finger(ctx, CGPoint(x: x, y: y), c) } }
      }
    }
  }
}

private struct FillShapePicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.4, still: 0.9) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        var blob = Path()
        for k in 0...48 {
          let a = CGFloat(k) / 48 * 2 * .pi
          let rr = 1 + 0.12 * sin(a * 3) + 0.06 * cos(a * 5)
          let p = CGPoint(x: w * 0.5 + cos(a) * w * 0.3 * rr, y: h * 0.5 + sin(a) * h * 0.3 * rr)
          if k == 0 { blob.move(to: p) } else { blob.addLine(to: p) }
        }
        blob.closeSubpath()
        let tap = CGPoint(x: w * 0.45, y: h * 0.52)
        let spread = ease(phase(t, 0.25, 0.6))
        if spread > 0 {
          var inside = ctx
          inside.clip(to: blob)
          inside.fill(circle(tap, w * 0.6 * spread), with: .color(Color(argb: 0xFF8B_C4F0)))
        }
        ink(ctx, blob, c.ink, 2.6)
        if t >= 0.15 && t <= 0.3 { finger(ctx, tap, c) }
      }
    }
  }
}

private struct ShotPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4, still: 0.8) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ruledPage(ctx, size, c)
        triangle(ctx, w * 0.3, h * 0.42, 18, c.ink)
        ink(ctx, partial(cursive(w * 0.48, w * 0.85, h * 0.48, 10, seed: 4), 1), blue, 2.2)
        let drawn = ease(phase(t, 0.05, 0.35))
        let l = w * 0.14, r = w * 0.9, top = h * 0.24, b = h * 0.62
        if t < 0.45 { dashedRect(ctx, CGRect(x: l, y: top, width: (r - l) * drawn, height: (b - top) * drawn), c) }
        if t >= 0.45 && t <= 0.55 {
          ctx.fill(Path(CGRect(x: l, y: top, width: r - l, height: b - top)), with: .color(.white.opacity((1 - phase(t, 0.45, 0.55)) * 0.9)))
        }
        let slide = ease(phase(t, 0.55, 0.7))
        if slide > 0 {
          let y = h - h * 0.42 * slide
          card(ctx, CGRect(x: w * 0.22, y: y, width: w * 0.56, height: h * 0.36), 10, c.line)
          triangle(ctx, w * 0.36, y + h * 0.16, 10, c.ink, 1.8)
          ink(ctx, partial(cursive(w * 0.46, w * 0.72, y + h * 0.2, 6, seed: 4), 1), blue, 1.6)
        }
      }
    }
  }
}

private struct LockPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.2, still: 0.5) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ctx.stroke(Path(roundedRect: CGRect(x: w * 0.25, y: h * 0.35, width: w * 0.5, height: h * 0.4), cornerRadius: 4), with: .color(c.ink), lineWidth: 2.6)
        let lock = CGPoint(x: w * 0.5, y: h * 0.2)
        padlock(ctx, lock, c, open: ease(phase(t, 0.65, 0.75)))
        if t >= 0.25 && t <= 0.68 {
          finger(ctx, CGPoint(x: w * 0.5, y: h * 0.6), c)
          holdRing(ctx, lock, phase(t, 0.3, 0.65), c)
        }
      }
    }
  }
}

private struct LaserPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.6, still: 0.5) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ruledPage(ctx, size, c)
        let pts = (0..<60).map { k -> CGPoint in
          let a = CGFloat(k) / 59 * 2.2 * .pi
          return CGPoint(x: w * 0.5 + cos(a) * w * 0.28 * (1 - CGFloat(k) / 200), y: h * 0.5 + sin(a) * h * 0.22)
        }
        let fade = 1 - phase(t, 0.62, 0.85)
        if fade > 0 {
          let p = partial(pts, ease(phase(t, 0, 0.4)))
          ctx.stroke(p, with: .color(red.opacity(0.25 * fade)), style: StrokeStyle(lineWidth: 12 * fade, lineCap: .round))
          ctx.stroke(p, with: .color(Color(argb: 0xFFFF_B3B5).opacity(fade)), style: StrokeStyle(lineWidth: 2.5 * fade + 0.5, lineCap: .round))
        }
      }
    }
  }
}

private struct PagesPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4, still: 0.65) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let pw = w * 0.2, ph = h * 0.36
        func slot(_ i: Int) -> CGPoint { CGPoint(x: w * 0.12 + CGFloat(i % 3) * w * 0.28, y: h * 0.08 + CGFloat(i / 3) * h * 0.48) }
        func page(_ at: CGPoint, _ edge: Color, _ width: CGFloat) {
          let r = CGRect(origin: at, size: CGSize(width: pw, height: ph))
          ctx.fill(Path(roundedRect: r, cornerRadius: 5), with: .color(.white))
          ctx.stroke(Path(roundedRect: r, cornerRadius: 5), with: .color(edge), lineWidth: width)
        }
        let move = ease(phase(t, 0.2, 0.6))
        for p in 1...4 {
          let from = slot(p), to = slot(p - 1)
          let at = CGPoint(x: from.x + (to.x - from.x) * move, y: from.y + (to.y - from.y) * move)
          page(at, c.line, 1)
          for k in 1...3 {
            let y = at.y + ph * CGFloat(k) / 4
            line(ctx, CGPoint(x: at.x + 6, y: y), CGPoint(x: at.x + pw - 6, y: y), c.line, 1)
          }
        }
        let a = slot(0), z = slot(4)
        let lifted = t >= 0.1 && t <= 0.7
        let held = CGPoint(x: a.x + (z.x - a.x) * move, y: a.y + (z.y - a.y) * move - (lifted ? 6 : 0))
        page(held, c.accent, 2)
        ink(ctx, partial(cursive(held.x + 6, held.x + pw - 6, held.y + ph * 0.4, 5), 1), c.ink, 1.4)
        if lifted { finger(ctx, CGPoint(x: held.x + pw / 2, y: held.y + ph / 2), c) }
      }
    }
  }
}

private struct RoomPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.8, still: 0.5) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let hide = t < 0.5 ? ease(phase(t, 0.15, 0.35)) : 1 - ease(phase(t, 0.7, 0.9))
        ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 12), with: .color(c.desk))
        let page = CGSize(width: w * (0.62 + 0.16 * hide), height: h * (0.7 + 0.22 * hide))
        let po = CGPoint(x: (w - page.width) / 2, y: h * (0.22 - 0.18 * hide))
        ctx.fill(Path(roundedRect: CGRect(origin: po, size: page), cornerRadius: 4), with: .color(.white))
        var y = po.y + 14
        while y < po.y + page.height {
          line(ctx, CGPoint(x: po.x + 6, y: y), CGPoint(x: po.x + page.width - 6, y: y), c.line, 1)
          y += 14
        }
        let barY = h * 0.08 - h * 0.2 * hide
        ctx.fill(Path(roundedRect: CGRect(x: w * 0.2, y: barY - 10, width: w * 0.6, height: 20), cornerRadius: 10), with: .color(c.surface))
        ctx.fill(Path(roundedRect: CGRect(x: w * 0.84, y: barY - 10, width: w * 0.12, height: 20), cornerRadius: 10), with: .color(c.surface))
        ctx.fill(Path(CGRect(x: 0, y: h - 6, width: w, height: 6)), with: .color(c.inkMuted.opacity(0.5 * (1 - hide))))
      }
    }
  }
}

private struct StarNotebookPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.6, still: 0.8) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let spines = [Color(argb: 0xFF7C_5CE0), Color(argb: 0xFF2F_A37A), blue]
        for (i, col) in spines.enumerated() {
          let x = w * (0.06 + CGFloat(i) * 0.32), y = h * 0.28
          card(ctx, CGRect(x: x, y: y, width: w * 0.26, height: h * 0.46), 8, c.line)
          ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: 8, height: h * 0.46), cornerRadius: 3), with: .color(col))
          for k in 1...3 {
            let ly = y + h * 0.46 * CGFloat(k) / 4
            line(ctx, CGPoint(x: x + 14, y: ly), CGPoint(x: x + w * 0.26 - 6, y: ly), c.line, 1)
          }
        }
        if t >= 0.1 && t <= 0.35 { finger(ctx, CGPoint(x: w * 0.51, y: h * 0.51), c) }
        let pop = ease(phase(t, 0.38, 0.5))
        if pop > 0 {
          let s = pop < 1 ? pop * 1.25 : 1
          star(ctx, CGPoint(x: w * 0.62, y: h * 0.7), 9 * s, 9 * s * 0.42, starGold)
        }
      }
    }
  }
}

/// Circle to select: a loop drawn round a word, the pen pressed on it until it glows, then the loop
/// pulls tight into the selection's frame (Android's `CircleSelectPicture`).
private struct CircleSelectPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.2, still: 0.8) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ruledPage(ctx, size, c)
        ink(ctx, partial(cursive(w * 0.28, w * 0.72, h * 0.55, 12, seed: 2), 1), c.ink, 2.4)
        let ring = (0..<64).map { k -> CGPoint in
          let a = -Double.pi * 0.6 + Double(k) / 63 * Double.pi * 2.08
          return CGPoint(x: w * 0.5 + cos(a) * w * 0.32, y: h * 0.5 + sin(a) * h * 0.24)
        }
        let drawn = ease(phase(t, 0.02, 0.35))
        let press = phase(t, 0.42, 0.6)
        let caught = ease(phase(t, 0.6, 0.75))
        if caught <= 0 {
          if press > 0 {
            ctx.stroke(partial(ring, 1), with: .color(c.accent.opacity(0.25 * press)), style: StrokeStyle(lineWidth: 10, lineCap: .round))
          }
          ink(ctx, partial(ring, drawn), blue, 2.4)
          if press > 0 { finger(ctx, ring[10], c) }
        } else {
          let l = w * 0.26, r = w * 0.74, top = h * 0.38, b = h * 0.62
          let box = ring.map { p -> CGPoint in
            let q = CGPoint(x: min(max(p.x, l), r), y: min(max(p.y, top), b))
            return CGPoint(x: p.x + (q.x - p.x) * caught, y: p.y + (q.y - p.y) * caught)
          }
          ctx.stroke(partial(box, 1), with: .color(c.accent), style: StrokeStyle(lineWidth: 1.8, dash: [5, 4]))
        }
      }
    }
  }
}

/// A hand's scribble, as Tali scribbles (Android's `scribble`): tall, narrow strokes up and down,
/// leaning forward, reaching above and below the word, each a little different, travelling along from
/// [x0] to [x1] around [y] ([r] about half the word's height), with soft rounded turns.
private func scribble(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, _ r: CGFloat) -> [CGPoint] {
  let legs = 13
  let lean = r * 0.45
  var corners: [CGPoint] = []
  for k in 0...legs {
    let f = CGFloat(k) / CGFloat(legs)
    // Bunched at the start, then travelling faster, as a hand speeds up.
    let x = x0 + (x1 - x0) * (f * 0.75 + f * f * 0.25) + sin(CGFloat(k) * 2.3) * r * 0.12
    let up = k % 2 == 1
    let reach = r * (up ? 1.5 + 0.25 * sin(CGFloat(k) * 1.7) : 1.4 + 0.2 * cos(CGFloat(k) * 1.3))
    corners.append(CGPoint(x: x + (up ? lean : -lean * 0.4), y: y + (up ? -reach : reach)))
  }
  // Soft, rounded turns as a hand makes them: each corner cut well short and joined by a curve.
  var out = [corners[0]]
  for k in 1..<(corners.count - 1) {
    let a = corners[k - 1], c = corners[k], b = corners[k + 1]
    let inA = CGPoint(x: c.x + (a.x - c.x) * 0.32, y: c.y + (a.y - c.y) * 0.32)
    let outB = CGPoint(x: c.x + (b.x - c.x) * 0.32, y: c.y + (b.y - c.y) * 0.32)
    for t in 0...10 {
      let u = CGFloat(t) / 10
      let p = CGPoint(
        x: inA.x * (1 - u) * (1 - u) + c.x * 2 * u * (1 - u) + outB.x * u * u,
        y: inA.y * (1 - u) * (1 - u) + c.y * 2 * u * (1 - u) + outB.y * u * u)
      out.append(p)
    }
  }
  out.append(corners[corners.count - 1])
  return out
}

/// Scribble to delete: a word is scribbled over and goes with the scribble; the line below stays.
private struct ScribblePicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.2, still: 0.5) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ruledPage(ctx, size, c)
        let gone = 1 - ease(phase(t, 0.62, 0.76))
        if gone > 0 { ink(ctx, partial(cursive(w * 0.2, w * 0.62, h * 0.4, 13, seed: 5), ease(phase(t, 0, 0.22))), c.ink.opacity(gone), 2.4) }
        ink(ctx, partial(cursive(w * 0.2, w * 0.78, h * 0.72, 13, seed: 6), 1), c.ink, 2.4)
        let drawn = phase(t, 0.28, 0.58)
        if drawn > 0 && gone > 0 { ink(ctx, partial(scribble(w * 0.17, w * 0.62, h * 0.36, 13), drawn), blue.opacity(gone), 2.2) }
      }
    }
  }
}

/// A wobbly circle by hand, the pen held still at its end (a ring fills), then it snaps round and
/// shows its dot (Android's `HoldCirclePicture`).
private struct HoldCirclePicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.2, still: 0.85) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let o = CGPoint(x: w * 0.5, y: h * 0.52)
        let rr = min(w, h) * 0.3
        let n = 72
        let turn = 2.08 * Double.pi
        let start = -Double.pi * 0.5
        let snap = ease(phase(t, 0.58, 0.68))
        let pts = (0...n).map { k -> CGPoint in
          let a = start + turn * Double(k) / Double(n)
          // Nearly round already, as a careful hand circle is; holding makes it exact.
          let wob = 1 + (0.035 * sin(a * 3 + 0.6) + 0.02 * cos(a * 5)) * (1 - snap)
          let sx = 1 + 0.03 * (1 - snap)
          return CGPoint(x: o.x + cos(a) * rr * wob * sx, y: o.y + sin(a) * rr * wob)
        }
        if snap < 1 {
          ink(ctx, partial(pts, ease(phase(t, 0.02, 0.4))), c.ink, 2.8)
        } else {
          ctx.stroke(circle(o, rr), with: .color(c.ink), lineWidth: 2.8)
        }
        let hold = phase(t, 0.42, 0.58)
        if hold > 0 && snap < 1, let tip = pts.last {
          var arc = Path()
          arc.addArc(center: tip, radius: 14, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * hold), clockwise: false)
          ctx.stroke(arc, with: .color(c.accent), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        if snap >= 1 {
          let grow = ease(phase(t, 0.76, 0.9))
          handle(ctx, CGPoint(x: o.x + rr * 0.71, y: o.y - rr * 0.71), c)
          if grow > 0 && t < 0.95 { ctx.stroke(circle(o, rr * (1 + 0.15 * grow)), with: .color(c.accent.opacity(0.3 * (1 - grow))), lineWidth: 2) }
        }
      }
    }
  }
}

/// The basic shapes pop in one by one, then a starred subject's shapes join them below (Android's
/// `ShapesPicture`).
private struct ShapesPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 5.2, still: 0.8) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let s: CGFloat = 15, sw: CGFloat = 2.2
        let round = StrokeStyle(lineWidth: sw, lineCap: .round, lineJoin: .round)
        let cols: [CGFloat] = [0.2, 0.5, 0.8]
        for k in 0..<6 {
          let a = ease(phase(t, 0.04 + Double(k) * 0.06, 0.14 + Double(k) * 0.06))
          guard a > 0 else { continue }
          let o = CGPoint(x: w * cols[k % 3], y: h * (0.16 + CGFloat(k / 3) * 0.27) + 6 * (1 - a))
          let col = c.ink.opacity(a)
          var p = Path()
          switch k {
          case 0:
            p.move(to: CGPoint(x: o.x - s, y: o.y + s * 0.6))
            p.addLine(to: CGPoint(x: o.x + s, y: o.y - s * 0.6))
            p.move(to: CGPoint(x: o.x + s * 0.35, y: o.y - s * 0.62))
            p.addLine(to: CGPoint(x: o.x + s, y: o.y - s * 0.6))
            p.addLine(to: CGPoint(x: o.x + s * 0.72, y: o.y - s * 0.02))
          case 1: p = circle(o, s * 0.9)
          case 2: p = Path(CGRect(x: o.x - s, y: o.y - s * 0.7, width: 2 * s, height: 1.4 * s))
          case 3:
            triangle(ctx, o.x, o.y, s * 0.95, col, sw)
            continue
          case 4:
            for i in 0..<10 {
              let r = i % 2 == 0 ? s : s * 0.45
              let ang = -Double.pi / 2 + Double(i) * Double.pi / 5
              let q = CGPoint(x: o.x + r * cos(ang), y: o.y + r * sin(ang))
              if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
          default:
            p.move(to: CGPoint(x: o.x - s, y: o.y))
            p.addCurve(to: CGPoint(x: o.x + s, y: o.y), control1: CGPoint(x: o.x - s * 0.4, y: o.y - s * 1.3), control2: CGPoint(x: o.x + s * 0.4, y: o.y + s * 1.3))
          }
          ctx.stroke(p, with: .color(col), style: round)
        }
        let sub = ease(phase(t, 0.5, 0.62))
        guard sub > 0 else { return }
        let y = h * 0.8 + 8 * (1 - sub)
        ctx.fill(Path(roundedRect: CGRect(x: w * 0.04, y: y - 24, width: w * 0.92, height: 48), cornerRadius: 12), with: .color(c.accentSoft.opacity(sub)))
        let starR = 8 * (sub < 1 ? sub : 1)
        star(ctx, CGPoint(x: w * 0.1, y: y), starR, starR * 0.42, starGold)
        let col = c.ink.opacity(sub)
        // A pin support on hatched ground, a resistor and a stack.
        let px = w * 0.3
        triangle(ctx, px, y - 2, s * 0.7, col, sw)
        line(ctx, CGPoint(x: px - s, y: y + s * 0.6), CGPoint(x: px + s, y: y + s * 0.6), col, sw, round: true)
        for k in 0...3 {
          let x = px - s + CGFloat(k) * s * 0.6
          line(ctx, CGPoint(x: x + 4, y: y + s * 0.6), CGPoint(x: x, y: y + s * 0.6 + 5), col, 1.4)
        }
        let rx = w * 0.56
        var zig = Path()
        zig.move(to: CGPoint(x: rx - s * 1.3, y: y))
        zig.addLine(to: CGPoint(x: rx - s * 0.7, y: y))
        for k in 0..<6 {
          zig.addLine(to: CGPoint(x: rx - s * 0.7 + (CGFloat(k) + 0.5) * s * 1.4 / 6, y: y + (k % 2 == 0 ? -1 : 1) * s * 0.45))
        }
        zig.addLine(to: CGPoint(x: rx + s * 0.7, y: y))
        zig.addLine(to: CGPoint(x: rx + s * 1.3, y: y))
        ctx.stroke(zig, with: .color(col), style: round)
        let sx = w * 0.82
        ctx.stroke(Path(CGRect(x: sx - s * 0.5, y: y - s, width: s, height: 2 * s)), with: .color(col), lineWidth: sw)
        for k in 1...2 {
          let ly = y - s + CGFloat(k) * s * 2 / 3
          line(ctx, CGPoint(x: sx - s * 0.5, y: ly), CGPoint(x: sx + s * 0.5, y: ly), col, 1.6)
        }
      }
    }
  }
}

/// A page; the mic is tapped, its bar records (a red Done and a moving wave), and on Add the memo
/// pops in beside the page and plays (Android's `RecordPicture`).
private struct RecordPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 5.2, still: 0.9) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        card(ctx, CGRect(x: w * 0.04, y: h * 0.06, width: w * 0.46, height: h * 0.88), 6, c.line)
        for k in 0..<6 {
          let y = h * (0.2 + CGFloat(k) * 0.12)
          line(ctx, CGPoint(x: w * 0.08, y: y), CGPoint(x: w * 0.46, y: y), c.line, 1)
        }
        // Dark ink on the white page, in dark mode too.
        ink(ctx, partial(cursive(w * 0.09, w * 0.44, h * 0.2 - 2, 7, seed: 1), 1), Color(argb: 0xFF2B_2640), 1.8)
        let mic = CGPoint(x: w * 0.8, y: h * 0.13)
        ctx.fill(circle(mic, 15), with: .color(c.surface))
        ctx.stroke(circle(mic, 15), with: .color(c.line), lineWidth: 1)
        ctx.fill(Path(roundedRect: CGRect(x: mic.x - 3.5, y: mic.y - 8, width: 7, height: 11), cornerRadius: 3.5), with: .color(c.ink))
        var cup = Path()
        cup.addArc(center: CGPoint(x: mic.x, y: mic.y + 0.5), radius: 6, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        ctx.stroke(cup, with: .color(c.ink), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        line(ctx, CGPoint(x: mic.x, y: mic.y + 6.5), CGPoint(x: mic.x, y: mic.y + 9), c.ink, 1.5, round: true)
        if t >= 0.04 && t <= 0.14 { finger(ctx, mic, c) }
        let bar = ease(phase(t, 0.12, 0.2)) * (1 - ease(phase(t, 0.56, 0.62)))
        let top = h * 0.3
        let dot = CGPoint(x: w * 0.55 + 17, y: top + 17)
        if bar > 0 {
          let barShape = Path(roundedRect: CGRect(x: w * 0.55, y: top, width: w * 0.42, height: 34), cornerRadius: 17)
          ctx.fill(barShape, with: .color(c.surface.opacity(bar)))
          ctx.stroke(barShape, with: .color(c.line.opacity(bar)), lineWidth: 1)
          let breathe = sin(t * 40) * 0.5 + 0.5
          ctx.fill(circle(dot, 10 + 3 * breathe), with: .color(red.opacity(0.2 * bar)))
          ctx.fill(circle(dot, 8), with: .color(red.opacity(bar)))
          for k in 0..<7 {
            let x = dot.x + 18 + CGFloat(k) * 6
            let wave = sin(Double(k) * 1.4 + t * 60) * 0.5 + 0.5
            let amp = CGFloat(0.3 + 0.7 * wave) * 16 * bar
            line(ctx, CGPoint(x: x, y: dot.y - amp / 2), CGPoint(x: x, y: dot.y + amp / 2), c.accent.opacity(bar), 3, round: true)
          }
        }
        if t >= 0.5 && t <= 0.57 { finger(ctx, dot, c) }
        let pop = phase(t, 0.6, 0.72)
        if pop > 0 {
          let m = CGPoint(x: w * 0.6, y: h * 0.6)
          let k = pop < 1 ? ease(pop) * (1 + 0.25 * sin(pop * .pi)) : 1
          ctx.fill(circle(m, 14 * k), with: .color(c.accent))
          var tri = Path()
          tri.move(to: CGPoint(x: m.x - 3, y: m.y - 5))
          tri.addLine(to: CGPoint(x: m.x + 5, y: m.y))
          tri.addLine(to: CGPoint(x: m.x - 3, y: m.y + 5))
          tri.closeSubpath()
          ctx.fill(tri, with: .color(c.onAccent))
          let play = phase(t, 0.76, 0.98)
          if play > 0 {
            var ring = Path()
            ring.addArc(center: m, radius: 19, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * play), clockwise: false)
            ctx.stroke(ring, with: .color(c.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
          }
        }
      }
    }
  }
}

/// The + button is tapped and a notebook, a PDF and a picture land in the library (Android's
/// `FilesPicture`).
private struct FilesPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.6, still: 0.7) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let plus = CGPoint(x: w * 0.86, y: h * 0.84)
        ctx.fill(Path(roundedRect: CGRect(x: plus.x - 16, y: plus.y - 16, width: 32, height: 32), cornerRadius: 11), with: .color(c.accent))
        line(ctx, CGPoint(x: plus.x - 7, y: plus.y), CGPoint(x: plus.x + 7, y: plus.y), c.onAccent, 2.2, round: true)
        line(ctx, CGPoint(x: plus.x, y: plus.y - 7), CGPoint(x: plus.x, y: plus.y + 7), c.onAccent, 2.2, round: true)
        if t >= 0.04 && t <= 0.14 { finger(ctx, plus, c) }
        let cw = w * 0.2, ch = h * 0.46
        let pdfRed = Color(argb: 0xFFD6_4545), pink = Color(argb: 0xFFD9_529A)
        let slideOrange = Color(argb: 0xFFD9_622B)
        // A notebook, a PDF, PowerPoint slides and a picture.
        for k in 0...3 {
          let a = ease(phase(t, 0.16 + Double(k) * 0.08, 0.32 + Double(k) * 0.08)) * (1 - phase(t, 0.9, 0.98))
          guard a > 0 else { continue }
          let x = w * (0.03 + CGFloat(k) * 0.245)
          let y = h * 0.12 + 10 * (1 - a)
          if k == 0 {
            let r = CGRect(x: x, y: y, width: cw, height: ch)
            ctx.fill(Path(roundedRect: r, cornerRadius: 7), with: .color(.white.opacity(a)))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 7), with: .color(c.line.opacity(a)), lineWidth: 1)
            ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: 7, height: ch), cornerRadius: 3), with: .color(Color(argb: 0xFF7C_5CE0).opacity(a)))
            for l in 1...4 {
              let ly = y + ch * CGFloat(l) / 5
              line(ctx, CGPoint(x: x + 12, y: ly), CGPoint(x: x + cw - 6, y: ly), c.line.opacity(a), 1)
            }
          } else {
            let fold: CGFloat = 12
            var sheet = Path()
            sheet.move(to: CGPoint(x: x, y: y))
            sheet.addLine(to: CGPoint(x: x + cw - fold, y: y))
            sheet.addLine(to: CGPoint(x: x + cw, y: y + fold))
            sheet.addLine(to: CGPoint(x: x + cw, y: y + ch))
            sheet.addLine(to: CGPoint(x: x, y: y + ch))
            sheet.closeSubpath()
            ctx.fill(sheet, with: .color(.white.opacity(a)))
            ctx.stroke(sheet, with: .color(c.line.opacity(a)), lineWidth: 1)
            var corner = Path()
            corner.move(to: CGPoint(x: x + cw - fold, y: y))
            corner.addLine(to: CGPoint(x: x + cw - fold, y: y + fold))
            corner.addLine(to: CGPoint(x: x + cw, y: y + fold))
            corner.closeSubpath()
            ctx.fill(corner, with: .color(c.sunken.opacity(a)))
            if k == 2 {
              // A slide: a title bar and a little chart.
              ctx.fill(Path(CGRect(x: x + 5, y: y + ch * 0.2, width: cw - 10, height: ch * 0.12)), with: .color(slideOrange.opacity(0.3 * a)))
              for b in 0...2 {
                let bh = ch * (0.12 + 0.08 * CGFloat(b))
                ctx.fill(Path(CGRect(x: x + 8 + CGFloat(b) * 9, y: y + ch * 0.68 - bh, width: 6, height: bh)), with: .color(slideOrange.opacity(0.55 * a)))
              }
              pill(ctx, "PPT", at: CGPoint(x: x + cw / 2, y: y + ch * 0.86), slideOrange, alpha: a)
            } else if k == 1 {
              for l in 1...3 {
                let ly = y + ch * (0.22 + CGFloat(l) * 0.14)
                line(ctx, CGPoint(x: x + 6, y: ly), CGPoint(x: x + cw - 6, y: ly), c.line.opacity(a), 1.5)
              }
              pill(ctx, "PDF", at: CGPoint(x: x + cw / 2, y: y + ch * 0.86), pdfRed, alpha: a)
            } else {
              var hills = Path()
              hills.move(to: CGPoint(x: x + 6, y: y + ch * 0.62))
              hills.addLine(to: CGPoint(x: x + cw * 0.38, y: y + ch * 0.32))
              hills.addLine(to: CGPoint(x: x + cw * 0.6, y: y + ch * 0.5))
              hills.addLine(to: CGPoint(x: x + cw * 0.74, y: y + ch * 0.4))
              hills.addLine(to: CGPoint(x: x + cw - 6, y: y + ch * 0.62))
              hills.closeSubpath()
              ctx.fill(hills, with: .color(pink.opacity(0.35 * a)))
              ctx.fill(circle(CGPoint(x: x + cw * 0.72, y: y + ch * 0.22), 4), with: .color(starGold.opacity(a)))
              ctx.fill(Path(roundedRect: CGRect(x: x + cw / 2 - 12, y: y + ch * 0.86 - 9, width: 24, height: 18), cornerRadius: 9), with: .color(pink.opacity(a)))
              ctx.fill(circle(CGPoint(x: x + cw / 2, y: y + ch * 0.86), 2.5), with: .color(.white.opacity(a)))
            }
          }
        }
      }
    }
  }
}

/// The quick-open button (its own icon: a notebook with a rewind clock) beside Back, and recent
/// notebooks drifting in under it.
private struct QuickOpenPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .topLeading) {
        Loop(seconds: 3.6, still: 0.7) { t in
          Canvas { ctx, size in
            let w = size.width, h = size.height
            ctx.fill(circle(CGPoint(x: w * 0.18, y: h * 0.14), 18), with: .color(c.accentSoft))
            let spines = [Color(argb: 0xFF7C_5CE0), Color(argb: 0xFF2F_A37A), red, blue]
            for (i, col) in spines.enumerated() {
              let k = ease(phase(t, 0.08 + Double(i) * 0.07, 0.28 + Double(i) * 0.07)) * (1 - phase(t, 0.85, 0.95))
              guard k > 0 else { continue }
              let y = h * (0.3 + CGFloat(i) * 0.17) + 8 * (1 - k)
              ctx.fill(Path(roundedRect: CGRect(x: w * 0.12, y: y, width: w * 0.76, height: h * 0.14), cornerRadius: 8), with: .color(.white.opacity(k)))
              ctx.fill(Path(roundedRect: CGRect(x: w * 0.14, y: y + 4, width: 20, height: h * 0.14 - 8), cornerRadius: 3), with: .color(col.opacity(k)))
              line(ctx, CGPoint(x: w * 0.3, y: y + h * 0.07), CGPoint(x: w * (0.6 + 0.06 * CGFloat(i % 2)), y: y + h * 0.07), c.inkMuted.opacity(k), 3, round: true)
            }
            if t >= 0.5 && t <= 0.62 { finger(ctx, CGPoint(x: w * 0.5, y: h * 0.54), c) }
          }
        }
        RecentNotebookIcon(color: c.accent, size: 24).frame(width: 24, height: 24)
          .position(x: g.size.width * 0.18, y: g.size.height * 0.14)
      }
    }
  }
}

/// The eraser's Erases choices (Android's `ErasesPicture`): the pen ticked, the highlighter and
/// fill not; the eraser sweeps across and takes the writing, leaving the highlight and the
/// coloured-in area as they were.
private struct ErasesPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.4, still: 0.1) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let chipW = w * 0.28, chipH: CGFloat = 24, cy = h * 0.1
        let chips: [(CGFloat, Color, Bool)] = [(0.17, c.ink, true), (0.5, Color(argb: 0xFFFF_D43B), false), (0.83, Color(argb: 0xFF8B_C4F0), false)]
        for (x, swatch, on) in chips {
          let r = CGRect(x: w * x - chipW / 2, y: cy - chipH / 2, width: chipW, height: chipH)
          if on { ctx.fill(Path(roundedRect: r, cornerRadius: 9), with: .color(c.blueSoft)) }
          ctx.stroke(Path(roundedRect: r, cornerRadius: 9), with: .color(on ? c.sky : c.line), lineWidth: 1)
          if on {
            var tick = Path()
            tick.move(to: CGPoint(x: r.minX + 8, y: cy))
            tick.addLine(to: CGPoint(x: r.minX + 11, y: cy + 3.5))
            tick.addLine(to: CGPoint(x: r.minX + 17, y: cy - 4))
            ctx.stroke(tick, with: .color(c.blue), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
          }
          ctx.fill(Path(roundedRect: CGRect(x: r.minX + chipW * 0.45, y: cy - 3, width: chipW * 0.4, height: 6), cornerRadius: 3), with: .color(swatch))
        }
        ctx.fill(Path(roundedRect: CGRect(x: w * 0.08, y: h * 0.3, width: w * 0.84, height: h * 0.24), cornerRadius: 14), with: .color(Color(argb: 0xFF8B_C4F0)))
        ctx.fill(Path(roundedRect: CGRect(x: w * 0.1, y: h * 0.68, width: w * 0.8, height: h * 0.14), cornerRadius: 3), with: .color(Color(argb: 0xFFFF_D43B).opacity(0.75)))
        let sweep = ease(phase(t, 0.2, 0.7))
        let cut = w * 0.08 + w * 0.86 * sweep
        if t > 0 && t < 0.92 {
          var words = ctx
          words.clip(to: Path(CGRect(x: cut, y: 0, width: max(w - cut, 0), height: h)))
          let pageInk = Color(argb: 0xFF2B_2640)
          ink(words, partial(cursive(w * 0.14, w * 0.86, h * 0.48, 11, seed: 2), 1), pageInk, 2.4)
          ink(words, partial(cursive(w * 0.14, w * 0.86, h * 0.8, 11, seed: 4), 1), pageInk, 2.4)
        }
        // Down and up across both lines as it goes, following the sweep, and gone once it's across.
        if sweep > 0 && sweep < 0.97 {
          let y = h * (0.42 + 0.32 * CGFloat(0.5 - 0.5 * cos(sweep * 6 * .pi)))
          ctx.fill(circle(CGPoint(x: cut, y: y), 12), with: .color(c.accent.opacity(0.14)))
          ctx.stroke(circle(CGPoint(x: cut, y: y), 12), with: .color(c.accent), lineWidth: 2)
        }
      }
    }
  }
}
