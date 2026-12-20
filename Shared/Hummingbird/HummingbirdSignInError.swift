//
//  HummingbirdSignInError.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Why the built-in Hummingbird server turned a sign-in away (fork), in words that tell the reader
/// what to do. Hummingbird 0.7.0 and later limits sign-ins: too many failures for one name wait before
/// the next try (429), and too many at once are told to come back shortly (503). From 0.8.0 it answers
/// 504 when NNELS itself didn't answer, so an outage isn't reported as a wrong PIN
public enum HummingbirdSignInError: LocalizedError, Equatable {
  /// NNELS didn't take the name and password (401)
  case wrongNameOrPassword
  /// Too many failed tries with this name, or from this address; the server said how long to wait (429)
  case tooManyTries(waitSeconds: Int)
  /// Too many sign-ins on the server at once (503)
  case serverBusy
  /// NNELS couldn't be reached or didn't answer in time (504)
  case libraryUnreachable
  /// Any other answer
  case unexpected(code: Int)

  /// How long to tell the reader to wait when a 429 comes without a usable Retry-After
  static let defaultWaitSeconds = 60
  /// The longest wait said: the server's own cap is 15 minutes, so anything past an hour is broken
  static let longestWaitSeconds = 60 * 60

  static let wrongNameOrPasswordStatus = 401
  static let tooManyTriesStatus = 429
  static let serverBusyStatus = 503
  static let libraryUnreachableStatus = 504

  init(response: HTTPURLResponse) {
    switch response.statusCode {
    case Self.wrongNameOrPasswordStatus:
      self = .wrongNameOrPassword
    case Self.tooManyTriesStatus:
      let requested = response.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) }
      let wait = requested ?? Self.defaultWaitSeconds
      self = .tooManyTries(waitSeconds: max(1, min(wait, Self.longestWaitSeconds)))
    case Self.serverBusyStatus:
      self = .serverBusy
    case Self.libraryUnreachableStatus:
      self = .libraryUnreachable
    default:
      self = .unexpected(code: response.statusCode)
    }
  }

  public var errorDescription: String? {
    switch self {
    case .wrongNameOrPassword:
      return "nnels_error_wrong_credentials".localized
    case .tooManyTries(let waitSeconds):
      return String(format: "nnels_error_too_many_tries".localized, Self.spokenWait(waitSeconds))
    case .serverBusy:
      return "nnels_error_busy".localized
    case .libraryUnreachable:
      return "nnels_error_unreachable".localized
    case .unexpected(let code):
      return IntegrationError.unexpectedResponse(code: code).errorDescription
    }
  }

  /// "30 seconds", "2 minutes": the wait in the reader's language, in its largest whole unit, rounded up
  /// so the reader never comes back too soon
  static func spokenWait(_ seconds: Int) -> String {
    let formatter = DateComponentsFormatter()
    formatter.unitsStyle = .full
    formatter.maximumUnitCount = 1
    guard seconds >= secondsPerMinute else {
      formatter.allowedUnits = [.second]
      return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds)"
    }
    let minutes = Int((Double(seconds) / Double(secondsPerMinute)).rounded(.up))
    formatter.allowedUnits = [.minute]
    return formatter.string(from: TimeInterval(minutes * secondsPerMinute)) ?? "\(minutes)"
  }

  private static let secondsPerMinute = 60
}
