//
//  DAISYLibraryTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation
import XCTest
import ZipArchive

@testable import BookPlayer
@testable import BookPlayerKit

/// A DAISY book in the library (fork): landed bound, titled and in reading order; finished by the sweep
/// when the app died mid-landing; never sorted; rebound in reading order.
@MainActor
final class DAISYLibraryTests: XCTestCase {
  private var sut: LibraryService!
  private var scratch: [URL] = []

  override func setUp() {
    super.setUp()
    DataTestUtils.clearFolderContents(url: DataManager.getDocumentsFolderURL())
    DataTestUtils.clearFolderContents(url: DataManager.getProcessedFolderURL())
    let dataManager = DataManager(coreDataStack: CoreDataStack(testPath: "/dev/null"))
    sut = LibraryService()
    sut.setup(dataManager: dataManager, audioMetadataService: AudioMetadataService())
    _ = sut.getLibrary()
  }

  override func tearDown() {
    for url in scratch {
      try? FileManager.default.removeItem(at: url)
    }
    scratch = []
    DataTestUtils.clearFolderContents(url: DataManager.getDocumentsFolderURL())
    DataTestUtils.clearFolderContents(url: DataManager.getProcessedFolderURL())
    sut = nil
    super.tearDown()
  }

  /// Three files: the first starts with chapter 1, the second starts in the middle of its part 2, the
  /// third with chapter 2. Named so that their names' order (x, y, z) is the reverse of reading order.
  private static let book = DAISYFixtures.tinyBook(
    ncc: """
      <h1 id="h1"><a href="s.smil#p1">Chapter 1</a></h1>
      <h2 id="h2"><a href="s.smil#p2">Part 2</a></h2>
      <h1 id="h3"><a href="s.smil#p4">Chapter 2</a></h1>
      """,
    smil: ["s.smil":
      DAISYFixtures.par("p1", "z.mp3", "0", "30")
      + DAISYFixtures.par("p2", "z.mp3", "30", "60")
      + DAISYFixtures.par("p3", "y.mp3", "0", "40")
      + DAISYFixtures.par("p4", "x.mp3", "0", "20"),
    ],
    audio: ["z.mp3", "y.mp3", "x.mp3"]
  )

  /// Lays the book out in the library folder as an import would, up to the move: no rows yet
  private func landedBook(_ files: [String: Any] = DAISYLibraryTests.book) throws -> URL {
    let root = try DAISYFixtures.makeFolder(files)
    scratch.append(root)
    let outcome = try XCTUnwrap(DAISYPackageImporter().importBooks(
      from: root,
      into: DataManager.getProcessedFolderURL(),
      fallbackName: "Tiny"
    ))
    XCTAssertEqual(outcome.failures, [])
    return try XCTUnwrap(outcome.landed.first)
  }

  private func children(of folderPath: String) -> [SimpleLibraryItem] {
    sut.fetchContents(at: folderPath, limit: nil, offset: nil) ?? []
  }

  private func assertLandedLikeAnImport(_ folder: URL, file: StaticString = #filePath, line: UInt = #line) {
    let item = sut.getSimpleItem(with: "Tiny")
    XCTAssertEqual(item?.type, .bound, file: file, line: line)
    let books = children(of: "Tiny")
    XCTAssertEqual(books.map(\.relativePath), ["Tiny/001 - z.mp3", "Tiny/002 - y.mp3", "Tiny/003 - x.mp3"], file: file, line: line)
    XCTAssertEqual(books.map(\.title), ["Chapter 1", "Part 2, continued", "Chapter 2"], file: file, line: line)
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: folder)?.isComplete, true, file: file, line: line)
  }

  // MARK: - Landing

  func testAnImportedBookLandsBoundTitledAndInReadingOrder() async throws {
    let folder = try landedBook()

    let inserted = await sut.insertItems(from: [folder])

    XCTAssertEqual(inserted.map(\.type), [.bound])
    assertLandedLikeAnImport(folder)
  }

  func testAFileBeforeTheFirstHeadingIsTitledByTheBookNotItsFileName() async throws {
    let book = DAISYFixtures.tinyBook(
      ncc: """
        <h1 id="h1"><a href="s.smil#p1">Chapter 1</a></h1>
        """,
      smil: ["s.smil":
        DAISYFixtures.par("p0", "w.mp3", "0", "10")
        + DAISYFixtures.par("p1", "z.mp3", "0", "30"),
      ],
      audio: ["w.mp3", "z.mp3"]
    )
    let folder = try landedBook(book)

    await sut.insertItems(from: [folder])

    XCTAssertEqual(children(of: "Tiny").map(\.title), ["Tiny", "Chapter 1"])
  }

  func testFilesWhoseTagsNameNobodyAreCreditedToTheBooksAuthors() async throws {
    let book = DAISYFixtures.tinyBook(
      ncc: """
        <h1 id="h1"><a href="s.smil#p1">Chapter 1</a></h1>
        """,
      smil: ["s.smil": DAISYFixtures.par("p1", "z.mp3", "0", "30") + DAISYFixtures.par("p2", "y.mp3", "0", "40")],
      audio: ["z.mp3", "y.mp3"],
      head: "<meta name=\"dc:creator\" content=\"Bruce Coville\"/>"
    )
    let folder = try landedBook(book)

    await sut.insertItems(from: [folder])

    XCTAssertEqual(children(of: "Tiny").map(\.details), ["Bruce Coville", "Bruce Coville"])
  }

  func testFilesTakeTheBooksOrderNotTheirNamesAndUnlistedOnesFollow() async throws {
    // Laid out by hand: the import names files so that they sort in reading order, which would hide this
    let folder = DataManager.getProcessedFolderURL().appendingPathComponent("Tiny", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for name in ["0.mp3", "a.mp3", "b.mp3"] {
      try DAISYFixtures.emptyAudio.write(to: folder.appendingPathComponent(name))
    }
    let navigation = DAISYNavigation(
      daisyVersion: .daisy3,
      audioFiles: [
        .init(originalPath: "b.mp3", storedName: "b.mp3"),
        .init(originalPath: "a.mp3", storedName: "a.mp3"),
      ]
    )
    try navigation.write(toBookFolder: folder)
    try DAISYLandingJournal().write(toBookFolder: folder)

    await sut.insertItems(from: [folder])

    XCTAssertEqual(sut.getSimpleItem(with: "Tiny")?.type, .bound)
    XCTAssertEqual(children(of: "Tiny").map(\.relativePath), ["Tiny/b.mp3", "Tiny/a.mp3", "Tiny/0.mp3"])
  }

  func testAPlainFolderStillLandsAsAFolder() async throws {
    let folder = try DAISYFixtures.makeFolder(["Plain/01.mp3": DAISYFixtures.emptyAudio])
    scratch.append(folder)
    let destination = DataManager.getProcessedFolderURL().appendingPathComponent("Plain")
    try FileManager.default.moveItem(at: folder.appendingPathComponent("Plain"), to: destination)

    let inserted = await sut.insertItems(from: [destination])

    XCTAssertEqual(inserted.map(\.type), [.folder])
  }

  /// The Files picker and Storage's repair register what's in the library folder without rows: a
  /// half-landed book they find comes out as an import would have made it
  func testRegisteringALandedBookLandsIt() async throws {
    let folder = try landedBook()

    await sut.registerExistingProcessedItems(at: [folder])

    assertLandedLikeAnImport(folder)
  }

  // MARK: - The sweep

  /// The sweep at the next launch
  private func sweep(currentSession: UUID = UUID()) async -> SyncServiceProtocolMock {
    let sync = SyncServiceProtocolMock()
    await DAISYLandingCompleter(libraryService: sut, syncService: sync).sweep(currentSession: currentSession)
    return sync
  }

  private func tinyZip() throws -> URL {
    let staging = try DAISYFixtures.makeFolder(Self.book)
    scratch.append(staging)
    let zip = DataManager.getDocumentsFolderURL().appendingPathComponent("Tiny.zip")
    XCTAssertTrue(SSZipArchive.createZipFile(atPath: zip.path, withContentsOfDirectory: staging.path))
    return zip
  }

  /// The real import, to its end, without the library's insert that follows it
  private func runImport(_ files: [URL]) async -> ImportOperation {
    let operation = ImportOperation(files: files, libraryService: sut)
    let done = XCTestExpectation(description: "import finished")
    operation.completionBlock = { done.fulfill() }
    operation.start()
    await fulfillment(of: [done], timeout: 15)
    return operation
  }

  private var processedEntries: [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: DataManager.getProcessedFolderURL().path)) ?? [])
      .filter { !$0.hasPrefix(".") }
      .sorted()
  }

  /// The app died after the book moved in, before the import was done with the zip: the import lands the
  /// book exactly as here, with the zip recorded and not released
  private func landedFromZip(_ zip: URL) throws -> URL {
    let unpacked = try DAISYFixtures.makeFolder([:])
    scratch.append(unpacked)
    XCTAssertTrue(SSZipArchive.unzipFile(atPath: zip.path, toDestination: unpacked.path))
    let outcome = try XCTUnwrap(DAISYPackageImporter().importBooks(
      from: unpacked,
      into: DataManager.getProcessedFolderURL(),
      fallbackName: "Tiny",
      source: .init(location: .documents, relativePath: zip.lastPathComponent),
      sourceFingerprint: DAISYLandingJournal.SourceFingerprint(of: zip)
    ))
    return try XCTUnwrap(outcome.landed.first)
  }

  func testAfterADeathBeforeTheZipWasReleasedTheBookIsInOnceAndTheZipIsKept() async throws {
    let zip = try tinyZip()
    let folder = try landedFromZip(zip)

    let sync = await sweep()

    assertLandedLikeAnImport(folder)
    XCTAssertEqual(sync.scheduleUploadItemsReceivedItems?.map(\.relativePath), ["Tiny"])
    // Another book in it, or other files, may not have come in
    XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path))

    // Imported again: the book isn't landed twice, and the zip goes
    let operation = await runImport([zip])

    XCTAssertEqual(operation.processedFiles, [])
    XCTAssertEqual(operation.failureMessages, [])
    XCTAssertFalse(FileManager.default.fileExists(atPath: zip.path))
    XCTAssertEqual(processedEntries, ["Tiny"])
    XCTAssertEqual(children(of: "Tiny").count, 3)
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: folder)?.releasesSource, true)
  }

  /// The import wrote that it was done with the zip and died before removing it (`releaseSource` writes
  /// the journals first): the sweep removes it
  func testAfterADeathWhileTheZipWasBeingReleasedTheSweepRemovesIt() async throws {
    let zip = try tinyZip()
    let folder = try landedFromZip(zip)
    var journal = try XCTUnwrap(DAISYLandingJournal.load(fromBookFolder: folder))
    journal.releasesSource = true
    try journal.write(toBookFolder: folder)

    _ = await sweep()

    assertLandedLikeAnImport(folder)
    XCTAssertFalse(FileManager.default.fileExists(atPath: zip.path))
  }

  /// As above, and before the next launch another file was put at the zip's path under its name: the
  /// sweep finishes the book and leaves that file alone
  func testTheSweepLeavesAnotherFileUnderTheZipsName() async throws {
    let zip = try tinyZip()
    let folder = try landedFromZip(zip)
    var journal = try XCTUnwrap(DAISYLandingJournal.load(fromBookFolder: folder))
    journal.releasesSource = true
    try journal.write(toBookFolder: folder)
    try FileManager.default.removeItem(at: zip)
    try Data("another download".utf8).write(to: zip)

    _ = await sweep()

    assertLandedLikeAnImport(folder)
    XCTAssertEqual(try Data(contentsOf: zip), Data("another download".utf8))
  }

  func testAfterADeathBetweenTheImportAndTheLibraryTheSweepFinishesIt() async throws {
    let zip = try tinyZip()
    let operation = await runImport([zip])
    let folder = try XCTUnwrap(operation.processedFiles.first)
    XCTAssertFalse(FileManager.default.fileExists(atPath: zip.path))

    let sync = await sweep()

    assertLandedLikeAnImport(folder)
    XCTAssertEqual(sync.scheduleUploadItemsReceivedItems?.map(\.relativePath), ["Tiny"])
    XCTAssertEqual(processedEntries, ["Tiny"])
  }

  /// An import of this launch inserts its own books: the sweep running beside it leaves them alone
  func testTheSweepLeavesThisLaunchsLandingsToTheirImport() async throws {
    let operation = await runImport([try tinyZip()])
    let folder = try XCTUnwrap(operation.processedFiles.first)

    let sync = await sweep(currentSession: DAISYLandingJournal.currentSession)

    XCTAssertNil(sut.getSimpleItem(with: "Tiny"))
    XCTAssertFalse(sync.scheduleUploadItemsCalled)

    await sut.insertItems(from: operation.processedFiles)
    assertLandedLikeAnImport(folder)
    XCTAssertEqual(sut.fetchContents(at: nil, limit: nil, offset: nil)?.map(\.relativePath), ["Tiny"])
  }

  /// The repair registered the half-landed book as a plain folder (its navigation was out of sight at
  /// the time, as for a build without DAISY), and one of its files' rows is missing
  func testTheSweepFinishesABookRegisteredAsAPlainFolderWithARowMissing() async throws {
    let folder = try landedBook()
    let navigation = DAISYNavigation.directory(inBookFolder: folder)
    let aside = folder.deletingLastPathComponent().appendingPathComponent("aside-\(UUID().uuidString)")
    scratch.append(aside)
    try FileManager.default.moveItem(at: navigation, to: aside)
    await sut.insertItems(from: [folder])
    try FileManager.default.moveItem(at: aside, to: navigation)
    XCTAssertEqual(sut.getSimpleItem(with: "Tiny")?.type, .folder)
    let missing = try XCTUnwrap(sut.getItemReference(with: "Tiny/002 - y.mp3"))
    sut.dataManager.getContext().delete(missing)
    sut.dataManager.saveContext()
    XCTAssertEqual(children(of: "Tiny").count, 2)

    _ = await sweep()

    assertLandedLikeAnImport(folder)
  }

  func testTheSweepLeavesFinishedBooksAlone() async throws {
    let folder = try landedBook()
    await sut.insertItems(from: [folder])
    try sut.updateFolder(at: "Tiny", type: .folder)

    let sync = await sweep()

    // Unbound by hand afterwards, and left that way
    XCTAssertEqual(sut.getSimpleItem(with: "Tiny")?.type, .folder)
    XCTAssertFalse(sync.scheduleUploadItemsCalled)
  }

  // MARK: - Order

  func testADAISYBookIsNeverSortedOrRearranged() async throws {
    let folder = try landedBook()
    await sut.insertItems(from: [folder])
    let order = children(of: "Tiny").map(\.relativePath)

    sut.sortContents(at: "Tiny", by: .fileName)
    sut.reverseContents(at: "Tiny")
    sut.reorderItems(inside: "Tiny", fromOffsets: IndexSet(integer: 0), toOffset: 3)

    XCTAssertEqual(children(of: "Tiny").map(\.relativePath), order)
  }

  func testRebindingAfterAReorderPlaysInReadingOrderAgain() async throws {
    let folder = try landedBook()
    await sut.insertItems(from: [folder])
    try sut.updateFolder(at: "Tiny", type: .folder)
    sut.reverseContents(at: "Tiny")
    XCTAssertEqual(children(of: "Tiny").map(\.relativePath).first, "Tiny/003 - x.mp3")

    try sut.updateFolder(at: "Tiny", type: .bound)

    XCTAssertEqual(children(of: "Tiny").map(\.relativePath), ["Tiny/001 - z.mp3", "Tiny/002 - y.mp3", "Tiny/003 - x.mp3"])
  }

  func testAPlainBoundBookStillSorts() async throws {
    let root = try DAISYFixtures.makeFolder(["Plain/b.mp3": DAISYFixtures.emptyAudio, "Plain/a.mp3": DAISYFixtures.emptyAudio])
    scratch.append(root)
    let destination = DataManager.getProcessedFolderURL().appendingPathComponent("Plain")
    try FileManager.default.moveItem(at: root.appendingPathComponent("Plain"), to: destination)
    await sut.insertItems(from: [destination])
    try sut.updateFolder(at: "Plain", type: .bound)
    sut.reverseContents(at: "Plain")

    XCTAssertEqual(children(of: "Plain").map(\.relativePath), ["Plain/b.mp3", "Plain/a.mp3"])
  }
}
