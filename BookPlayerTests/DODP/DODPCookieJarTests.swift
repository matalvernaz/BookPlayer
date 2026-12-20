//
//  DODPCookieJarTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// A DAISY Online session cookie (fork): taken only from the service's exact origin and sent only there
final class DODPCookieJarTests: XCTestCase {
  private let service = URL(string: "https://dodp.example.org/service")!
  private let clock = TestClock()

  private func makeJar() -> DODPCookieJar {
    DODPCookieJar(origin: DODPOrigin(url: service)!, now: { [clock] in clock.now })
  }

  private func answer(from url: URL, setting cookies: [String]) -> HTTPURLResponse {
    // Foundation hands several Set-Cookie headers over joined by commas
    HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Set-Cookie": cookies.joined(separator: ", ")])!
  }

  private func cookieHeader(_ jar: DODPCookieJar, for url: String) -> String? {
    var request = URLRequest(url: URL(string: url)!)
    request.setValue("stale=1", forHTTPHeaderField: "Cookie")
    jar.apply(to: &request)
    return request.value(forHTTPHeaderField: "Cookie")
  }

  func testTheSessionCookieGoesBackToTheService() {
    let jar = makeJar()
    jar.store(from: answer(from: service, setting: ["PHPSESSID=abc; path=/"]))

    XCTAssertEqual(cookieHeader(jar, for: "https://dodp.example.org/service"), "PHPSESSID=abc")
    XCTAssertEqual(cookieHeader(jar, for: "https://DODP.example.org:443/files/1.mp3"), "PHPSESSID=abc")
  }

  func testNoOtherOriginGetsIt() {
    let jar = makeJar()
    jar.store(from: answer(from: service, setting: ["PHPSESSID=abc; path=/; domain=example.org"]))

    for url in [
      "https://files.example.org/1.mp3", "https://example.org/1.mp3", "https://dodp.example.org:8443/1.mp3",
      "http://dodp.example.org/1.mp3", "https://dodp.example.org.evil.test/1.mp3",
    ] {
      XCTAssertNil(cookieHeader(jar, for: url), url)
    }
  }

  func testCookiesFromAnotherOriginAreNotKept() {
    let jar = makeJar()
    jar.store(from: answer(from: URL(string: "https://files.example.org/1.mp3")!, setting: ["PHPSESSID=evil; path=/; domain=dodp.example.org"]))
    jar.store(from: answer(from: URL(string: "http://dodp.example.org/service")!, setting: ["PHPSESSID=plain; path=/"]))

    XCTAssertTrue(jar.isEmpty)
  }

  func testAPathCookieGoesOnlyUnderItsPath() {
    let jar = makeJar()
    jar.store(from: answer(from: service, setting: ["deep=1; path=/service"]))

    XCTAssertEqual(cookieHeader(jar, for: "https://dodp.example.org/service/x"), "deep=1")
    XCTAssertEqual(cookieHeader(jar, for: "https://dodp.example.org/service"), "deep=1")
    XCTAssertNil(cookieHeader(jar, for: "https://dodp.example.org/services"))
    XCTAssertNil(cookieHeader(jar, for: "https://dodp.example.org/"))
  }

  func testAnExpiredCookieIsDroppedAndAnExpiryDeletesIt() {
    let jar = makeJar()
    jar.store(from: answer(from: service, setting: ["a=1; path=/; max-age=60", "b=2; path=/"]))
    clock.advance(by: 120)

    XCTAssertEqual(cookieHeader(jar, for: service.absoluteString), "b=2")
    jar.store(from: answer(from: service, setting: ["b=gone; path=/; expires=Thu, 01 Jan 1970 00:00:00 GMT"]))
    XCTAssertNil(cookieHeader(jar, for: service.absoluteString))
  }

  func testTwoAccountsOnOneServiceKeepTheirOwn() {
    let first = makeJar()
    let second = makeJar()
    first.store(from: answer(from: service, setting: ["PHPSESSID=first; path=/"]))

    XCTAssertNil(cookieHeader(second, for: service.absoluteString))
    second.store(from: answer(from: service, setting: ["PHPSESSID=second; path=/"]))
    XCTAssertEqual(cookieHeader(first, for: service.absoluteString), "PHPSESSID=first")
  }

  func testRemovingAllEndsTheSession() {
    let jar = makeJar()
    jar.store(from: answer(from: service, setting: ["PHPSESSID=abc; path=/"]))
    jar.removeAll()

    XCTAssertNil(cookieHeader(jar, for: service.absoluteString))
  }
}
