//
//  DODPTransport.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Sends one SOAP call and hands back the answer as it came (fork). Never follows a redirect: the
/// 3xx answer itself comes back, and the client refuses it. Tests put a fake in its place.
protocol DODPTransport: Sendable {
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// The transport for one account (fork): its own ephemeral URLSession, so two accounts, even on the
/// same service, never share a connection, a cache or a cookie. URLSession's cookie handling is off;
/// `DODPCookieJar` does that job, by exact origin.
final class DODPSessionTransport: DODPTransport {
  /// How long one SOAP call may take. Making a bookshelf of many books can be slow on a busy service
  static let requestTimeout: TimeInterval = 60

  private let session: URLSession

  /// - Parameter configuration: tests pass one carrying a stub `URLProtocol`
  init(configuration: URLSessionConfiguration = .ephemeral) {
    let configuration = CookielessSession.configuration(from: configuration, timeout: Self.requestTimeout)
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    session = URLSession(configuration: configuration)
  }

  deinit {
    session.invalidateAndCancel()
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let (data, response) = try await session.data(for: request, delegate: RedirectBlocker.shared)
    guard let http = response as? HTTPURLResponse else {
      throw URLError(.badServerResponse)
    }
    return (data, http)
  }
}
