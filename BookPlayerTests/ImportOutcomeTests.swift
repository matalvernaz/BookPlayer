//
//  ImportOutcomeTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import XCTest

/// Learning how an import handed to the library ended (fork)
@MainActor
final class ImportOutcomeTests: XCTestCase {
  private var folder: URL!
  private var libraryService: LibraryService!
  private var queue: OperationQueue!

  override func setUp() async throws {
    try await super.setUp()
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("ImportOutcomeTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    libraryService = LibraryService()
    libraryService.setup(
      dataManager: DataManager(coreDataStack: CoreDataStack(testPath: "/dev/null")),
      audioMetadataService: AudioMetadataService()
    )
    queue = OperationQueue()
  }

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: folder)  // The import may have removed it already
    libraryService = nil
    queue = nil
    try await super.tearDown()
  }

  func testAnImportThatEndsWithNothingFailedBroughtItIn() async {
    let operation = ImportOperation(files: [], libraryService: libraryService)

    let outcome = await ImportOutcome.of(operation) { queue.addOperation(operation) }

    XCTAssertEqual(outcome, .broughtIn)
  }

  func testAnImportCancelledBeforeItStartsBroughtNothingIn() async {
    let operation = ImportOperation(files: [], libraryService: libraryService)

    let outcome = await ImportOutcome.of(operation) {
      operation.cancel()
      queue.addOperation(operation)
    }

    XCTAssertEqual(outcome, .notBroughtIn)
  }

  func testAnImportWithAFailureDidNotBringItIn() async throws {
    let zip = folder.appendingPathComponent("book.zip")
    try Data("not a zip".utf8).write(to: zip)
    let operation = ImportOperation(files: [zip], libraryService: libraryService)

    let outcome = await ImportOutcome.of(operation) { queue.addOperation(operation) }

    XCTAssertEqual(outcome, .notBroughtIn)
    XCTAssertEqual(operation.failureMessages.count, 1, "the library has words for it")
  }
}
