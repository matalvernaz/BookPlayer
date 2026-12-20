//
//  DODPLogDescriptionTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// What the logs may say about a DAISY Online failure (fork): kinds and codes, never a library's words
/// or an address
final class DODPLogDescriptionTests: XCTestCase {
  private let sentinel = "sentinel-password"

  func testALibrarysOwnWordsNeverReachTheLog() {
    let fault = DODPError.fault(.logOn, DODPFault(kind: .invalidParameter, faultString: "No user reader:\(sentinel)"))

    let text = DODPLogDescription.of(fault)

    XCTAssertEqual(text, "fault(logOn, invalidParameter)")
  }

  func testAFailedAddressNeverReachesTheLog() {
    let address = "https://reader:\(sentinel)@files.example.org/01.mp3"
    let error = URLError(.timedOut, userInfo: [NSURLErrorFailingURLStringErrorKey: address])

    let text = DODPLogDescription.of(error)

    XCTAssertEqual(text, "URLError(\(URLError.Code.timedOut.rawValue))")
  }

  func testAnUnknownErrorIsNamedByItsTypeOnly() {
    let error = NSError(domain: "elsewhere", code: 1, userInfo: [NSLocalizedDescriptionKey: sentinel])

    XCTAssertFalse(DODPLogDescription.of(error).contains(sentinel))
  }

  func testTheAppsOwnFailuresKeepTheirCase() {
    XCTAssertEqual(DODPLogDescription.of(DAISYOnlineDownloadPlan.Refusal.noAudio), "noAudio")
    XCTAssertEqual(DODPLogDescription.of(DAISYOnlineFetchError.httpStatus(404)), "httpStatus(404)")
    XCTAssertEqual(DODPLogDescription.of(DODPError.transport(.getContentResources, .notConnectedToInternet)), "transport(getContentResources, -1009)")
  }
}
