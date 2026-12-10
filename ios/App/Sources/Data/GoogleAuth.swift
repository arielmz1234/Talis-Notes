import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

/// Google sign-in for the Drive backup, with only the `drive.file` scope (the app sees the files it
/// made itself, nothing else in her Drive), as Android's `DriveBackup.authorize`.
///
/// The standard flow for an installed app: Google's sign-in page in the system's own secure sheet
/// (`ASWebAuthenticationSession`, sharing Safari's Google sign-in), a one-time code exchanged with
/// PKCE, and a refresh token kept in the Keychain, so later backups get a fresh token quietly. The OAuth
/// client is the "iPad and iPhone" iOS client in the "Tali's Notes" Google Cloud project (bundle id
/// com.tali.notes.app); an iOS client has no secret.
@MainActor
final class GoogleAuth {
  static let shared = GoogleAuth()

  static let clientId = "881764155630-c4dleotv9n0f1u1cc5up4o5nfm8edhfa.apps.googleusercontent.com"
  /// The client id turned round: the address Google sends her back to after signing in.
  static let scheme = "com.googleusercontent.apps.881764155630-c4dleotv9n0f1u1cc5up4o5nfm8edhfa"
  static let redirect = scheme + ":/oauth2redirect"
  static let scope = "https://www.googleapis.com/auth/drive.file"

  enum Failure: Error {
    /// Nothing kept (or Google no longer accepts it): she has to sign in again.
    case needsSignIn
    /// She closed Google's page.
    case cancelled
    /// Google answered without a token.
    case noToken
  }

  private var access: (token: String, until: Date)?
  private var session: ASWebAuthenticationSession?
  private var anchor: AuthAnchor?

  /// Signed in once on this device (a refresh token is kept).
  var hasAccount: Bool { Keychain.read() != nil }

  /// A token for Drive: the one in hand, a fresh one from the kept refresh token, or (when
  /// [interactive]) Google's sign-in page. Without [interactive] it never shows anything.
  func token(interactive: Bool) async throws -> String {
    if let a = access, a.until > Date().addingTimeInterval(60) { return a.token }
    if let refresh = Keychain.read() {
      do {
        return try await exchange(["grant_type": "refresh_token", "refresh_token": refresh])
      } catch Failure.needsSignIn {
        Keychain.delete()
      }
    }
    guard interactive else { throw Failure.needsSignIn }
    return try await signIn()
  }

  /// Google's sign-in and consent page; then the code is exchanged for tokens.
  private func signIn() async throws -> String {
    let verifier = Self.randomVerifier()
    let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
    let state = UUID().uuidString
    var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    c.queryItems = [
      .init(name: "client_id", value: Self.clientId), .init(name: "redirect_uri", value: Self.redirect), .init(name: "response_type", value: "code"),
      .init(name: "scope", value: Self.scope), .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256"),
      .init(name: "state", value: state),
    ]
    guard let url = c.url else { throw Failure.noToken }
    let callback: URL = try await withCheckedThrowingContinuation { cont in
      let s = ASWebAuthenticationSession(url: url, callbackURLScheme: Self.scheme) { url, error in
        if let url {
          cont.resume(returning: url)
        } else if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
          cont.resume(throwing: Failure.cancelled)
        } else {
          cont.resume(throwing: error ?? Failure.noToken)
        }
      }
      let a = AuthAnchor(window: Self.window())
      s.presentationContextProvider = a
      // Shares Safari's Google sign-in, so an account already signed in is one tap.
      s.prefersEphemeralWebBrowserSession = false
      anchor = a
      session = s
      if !s.start() { cont.resume(throwing: Failure.noToken) }
    }
    session = nil
    anchor = nil
    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
    if item("error") == "access_denied" { throw Failure.cancelled }
    guard item("state") == state, let code = item("code") else { throw Failure.noToken }
    return try await exchange(["grant_type": "authorization_code", "code": code, "code_verifier": verifier, "redirect_uri": Self.redirect])
  }

  /// Google's token endpoint: a code or a refresh token in, an access token out (and a refresh token
  /// the first time, kept in the Keychain).
  private func exchange(_ fields: [String: String]) async throws -> String {
    var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
    req.httpMethod = "POST"
    req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var all = fields
    all["client_id"] = Self.clientId
    req.httpBody = Data(all.map { "\($0.key)=\(Self.formEncoded($0.value))" }.joined(separator: "&").utf8)
    req.timeoutInterval = 20
    let (data, response) = try await URLSession.shared.data(for: req)
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    let o = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    // Access taken away (in her Google account) or the refresh token expired: sign in again.
    if code == 400 || code == 401 { throw Failure.needsSignIn }
    guard (200..<300).contains(code), let token = o["access_token"] as? String else {
      if code >= 500 { throw URLError(.badServerResponse) }
      throw Failure.noToken
    }
    if let refresh = o["refresh_token"] as? String { Keychain.save(refresh) }
    let seconds = (o["expires_in"] as? NSNumber)?.doubleValue ?? 3600
    access = (token, Date().addingTimeInterval(seconds))
    return token
  }

  private static func formEncoded(_ s: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
  }

  /// 64 random characters from PKCE's unreserved set.
  private static func randomVerifier() -> String {
    let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    var rng = SystemRandomNumberGenerator()
    return String((0..<64).map { _ in chars[Int(rng.next(upperBound: UInt32(chars.count)))] })
  }

  private static func window() -> UIWindow {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    if let w = scenes.compactMap(\.keyWindow).first ?? scenes.flatMap(\.windows).first { return w }
    return UIWindow()
  }
}

/// Where Google's sign-in sheet is shown: the app's window.
private final class AuthAnchor: NSObject, ASWebAuthenticationPresentationContextProviding, @unchecked Sendable {
  let window: UIWindow
  init(window: UIWindow) { self.window = window }
  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }
}

/// The refresh token, in the Keychain (readable after the first unlock, so a backup can run while
/// the app is in the background).
private enum Keychain {
  private static var query: [String: Any] {
    [
    kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.tali.notes.google-drive", kSecAttrAccount as String: "refresh",
    ]
  }

  static func read() -> String? {
    var q = query
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var out: AnyObject?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
    return String(data: d, encoding: .utf8)
  }

  static func save(_ value: String) {
    delete()
    var q = query
    q[kSecValueData as String] = Data(value.utf8)
    q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(q as CFDictionary, nil)
  }

  static func delete() { SecItemDelete(query as CFDictionary) }
}

extension Data {
  /// Base64 for URLs, without padding (PKCE's code challenge).
  fileprivate var base64URL: String {
    base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
}
