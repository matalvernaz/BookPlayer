//
//  DODPSessionTransportTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// The real transport over a stubbed network (fork): a SOAP call's redirect comes back unfollowed, and
/// URLSession itself keeps and sends no cookie (the client's jar does that, by exact origin)
final class DODPSessionTransportTests: XCTestCase {
  private let service = "https://dodp.example.org/service"

  override func setUp() {
    super.setUp()
    URLProtocolStub.reset()
  }

  override func tearDown() {
    URLProtocolStub.reset()
    super.tearDown()
  }

  private func makeTransport() -> DODPSessionTransport {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [URLProtocolStub.self]
    return DODPSessionTransport(configuration: configuration)
  }

  private func post(_ url: String) -> URLRequest {
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = "POST"
    request.httpBody = DODPEnvelope.data(for: .getServiceAttributes)
    return request
  }

  func testARedirectComesBackUnfollowed() async throws {
    URLProtocolStub.reply(service, .answer(status: 302, headers: ["Location": "https://elsewhere.example/service"]))
    URLProtocolStub.reply("https://elsewhere.example/service", .answer(status: 200, body: DODPFixtures.celaServiceAttributes))

    let (_, response) = try await makeTransport().send(post(service))

    XCTAssertEqual(response.statusCode, 302)
    XCTAssertEqual(URLProtocolStub.loadedURLs, [service])
  }

  func testURLSessionNeitherKeepsNorSendsCookies() async throws {
    URLProtocolStub.reply(service, .answer(status: 200, headers: ["Set-Cookie": "PHPSESSID=abc; path=/"], body: DODPFixtures.celaServiceAttributes))
    let transport = makeTransport()

    let (_, first) = try await transport.send(post(service))
    _ = try await transport.send(post(service))

    XCTAssertEqual(first.value(forHTTPHeaderField: "Set-Cookie"), "PHPSESSID=abc; path=/", "the client still reads it")
    XCTAssertEqual(URLProtocolStub.loadedRequests.map { $0.value(forHTTPHeaderField: "Cookie") }, [nil, nil])
  }

  func testAConnectionFailureComesBackAsIs() async throws {
    URLProtocolStub.reply(service, .fail(URLError(.timedOut)))

    do {
      _ = try await makeTransport().send(post(service))
      XCTFail("expected a failure")
    } catch let error as URLError {
      XCTAssertEqual(error.code, .timedOut)
    }
  }
}
