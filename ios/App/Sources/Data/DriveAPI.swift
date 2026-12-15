import Foundation
import TaliCore

/// The few Google Drive calls the backup makes (Drive API v3, plain HTTPS), as Android's
/// `DriveBackup` makes them: find or make the "Tali's Notes" folder, list it, upload (resumable, any
/// size; replacing a file renames it), download, and move to Drive's trash.
struct DriveAPI: Sendable {
  let token: String

  private static let api = "https://www.googleapis.com/drive/v3"
  private static let upload = "https://www.googleapis.com/upload/drive/v3"

  enum Failure: Error {
    case notFound
    /// 401 or 403: access was taken away, or Drive said no.
    case refused(Int)
    /// 403 "storageQuotaExceeded": her Google Drive is full.
    case full
    case status(Int)
    case noSession
  }

  // MARK: The folder

  func findFolder() async throws -> String? {
    let q = "mimeType='application/vnd.google-apps.folder' and name=\(CloudPlan.quoted(CloudPlan.folderName)) and trashed=false"
    let o = try await json(get(Self.api + "/files", ["q": q, "spaces": "drive", "fields": "files(id)"]))
    return ((o["files"] as? [[String: Any]])?.first?["id"]) as? String
  }

  func findOrCreateFolder() async throws -> String {
    if let id = try await findFolder() { return id }
    var req = request(Self.api + "/files", ["fields": "id"], method: "POST")
    req.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: ["name": CloudPlan.folderName, "mimeType": "application/vnd.google-apps.folder"])
    guard let id = try await json(req)["id"] as? String else { throw Failure.status(0) }
    return id
  }

  /// Every file in the backup folder (the app only ever sees its own files).
  func list(_ folder: String) async throws -> [CloudPlan.Remote] {
    var out: [CloudPlan.Remote] = []
    var page: String?
    repeat {
      var params = ["q": "'\(folder)' in parents and trashed=false", "spaces": "drive", "pageSize": "1000", "fields": "nextPageToken,files(id,name,appProperties)"]
      if let page { params["pageToken"] = page }
      let o = try await json(get(Self.api + "/files", params))
      out += ((o["files"] as? [[String: Any]]) ?? []).compactMap(CloudPlan.Remote.init(json:))
      page = o["nextPageToken"] as? String
    } while page != nil
    return out
  }

  /// The single backup file older Android versions kept, if it's there.
  func findOldBackup() async throws -> String? {
    let q = "name=\(CloudPlan.quoted(CloudPlan.oldFileName)) and trashed=false"
    let o = try await json(get(Self.api + "/files", ["q": q, "spaces": "drive", "orderBy": "modifiedTime desc", "fields": "files(id)"]))
    return ((o["files"] as? [[String: Any]])?.first?["id"]) as? String
  }

  // MARK: Files

  func download(_ id: String) async throws -> Data {
    try await send(get(Self.api + "/files/\(id)", ["alt": "media"]))
  }

  /// The file's name and properties as they are now; nil if it's gone.
  func current(_ id: String) async throws -> CloudPlan.Remote? {
    do {
      return CloudPlan.Remote(json: try await json(get(Self.api + "/files/\(id)", ["fields": "id,name,appProperties"])))
    } catch Failure.notFound { return nil }
  }

  /// Moves a file to Drive's trash (it can be brought back there for 30 days). Already gone is fine.
  func trash(_ id: String) async throws {
    var req = request(Self.api + "/files/\(id)", ["fields": "id"], method: "PATCH")
    req.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: ["trashed": true])
    do { _ = try await send(req) } catch Failure.notFound {}
  }

  /// Replaces [existing] (renaming it to [name]) or makes a new file in [folder]. A file that went
  /// in the meantime is made again. Returns the file's id.
  @discardableResult
  func upload(_ data: Data, existing: String?, folder: String, name: String, mime: String, props: [String: String]) async throws -> String {
    do {
      return try await uploadOnce(data, existing: existing, folder: folder, name: name, mime: mime, props: props)
    } catch Failure.notFound where existing != nil {
      return try await uploadOnce(data, existing: nil, folder: folder, name: name, mime: mime, props: props)
    }
  }

  /// A resumable upload: start a session with the file's name and properties, then send the bytes.
  private func uploadOnce(_ data: Data, existing: String?, folder: String, name: String, mime: String, props: [String: String]) async throws -> String {
    var start =
      existing.map { request(Self.upload + "/files/\($0)", ["uploadType": "resumable", "fields": "id"], method: "PATCH") }
      ?? request(Self.upload + "/files", ["uploadType": "resumable", "fields": "id"], method: "POST")
    start.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
    start.setValue(mime, forHTTPHeaderField: "X-Upload-Content-Type")
    start.setValue("\(data.count)", forHTTPHeaderField: "X-Upload-Content-Length")
    var meta: [String: Any] = ["name": name, "appProperties": props]
    if existing == nil { meta["parents"] = [folder] }
    start.httpBody = try JSONSerialization.data(withJSONObject: meta)
    let (startBody, response) = try await URLSession.shared.data(for: start)
    try check(response, startBody)
    guard let http = response as? HTTPURLResponse, let where_ = http.value(forHTTPHeaderField: "Location"), let session = URL(string: where_) else { throw Failure.noSession }
    var put = URLRequest(url: session)
    put.httpMethod = "PUT"
    put.timeoutInterval = 120
    put.setValue(mime, forHTTPHeaderField: "Content-Type")
    let (body, done) = try await URLSession.shared.upload(for: put, from: data)
    try check(done, body)
    guard let id = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["id"] as? String else { throw Failure.status(0) }
    return id
  }

  // MARK: Plumbing

  private func request(_ url: String, _ params: [String: String], method: String = "GET") -> URLRequest {
    var c = URLComponents(string: url)!
    c.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    // URLComponents leaves "+" alone, which a server reads as a space.
    c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    var req = URLRequest(url: c.url!)
    req.httpMethod = method
    req.timeoutInterval = 60
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    return req
  }

  private func get(_ url: String, _ params: [String: String]) -> URLRequest { request(url, params) }

  private func send(_ req: URLRequest) async throws -> Data {
    let (data, response) = try await URLSession.shared.data(for: req)
    try check(response, data)
    return data
  }

  private func json(_ req: URLRequest) async throws -> [String: Any] {
    (try JSONSerialization.jsonObject(with: try await send(req)) as? [String: Any]) ?? [:]
  }

  private func check(_ response: URLResponse, _ body: Data) throws {
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    if code == 404 { throw Failure.notFound }
    if code == 403, String(decoding: body, as: UTF8.self).contains("storageQuotaExceeded") { throw Failure.full }
    if code == 401 || code == 403 { throw Failure.refused(code) }
    if !(200..<300).contains(code) { throw Failure.status(code) }
  }
}
