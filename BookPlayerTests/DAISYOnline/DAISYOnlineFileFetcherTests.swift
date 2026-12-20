//
//  DAISYOnlineFileFetcherTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// The real file fetcher over a stubbed network (fork): what it keeps of a failure, and the redirects it
/// follows and refuses
final class DAISYOnlineFileFetcherTests: XCTestCase {
  /// A file address carrying a name and password, as KADOS-based libraries may send
  private let fileWithLogin = "https://reader:sentinel-password@files.example.org/c/1/01.mp3"
  private let file = "https://files.example.org/c/1/01.mp3"
  private var destination: URL!

  override func setUp() {
    super.setUp()
    URLProtocolStub.reset()
    destination = FileManager.default.temporaryDirectory.appendingPathComponent("DAISYOnlineFileFetcherTests-\(UUID().uuidString)")
  }

  override func tearDown() {
    try? FileManager.default.removeItem(at: destination)  // A test that failed early made none
    URLProtocolStub.reset()
    super.tearDown()
  }

  private func makeFetcher() -> DAISYOnlineURLSessionFetcher {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [URLProtocolStub.self]
    return DAISYOnlineURLSessionFetcher(configuration: configuration)
  }

  private func request(_ address: String, cookie: String? = nil) throws -> URLRequest {
    var request = URLRequest(url: try XCTUnwrap(URL(string: address)))
    request.setValue(cookie, forHTTPHeaderField: DODPCookieJar.cookieHeader)
    return request
  }

  func testAFailedFileKeepsOnlyItsErrorCode() async throws {
    let failure = URLError(
      .timedOut,
      userInfo: [NSURLErrorFailingURLStringErrorKey: fileWithLogin, NSURLErrorFailingURLErrorKey: URL(string: fileWithLogin) as Any]
    )
    URLProtocolStub.reply(fileWithLogin, .fail(failure))

    do {
      try await makeFetcher().fetch(try request(fileWithLogin), to: destination)
      XCTFail("expected the file to fail")
    } catch {
      XCTAssertEqual((error as? URLError)?.code, .timedOut)
      XCTAssertFalse(String(describing: error).contains("sentinel"), "the error kept the file's address")
      XCTAssertFalse((error as NSError).userInfo.description.contains("sentinel"))
    }
  }

  func testARedirectIsFollowedWithoutTheLibrarysCookie() async throws {
    let moved = "https://cdn.example.org/01.mp3"
    URLProtocolStub.reply(file, .answer(status: 302, headers: ["Location": moved]))
    URLProtocolStub.reply(moved, .answer(status: 200, body: Data(repeating: 7, count: 3)))

    try await makeFetcher().fetch(try request(file, cookie: "PHPSESSID=s1"), to: destination)

    XCTAssertEqual(URLProtocolStub.loadedURLs, [file, moved])
    XCTAssertNil(URLProtocolStub.loadedRequests.last?.value(forHTTPHeaderField: DODPCookieJar.cookieHeader))
    XCTAssertEqual(try Data(contentsOf: destination).count, 3)
  }

  /// The rule itself, whatever the loading system does with headers on its own
  func testTheRedirectRuleDropsTheCookieAndRefusesHttp() throws {
    var request = try request("https://cdn.example.org/01.mp3", cookie: "PHPSESSID=s1")

    let followed = try XCTUnwrap(DAISYOnlineURLSessionFetcher.followed(request))
    XCTAssertNil(followed.value(forHTTPHeaderField: DODPCookieJar.cookieHeader))

    request.url = URL(string: "http://cdn.example.org/01.mp3")
    XCTAssertNil(DAISYOnlineURLSessionFetcher.followed(request))
  }

  func testARedirectAwayFromHttpsIsRefused() async throws {
    URLProtocolStub.reply(file, .answer(status: 302, headers: ["Location": "http://cdn.example.org/01.mp3"]))

    do {
      try await makeFetcher().fetch(try request(file), to: destination)
      XCTFail("expected the redirect to be refused")
    } catch {
      XCTAssertEqual(error as? DAISYOnlineFetchError, .httpStatus(302))
    }
    XCTAssertEqual(URLProtocolStub.loadedURLs, [file])
  }
}
