import Foundation

extension PPT {
  /// Which font stands in for a font named in a slide, and how (Android's `Faces.kt`; the table is
  /// generated from it). Calibri, Cambria, Arial, Times New Roman and Segoe UI have open fonts made
  /// to the same widths (Carlito, Caladea, Liberation Sans and Serif, Selawik); others use the
  /// nearest, stretched by [scale] to their average width, and their letters are placed at the real
  /// font's widths ([Widths]). PowerPoint's single line is 1.2 × the size for every font; [descent]
  /// (em, measured in PowerPoint) is how far above the line's bottom the baseline sits at 100 percent.
  public struct Face: Sendable {
    public enum Family: String, Sendable { case carlito = "Carlito", caladea = "Caladea", sans = "LiberationSans", serif = "LiberationSerif", selawik = "Selawik", mono = "mono" }

    public let family: Family
    public let scale: Double
    public let ascent: Double
    public let descent: Double
    public var boldScale: Double
    public var heavy = false
    /// The stand-in has the same widths (and kerning), so the width table isn't needed.
    public var exact = false

    init(_ family: Family, _ scale: Double, _ ascent: Double, _ descent: Double, boldScale: Double? = nil, heavy: Bool = false, exact: Bool = false) {
      self.family = family
      self.scale = scale
      self.ascent = ascent
      self.descent = descent
      self.boldScale = boldScale ?? scale
      self.heavy = heavy
      self.exact = exact
    }
  }

  public enum Faces {
    static let table: [String: Face] = [
      "calibri": Face(.carlito, 1.000, 0.9521, 0.2500, exact: true),
      "calibri light": Face(.carlito, 0.988, 0.9521, 0.2375),
      "cambria": Face(.caladea, 1.000, 0.9502, 0.2125, exact: true),
      "cambria math": Face(.caladea, 1.000, 0.9502, 0.2125),
      "arial": Face(.sans, 1.000, 0.9053, 0.2125, exact: true),
      "helvetica": Face(.sans, 1.000, 0.9053, 0.2125),
      "helvetica neue": Face(.sans, 1.000, 0.9053, 0.2125),
      "arial black": Face(.sans, 1.238, 1.1006, 0.2000, heavy: true),
      "arial narrow": Face(.sans, 0.820, 0.9219, 0.2125),
      "arial nova": Face(.sans, 0.963, 0.9819, 0.2275),
      "times new roman": Face(.serif, 1.000, 0.8911, 0.2250, exact: true),
      "times": Face(.serif, 1.000, 0.8911, 0.2250),
      "georgia": Face(.serif, 1.093, 0.9170, 0.2250),
      "verdana": Face(.sans, 1.143, 1.0054, 0.2250),
      "tahoma": Face(.sans, 1.000, 1.0005, 0.2625),
      "trebuchet ms": Face(.sans, 1.016, 0.9390, 0.2125),
      "segoe ui": Face(.selawik, 1.000, 1.0791, 0.2125),
      "segoe ui light": Face(.selawik, 0.947, 1.0791, 0.2125),
      "segoe ui semilight": Face(.selawik, 0.970, 1.0791, 0.2125),
      "segoe ui semibold": Face(.selawik, 1.030, 1.0791, 0.2250),
      "segoe ui black": Face(.selawik, 1.080, 1.0791, 0.2125, heavy: true),
      "gadugi": Face(.selawik, 1.000, 1.0791, 0.2375),
      "century gothic": Face(.sans, 1.086, 0.9712, 0.2125),
      "tw cen mt": Face(.carlito, 0.983, 0.8560, 0.2500),
      "tw cen mt condensed": Face(.carlito, 0.732, 0.8271, 0.2125),
      "garamond": Face(.serif, 0.968, 0.8618, 0.2625),
      "gill sans mt": Face(.carlito, 1.006, 0.9292, 0.2125),
      "gill sans": Face(.carlito, 1.006, 0.9292, 0.2305),
      "rockwell": Face(.serif, 1.133, 0.9458, 0.2125),
      "franklin gothic book": Face(.carlito, 1.037, 0.9165, 0.2500),
      "franklin gothic medium": Face(.sans, 0.965, 0.9165, 0.2125),
      "corbel": Face(.carlito, 1.008, 0.9521, 0.2000),
      "candara": Face(.carlito, 1.033, 0.9521, 0.2500),
      "constantia": Face(.serif, 1.074, 0.9521, 0.2375),
      "consolas": Face(.mono, 0.917, 0.9199, 0.2000),
      "courier new": Face(.mono, 1.000, 0.8325, 0.2500),
      "courier": Face(.mono, 1.000, 0.8325, 0.3003),
      "lucida console": Face(.mono, 1.000, 0.7891, 0.2375),
      "book antiqua": Face(.serif, 1.099, 0.9604, 0.2250),
      "bookman old style": Face(.serif, 1.219, 0.8940, 0.2625),
      "century schoolbook": Face(.serif, 1.289, 0.9658, 0.2625),
      "century": Face(.serif, 1.153, 0.9858, 0.2125),
      "palatino linotype": Face(.serif, 1.099, 1.0498, 0.2500),
      "palatino": Face(.serif, 1.099, 1.0498, 0.2993),
      "comic sans ms": Face(.sans, 1.057, 1.1021, 0.2875),
      "impact": Face(.carlito, 0.991, 1.0088, 0.2125, heavy: true),
      "aptos": Face(.carlito, 1.049, 1.0098, 0.2625, boldScale: 1.081),
      "aptos display": Face(.carlito, 0.982, 1.0098, 0.2500),
      "aptos narrow": Face(.carlito, 1.000, 1.0098, 0.2625),
      "aptos light": Face(.carlito, 1.030, 1.0098, 0.2625),
      "open sans": Face(.sans, 1.040, 1.0693, 0.2930),
      "roboto": Face(.sans, 0.985, 0.9277, 0.2441),
      "lato": Face(.carlito, 1.030, 0.9870, 0.2130),
      "montserrat": Face(.sans, 1.150, 0.9680, 0.2510),
      "david": Face(.sans, 0.920, 0.8730, 0.2080),
      "miriam": Face(.sans, 0.960, 0.8980, 0.2050),
      "narkisim": Face(.sans, 0.950, 0.8730, 0.2080),
      "frank ruehl": Face(.serif, 0.950, 0.8730, 0.2080),
      "traditional arabic": Face(.sans, 1.000, 1.0600, 0.5000),
      "simplified arabic": Face(.sans, 1.000, 1.0300, 0.4900),
    ]

    static let serifHints = ["serif", "times", "roman", "garamond", "book", "georgia", "palatino", "cambria", "baskerville", "bodoni", "didot", "caslon", "minion", "goudy", "century", "rockwell", "slab"]
    static let monoHints = ["mono", "courier", "consol", "code", "typewriter"]

    /// The stand-in for [name]; unknown fonts get the closest family by their name.
    public static func of(_ name: String?) -> Face {
      let n = (name ?? "").trimmingCharacters(in: .whitespaces).lowercased()
      if let f = table[n] { return f }
      if n.isEmpty { return table["calibri"]! }
      // "Calibri (Body)", "Segoe UI Historic"… fall to the longest font they start with.
      if let hit = table.filter({ n.hasPrefix($0.key + " ") }).max(by: { $0.key.count < $1.key.count }) {
        var f = hit.value
        f.exact = false
        return f
      }
      if monoHints.contains(where: { n.contains($0) }) { return Face(.mono, 1, 0.8325, 0.3003) }
      if serifHints.contains(where: { n.contains($0) }) && !n.contains("sans") { return Face(.serif, 1, 0.8911, 0.2163) }
      return Face(.sans, 1, 0.9053, 0.2119)
    }

    /// A light or semibold weight the bundled family has.
    public static func weight(_ name: String?) -> String? {
      let n = (name ?? "").lowercased()
      if n.contains("semibold") || n.contains("demibold") { return "Semibold" }
      if n.contains("light") { return "Light" }
      return nil
    }
  }
}
