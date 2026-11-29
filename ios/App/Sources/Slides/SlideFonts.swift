import CoreText
import Foundation
import TaliCore
import UIKit

/// Fonts for slides (Android's `FontBook`): the font a slide names when this device has it (Apple's
/// devices carry Arial, Georgia, Verdana, Trebuchet, Times New Roman and more, with the same
/// metrics as on Windows), else the bundled stand-in for it (`pptx/fonts`, shared with Android),
/// stretched to the named font's average width.
enum SlideFonts {
  struct Picked {
    let font: CTFont
    /// The font itself (not a stand-in): its letters already have the right widths.
    let real: Bool
  }

  /// The folder with the slide assets (presets, widths, fonts), copied from the Android app's assets.
  static let folder: URL? = Bundle.main.url(forResource: "pptx", withExtension: nil)

  nonisolated(unsafe) private static var descriptors: [String: CTFontDescriptor] = [:]
  nonisolated(unsafe) private static var realNames: [String: String?] = [:]
  private static let lock = NSLock()

  /// Points the shared slide reader at the bundled presets and letter widths.
  static func setUp() {
    PPT.Geometries.source = { folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("presets.xml")) } }
    PPT.Widths.source = { folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("widths.txt")) } }
  }

  /// The PostScript name of [family] here, if this device has that font (checked once).
  private static func realFamily(_ family: String) -> String? {
    lock.lock()
    defer { lock.unlock() }
    if let hit = realNames[family] { return hit }
    let f = CTFontCreateWithName(family as CFString, 12, nil)
    let got = (CTFontCopyFamilyName(f) as String).lowercased()
    let name: String? = got == family.lowercased() ? (CTFontCopyPostScriptName(f) as String) : nil
    realNames[family] = name
    return name
  }

  private static func descriptor(_ file: String) -> CTFontDescriptor? {
    lock.lock()
    defer { lock.unlock() }
    if let d = descriptors[file] { return d }
    guard let url = folder?.appendingPathComponent("fonts/\(file)"), let data = try? Data(contentsOf: url),
      let list = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor], let d = list.first
    else { return nil }
    descriptors[file] = d
    return d
  }

  static func font(_ name: String, size: Double, bold: Bool, italic: Bool) -> Picked {
    let face = PPT.Faces.of(name)
    let b = bold || face.heavy
    let size = max(size, 0.1)
    var traits: CTFontSymbolicTraits = []
    if b { traits.insert(.traitBold) }
    if italic { traits.insert(.traitItalic) }
    let lower = name.lowercased()
    // The real font, when this device has it (not the symbol fonts, which have other letters).
    if !lower.isEmpty, !PPT.Symbols.isSymbolFont(name), let ps = realFamily(name) {
      let base = CTFontCreateWithName(ps as CFString, size, nil)
      let styled = traits.isEmpty ? base : (CTFontCreateCopyWithSymbolicTraits(base, size, nil, traits, traits) ?? base)
      return Picked(font: styled, real: true)
    }
    var matrix = CGAffineTransform(scaleX: b ? face.boldScale : face.scale, y: 1)
    if face.family == .mono {
      let base = CTFontCreateWithName("Courier" as CFString, size, &matrix)
      return Picked(font: traits.isEmpty ? base : (CTFontCreateCopyWithSymbolicTraits(base, size, &matrix, traits, traits) ?? base), real: false)
    }
    let file: String
    if face.family == .selawik {
      file = "Selawik-" + (b ? "Bold" : PPT.Faces.weight(name) ?? "Regular") + ".ttf"
    } else {
      file = face.family.rawValue + "-" + (b && italic ? "BoldItalic" : b ? "Bold" : italic ? "Italic" : "Regular") + ".ttf"
    }
    if let d = descriptor(file) {
      // Selawik has no italics: slant the upright one.
      if face.family == .selawik && italic { matrix = matrix.concatenating(CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)) }
      return Picked(font: CTFontCreateWithFontDescriptor(d, size, &matrix), real: false)
    }
    let fallback = face.family == .serif || face.family == .caladea ? "TimesNewRomanPSMT" : "Helvetica"
    let base = CTFontCreateWithName(fallback as CFString, size, &matrix)
    return Picked(font: traits.isEmpty ? base : (CTFontCreateCopyWithSymbolicTraits(base, size, &matrix, traits, traits) ?? base), real: false)
  }
}
