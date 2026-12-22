import Foundation

/// When to ask for a rating and when to show Ariel's hello (the same rules as Android's `AskTimes`).
///
/// Both wait for real use, counted in different days the app was used: the rating from the 5th day,
/// at least a week after the first, once she has written in notebooks a few times, and again no sooner
/// than 120 days later; the hello once ever, from the 10th day, at least 15 days after the first. The two are never
/// within a week of each other.
public struct AskTimes: Codable, Equatable, Sendable {
  public static let ratingDays = 5, ratingAfter = 7, ratingNotebooks = 5, ratingAgain = 120
  public static let helloDays = 10, helloAfter = 15, apart = 7

  /// Day numbers (days since 1970, in local time).
  public var firstDay: Int?
  public var lastDay: Int?
  /// How many different days the app was used.
  public var days = 0
  /// How many times a notebook was closed after a real while in it.
  public var notebooks = 0
  public var ratedDay: Int?
  public var helloDay: Int?

  public init() {}

  public mutating func used(on day: Int) {
    if firstDay == nil { firstDay = day }
    guard day != lastDay else { return }
    lastDay = day
    days += 1
  }

  public func wantsRating(on day: Int) -> Bool {
    guard let firstDay, days >= Self.ratingDays, day - firstDay >= Self.ratingAfter, notebooks >= Self.ratingNotebooks else { return false }
    if let ratedDay, day - ratedDay < Self.ratingAgain { return false }
    return helloDay.map { day - $0 >= Self.apart } ?? true
  }

  public func wantsHello(on day: Int) -> Bool {
    guard helloDay == nil, let firstDay, days >= Self.helloDays, day - firstDay >= Self.helloAfter else { return false }
    return ratedDay.map { day - $0 >= Self.apart } ?? true
  }

  /// Today's day number where she is.
  public static func day(_ now: Date = Date(), in zone: TimeZone = .current) -> Int {
    Int(((now.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: now))) / 86_400).rounded(.down))
  }
}
