//
//  DAISYFileNamingTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayerKit

/// What a DAISY book's files are called in the library (fork): the title and author each file gets when
/// it lands, and when what its tags say is kept.
final class DAISYFileNamingTests: XCTestCase {
  func testAFileTitleFromItsTagsIsKept() {
    let headings = ["002 - z.mp3": "Chapter 1"]
    func title(_ current: String?) -> String? {
      LibraryService.daisyFileTitle(fileName: "001 - w.mp3", currentTitle: current, headingTitles: headings, bookTitle: "Tiny")
    }

    XCTAssertEqual(title("001 - w.mp3"), "Tiny")
    XCTAssertEqual(title("001 - w"), "Tiny")
    XCTAssertEqual(title(nil), "Tiny")
    XCTAssertNil(title("Opening announcement"))
    XCTAssertEqual(
      LibraryService.daisyFileTitle(fileName: "002 - z.mp3", currentTitle: "Track 2", headingTitles: headings, bookTitle: "Tiny"),
      "Chapter 1"
    )
    XCTAssertNil(LibraryService.daisyFileTitle(fileName: "001 - w.mp3", currentTitle: "001 - w.mp3", headingTitles: [:], bookTitle: nil))
  }

  func testAnArtistFromAFilesTagsIsKept() {
    let unknown = "voiceover_unknown_author".localized
    func author(_ current: String?, _ authors: [String] = ["Bruce Coville"]) -> String? {
      LibraryService.daisyFileAuthor(currentDetails: current, bookAuthors: authors)
    }

    XCTAssertEqual(author(unknown), "Bruce Coville")
    XCTAssertEqual(author(""), "Bruce Coville")
    XCTAssertEqual(author(nil), "Bruce Coville")
    XCTAssertNil(author("A narrator in the tags"))
    XCTAssertEqual(author(unknown, [" Bruce Coville ", "", "Katherine Coville"]), "Bruce Coville, Katherine Coville")
    XCTAssertNil(author(unknown, []))
    XCTAssertNil(author(unknown, ["  "]))
  }
}
