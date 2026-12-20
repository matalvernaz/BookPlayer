//
//  DAISYOnlineLibraryTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// Libraries given by address (fork): only https, and a known library's address finds it by name
final class DAISYOnlineLibraryTests: XCTestCase {
  func testAKnownLibrarysAddressFindsItByName() {
    XCTAssertEqual(DAISYOnlineLibrary.at(address: " https://DODP.celalibrary.ca "), .cela)
    XCTAssertEqual(DAISYOnlineLibrary.cela.name, "CELA")
  }

  func testAnotherLibraryIsNamedAfterItsHost() {
    let library = DAISYOnlineLibrary.at(address: "https://dodp.example.org/service")

    XCTAssertEqual(library?.name, "dodp.example.org")
    XCTAssertEqual(library?.serviceURL, URL(string: "https://dodp.example.org/service"))
  }

  func testAnAddressThatIsntHttpsIsRefused() {
    XCTAssertNil(DAISYOnlineLibrary.at(address: "http://dodp.example.org/service"))
    XCTAssertNil(DAISYOnlineLibrary.at(address: "dodp.example.org"))
    XCTAssertNil(DAISYOnlineLibrary.at(address: "https://"))
    XCTAssertNil(DAISYOnlineLibrary.at(address: ""))
  }
}
