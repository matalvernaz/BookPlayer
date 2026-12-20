//
//  DAISYOnlineErrorMessageTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// What a reader is told when a DAISY Online library call fails (fork), and how a file's redirect is
/// followed
final class DAISYOnlineErrorMessageTests: XCTestCase {
  func testEachFailureIsSaidInWords() {
    let text = DAISYOnlineErrorMessage.text(for:)

    XCTAssertEqual(text(DODPError.signInRefused), "integration_error_unauthorized".localized)
    XCTAssertEqual(text(DODPError.insecureAddress), "daisy_online_error_insecure_address".localized)
    XCTAssertEqual(text(DODPError.readingSystemRefused), "daisy_online_error_app_refused".localized)
    XCTAssertEqual(text(DODPError.transport(.logOn, .timedOut)), URLError(.timedOut).localizedDescription)
    XCTAssertEqual(text(DODPError.refused(.issueContent)), "daisy_online_error_borrow_refused".localized)
    XCTAssertEqual(text(DODPError.httpStatus(.getContentList, 502)), "daisy_online_error_library".localized)
    XCTAssertEqual(text(DODPError.malformedResponse(.getContentList, reason: "x")), "daisy_online_error_library".localized)
  }

  func testALibrarysFaultIsShownInItsOwnWords() {
    let text = DAISYOnlineErrorMessage.text(for:)

    XCTAssertEqual(text(DODPError.fault(.issueContent, DODPFault(kind: .invalidParameter, faultString: " Try later. "))), "Try later.")
    XCTAssertEqual(text(DODPError.fault(.issueContent, DODPFault(kind: .invalidParameter, faultString: " "))), "daisy_online_error_library".localized)
    XCTAssertEqual(text(DODPError.fault(.issueContent, DODPFault(kind: nil))), "daisy_online_error_library".localized)
  }
}
