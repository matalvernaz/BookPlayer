//
//  DAISYParsingTestCase.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer
@testable import BookPlayerKit

/// What tests that parse whole DAISY books share (fork): books written to throwaway folders, removed
/// after each test
class DAISYParsingTestCase: XCTestCase {
  var folders: [URL] = []

  override func tearDown() {
    for folder in folders {
      try? FileManager.default.removeItem(at: folder)
    }
    folders = []
    super.tearDown()
  }

  func index(_ files: [String: Any]) throws -> DAISYFileIndex {
    let root = try DAISYFixtures.makeFolder(files)
    folders.append(root)
    return DAISYFileIndex(root: root)
  }

  func parseOnlyBook(_ files: [String: Any], audioDuration: (String) -> TimeInterval? = { _ in nil }) throws -> DAISYParsedBook {
    let fileIndex = try index(files)
    let books = DAISYPackageLocator.locateBooks(in: fileIndex)
    XCTAssertEqual(books.count, 1)
    let book = try XCTUnwrap(books.first)
    return try DAISYBookParser.parse(book, index: fileIndex, audioDuration: audioDuration)
  }

  func position(_ file: String, _ offset: TimeInterval) -> DAISYNavigation.Position {
    DAISYNavigation.Position(file: file, offset: offset)
  }
}
