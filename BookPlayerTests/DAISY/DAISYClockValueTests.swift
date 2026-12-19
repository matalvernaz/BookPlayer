//
//  DAISYClockValueTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// Every way real DAISY books write a time, and the ways that must read as missing (fork)
final class DAISYClockValueTests: XCTestCase {
  private func assertSeconds(_ text: String?, _ expected: TimeInterval?, file: StaticString = #filePath, line: UInt = #line) {
    let actual = DAISYClockValue.seconds(from: text)
    guard let expected else {
      XCTAssertNil(actual, "\(text ?? "nil") should be missing", file: file, line: line)
      return
    }
    guard let actual else {
      XCTFail("\(text ?? "nil") should be \(expected), got nil", file: file, line: line)
      return
    }
    XCTAssertEqual(actual, expected, accuracy: 0.0005, "\(text ?? "nil")", file: file, line: line)
  }

  func testFullClockValues() {
    assertSeconds("0:00:05.939", 5.939)
    assertSeconds("00:05:27", 327)
    assertSeconds("1:02:03.5", 3723.5)
    assertSeconds("0:50:27.083", 3027.083)
    // Hours past 99 in very long books
    assertSeconds("123:00:00", 442_800)
  }

  func testPartialClockValues() {
    assertSeconds("02:03.5", 123.5)
    assertSeconds("5:30", 330)
  }

  func testTimecountsWithUnits() {
    assertSeconds("3.5s", 3.5)
    assertSeconds("12.345", 12.345)
    assertSeconds("200ms", 0.2)
    // daisy-player reads this as 356 seconds
    assertSeconds("356ms", 0.356)
    assertSeconds("2min", 120)
    assertSeconds("1.5h", 5400)
    assertSeconds("7", 7)
  }

  func testDAISY202NormalPlayTime() {
    assertSeconds("npt=12.345s", 12.345)
    assertSeconds("npt=0.000s", 0)
    assertSeconds("NPT=6.269S", 6.269)
    assertSeconds("npt=1:02.5", 62.5)
  }

  func testBrokenFormsFromRealBooksAndTheSpec() {
    // The 2.02 spec's own example
    assertSeconds("npt=8.345ss", 8.345)
    // No unit at all after npt=
    assertSeconds("npt=8.345", 8.345)
    // A comma for the decimal point
    assertSeconds("npt=3,5s", 3.5)
    assertSeconds("0:00:05,939", 5.939)
    // Spaces where there shouldn't be any
    assertSeconds(" npt = 4.5 s ", 4.5)
    // A unit after a clock value
    assertSeconds("0:00:05.939s", 5.939)
    // Leading or trailing point
    assertSeconds(".5s", 0.5)
    assertSeconds("5.s", 5)
  }

  func testFractionsAreKept() {
    // Kolibre's parsers drop the fraction; three clips at 0.4 s each would all start at 0
    assertSeconds("npt=0.4s", 0.4)
    assertSeconds("0:00:00.4", 0.4)
  }

  func testUnparseableValuesAreMissingNotZero() {
    assertSeconds(nil, nil)
    assertSeconds("", nil)
    assertSeconds("   ", nil)
    assertSeconds("npt=", nil)
    assertSeconds("abc", nil)
    assertSeconds("1.2.3s", nil)
    assertSeconds(".", nil)
    assertSeconds("-5s", nil)
    assertSeconds("5 parsecs", nil)
    assertSeconds("1:2:3:4", nil)
    assertSeconds(":30", nil)
    assertSeconds("1:x:30", nil)
    assertSeconds("1.5:30", nil)
    assertSeconds("smpte=00:00:10:00", nil)
    assertSeconds("smpte-30-drop=00:00:10:00", nil)
  }
}
