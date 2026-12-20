//
//  HummingbirdHTTPStub.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import Foundation

/// `@unchecked Sendable`: a test double used from one task at a time
final class HummingbirdHTTPStub: IntegrationHTTPClient, @unchecked Sendable {
  struct Reply {
    var status: Int
    var body: String
    var headers: [String: String] = [:]
  }

  private(set) var requests = [URLRequest]()
  /// Answered in order; the last one repeats
  var replies = [Reply(status: 200, body: "{}")]

  func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    let reply = replies.count > 1 ? replies.removeFirst() : replies[0]
    let response = HTTPURLResponse(
      url: request.url!,
      statusCode: reply.status,
      httpVersion: nil,
      headerFields: reply.headers
    )!
    return (Data(reply.body.utf8), response)
  }

  func redirectLocation(for request: URLRequest) async throws -> URL {
    throw URLError(.unsupportedURL)
  }
}
