//
//  ISO8601DateTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayerKit

/// Dates servers send as text (fork): Hummingbird's due dates, DAISY Online's return dates
final class ISO8601DateTests: XCTestCase {
  private let novemberFirst = Date(timeIntervalSince1970: 1_793_491_200)

  /// Python's `isoformat()` gives fractional seconds or none
  func testDatesParseWithOrWithoutFractions() {
    XCTAssertEqual(ISO8601Date.date(from: "2026-11-01T00:00:00+00:00"), novemberFirst)
    let fractional = ISO8601Date.date(from: "2026-11-01T00:00:00.250000+00:00")
    XCTAssertEqual(fractional?.timeIntervalSince1970 ?? 0, 1_793_491_200.25, accuracy: 0.001)
  }

  func testOtherZonesAreKept() {
    XCTAssertEqual(ISO8601Date.date(from: "2026-10-31T17:00:00-07:00"), novemberFirst)
    XCTAssertEqual(ISO8601Date.date(from: "2026-11-01T00:00:00Z"), novemberFirst)
  }

  /// XML Schema lets a dateTime leave its zone out
  func testADateWithoutAZoneIsUTC() {
    XCTAssertEqual(ISO8601Date.date(from: "2026-11-01T00:00:00"), novemberFirst)
    XCTAssertEqual(ISO8601Date.date(from: " 2026-11-01T00:00:00.5\n")?.timeIntervalSince1970 ?? 0, 1_793_491_200.5, accuracy: 0.001)
  }

  func testTextThatIsntADateIsNothing() {
    XCTAssertNil(ISO8601Date.date(from: "next tuesday"))
    XCTAssertNil(ISO8601Date.date(from: ""))
    XCTAssertNil(ISO8601Date.date(from: "2026-11-01"))
  }
}
