import Foundation

extension PPT {
  /// Bullets in the symbol fonts (Wingdings 1-3, Symbol; Android's `Symbols.kt`, generated from it).
  /// The plain shapes among them are drawn as shapes, at the size and place each has in its font
  /// (em, y up from the baseline); the others show as the Unicode character that looks like them.
  public enum Symbols {
    public enum Kind: Sendable { case triRight, triLeft, triUp, triDown, square, squareOutline, circle, circleOutline, diamond, boxShadow }

    public struct Glyph: Sendable {
      public let kind: Kind
      public let x0: Double, y0: Double, x1: Double, y1: Double
      public let advance: Double
    }

    static let shapes: [String: [Int: Glyph]] = [
      "wingdings": [
        0x6C: Glyph(kind: .circle, x0: 0.084, y0: 0.072, x1: 0.663, y1: 0.650, advance: 0.747),
        0x6E: Glyph(kind: .square, x0: 0.084, y0: 0.072, x1: 0.663, y1: 0.650, advance: 0.747),
        0x6F: Glyph(kind: .squareOutline, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
        0x71: Glyph(kind: .boxShadow, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
        0x75: Glyph(kind: .diamond, x0: 0.084, y0: -0.047, x1: 0.902, y1: 0.771, advance: 0.986),
        0x77: Glyph(kind: .diamond, x0: 0.084, y0: 0.157, x1: 0.493, y1: 0.566, advance: 0.578),
        0x73: Glyph(kind: .diamond, x0: 0.084, y0: 0.157, x1: 0.374, y1: 0.566, advance: 0.458),
        0x74: Glyph(kind: .diamond, x0: 0.084, y0: -0.047, x1: 0.663, y1: 0.771, advance: 0.747),
        0xA7: Glyph(kind: .square, x0: 0.084, y0: 0.217, x1: 0.374, y1: 0.506, advance: 0.458),
        0x9F: Glyph(kind: .circle, x0: 0.084, y0: 0.217, x1: 0.374, y1: 0.506, advance: 0.458),
        0x9E: Glyph(kind: .circle, x0: 0.084, y0: 0.289, x1: 0.229, y1: 0.434, advance: 0.313),
        0xA0: Glyph(kind: .square, x0: 0.084, y0: 0.289, x1: 0.229, y1: 0.434, advance: 0.313),
        0xA1: Glyph(kind: .circleOutline, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
        0xA8: Glyph(kind: .squareOutline, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
      ],
      "wingdings 2": [
        0x96: Glyph(kind: .circle, x0: 0.084, y0: 0.265, x1: 0.277, y1: 0.458, advance: 0.361),
        0x97: Glyph(kind: .circle, x0: 0.084, y0: 0.168, x1: 0.470, y1: 0.554, advance: 0.554),
        0x98: Glyph(kind: .circle, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
        0xA0: Glyph(kind: .square, x0: 0.084, y0: 0.265, x1: 0.277, y1: 0.458, advance: 0.361),
        0xA1: Glyph(kind: .square, x0: 0.084, y0: 0.168, x1: 0.470, y1: 0.554, advance: 0.554),
        0xA2: Glyph(kind: .square, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
        0xA3: Glyph(kind: .squareOutline, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
        0xA4: Glyph(kind: .squareOutline, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
        0xAC: Glyph(kind: .diamond, x0: 0.084, y0: 0.259, x1: 0.289, y1: 0.463, advance: 0.373),
        0xAD: Glyph(kind: .diamond, x0: 0.084, y0: 0.225, x1: 0.357, y1: 0.498, advance: 0.441),
        0xAE: Glyph(kind: .diamond, x0: 0.084, y0: 0.089, x1: 0.629, y1: 0.634, advance: 0.713),
        0xBE: Glyph(kind: .square, x0: 0.190, y0: 0.106, x1: 0.701, y1: 0.617, advance: 0.891),
        0xBF: Glyph(kind: .diamond, x0: 0.084, y0: 0.0, x1: 0.807, y1: 0.723, advance: 0.891),
      ],
      "wingdings 3": [
        0x70: Glyph(kind: .triUp, x0: 0.072, y0: 0.0, x1: 0.907, y1: 0.723, advance: 0.979),
        0x71: Glyph(kind: .triDown, x0: 0.072, y0: 0.0, x1: 0.907, y1: 0.723, advance: 0.979),
        0x74: Glyph(kind: .triLeft, x0: 0.072, y0: -0.056, x1: 0.795, y1: 0.779, advance: 0.879),
        0x75: Glyph(kind: .triRight, x0: 0.084, y0: -0.056, x1: 0.807, y1: 0.779, advance: 0.879),
        0x7D: Glyph(kind: .triRight, x0: 0.084, y0: 0.0, x1: 0.446, y1: 0.723, advance: 0.530),
        0x84: Glyph(kind: .triRight, x0: 0.216, y0: 0.048, x1: 0.758, y1: 0.674, advance: 0.891),
        0xAD: Glyph(kind: .square, x0: 0.048, y0: 0.265, x1: 0.241, y1: 0.458, advance: 0.289),
        0xAE: Glyph(kind: .square, x0: 0.048, y0: 0.265, x1: 0.193, y1: 0.458, advance: 0.241),
      ],
      "symbol": [
        0xB7: Glyph(kind: .circle, x0: 0.0, y0: 0.103, x1: 0.357, y1: 0.460, advance: 0.460),
        0xA8: Glyph(kind: .diamond, x0: 0.0, y0: -0.015, x1: 0.456, y1: 0.564, advance: 0.753),
      ],
    ]

    static let chars: [String: [Int: String]] = [
      "wingdings": [0x76: "❖", 0xD8: "➢", 0xFC: "✔", 0xFB: "✘", 0xAB: "★", 0xE0: "➔", 0xE8: "➔", 0xF0: "⇨", 0x46: "☞", 0x4A: "☺", 0x7B: "❀", 0xA2: "◯", 0x6D: "❍", 0xD5: "⌫"],
      "wingdings 2": [0x50: "✓", 0x4F: "✗", 0x52: "☑", 0x53: "☒", 0xB7: "✦"],
      "wingdings 3": [0x86: "➤", 0xB4: "➡", 0xC6: "➡", 0xA2: "➡", 0x22: "→", 0x5B: "⇨"],
      "symbol": [0x2D: "−", 0xAE: "→", 0xDE: "⇒", 0xD8: "¬", 0xB0: "°", 0xA7: "♣", 0xA9: "♥", 0xAA: "♠"],
    ]

    public static func isSymbolFont(_ font: String) -> Bool {
      let f = font.lowercased()
      return f.hasPrefix("wingdings") || f == "symbol" || f == "webdings" || f == "marlett"
    }

    /// A symbol font's character code: stored as is, or in the private-use area at F000.
    static func code(_ c: String) -> Int? {
      guard let v = c.unicodeScalars.first?.value else { return nil }
      return v >= 0xF000 && v <= 0xF0FF ? Int(v) - 0xF000 : Int(v)
    }

    public static func glyph(_ c: String, _ font: String?) -> Glyph? {
      guard let font, let k = code(c) else { return nil }
      return shapes[font.lowercased()]?[k]
    }

    /// The text to show for a bullet character in [font].
    public static func map(_ c: String, _ font: String?) -> String {
      guard let font, isSymbolFont(font) else { return c.isEmpty ? "•" : c }
      guard let k = code(c) else { return "•" }
      if let s = chars[font.lowercased()]?[k] { return s }
      if (0x20...0x7E).contains(k) && font.lowercased() == "symbol" { return String(UnicodeScalar(UInt8(k))) }
      return "•"
    }
  }
}
