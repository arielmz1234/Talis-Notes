import Foundation

/// A colour written as six characters, as on the web: 2F6FE0 (Android's `ColorCode`).
public enum ColourCode {
  public static func of(_ colour: UInt32) -> String { String(format: "%06X", colour & 0xFF_FFFF) }

  /// What's kept of what was typed or pasted: up to six of 0-9 and A-F, in capitals, after the # if there's one.
  public static func typed(_ text: String) -> String {
    let after = text.lastIndex(of: "#").map { text[text.index(after: $0)...] } ?? text[...]
    return String(after.filter { $0.isASCII && $0.isHexDigit }.prefix(6)).uppercased()
  }

  /// F0A, the web's short way, as FF00AA.
  public static func whole(_ code: String) -> String { code.count == 3 ? code.map { "\($0)\($0)" }.joined() : code }

  /// The colour of a whole code, nil while it's unfinished.
  public static func colour(_ code: String) -> UInt32? { code.count == 6 ? UInt32(code, radix: 16).map { $0 | 0xFF00_0000 } : nil }
}
