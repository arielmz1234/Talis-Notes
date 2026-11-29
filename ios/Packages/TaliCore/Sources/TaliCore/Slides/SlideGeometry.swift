import Foundation

extension PPT {
  public struct Geometry: Sendable {
    public let paths: [GeoPath]
    public let textRect: TextRect
  }

  /// DrawingML shape geometry (Android's `ShapeGeometry.kt`): the standard's preset shapes (the
  /// guides and paths of ECMA-376's presetShapeDefinitions.xml, the app's `pptx/presets.xml`) and
  /// custom geometry, both through the standard's guide formulas.
  public enum Geometries {
    static let emuPerPt = 12700.0

    /// Reads the preset definitions; the app points it at its bundle, tests at the file.
    nonisolated(unsafe) public static var source: (() -> Data?)?

    nonisolated(unsafe) private static var loaded: [String: Node]?
    private static let lock = NSLock()

    private static var presets: [String: Node] {
      lock.lock()
      defer { lock.unlock() }
      if let loaded { return loaded }
      var out: [String: Node] = [:]
      if let data = source?(), let root = PPT.parse(data) {
        for k in root.children { out[k.name] = k }
      }
      loaded = out
      return out
    }

    public static func hasPreset(_ name: String) -> Bool { presets[name] != nil }

    public static func preset(_ name: String, _ w: Double, _ h: Double, adj: [Node]) -> Geometry? {
      guard let def = presets[name] else { return nil }
      return build(def, w, h, adj, unit: 1)
    }

    public static func custom(_ geom: Node, _ w: Double, _ h: Double) -> Geometry { build(geom, w, h, [], unit: 1 / emuPerPt) }

    public static func rect(_ w: Double, _ h: Double) -> Geometry {
      Geometry(paths: [GeoPath(cmds: [.move(0, 0), .line(w, 0), .line(w, h), .line(0, h), .close])], textRect: TextRect(l: 0, t: 0, r: w, b: h))
    }

    private static func build(_ def: Node, _ w: Double, _ h: Double, _ adj: [Node], unit: Double) -> Geometry {
      let g = Guides(w, h)
      def.child("avLst")?.all("gd").forEach(g.define)
      adj.forEach(g.define)
      def.child("gdLst")?.all("gd").forEach(g.define)
      let tr = def.child("rect").map { r in TextRect(l: g.value(r.attr("l")), t: g.value(r.attr("t")), r: g.value(r.attr("r")), b: g.value(r.attr("b"))) }
        ?? TextRect(l: 0, t: 0, r: w, b: h)
      let paths = def.child("pathLst")?.all("path").map { path($0, g, w, h, unit) } ?? []
      return Geometry(paths: paths, textRect: tr)
    }

    private static func path(_ p: Node, _ g: Guides, _ w: Double, _ h: Double, _ unit: Double) -> GeoPath {
      let pw = p.attr("w").flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }
      let ph = p.attr("h").flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }
      let sx = pw.map { w / $0 } ?? unit
      let sy = ph.map { h / $0 } ?? unit
      var cmds: [PathCmd] = []
      var cx = 0.0, cy = 0.0, startX = 0.0, startY = 0.0
      func pt(_ e: Node?) -> (Double, Double) { (g.value(e?.attr("x")) * sx, g.value(e?.attr("y")) * sy) }
      for c in p.children {
        switch c.name {
        case "moveTo":
          let (x, y) = pt(c.child("pt"))
          cmds.append(.move(x, y))
          cx = x; cy = y; startX = x; startY = y
        case "lnTo":
          let (x, y) = pt(c.child("pt"))
          cmds.append(.line(x, y))
          cx = x; cy = y
        case "cubicBezTo":
          let pts = c.all("pt").map(pt)
          if pts.count == 3 {
            cmds.append(.cubic(pts[0].0, pts[0].1, pts[1].0, pts[1].1, pts[2].0, pts[2].1))
            cx = pts[2].0; cy = pts[2].1
          }
        case "quadBezTo":
          let pts = c.all("pt").map(pt)
          if pts.count == 2 {
            let (qx, qy) = pts[0], (x, y) = pts[1]
            cmds.append(.cubic(cx + 2.0 / 3 * (qx - cx), cy + 2.0 / 3 * (qy - cy), x + 2.0 / 3 * (qx - x), y + 2.0 / 3 * (qy - y), x, y))
            cx = x; cy = y
          }
        case "arcTo":
          let end = arc(&cmds, cx, cy, g.value(c.attr("wR")) * sx, g.value(c.attr("hR")) * sy, g.value(c.attr("stAng")) / 60000, g.value(c.attr("swAng")) / 60000)
          cx = end.0; cy = end.1
        case "close":
          cmds.append(.close)
          cx = startX; cy = startY
        default: break
        }
      }
      let shade: Double =
        switch p.attr("fill") {
        case "darken": -0.4
        case "darkenLess": -0.2
        case "lighten": 0.4
        case "lightenLess": 0.2
        default: 0
        }
      return GeoPath(cmds: cmds, filled: p.attr("fill") != "none", stroked: p.flag("stroke") != false, shade: shade)
    }

    /// An elliptical arc from the current point, as cubics. Angles are the standard's (degrees, clockwise, as seen).
    static func arc(_ cmds: inout [PathCmd], _ x0: Double, _ y0: Double, _ wr: Double, _ hr: Double, _ stDeg: Double, _ swDeg: Double) -> (Double, Double) {
      guard wr > 0, hr > 0, abs(swDeg) > 1e-9 else { return (x0, y0) }
      func param(_ deg: Double) -> Double {
        let a = deg * .pi / 180
        return atan2(wr * sin(a), hr * cos(a))
      }
      let ps = param(stDeg)
      let pe = param(stDeg + swDeg)
      var d = pe - ps
      if abs(swDeg) >= 360 - 1e-6 {
        d = swDeg > 0 ? 2 * .pi : -2 * .pi
      } else if swDeg > 0 {
        while d <= 0 { d += 2 * .pi }
        if swDeg > 180 && d < .pi { d += 2 * .pi }
      } else {
        while d >= 0 { d -= 2 * .pi }
        if swDeg < -180 && d > -.pi { d -= 2 * .pi }
      }
      let ccx = x0 - wr * cos(ps), ccy = y0 - hr * sin(ps)
      let segs = max(1, Int((abs(d) / (.pi / 2)).rounded(.up)))
      let step = d / Double(segs)
      var a = ps, px = x0, py = y0
      for _ in 0..<segs {
        let b = a + step
        let k = 4.0 / 3 * tan(step / 4)
        let c1x = px - k * wr * sin(a), c1y = py + k * hr * cos(a)
        let ex = ccx + wr * cos(b), ey = ccy + hr * sin(b)
        let c2x = ex + k * wr * sin(b), c2y = ey - k * hr * cos(b)
        cmds.append(.cubic(c1x, c1y, c2x, c2y, ex, ey))
        px = ex; py = ey; a = b
      }
      return (px, py)
    }

    /// The standard's guide formulas over a shape [w]×[h]. Angles are 60000ths of a degree.
    final class Guides {
      private var v: [String: Double] = [:]

      init(_ w: Double, _ h: Double) {
        let ss = min(w, h), ls = max(w, h)
        v = ["w": w, "h": h, "l": 0, "t": 0, "r": w, "b": h, "hc": w / 2, "vc": h / 2, "ss": ss, "ls": ls,
             "cd2": 10_800_000, "cd4": 5_400_000, "cd8": 2_700_000, "3cd4": 16_200_000, "3cd8": 8_100_000, "5cd8": 13_500_000, "7cd8": 18_900_000]
        for n in [2, 3, 4, 5, 6, 8, 10, 12, 16, 32] {
          v["wd\(n)"] = w / Double(n)
          v["hd\(n)"] = h / Double(n)
          v["ssd\(n)"] = ss / Double(n)
        }
      }

      func value(_ s: String?) -> Double {
        guard let s else { return 0 }
        return v[s] ?? Double(s) ?? 0
      }

      func define(_ gd: Node) {
        guard let name = gd.attr("name") else { return }
        v[name] = eval(gd.attr("fmla") ?? "")
      }

      private func rad(_ a: Double) -> Double { a / 60000 * .pi / 180 }

      func eval(_ f: String) -> Double {
        let p = f.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard let op = p.first else { return 0 }
        func a(_ i: Int) -> Double { value(i < p.count ? p[i] : nil) }
        switch op {
        case "val": return a(1)
        case "*/": return a(3) == 0 ? 0 : a(1) * a(2) / a(3)
        case "+-": return a(1) + a(2) - a(3)
        case "+/": return a(3) == 0 ? 0 : (a(1) + a(2)) / a(3)
        case "?:": return a(1) > 0 ? a(2) : a(3)
        case "abs": return abs(a(1))
        case "at2": return atan2(a(2), a(1)) * 180 / .pi * 60000
        case "cat2": return a(1) * cos(atan2(a(3), a(2)))
        case "sat2": return a(1) * sin(atan2(a(3), a(2)))
        case "cos": return a(1) * cos(rad(a(2)))
        case "sin": return a(1) * sin(rad(a(2)))
        case "tan": return a(1) * tan(rad(a(2)))
        case "max": return max(a(1), a(2))
        case "min": return min(a(1), a(2))
        case "mod": return (a(1) * a(1) + a(2) * a(2) + a(3) * a(3)).squareRoot()
        case "pin": return a(2) < a(1) ? a(1) : (a(2) > a(3) ? a(3) : a(2))
        case "sqrt": return max(0, a(1)).squareRoot()
        default: return value(op)
        }
      }
    }
  }
}
