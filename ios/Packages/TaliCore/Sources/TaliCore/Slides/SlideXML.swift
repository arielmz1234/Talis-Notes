import Foundation

/// PowerPoint files (Android's `pptx/` package): a slide deck read into a model that says exactly
/// how to draw each slide. Everything lives in this namespace so its names (Box, Line, Run…) don't
/// meet the app's own.
public enum PPT {}

extension PPT {
  /// A parsed XML element. Names are kept without their prefix ("p:sp" → "sp"); attributes both
  /// ways, so a plain `id` and a relationship `r:id` can be told apart.
  public final class Node: @unchecked Sendable {
    public let name: String
    public let qualified: String
    public internal(set) var attributes: [String: String] = [:]
    public internal(set) var children: [Node] = []
    public internal(set) var text = ""
    public internal(set) weak var parent: Node?
    /// Which file it was read from (its root's), so a picture is looked up in the right part.
    public internal(set) var document: Int = 0

    init(qualified: String) {
      self.qualified = qualified
      name = qualified.split(separator: ":").last.map(String.init) ?? qualified
    }

    public func child(_ n: String) -> Node? { children.first { $0.name == n } }
    public func all(_ n: String) -> [Node] { children.filter { $0.name == n } }

    public func at(_ names: String...) -> Node? {
      var e: Node? = self
      for n in names { e = e?.child(n) }
      return e
    }

    /// An attribute by its name without prefix, the plain one first.
    public func attr(_ n: String) -> String? {
      if let v = attributes[n] { return v }
      for (k, v) in attributes where k.hasSuffix(":" + n) { return v }
      return nil
    }

    /// A relationship attribute (r:id, r:embed…), never the plain one of the same name.
    public func rel(_ n: String) -> String? {
      for (k, v) in attributes where k.hasSuffix(":" + n) && !k.hasPrefix("xmlns") { return v }
      return nil
    }

    public func int(_ n: String) -> Int? { attr(n).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } }
    public func long(_ n: String) -> Int64? { attr(n).flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) } }

    public func flag(_ n: String) -> Bool? {
      switch attr(n)?.trimmingCharacters(in: .whitespaces) {
      case "1", "true", "on": true
      case "0", "false", "off": false
      default: nil
      }
    }

    /// All the text inside, joined.
    public var allText: String { text + children.map(\.allText).joined() }

    /// For mc:AlternateContent: the fallback's content (what any reader can draw), else the first choice.
    public var resolvedChildren: [Node] {
      children.flatMap { k -> [Node] in
        if k.name == "AlternateContent" {
          let pick = k.child("Fallback").flatMap { $0.children.isEmpty ? nil : $0 } ?? k.child("Choice")
          return pick?.resolvedChildren ?? []
        }
        return [k]
      }
    }
  }

  /// Parses XML data into a tree; nil when it isn't XML.
  public static func parse(_ data: Data, document: Int = 0) -> Node? {
    let builder = TreeBuilder(document: document)
    let p = XMLParser(data: data)
    p.shouldProcessNamespaces = false
    p.shouldResolveExternalEntities = false
    p.delegate = builder
    guard p.parse() else { return nil }
    return builder.root
  }

  private final class TreeBuilder: NSObject, XMLParserDelegate {
    var root: Node?
    var stack: [Node] = []
    let document: Int

    init(document: Int) { self.document = document }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
      let n = Node(qualified: elementName)
      n.attributes = attributeDict
      n.document = document
      if let top = stack.last {
        n.parent = top
        top.children.append(n)
      } else {
        root = n
      }
      stack.append(n)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
      _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
      stack.last?.text += string
    }
  }

  /// The parts of an Office file: a zip of XML parts, each with its own relationships.
  public final class Package: @unchecked Sendable {
    public struct Rel: Sendable {
      public let id: String
      public let type: String
      public let target: String
      public let external: Bool
    }

    private let zip: Zip.Reader
    private var xmlCache: [String: Node?] = [:]
    private var relsCache: [String: [String: Rel]] = [:]
    private var documents: [String: Int] = [:]
    private let lock = NSLock()

    public init(data: Data) throws { zip = try Zip.Reader(data) }

    public func bytes(_ path: String) -> Data? { (try? zip.read(path)) ?? nil }

    public func xml(_ path: String) -> Node? {
      lock.lock()
      defer { lock.unlock() }
      if let hit = xmlCache[path] { return hit }
      let doc = documents[path] ?? (documents.count + 1)
      documents[path] = doc
      let n = bytes(path).flatMap { PPT.parse($0, document: doc) }
      xmlCache[path] = n
      return n
    }

    /// Which part a node was read from.
    public func path(of node: Node) -> String? {
      lock.lock()
      defer { lock.unlock() }
      return documents.first { $0.value == node.document }?.key
    }

    /// The relationships of [part], their targets as paths inside the package.
    public func rels(_ part: String) -> [String: Rel] {
      lock.lock()
      if let hit = relsCache[part] {
        lock.unlock()
        return hit
      }
      lock.unlock()
      let dir = part.contains("/") ? String(part[..<part.lastIndex(of: "/")!]) : ""
      let file = part.split(separator: "/").last.map(String.init) ?? part
      let relsPath = (dir.isEmpty ? "" : dir + "/") + "_rels/" + file + ".rels"
      var out: [String: Rel] = [:]
      if let root = xml(relsPath) {
        for r in root.all("Relationship") {
          let id = r.attr("Id") ?? ""
          let external = r.attr("TargetMode") == "External"
          let target = r.attr("Target") ?? ""
          out[id] = Rel(id: id, type: r.attr("Type") ?? "", target: external ? target : Self.resolve(dir, target), external: external)
        }
      }
      lock.lock()
      relsCache[part] = out
      lock.unlock()
      return out
    }

    public func relOfType(_ part: String, _ typeEnd: String) -> Rel? {
      rels(part).values.sorted { $0.id < $1.id }.first { $0.type.hasSuffix(typeEnd) }
    }

    public static func resolve(_ dir: String, _ target: String) -> String {
      if target.hasPrefix("/") { return String(target.drop { $0 == "/" }) }
      var parts = dir.isEmpty ? [] : dir.split(separator: "/").map(String.init)
      for p in target.split(separator: "/", omittingEmptySubsequences: false).map(String.init) {
        switch p {
        case "", ".": continue
        case "..": if !parts.isEmpty { parts.removeLast() }
        default: parts.append(p)
        }
      }
      return parts.joined(separator: "/")
    }
  }
}
