import Foundation

extension PPT {
  /// How wide each letter is in the common Office fonts (the app's `pptx/widths.txt`, shared with
  /// Android: thousandths of an em, measured from the fonts). Text in a font with no metric-matched
  /// stand-in is laid out with these widths, so lines break where PowerPoint breaks them.
  public enum Widths {
    /// Reads the table; the app points it at its bundle, tests at the file.
    nonisolated(unsafe) public static var source: (() -> Data?)?

    nonisolated(unsafe) private static var loaded: (index: [Character: Int], fonts: [String: [Double]])?
    private static let lock = NSLock()

    private static var table: (index: [Character: Int], fonts: [String: [Double]]) {
      lock.lock()
      defer { lock.unlock() }
      if let loaded { return loaded }
      var index: [Character: Int] = [:]
      var fonts: [String: [Double]] = [:]
      if let data = source?(), let text = String(data: data, encoding: .utf8) {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        if let first = lines.first, first.hasPrefix("chars:") {
          for (i, h) in first.dropFirst(6).split(separator: ",").enumerated() {
            if let v = UInt32(h, radix: 16), let s = UnicodeScalar(v) { index[Character(s)] = i }
          }
        }
        for l in lines.dropFirst() {
          let parts = l.split(separator: "|", omittingEmptySubsequences: false)
          guard parts.count == 3 else { continue }
          fonts["\(parts[0])|\(parts[1])"] = parts[2].split(separator: ",", omittingEmptySubsequences: false).map { Double($0).map { $0 / 1000 } ?? -1 }
        }
      }
      loaded = (index, fonts)
      return (index, fonts)
    }

    /// The widths for [font] in this style (the nearest style it has), or nil if it isn't in the table.
    public static func of(_ font: String, bold: Bool, italic: Bool) -> [Double]? {
      let n = font.trimmingCharacters(in: .whitespaces).lowercased()
      let order: [String] = bold && italic ? ["bi", "b", "i", "r"] : bold ? ["b", "r"] : italic ? ["i", "r"] : ["r"]
      let t = table.fonts
      for s in order { if let w = t["\(n)|\(s)"] { return w } }
      return nil
    }

    /// [c]'s width in em from [widths], or nil if the table doesn't have it.
    public static func width(_ widths: [Double], _ c: Character) -> Double? {
      guard let i = table.index[c], i < widths.count, widths[i] >= 0 else { return nil }
      return widths[i]
    }
  }
}
