//
//  DAISYOnlineDownloadPlanTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// What a DAISY Online book's files may be before anything downloads (fork)
final class DAISYOnlineDownloadPlanTests: XCTestCase {
  private func list(_ data: Data) throws -> DODPResourceList {
    try DODPResourceList(response: DODPResponseReader.responseElement(of: data, status: 200, operation: .getContentResources))
  }

  private func plan(_ entries: [(localURI: String, mimeType: String, size: Int)]) throws -> DAISYOnlineDownloadPlan {
    try DAISYOnlineDownloadPlan(resources: list(DODPFixtures.resources(entries)))
  }

  private func assertRefused(
    _ expected: DAISYOnlineDownloadPlan.Refusal,
    _ entries: [(localURI: String, mimeType: String, size: Int)],
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertThrowsError(try plan(entries), file: file, line: line) {
      XCTAssertEqual($0 as? DAISYOnlineDownloadPlan.Refusal, expected, file: file, line: line)
    }
  }

  func testCELAsBookPlansEveryFileInItsPlace() throws {
    let plan = try DAISYOnlineDownloadPlan(resources: list(DODPFixtures.celaResources))

    XCTAssertEqual(plan.files.map { $0.pathComponents.count }, [1, 1, 1])
    XCTAssertEqual(plan.totalSize, 19_165 + 2_776_695 + 4_616)
    XCTAssertTrue(plan.files.allSatisfy { $0.source.scheme == "https" })
  }

  func testFoldersInsideTheBookAreKept() throws {
    let plan = try plan([("ncc.html", "text/html", 10), ("audio/01.mp3", "audio/mpeg", 20)])

    XCTAssertEqual(plan.files.map(\.pathComponents), [["ncc.html"], ["audio", "01.mp3"]])
    XCTAssertEqual(plan.files.map(\.size), [10, 20])
  }

  func testATextOnlyBookIsRefused() {
    assertRefused(.noAudio, [("ncc.html", "text/html", 10), ("book.xml", "application/x-dtbook+xml", 20)])
  }

  func testAProtectedBookIsRefused() {
    assertRefused(.protected, [("a.mp3", "audio/mpeg", 10), ("key.xml", "application/x-pdtb+xml", 20)])
  }

  func testAFileThatWouldLandOutsideTheBookIsRefused() {
    assertRefused(.unsafePath, [("a.mp3", "audio/mpeg", 10), ("../escape.mp3", "audio/mpeg", 20)])
  }

  func testTwoFilesInOnePlaceAreRefused() {
    assertRefused(.duplicatePath, [("A.mp3", "audio/mpeg", 10), ("a.mp3", "audio/mpeg", 20)])
  }

  /// One would replace the other on disk, leaving the book short a file
  func testAFileWhereAnotherFilesFolderGoesIsRefused() {
    assertRefused(.duplicatePath, [("audio", "audio/mpeg", 10), ("audio/01.mp3", "audio/mpeg", 20)])
    assertRefused(.duplicatePath, [("audio/01.mp3", "audio/mpeg", 20), ("audio", "audio/mpeg", 10)])
    assertRefused(.duplicatePath, [("Audio/01.mp3", "audio/mpeg", 20), ("audio", "audio/mpeg", 10)])
  }

  func testAFileOverPlainHttpIsRefused() throws {
    let data = Data(String(decoding: DODPFixtures.resources([("a.mp3", "audio/mpeg", 10)]), as: UTF8.self)
      .replacingOccurrences(of: "https://files.example.org", with: "http://reader:secret@files.example.org").utf8)

    XCTAssertThrowsError(try DAISYOnlineDownloadPlan(resources: list(data))) {
      XCTAssertEqual($0 as? DAISYOnlineDownloadPlan.Refusal, .insecureFile)
    }
  }
}
