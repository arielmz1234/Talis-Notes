import CryptoKit
import Foundation

// Two devices sharing a backup can both change the same notebook before seeing each other's change.
// Nothing is thrown away then: the newer version keeps the name, and the other is kept beside it as
// "Name (conflict)".
//
// To tell a real conflict from one device simply being behind, each notebook carries the versions it
// grew out of (the `history` table, in the database and in every backup made from it; a version is the
// notebook's last-edit time). A copy whose history holds the other's version already includes it.
// The Android app follows the same rules and writes the same table (`data/Conflicts.kt`): keep the two
// in step, as they share backups.

/// What to do with a backup's copy of a notebook that's here too.
enum Verdict { case same, take, keep, conflict }

/// Versions a notebook grew out of; [hashes]: what its writing boiled down to at each, where known.
struct History: Equatable {
  var versions: Set<Int64> = []
  var hashes: [Int64: String] = [:]

  /// How many versions are remembered for each notebook.
  static let kept = 120

  func contains(_ v: Int64) -> Bool { versions.contains(v) }

  func adding(_ version: Int64, _ hash: String?) -> History {
    var h = self
    h.versions.insert(version)
    if let hash { h.hashes[version] = hash }
    return h
  }

  func adding(_ o: History) -> History {
    History(versions: versions.union(o.versions), hashes: hashes.merging(o.hashes) { _, new in new })
  }
}

/// [there], with [theirs], is the backup's copy; [here], with [mine], is this device's.
func compareVersions(here: Int64, there: Int64, mine: History, theirs: History) -> Verdict {
  if here == there { return .same }
  // One already includes the other (whatever the devices' clocks say).
  if theirs.contains(here) { return .take }
  if mine.contains(there) { return .keep }
  // Nothing known yet (from before histories were kept): the later edit wins, as it always did.
  guard let first = mine.versions.min() else { return there > here ? .take : .keep }
  if there > here {
    // Nothing unsent here, and the other copy can't say what it grew out of, or goes back further than it remembers.
    if mine.contains(here), mine.hashes[here] == nil || theirs.hashes.isEmpty || (theirs.versions.count >= History.kept && theirs.versions.min()! > here) { return .take }
    return .conflict
  }
  // An edit made elsewhere since the first version known here, that this copy never saw; or just an old backup.
  return there > first ? .conflict : .keep
}

/// A version kept as a notebook of its own. [quiet]: it went to Recently deleted, as it was there on its own device.
public struct KeptCopy: Codable, Sendable, Equatable {
  public var id: String
  public var of: String
  public var title: String
  public var fromBackup: Bool
  public var quiet: Bool
}

/// The same id on every device that meets the same conflict, so one copy is made, not one each.
func conflictId(_ notebook: String, _ version: Int64) -> String { nameUUID("conflict:\(notebook):\(version)") }

func copiedItemId(_ copy: String, _ item: String) -> String { nameUUID("\(copy):\(item)") }

/// Java's `UUID.nameUUIDFromBytes`: a version 3 (MD5) id made from [name].
func nameUUID(_ name: String) -> String {
  var b = Array(Insecure.MD5.hash(data: Data(name.utf8)))
  b[6] = b[6] & 0x0F | 0x30
  b[8] = b[8] & 0x3F | 0x80
  let hex = b.map { String(format: "%02x", $0) }.joined()
  var out = ""
  for (i, c) in hex.enumerated() {
    if [8, 12, 16, 20].contains(i) { out.append("-") }
    out.append(c)
  }
  return out
}

/// What a kept version is called, in the app's words ("%@ (conflict)", "%@ (conflict %d)"); the app
/// sets its own language's as it starts.
public struct ConflictNames: Sendable {
  /// The first copy's name, then the numbered ones', with `%@` for the name and `%#` for the number.
  public var one: String
  public var more: String
  /// The word in the brackets in every language of the app.
  public var words: [String]

  public init(one: String, more: String, words: [String]) {
    self.one = one
    self.more = more
    self.words = words
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var set = ConflictNames(one: "%@ (conflict)", more: "%@ (conflict %#)", words: ["conflict"])

  public static var current: ConflictNames {
    get { lock.withLock { set } }
    set { lock.withLock { set = newValue } }
  }

  nonisolated(unsafe) private static var copySet = ConflictNames(one: "%@ (copy)", more: "%@ (copy %#)", words: ["copy"])

  /// A duplicate's name works the same way, with "(copy)".
  public static var copies: ConflictNames {
    get { lock.withLock { copySet } }
    set { lock.withLock { copySet = newValue } }
  }

  /// [name] without its mark, when it's a kept version's.
  public func stem(_ name: String) -> String? {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard name.hasSuffix(")"), let open = name.lastIndex(of: "(") else { return nil }
    let inside = name[name.index(after: open)...].dropLast()
    let before = name[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
    guard !before.isEmpty else { return nil }
    let marked = words.contains { w in
      if inside == w { return true }
      guard inside.hasPrefix(w + " ") else { return false }
      let number = inside.dropFirst(w.count + 1)
      return !number.isEmpty && number.allSatisfy { $0.isASCII && $0.isNumber }
    }
    return marked ? before : nil
  }

  /// "Statics (conflict)", or "(conflict 2)"… when that's [taken]. A conflict of a conflict counts on from the first name.
  public func name(_ title: String, taken: [String]) -> String {
    let used = Set(taken.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
    let stem = stem(title) ?? title.trimmingCharacters(in: .whitespacesAndNewlines)
    var out = one.replacingOccurrences(of: "%@", with: stem)
    var n = 2
    while used.contains(out.lowercased()) {
      out = more.replacingOccurrences(of: "%#", with: "\(n)").replacingOccurrences(of: "%@", with: stem)
      n += 1
    }
    return out
  }
}

extension NotesDb {
  /// A notebook's version and what its writing boils down to, as it went into a backup.
  public struct Version: Sendable, Equatable {
    public var version: Int64
    public var hash: String
  }

  /// The table every copy of the database carries its notebooks' versions in (older versions of the
  /// app pass over it). Made whenever a database is opened, not with a new schema version, so a backup
  /// still opens on a device that has the app from before it.
  static let historyTable = "history(notebook_id TEXT NOT NULL, version INTEGER NOT NULL, hash TEXT, PRIMARY KEY(notebook_id, version))"

  func history(of notebook: String, in schema: String = "main") throws -> History {
    guard try scalarInt("SELECT COUNT(*) FROM \(schema).sqlite_master WHERE type = 'table' AND name = 'history'") == 1 else { return History() }
    var h = History()
    for (v, hash) in try query("SELECT version, hash FROM \(schema).history WHERE notebook_id = ?", [.text(notebook)], { ($0.int(0), $0.text(1)) }) { h = h.adding(v, hash) }
    return h
  }

  /// Adds versions to [notebook]'s history, keeping a hash already known and only the newest `History.kept`.
  func addHistory(_ notebook: String, _ h: History) throws {
    for v in h.versions.sorted() {
      try run("INSERT OR IGNORE INTO main.history (notebook_id, version) VALUES (?, ?)", [.text(notebook), .int(v)])
      if let hash = h.hashes[v] { try run("UPDATE main.history SET hash = ? WHERE notebook_id = ? AND version = ?", [.text(hash), .text(notebook), .int(v)]) }
    }
    try run(
      "DELETE FROM main.history WHERE notebook_id = ? AND version NOT IN (SELECT version FROM main.history WHERE notebook_id = ? ORDER BY version DESC LIMIT \(History.kept))",
      [.text(notebook), .text(notebook)])
  }

  /// What's on a notebook's pages, boiled down (not its name, folder, cover or paper): two versions
  /// with the same one hold the same writing. Byte for byte as the Android app works it out.
  func contentHash(_ notebook: String, in schema: String = "main") throws -> String {
    var sha = SHA256()
    _ = try query("SELECT id, z, kind, pen, color, size, payload FROM \(schema).items WHERE notebook_id = ? ORDER BY id", [.text(notebook)]) { r in
      let size = Int32(bitPattern: Float(r.double(5)).bitPattern)
      sha.update(data: Data("\(r.text(0) ?? "")|\(r.int(1))|\(r.int(2))|\(r.text(3) ?? "")|\(Int32(truncatingIfNeeded: r.int(4)))|\(size)|".utf8))
      sha.update(data: r.blob(6))
      sha.update(data: Data([10]))
    }
    return sha.finalize().prefix(16).map { String(format: "%02x", $0) }.joined()
  }

  /// Writes [notebook]'s own version into its history in this copy, so whoever reads the backup can
  /// tell what later versions grew out of.
  func stamp(_ notebook: String) throws -> Version? {
    guard let at = try scalarInt("SELECT updated FROM main.notebooks WHERE id = ?", [.text(notebook)]) else { return nil }
    let hash = try history(of: notebook).hashes[at] ?? contentHash(notebook)
    try addHistory(notebook, History().adding(at, hash))
    return Version(version: at, hash: hash)
  }

  /// Whether notebook [id] here already includes [version] (or is it).
  public func includes(_ id: String, _ version: Int64) -> Bool {
    (try? scalarInt("SELECT 1 FROM history WHERE notebook_id = ? AND version = ?", [.text(id), .int(version)])) == 1
  }

  /// [version] of notebook [id], holding [hash], has gone into a backup that other devices read.
  public func shared(_ id: String, _ version: Int64, _ hash: String?) throws { try addHistory(id, History().adding(version, hash)) }

  /// Copies of [rows] for the notebook [copy], with ids of their own; a fill still knows the outline copied with it.
  public func copyRows(_ rows: [ItemRow], to copy: String) -> [ItemRow] {
    let ids = Dictionary(rows.map { ($0.id, copiedItemId(copy, $0.id)) }, uniquingKeysWith: { a, _ in a })
    return rows.map { row in
      var r = row
      r.id = ids[row.id]!
      if row.kind == PictureRow.kind, let o = try? JSONSerialization.jsonObject(with: row.payload) as? [String: Any], let walls = o["walls"] as? [String], !walls.isEmpty {
        // Only the ids themselves change, as text: the rest stays exactly as it was written.
        var text = String(decoding: row.payload, as: UTF8.self)
        for w in Set(walls) { if let new = ids[w] { text = text.replacingOccurrences(of: "\"\(w)\"", with: "\"\(new)\"") } }
        r.payload = Data(text.utf8)
      }
      return r
    }
  }
}
