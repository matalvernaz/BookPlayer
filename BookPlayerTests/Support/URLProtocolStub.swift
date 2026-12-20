//
//  URLProtocolStub.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Canned answers for a test's URLSession, by URL (fork). Set on the session's configuration
/// (`protocolClasses`), never registered globally. A redirect is reported the way the loading system
/// reports one, so following it is the session's own decision: a followed redirect asks for its
/// `Location`, which shows in `loadedURLs`.
final class URLProtocolStub: URLProtocol {
  enum Reply {
    case answer(status: Int, headers: [String: String] = [:], body: Data = Data())
    case fail(URLError)
    /// Never answers, so the test can cancel the task
    case hold
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var replies = [String: Reply]()
  nonisolated(unsafe) private static var loaded = [URLRequest]()

  static func reset() {
    lock.withLock {
      replies = [:]
      loaded = []
    }
  }

  static func reply(_ url: String, _ reply: Reply) {
    lock.withLock { replies[url] = reply }
  }

  static var loadedRequests: [URLRequest] { lock.withLock { loaded } }
  static var loadedURLs: [String] { loadedRequests.map { $0.url?.absoluteString ?? "" } }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let reply: Reply? = Self.lock.withLock {
      Self.loaded.append(request)
      return Self.replies[request.url?.absoluteString ?? ""]
    }
    guard let url = request.url, let reply else {
      client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
      return
    }

    switch reply {
    case .answer(let status, let headers, let body):
      let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
      if (300...399).contains(status),
        let location = headers["Location"],
        let target = URL(string: location, relativeTo: url)?.absoluteURL
      {
        // Refused by the session's delegate, the redirect itself is the answer; followed, the target loads
        client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
      }
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: body)
      client?.urlProtocolDidFinishLoading(self)
    case .fail(let error):
      client?.urlProtocol(self, didFailWithError: error)
    case .hold:
      break
    }
  }

  override func stopLoading() {}
}
