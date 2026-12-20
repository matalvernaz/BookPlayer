//
//  DAISYImportOperationTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation
import XCTest
import ZipArchive

@testable import BookPlayer
@testable import BookPlayerKit

/// Importing DAISY zips and folders (fork)
final class DAISYImportOperationTests: XCTestCase {
  private let suiteName = "DAISYImportOperationTests"
  private var userDefaults: UserDefaults!
  private var store: MediaServerSourceStore!
  private var libraryService: LibraryService!
  private var scratch: [URL] = []

  override func setUp() {
    super.setUp()
    DataTestUtils.clearFolderContents(url: DataManager.getDocumentsFolderURL())
    DataTestUtils.clearFolderContents(url: DataManager.getProcessedFolderURL())
    userDefaults = UserDefaults(suiteName: suiteName)!
    userDefaults.removePersistentDomain(forName: suiteName)
    store = MediaServerSourceStore(userDefaults: userDefaults)
    let dataManager = DataManager(coreDataStack: CoreDataStack(testPath: "/dev/null"))
    libraryService = LibraryService()
    libraryService.setup(dataManager: dataManager, audioMetadataService: AudioMetadataService())
  }

  override func tearDown() {
    for url in scratch {
      try? FileManager.default.removeItem(at: url)
    }
    DataTestUtils.clearFolderContents(url: DataManager.getDocumentsFolderURL())
    DataTestUtils.clearFolderContents(url: DataManager.getProcessedFolderURL())
    userDefaults.removePersistentDomain(forName: suiteName)
    super.tearDown()
  }

  private func runImport(_ files: [URL], landingSource: MediaServerSourceInfo? = nil) -> ImportOperation {
    let operation = ImportOperation(
      files: files,
      libraryService: libraryService,
      mediaServerSourceStore: store,
      landingSource: landingSource
    )
    let done = XCTestExpectation(description: "import finished")
    operation.completionBlock = { done.fulfill() }
    operation.start()
    wait(for: [done], timeout: 15)
    return operation
  }

  private func zip(_ files: [String: Any], named name: String) throws -> URL {
    let staging = try DAISYFixtures.makeFolder(files)
    scratch.append(staging)
    let zip = DataManager.getDocumentsFolderURL().appendingPathComponent(name)
    XCTAssertTrue(SSZipArchive.createZipFile(atPath: zip.path, withContentsOfDirectory: staging.path))
    return zip
  }

  private func info(_ itemId: String) -> MediaServerSourceInfo {
    MediaServerSourceInfo(kind: .audiobookshelf, connectionId: "conn-1", itemId: itemId, shouldBindFolder: nil)
  }

  func testADAISYZipLandsAsOneBookAndGoes() throws {
    let zip = try zip(DAISYFixtures.mountainsFiles(), named: "Mountains.zip")
    store.registerLandingSource(info("li_m"), at: "Mountains.zip")

    let operation = runImport([zip])

    let book = DataManager.getProcessedFolderURL().appendingPathComponent("Climbing the Highest Mountain")
    XCTAssertEqual(operation.processedFiles.map(\.lastPathComponent), [book.lastPathComponent])
    XCTAssertEqual(operation.failureMessages, [])
    XCTAssertTrue(DAISYNavigation.exists(inBookFolder: book))
    XCTAssertFalse(FileManager.default.fileExists(atPath: zip.path))
    // Recorded for the sweep, should the app die before the library has it
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: book)?.source, .init(location: .documents, relativePath: "Mountains.zip"))
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: book)?.releasesSource, true)
    XCTAssertNotNil(DAISYLandingJournal.load(fromBookFolder: book)?.sourceFingerprint)
    XCTAssertEqual(store.source(for: "Climbing the Highest Mountain"), info("li_m"))
  }

  func testARefusedDAISYZipIsKeptAndSaid() throws {
    let zip = try zip(DAISYFixtures.tinyBook(
      ncc: "<h1><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3"],
      head: "<meta name=\"ncc:multimediaType\" content=\"textNcc\"/>"
    ), named: "Text.zip")
    store.registerLandingSource(info("li_t"), at: "Text.zip")

    let operation = runImport([zip])

    // Nothing of it comes in, not even its audio as a loose file
    XCTAssertEqual(operation.processedFiles, [])
    XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path))
    XCTAssertEqual(operation.failureMessages, [
      String(format: "daisy_import_text_only".localized, "Text"),
      String(format: "import_failure_file_kept".localized, "Text.zip"),
    ])
    XCTAssertEqual(store.takeLandedSource(at: "Text.zip"), info("li_t"))
  }

  /// One book of two is refused, so the zip is kept for another try; the one that landed isn't brought in
  /// again by that try
  func testARetryOfAZipWithARefusedBookDoesntBringTheOtherTwice() throws {
    var files = DAISYFixtures.mountainsFiles(directory: "Good")
    let textOnly = DAISYFixtures.tinyBook(
      ncc: "<h1><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3"],
      head: "<meta name=\"ncc:multimediaType\" content=\"textNcc\"/>"
    )
    for (path, content) in textOnly {
      files["Text/" + path] = content
    }
    let zip = try zip(files, named: "Two.zip")

    let first = runImport([zip])
    XCTAssertEqual(first.processedFiles.map(\.lastPathComponent), ["Climbing the Highest Mountain"])
    XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path))
    let book = try XCTUnwrap(first.processedFiles.first)
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: book)?.releasesSource, false)

    let retry = runImport([zip])

    XCTAssertEqual(retry.processedFiles, [])
    XCTAssertEqual(retry.failureMessages.first, String(format: "daisy_import_text_only".localized, "Text"))
    XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path))
    let entries = try FileManager.default.contentsOfDirectory(atPath: DataManager.getProcessedFolderURL().path).filter { !$0.hasPrefix(".") }
    XCTAssertEqual(entries, ["Climbing the Highest Mountain"])
  }

  /// Every zip: one that doesn't open used to be deleted before the check
  func testAZipThatWontOpenIsKeptAndSaid() {
    let zip = DataTestUtils.generateTestFile(name: "Broken.zip", contents: Data("not a zip".utf8), destinationFolder: DataManager.getDocumentsFolderURL())

    let operation = runImport([zip])

    XCTAssertEqual(operation.processedFiles, [])
    XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path))
    XCTAssertEqual(operation.failureMessages.first, String(format: "import_failure_unreadable_zip".localized, "Broken.zip"))
  }

  func testADAISYFolderLandsAndGoes() throws {
    let staging = try DAISYFixtures.makeFolder(DAISYFixtures.readyFiles())
    scratch.append(staging)
    let folder = DataManager.getDocumentsFolderURL().appendingPathComponent("Are_you_ready_z3986")
    try FileManager.default.moveItem(at: staging.appendingPathComponent("Are_you_ready_z3986"), to: folder)

    let operation = runImport([folder])

    XCTAssertEqual(operation.processedFiles.map(\.lastPathComponent), ["ARE YOU READY?"])
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
  }

  func testWhatsBesideABookInAZipImportsAsBefore() throws {
    var files = DAISYFixtures.mountainsFiles()
    files["bonus.mp3"] = DAISYFixtures.emptyAudio
    let zip = try zip(files, named: "Mixed.zip")

    let operation = runImport([zip])

    XCTAssertEqual(Set(operation.processedFiles.map(\.lastPathComponent)), ["Climbing the Highest Mountain", "bonus.mp3"])
    XCTAssertFalse(FileManager.default.fileExists(atPath: zip.path))
  }

  // MARK: - DAISY Online loans

  private let loan = DAISYOnlineLoanMark(accountID: "account", contentID: "120086")

  /// `files` as a folder in Documents called `name`
  private func documentsFolder(_ files: [String: Any], named name: String) throws -> URL {
    let staging = try DAISYFixtures.makeFolder(files)
    let folder = DataManager.getDocumentsFolderURL().appendingPathComponent(name)
    try FileManager.default.moveItem(at: staging, to: folder)
    return folder
  }

  /// What a returned book's copies and a delete's return are found by
  func testADAISYOnlineDownloadIsMarkedAndRecordedAsItsLoan() throws {
    let folder = try documentsFolder(DAISYFixtures.readyFiles(), named: "Download")

    let operation = runImport([folder], landingSource: loan.source)

    let book = try XCTUnwrap(operation.processedFiles.first)
    XCTAssertEqual(DAISYOnlineLoanMark.load(fromBookFolder: book), loan)
    XCTAssertEqual(store.allResolved[book.lastPathComponent], loan.source)
  }

  /// Deleting it must still return the loan
  func testALoansBookThatLandedIsRecordedWhenAnotherOfItsBooksFails() throws {
    let files = DAISYFixtures.mountainsFiles(directory: "good").merging(DAISYFixtures.lockedBookFiles(directory: "locked")) { $1 }
    let folder = try documentsFolder(files, named: "Download")

    let operation = runImport([folder], landingSource: loan.source)

    XCTAssertEqual(operation.processedFiles.map(\.lastPathComponent), ["Climbing the Highest Mountain"])
    XCTAssertFalse(operation.failureMessages.isEmpty)
    XCTAssertEqual(store.allResolved["Climbing the Highest Mountain"], loan.source)
  }

  /// Nothing would tie a loose file to the loan: Return couldn't find it
  func testALoansFilesBesideItsBookStayOut() throws {
    var files = DAISYFixtures.mountainsFiles()
    files["bonus.mp3"] = DAISYFixtures.emptyAudio
    let folder = try documentsFolder(files, named: "Download")

    let operation = runImport([folder], landingSource: loan.source)

    XCTAssertEqual(operation.processedFiles.map(\.lastPathComponent), ["Climbing the Highest Mountain"])
  }

  func testABookFromNoLoanHasNoMark() throws {
    let zip = try zip(DAISYFixtures.mountainsFiles(), named: "Mountains.zip")

    let operation = runImport([zip])

    let book = try XCTUnwrap(operation.processedFiles.first)
    XCTAssertNil(DAISYOnlineLoanMark.load(fromBookFolder: book))
  }
}
