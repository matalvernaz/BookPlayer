//
//  DODPLocalPathTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// Where a service may put a downloaded file (fork): plain relative paths inside the book, and nothing
/// that climbs out of it or lands on the import's own files
final class DODPLocalPathTests: XCTestCase {
  func testPlainPathsInsideTheBook() {
    XCTAssertEqual(DODPLocalPath.components(of: "ncc.html"), ["ncc.html"])
    XCTAssertEqual(DODPLocalPath.components(of: "audio/01 Chapter.mp3"), ["audio", "01 Chapter.mp3"])
    XCTAssertEqual(DODPLocalPath.components(of: "my%20book/01.mp3"), ["my book", "01.mp3"])
    XCTAssertEqual(DODPLocalPath.components(of: "Livre/Été.mp3"), ["Livre", "Été.mp3"])
  }

  func testPathsThatLeaveTheBookAreRefused() {
    let hostile = [
      "../ncc.html", "audio/../../x.mp3", "a/%2e%2e/b.mp3", "%2E%2E/x", "/etc/passwd", "%2Fetc/passwd",
      "C:\\book\\x.mp3", "audio\\..\\x.mp3", "c:x.mp3", "file:///x.mp3", "https://evil.example/x.mp3",
    ]
    for path in hostile {
      XCTAssertNil(DODPLocalPath.components(of: path), path)
    }
  }

  func testPathsOntoTheImportsOwnFilesAreRefused() {
    for path in [".daisy/navigation.json", ".daisy-landing/x", "audio/.hidden.mp3", "./ncc.html"] {
      XCTAssertNil(DODPLocalPath.components(of: path), path)
    }
  }

  func testMalformedPathsAreRefused() {
    let tooDeep = Array(repeating: "a", count: DODPLocalPath.maximumDepth + 1).joined(separator: "/")
    let tooLong = String(repeating: "é", count: DODPLocalPath.maximumNameBytes)
    for path in ["", "a//b.mp3", "audio/", "a%ZZ.mp3", "a?b=1.mp3", "a.mp3#t=1", "a\u{7}.mp3", tooDeep, tooLong] {
      XCTAssertNil(DODPLocalPath.components(of: path), path)
    }
    XCTAssertNotNil(DODPLocalPath.components(of: Array(repeating: "a", count: DODPLocalPath.maximumDepth).joined(separator: "/")))
  }
}
