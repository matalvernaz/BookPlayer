//
//  CookielessSession.swift
//  BookPlayerKit
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Session settings for integrations that handle cookies themselves, or want none (fork): SoundBooth,
/// whose sign-in fails when a stale cookie rides along, and DAISY Online, whose session cookie must
/// only ever reach the library's own address.
public enum CookielessSession {
  /// A copy of `configuration` that stores no cookie, sends none and accepts none. Copied, so the
  /// caller's own configuration keeps its settings (tests pass one carrying a stub `URLProtocol`)
  public static func configuration(
    from configuration: URLSessionConfiguration,
    timeout: TimeInterval
  ) -> URLSessionConfiguration {
    let copy = configuration.copy() as! URLSessionConfiguration
    copy.timeoutIntervalForRequest = timeout
    copy.httpCookieStorage = nil
    copy.httpShouldSetCookies = false
    copy.httpCookieAcceptPolicy = .never
    return copy
  }
}

/// Declines every redirect, so a task finishes with the 3xx answer itself instead of what it points at
/// (fork). Passed as a task's delegate (`URLSession.data(for:delegate:)`)
public final class RedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
  public static let shared = RedirectBlocker()

  public func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? {
    nil
  }
}
