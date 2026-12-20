//
//  DODPCookieJar.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation
import os

/// A web origin: scheme, host and port, compared exactly (fork)
struct DODPOrigin: Hashable, Sendable {
  let scheme: String
  let host: String
  let port: Int

  static let defaultPorts = ["https": 443, "http": 80]

  init?(url: URL) {
    guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty,
      let port = url.port ?? Self.defaultPorts[scheme]
    else {
      return nil
    }
    self.scheme = scheme
    self.host = host
    self.port = port
  }
}

/// The session cookies of one account on one service (fork). This client keeps them itself, with
/// URLSession's own cookie handling switched off: a cookie is taken only from an answer from the
/// service's own origin and sent only to that exact origin (scheme, host and port), whatever Domain
/// the cookie claims. A service's session cookie is the account's sign-in, and a library's files can
/// be served from, or redirected to, other hosts that have no business seeing it.
final class DODPCookieJar: Sendable {
  /// A cookie as kept: what's needed to send it, and when it stops being sent
  private struct StoredCookie: Sendable {
    let name: String
    let value: String
    let path: String
    let expires: Date?
  }

  let origin: DODPOrigin
  private let now: @Sendable () -> Date
  private let cookies = OSAllocatedUnfairLock<[String: StoredCookie]>(initialState: [:])

  init(origin: DODPOrigin, now: @escaping @Sendable () -> Date = { Date() }) {
    self.origin = origin
    self.now = now
  }

  /// Keeps the cookies an answer sets, when it came from the service's origin. A cookie set with a
  /// time already past (how a server deletes one) is removed
  func store(from response: HTTPURLResponse) {
    guard let url = response.url, DODPOrigin(url: url) == origin else {
      return
    }
    var headers = [String: String]()
    for (key, value) in response.allHeaderFields {
      if let key = key as? String, let value = value as? String {
        headers[key] = value
      }
    }
    let current = now()
    let received = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url).map { cookie in
      let stored = StoredCookie(name: cookie.name, value: cookie.value, path: cookie.path, expires: cookie.expiresDate)
      return (key: cookie.name + "\u{0}" + cookie.path, cookie: stored)
    }
    guard !received.isEmpty else {
      return
    }
    cookies.withLock { stored in
      for (key, cookie) in received {
        if let expires = cookie.expires, expires <= current {
          stored[key] = nil
        } else {
          stored[key] = cookie
        }
      }
    }
  }

  /// Sets the request's Cookie header from what's kept, or removes it: only a request to the
  /// service's exact origin gets one
  func apply(to request: inout URLRequest) {
    request.setValue(nil, forHTTPHeaderField: Self.cookieHeader)
    guard let url = request.url, DODPOrigin(url: url) == origin else {
      return
    }
    let path = url.path.isEmpty ? "/" : url.path
    let current = now()
    let matching = cookies.withLock { stored in
      stored.values
        .filter { ($0.expires.map { $0 > current } ?? true) && Self.pathMatches(path, cookiePath: $0.path) }
        .sorted { $0.path.count > $1.path.count }
    }
    guard !matching.isEmpty else {
      return
    }
    request.setValue(matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: Self.cookieHeader)
  }

  func removeAll() {
    cookies.withLock { $0.removeAll() }
  }

  var isEmpty: Bool {
    cookies.withLock { $0.isEmpty }
  }

  static let cookieHeader = "Cookie"

  /// RFC 6265 section 5.1.4: the cookie's path is the request's path, or a folder above it
  private static func pathMatches(_ requestPath: String, cookiePath: String) -> Bool {
    if requestPath == cookiePath {
      return true
    }
    guard requestPath.hasPrefix(cookiePath) else {
      return false
    }
    return cookiePath.hasSuffix("/") || requestPath.dropFirst(cookiePath.count).hasPrefix("/")
  }
}
