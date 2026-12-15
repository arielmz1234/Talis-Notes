import Foundation
import TaliCore

/// Google Drive as a place for the backup (`CloudBackup.drive`): Google's sign-in (`GoogleAuth`) and
/// the "Tali's Notes" folder in her Drive (`DriveAPI`), the same folder the Android app backs up to.
@MainActor
final class GoogleDriveDestination: CloudDestination {
  // The names Android's Drive backup uses for its state, so they read the same on both.
  let key = "drive"

  func folder(interactive: Bool, create: Bool) async throws -> any CloudFolder {
    let token: String
    do {
      token = try await GoogleAuth.shared.token(interactive: interactive)
    } catch GoogleAuth.Failure.needsSignIn where !interactive {
      throw CloudBackup.NeedsUser()
    }
    let api = DriveAPI(token: token)
    let id: String?
    if create { id = try await api.findOrCreateFolder() } else { id = try await api.findFolder() }
    return DriveFolder(api: api, id: id)
  }

  func words(for error: Error) -> CloudBackup.Note? {
    switch error {
    case GoogleAuth.Failure.needsSignIn: return needsSignIn
    case GoogleAuth.Failure.noToken: return .init(key: "google_didn_t_return_a_token")
    case DriveAPI.Failure.full: return .init(key: "google_drive_is_full")
    case DriveAPI.Failure.refused(let code): return .init(key: "google_drive_refused_access_n", arg: "\(code)")
    case DriveAPI.Failure.noSession: return .init(key: "google_drive_didn_t_start_the")
    case DriveAPI.Failure.status(let code) where code > 0 && !isTransient(error): return .init(key: "google_drive_error_n", arg: "\(code)")
    default: return nil
    }
  }

  func isTransient(_ error: Error) -> Bool {
    if case DriveAPI.Failure.status(let code) = error { return code >= 500 || code == 429 || code == 0 }
    if case DriveAPI.Failure.noSession = error { return true }
    return false
  }

  func isCancel(_ error: Error) -> Bool {
    if case GoogleAuth.Failure.cancelled = error { return true }
    return false
  }

  var unreachable: CloudBackup.Note { .init(key: "couldn_t_reach_google_drive_will") }
  var needsSignIn: CloudBackup.Note { .init(key: "google_needs_you_to_sign_in") }
  var noBackup: CloudBackup.Note { .init(key: "there_s_no_backup_in_this") }
}

/// The "Tali's Notes" folder in her Drive; nil [id] while there isn't one (lists nothing).
struct DriveFolder: CloudFolder {
  let api: DriveAPI
  let id: String?

  func list() async throws -> [CloudPlan.Remote] {
    guard let id else { return [] }
    return try await api.list(id)
  }

  func put(_ data: Data, replacing: String?, name: String, mime: String, props: [String: String]) async throws -> String {
    guard let id else { throw DriveAPI.Failure.notFound }
    return try await api.upload(data, existing: replacing, folder: id, name: name, mime: mime, props: props)
  }

  func get(_ file: String) async throws -> Data { try await api.download(file) }
  func current(_ file: String) async throws -> CloudPlan.Remote? { try await api.current(file) }
  func trash(_ file: String) async throws { try await api.trash(file) }
  func oldBackup() async throws -> String? { try await api.findOldBackup() }
}
