//
//  DAISYOnlineFileFetcher.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Fetches one of a book's files to a place on disk (fork). Tests put a fake in its place
protocol DAISYOnlineFileFetching: Sendable {
  /// Saves what `request` answers at `destination`, replacing anything there. Throws on anything but 200
  func fetch(_ request: URLRequest, to destination: URL) async throws
}

/// Why a file didn't download (fork)
enum DAISYOnlineFetchError: DODPLogSafeError, Equatable {
  case httpStatus(Int)
}

/// Fetches files with an ephemeral session that keeps no cookie (fork). A library's session cookie is
/// put on a request by the caller, only for the library's own address; a redirect drops it, and one
/// that isn't https is refused, since a file's address may carry the reader's name and password
final class DAISYOnlineURLSessionFetcher: NSObject, DAISYOnlineFileFetching, URLSessionTaskDelegate {
  /// How long a file may go without a byte arriving. A book's audio files run to 100 MB and more
  static let requestTimeout: TimeInterval = 120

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

  func fetch(_ request: URLRequest, to destination: URL) async throws {
    let temporary: URL
    let response: URLResponse
    do {
      (temporary, response) = try await session.download(for: request, delegate: self)
    } catch let error as URLError {
      // Only the code goes on: the error keeps the address it failed on, which can carry the reader's
      // name and password, and whatever logs or shows it would pass that on
      throw URLError(error.code)
    }
    defer { try? FileManager.default.removeItem(at: temporary) }  // Gone already once moved; nothing to report
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard status == Self.okStatus else {
      throw DAISYOnlineFetchError.httpStatus(status)
    }
    if FileManager.default.fileExists(atPath: destination.path) {
      try FileManager.default.removeItem(at: destination)
    }
    try FileManager.default.moveItem(at: temporary, to: destination)
  }

  private static let okStatus = 200

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? {
    Self.followed(request)
  }

  /// The redirect's request without the library's cookie, or nil when it isn't https
  static func followed(_ request: URLRequest) -> URLRequest? {
    guard request.url?.scheme?.lowercased() == "https" else {
      return nil
    }
    var followed = request
    followed.setValue(nil, forHTTPHeaderField: DODPCookieJar.cookieHeader)
    return followed
  }
}
