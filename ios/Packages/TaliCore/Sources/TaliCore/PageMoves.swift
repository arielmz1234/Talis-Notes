import Foundation

/// Which page everything belongs to when pages are moved, copied, cleared or deleted (the same rule as
/// Android's `PageHomes`): something across two pages goes with the one its middle is on; a stroke with
/// the page it began on, which is where it shows; a group stays in one piece; and a coloured area goes
/// with the lines round it.
public enum PageHomes {
  public struct Item: Sendable {
    public var id: String
    public var top: Float
    public var bottom: Float
    /// Where a stroke that reaches onto another page began (nil: go by its middle).
    public var startY: Float?
    public var group: String?
    public var walls: [String]

    public init(_ id: String, _ top: Float, _ bottom: Float, startY: Float? = nil, group: String? = nil, walls: [String] = []) {
      self.id = id
      self.top = top
      self.bottom = bottom
      self.startY = startY
      self.group = group
      self.walls = walls
    }
  }

  /// The page (0 is the first) of each of [items] by id, among the first [count].
  public static func of(_ items: [Item], in layout: Pages, count: Int) -> [String: Int] {
    func page(_ y: Float) -> Int { min(max(layout.indexAt(y), 0), max(count - 1, 0)) }
    var spans: [String: (top: Float, bottom: Float)] = [:]
    for i in items {
      guard let g = i.group else { continue }
      let had = spans[g] ?? (i.top, i.bottom)
      spans[g] = (min(had.top, i.top), max(had.bottom, i.bottom))
    }
    var out: [String: Int] = [:]
    for i in items {
      if let g = i.group, let span = spans[g] {
        out[i.id] = page((span.top + span.bottom) / 2)
      } else {
        out[i.id] = page(i.startY ?? (i.top + i.bottom) / 2)
      }
    }
    // An area's lines may lie on different pages: the one most of them are on, its own if as many.
    var fills: [String: Int] = [:]
    for f in items where f.group == nil && !f.walls.isEmpty {
      var most: [Int: Int] = [:]
      for w in f.walls { if let p = out[w] { most[p, default: 0] += 1 } }
      guard let best = most.values.max(), let own = out[f.id], most[own] != best else { continue }
      fills[f.id] = most.filter { $0.value == best }.keys.min()
    }
    return out.merging(fills) { _, b in b }
  }
}

extension ItemRow {
  /// What `PageHomes` goes by. With [between] (Write between pages) a stroke shows on every page it
  /// reaches, so it goes by its middle too.
  public func homeItem(in layout: Pages, between: Bool) -> PageHomes.Item {
    var item = PageHomes.Item(id, t, b)
    if kind == 0 {
      item.group = group
      // Reading where a stroke began unpacks it: only for one that reaches onto another page.
      if !between, layout.indexAt(t) != layout.indexAt(b) { item.startY = (try? InkCodec.decode(payload))?.points.first?.y }
    } else if payload.range(of: Data("\"group\"".utf8)) != nil || payload.range(of: Data("\"walls\"".utf8)) != nil {
      let o = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any]
      item.group = o?["group"] as? String
      item.walls = o?["walls"] as? [String] ?? []
    }
    return item
  }

  /// Moved by [dx], [dy] world units, whatever kind of item it is. Everything else in it is kept.
  public func translated(_ dx: Float, _ dy: Float) -> ItemRow {
    var out = self
    out.l += dx
    out.r += dx
    out.t += dy
    out.b += dy
    switch kind {
    case 0:
      guard var inputs = try? InkCodec.decode(payload) else { return self }
      inputs.points = inputs.points.map {
        var p = $0
        p.x += dx
        p.y += dy
        return p
      }
      out.payload = InkCodec.encode(inputs)
    default:
      guard let obj = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] else { return self }
      out.payload = (try? JSONSerialization.data(withJSONObject: ItemRow.shift(obj, kind: kind, dx, dy))) ?? payload
    }
    return out
  }

  /// The group it's part of, whatever kind of item it is (see `ItemGroups`).
  public var group: String? {
    if kind == 0 { return InkTags.group((pen ?? "").split(separator: "/").map(String.init)) }
    return ((try? JSONSerialization.jsonObject(with: payload)) as? [String: Any])?["group"] as? String
  }

  /// A copy's payload: in the copies' own group, and a fill outlining the copies of its lines ([ids]:
  /// what was copied to what), so nothing in the copy is tied to the original.
  func asCopy(group: String?, ids: [String: String]) -> ItemRow {
    var out = self
    if kind == 0 {
      out.pen = pen.map { InkTags.with($0.split(separator: "/").map(String.init), group: group).joined(separator: "/") }
      return out
    }
    guard var o = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any], o["group"] != nil || o["walls"] != nil else { return out }
    o["group"] = group
    if let walls = o["walls"] as? [String] { o["walls"] = FillGroup.copiedWalls(walls, ids: ids) }
    out.payload = (try? JSONSerialization.data(withJSONObject: o)) ?? payload
    return out
  }

  private static func num(_ f: Float) -> Double { Double("\(f)") ?? Double(f) }
  private static func float(_ v: Any?) -> Float { (v as? NSNumber)?.floatValue ?? 0 }

  /// The payload with its places moved: a picture's rect, text's and a memo's x/y, and every point
  /// of a shape (its "place" for a subject shape).
  private static func shift(_ o: [String: Any], kind: Int, _ dx: Float, _ dy: Float) -> [String: Any] {
    var o = o
    switch kind {
    case 2:
      if let r = o["rect"] as? [String: Any] {
        var m = r
        for (k, d) in [("left", dx), ("right", dx), ("top", dy), ("bottom", dy)] { m[k] = num(float(r[k]) + d) }
        o["rect"] = m
      }
    case 1:
      o = shape(o, dx, dy)
    default:
      if o["x"] != nil { o["x"] = num(float(o["x"]) + dx) }
      if o["y"] != nil { o["y"] = num(float(o["y"]) + dy) }
    }
    return o
  }

  private static func shape(_ o: [String: Any], _ dx: Float, _ dy: Float) -> [String: Any] {
    func point(_ v: Any) -> Any {
      guard let p = v as? [String: Any], p["type"] == nil, p.keys.contains("x"), p.keys.contains("y") else { return v }
      var q = p
      q["x"] = num(float(p["x"]) + dx)
      q["y"] = num(float(p["y"]) + dy)
      return q
    }
    var out = o
    for (k, v) in o {
      switch k {
      case "parts": out[k] = (v as? [Any])?.map { ($0 as? [String: Any]).map { shape($0, dx, dy) } ?? $0 } ?? v
      case "place":
        guard var m = v as? [String: Any] else { continue }
        m["tx"] = num(float(m["tx"]) + dx)
        m["ty"] = num(float(m["ty"]) + dy)
        out[k] = m
      default:
        if let list = v as? [Any] { out[k] = list.map(point) } else { out[k] = point(v) }
      }
    }
    return out
  }
}

/// Laying pages out again (Android's `NoteCanvasView.rearrangePages`).
public struct PageRearrangement: Equatable, Sendable {
  /// Items to delete (by id): everything on a page left out.
  public var removed: [String] = []
  /// Items to write: moved ones, and copies (new ids) of pages listed twice.
  public var written: [ItemRow] = []
  /// How many pages there are afterwards (one empty page stays when nothing's left).
  public var count: Int = 1
}

extension Pages {
  /// Pages laid out as [order] (old page numbers, top to bottom): a page left out is deleted with
  /// everything on it, a page listed again is copied with new ids and on top, and `Pages.blank` is a
  /// new empty page. With nothing left, one empty page stays with the voice memos beside it (the
  /// owner, 22 Dec 2026: she deletes those herself).
  public func rearranged(_ rows: [ItemRow], count: Int, order: [Int], between: Bool = false, newId: () -> String, nextZ: inout Int64) -> PageRearrangement {
    var out = PageRearrangement(count: max(order.count, 1))
    var byPage: [Int: [ItemRow]] = [:]
    let home = PageHomes.of(rows.map { $0.homeItem(in: self, between: between) }, in: self, count: count)
    for r in rows { byPage[home[r.id] ?? 0, default: []].append(r) }
    var placed = Set<Int>()
    for (j, p) in order.enumerated() where p != Pages.blank {
      let dy = Float(j - p) * pitch
      let items = byPage[p] ?? []
      if placed.insert(p).inserted {
        if j != p { out.written += items.map { $0.translated(0, dy) } }
      } else {
        let ids = Dictionary(items.map { ($0.id, newId()) }, uniquingKeysWith: { a, _ in a })
        var groups: [String: String] = [:]
        for item in items {
          let group = item.group.map { g -> String in
            let own = groups[g] ?? newId()
            groups[g] = own
            return own
          }
          var copy = item.translated(0, dy).asCopy(group: group, ids: ids)
          copy.id = ids[item.id] ?? newId()
          nextZ += 1
          copy.z = nextZ
          out.written.append(copy)
        }
      }
    }
    for p in 0..<count where !placed.contains(p) {
      let items = byPage[p] ?? []
      let stay = order.isEmpty ? items.filter { $0.kind == MemoRow.kind } : []
      if p > 0 { out.written += stay.map { $0.translated(0, -Float(p) * pitch) } }
      out.removed += items.filter { i in !stay.contains { $0.id == i.id } }.map(\.id)
    }
    return out
  }

  /// A new empty page in an order for `rearranged`.
  public static let blank = -1

  /// Every page, with a new empty one straight after page [index].
  public static func withBlank(_ count: Int, after index: Int) -> [Int] { Array(0...index) + [blank] + Array((index + 1)..<max(count, index + 1)) }

  /// How far everything moves when an endless canvas becomes pages (Android's `convertToPages`):
  /// writing left of, above or wider than the first page comes onto the pages, centred when it fits.
  public func shiftOntoPages(_ content: Rect?) -> Pt {
    let margin: Float = 60
    guard let c = content, c.left < 0 || c.right > width || c.top < 0 else { return .zero }
    let dx = c.width <= width - 2 * margin ? (width - c.width) / 2 - c.left : margin - c.left
    let dy = c.top < margin ? margin - c.top : 0
    return Pt(dx, dy)
  }
}
