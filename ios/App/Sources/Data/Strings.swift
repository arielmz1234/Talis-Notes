import Foundation
import TaliCore

/// A string from the catalog by its key, which is the Android resource name (so wording matches).
func L(_ key: String) -> String {
  String(localized: String.LocalizationValue(key))
}

/// The app's own language as a locale, for dates (Android's `appLocale()`): `Locale.current` can
/// keep the device's language when the app's is set apart, so an English app showed a Hebrew date.
var appLocale: Locale {
  Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
}

/// A string with placeholders (%1$@, %2$@…), filled in with [args] shown as text. Every arg goes in
/// as text, so a whole-number placeholder (%1$lld, from Android's %1$d) is read as text too: given
/// text, %lld printed the text's address ("-5717056548585648272 updated").
func L(_ key: String, _ args: any CustomStringConvertible...) -> String {
  let format = L(key).replacingOccurrences(of: #"%(\d+\$)?l{0,2}[du]"#, with: "%$1@", options: .regularExpression)
  return String(format: format, arguments: args.map { "\($0)" as NSString })
}

/// Names the app makes up are English in every language, as on Android (`english()`).
enum English {
  static let newNotebook = "New notebook"
  static let newFolder = "New folder"
  static let untitled = "Untitled"
  static let picture = "Picture"
  static func nPictures(_ n: Int) -> String { "\(n) pictures" }
  static let slides = "Slides"
}

extension ConflictNames {
  /// What a notebook's other version is called, in the app's language, and how to know one named in another of its languages.
  static func useAppLanguage() {
    func words(_ bundle: Bundle) -> (String, String) {
      func text(_ key: String) -> String { bundle.localizedString(forKey: key, value: nil, table: nil) }
      let one = text("n_conflict").replacingOccurrences(of: #"%(1\$)?@"#, with: "%@", options: .regularExpression)
      let more = text("n_conflict_n").replacingOccurrences(of: #"%(1\$)?@"#, with: "%@", options: .regularExpression)
        .replacingOccurrences(of: #"%(2\$)?l{0,2}[du]"#, with: "%#", options: .regularExpression)
      return (one, more)
    }
    let marks = Bundle.main.localizations.compactMap { l -> String? in
      guard let b = Bundle.main.path(forResource: l, ofType: "lproj").flatMap(Bundle.init(path:)) else { return nil }
      let one = words(b).0
      guard let open = one.lastIndex(of: "("), one.hasSuffix(")") else { return nil }
      return String(one[one.index(after: open)...].dropLast())
    }
    let (one, more) = words(.main)
    guard one.contains("%@"), more.contains("%@"), more.contains("%#") else { return }
    current = ConflictNames(one: one, more: more, words: Array(Set(marks + ["conflict"])))
  }
}

func nowMillis() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

func newId() -> String { UUID().uuidString.lowercased() }
