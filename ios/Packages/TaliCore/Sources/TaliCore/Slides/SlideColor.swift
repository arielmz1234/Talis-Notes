import Foundation

extension PPT {
  /// Office colours (Android's `OfficeColor.kt`): a colour element and its changes, worked out as
  /// PowerPoint does: tint and shade in linear light, luminance and saturation in HSL.
  public struct ColorScheme: Sendable {
    let theme: [String: UInt32]
    let map: [String: String]

    public init(theme: [String: UInt32], map: [String: String]) {
      self.theme = theme
      self.map = map
    }

    /// A scheme name (bg1, tx1, accent1, dk2…) as a colour.
    public func scheme(_ name: String) -> UInt32? {
      let mapped = map[name] ?? name
      return theme[mapped] ?? theme[name]
    }

    /// The colour inside a fill-like element (its first colour child). [ph] stands for phClr.
    public func colorIn(_ parent: Node?, _ ph: UInt32? = nil) -> UInt32? {
      guard let parent else { return nil }
      for k in parent.children { if let c = color(k, ph) { return c } }
      return nil
    }

    public func color(_ e: Node, _ ph: UInt32? = nil) -> UInt32? {
      let base: UInt32
      switch e.name {
      case "srgbClr": guard let v = e.attr("val").flatMap(Self.hex) else { return nil }; base = v
      case "schemeClr":
        guard let v = e.attr("val") else { return nil }
        base = v == "phClr" ? (ph ?? 0xFF00_0000) : (scheme(v) ?? 0xFF00_0000)
      case "sysClr": base = e.attr("lastClr").flatMap(Self.hex) ?? (e.attr("val") == "window" ? 0xFFFF_FFFF : 0xFF00_0000)
      case "prstClr": base = Self.preset[e.attr("val")?.lowercased() ?? ""] ?? 0xFF00_0000
      case "hslClr":
        base = Self.fromHsl(Double(e.long("hue") ?? 0) / 60000, Double(e.long("sat") ?? 0) / 100000, Double(e.long("lum") ?? 0) / 100000, 1)
      case "scrgbClr":
        base = Self.argb(1, Self.toGamma(Double(e.long("r") ?? 0) / 100000), Self.toGamma(Double(e.long("g") ?? 0) / 100000), Self.toGamma(Double(e.long("b") ?? 0) / 100000))
      default: return nil
      }
      return Self.modify(base, e)
    }

    public static func hex(_ s: String) -> UInt32? {
      guard let v = UInt32(s.trimmingCharacters(in: .whitespaces), radix: 16) else { return nil }
      return 0xFF00_0000 | (v & 0xFF_FFFF)
    }

    static let preset: [String: UInt32] = [
      "black": 0xFF00_0000, "white": 0xFFFF_FFFF, "red": 0xFFFF_0000, "green": 0xFF00_8000, "blue": 0xFF00_00FF,
      "yellow": 0xFFFF_FF00, "gray": 0xFF80_8080, "grey": 0xFF80_8080, "orange": 0xFFFF_A500, "purple": 0xFF80_0080,
      "cyan": 0xFF00_FFFF, "magenta": 0xFFFF_00FF, "ltgray": 0xFFD3_D3D3, "dkgray": 0xFFA9_A9A9, "navy": 0xFF00_0080,
      "silver": 0xFFC0_C0C0, "lime": 0xFF00_FF00, "maroon": 0xFF80_0000, "olive": 0xFF80_8000, "teal": 0xFF00_8080,
    ]

    public static func a(_ c: UInt32) -> Double { Double(c >> 24 & 0xFF) / 255 }
    public static func r(_ c: UInt32) -> Double { Double(c >> 16 & 0xFF) / 255 }
    public static func g(_ c: UInt32) -> Double { Double(c >> 8 & 0xFF) / 255 }
    public static func b(_ c: UInt32) -> Double { Double(c & 0xFF) / 255 }

    public static func argb(_ a: Double, _ r: Double, _ g: Double, _ b: Double) -> UInt32 {
      func q(_ v: Double) -> UInt32 { UInt32((min(max(v, 0), 1) * 255 + 0.5).rounded(.down)) }
      return q(a) << 24 | q(r) << 16 | q(g) << 8 | q(b)
    }

    public static func withAlpha(_ c: UInt32, _ alpha: Double) -> UInt32 { argb(a(c) * alpha, r(c), g(c), b(c)) }

    static func toLinear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    static func toGamma(_ c: Double) -> Double { c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }

    /// The colour changes inside [e], in order.
    static func modify(_ base: UInt32, _ e: Node) -> UInt32 {
      var al = a(base), rr = r(base), gg = g(base), bb = b(base)
      for m in e.children {
        let v = Double(m.long("val") ?? 0) / 100000
        switch m.name {
        case "alpha": al = v
        case "alphaMod": al *= v
        case "alphaOff": al += v
        case "tint":
          rr = toGamma(1 - (1 - toLinear(rr)) * v)
          gg = toGamma(1 - (1 - toLinear(gg)) * v)
          bb = toGamma(1 - (1 - toLinear(bb)) * v)
        case "shade":
          rr = toGamma(toLinear(rr) * v)
          gg = toGamma(toLinear(gg) * v)
          bb = toGamma(toLinear(bb) * v)
        case "lumMod", "lumOff", "satMod", "satOff", "hueMod", "hueOff", "lum", "sat", "hue":
          var hsl = toHsl(rr, gg, bb)
          switch m.name {
          case "lumMod": hsl.2 *= v
          case "lumOff": hsl.2 += v
          case "lum": hsl.2 = v
          case "satMod": hsl.1 *= v
          case "satOff": hsl.1 += v
          case "sat": hsl.1 = v
          case "hueMod": hsl.0 *= v
          case "hueOff": hsl.0 += Double(m.long("val") ?? 0) / 60000
          default: hsl.0 = Double(m.long("val") ?? 0) / 60000
          }
          let c = fromHsl((hsl.0.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360), min(max(hsl.1, 0), 1), min(max(hsl.2, 0), 1), 1)
          rr = r(c); gg = g(c); bb = b(c)
        case "comp":
          let hsl = toHsl(rr, gg, bb)
          let c = fromHsl((hsl.0 + 180).truncatingRemainder(dividingBy: 360), hsl.1, hsl.2, 1)
          rr = r(c); gg = g(c); bb = b(c)
        case "inv": rr = 1 - rr; gg = 1 - gg; bb = 1 - bb
        case "gray":
          let y = 0.3 * rr + 0.59 * gg + 0.11 * bb
          rr = y; gg = y; bb = y
        case "red": rr = v
        case "green": gg = v
        case "blue": bb = v
        case "redMod": rr *= v
        case "greenMod": gg *= v
        case "blueMod": bb *= v
        case "redOff": rr += v
        case "greenOff": gg += v
        case "blueOff": bb += v
        default: break
        }
      }
      return argb(al, rr, gg, bb)
    }

    public static func toHsl(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
      let mx = max(r, g, b), mn = min(r, g, b)
      let l = (mx + mn) / 2
      if mx == mn { return (0, 0, l) }
      let d = mx - mn
      let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
      let h: Double
      if mx == r { h = ((g - b) / d + (g < b ? 6 : 0)) * 60 } else if mx == g { h = ((b - r) / d + 2) * 60 } else { h = ((r - g) / d + 4) * 60 }
      return (h, s, l)
    }

    public static func fromHsl(_ h: Double, _ s: Double, _ l: Double, _ alpha: Double) -> UInt32 {
      if s == 0 { return argb(alpha, l, l, l) }
      let q = l < 0.5 ? l * (1 + s) : l + s - l * s
      let p = 2 * l - q
      func hue(_ t0: Double) -> Double {
        var t = t0
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1.0 / 6 { return p + (q - p) * 6 * t }
        if t < 0.5 { return q }
        if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
        return p
      }
      let hh = h / 360
      return argb(alpha, hue(hh + 1.0 / 3), hue(hh), hue(hh - 1.0 / 3))
    }

    /// [a] to [b] by [t], mixed in linear light (alpha straight).
    public static func mixLinear(_ a0: UInt32, _ b0: UInt32, _ t: Double) -> UInt32 {
      func ch(_ x: Double, _ y: Double) -> Double { toGamma(toLinear(x) + (toLinear(y) - toLinear(x)) * t) }
      return argb(a(a0) + (a(b0) - a(a0)) * t, ch(r(a0), r(b0)), ch(g(a0), g(b0)), ch(b(a0), b(b0)))
    }

    /// Gradient stops as PowerPoint blends them (measured): a plain two-colour gradient (stops at 0%
    /// and 100%) is eased with smoothstep and blended in linear light, so steps are added for a
    /// renderer that blends in sRGB; any other gradient blends straight in sRGB and is kept as it is.
    public static func linearStops(_ stops: [Stop], steps: Int = 12) -> [Stop] {
      guard stops.count == 2, stops[0].pos <= 0.001, stops[1].pos >= 0.999 else { return stops }
      var out: [Stop] = []
      for k in 0..<steps {
        let t = Double(k) / Double(steps)
        out.append(Stop(pos: t, argb: mixLinear(stops[0].argb, stops[1].argb, t * t * (3 - 2 * t))))
      }
      out.append(stops[1])
      return out
    }

    /// Lighter (amount > 0) or darker (< 0), for the sides of 3D presets.
    public static func shaded(_ c: UInt32, _ amount: Double) -> UInt32 {
      if abs(amount) < 1e-3 { return c }
      if amount < 0 {
        let f = 1 + amount
        return argb(a(c), r(c) * f, g(c) * f, b(c) * f)
      }
      return argb(a(c), r(c) + (1 - r(c)) * amount, g(c) + (1 - g(c)) * amount, b(c) + (1 - b(c)) * amount)
    }

    public static func mix(_ a0: UInt32, _ b0: UInt32, _ t: Double) -> UInt32 {
      argb(a(a0) + (a(b0) - a(a0)) * t, r(a0) + (r(b0) - r(a0)) * t, g(a0) + (g(b0) - g(a0)) * t, b(a0) + (b(b0) - b(a0)) * t)
    }
  }
}
