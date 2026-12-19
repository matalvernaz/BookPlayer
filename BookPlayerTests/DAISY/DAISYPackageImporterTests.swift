//
//  DAISYPackageImporterTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer
@testable import BookPlayerKit

/// Laying DAISY books out as bound book folders, before the library sees them (fork)
final class DAISYPackageImporterTests: XCTestCase {
  private var folders: [URL] = []
  private let fileManager = FileManager.default
  private let importer = DAISYPackageImporter(volumeLabel: { "volume \($0) of \($1)" })

  override func tearDown() {
    for folder in folders {
      try? fileManager.removeItem(at: folder)
    }
    folders = []
    super.tearDown()
  }

  private func folder(_ files: [String: Any]) throws -> URL {
    let root = try DAISYFixtures.makeFolder(files)
    // An empty one too
    try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    folders.append(root)
    return root
  }

  /// Every file under a folder, relative to it, hidden ones included
  private func tree(_ root: URL) -> [String] {
    let enumerator = fileManager.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey])
    var paths: [String] = []
    while let url = enumerator?.nextObject() as? URL {
      let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
      if !isDirectory {
        paths.append(String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1)))
      }
    }
    return paths.sorted()
  }

  private func visibleEntries(_ folder: URL) -> [String] {
    ((try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
  }

  // MARK: - One book

  func testABookLandsAsOneFolderWithItsAudioInReadingOrder() throws {
    let root = try folder(DAISYFixtures.mountainsFiles())
    let library = try folder([:])

    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "Mountains_skip"))
    XCTAssertEqual(outcome.failures, [])
    XCTAssertEqual(outcome.leftovers, [])
    XCTAssertEqual(outcome.landed.map(\.lastPathComponent), ["Climbing the Highest Mountain"])

    let book = try XCTUnwrap(outcome.landed.first)
    // Numbered in reading order (c, a, e, b, d), not in the order of their names
    XCTAssertEqual(visibleEntries(book), [
      "001 - bagw0014.mp3",
      "002 - bagw001A.mp3",
      "003 - bagw001B.mp3",
      "004 - bagw0002.mp3",
      "005 - bagw0010.mp3",
    ])
    // Everything else under .daisy/book, as it was laid out in the package
    XCTAssertEqual(tree(book).filter { $0.hasPrefix(".daisy/book/") }, [
      ".daisy/book/a.smil", ".daisy/book/b.smil", ".daisy/book/c.smil", ".daisy/book/d.smil",
      ".daisy/book/default.css", ".daisy/book/e.smil", ".daisy/book/master.smil", ".daisy/book/ncc.html",
    ])
    // Nothing of the book is left behind, staging included: not even an empty hidden folder
    XCTAssertEqual(tree(root), [])
    XCTAssertEqual(try fileManager.contentsOfDirectory(atPath: root.path), [])
    XCTAssertEqual(visibleEntries(library), ["Climbing the Highest Mountain"])
  }

  func testTheSavedNavigationUsesTheStoredNames() throws {
    let root = try folder(DAISYFixtures.mountainsFiles())
    let library = try folder([:])
    let book = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "x")?.landed.first)

    let navigation = try XCTUnwrap(DAISYNavigation.load(fromBookFolder: book))
    XCTAssertEqual(navigation.readingOrder, visibleEntries(book))
    XCTAssertEqual(navigation.audioFiles.first, .init(originalPath: "bagw0014.mp3", storedName: "001 - bagw0014.mp3"))
    XCTAssertEqual(navigation.headings.map(\.position.file), navigation.readingOrder)
    XCTAssertEqual(navigation.pages.map(\.position), [
      .init(file: "001 - bagw0014.mp3", offset: 9),
      .init(file: "003 - bagw001B.mp3", offset: 6.269),
    ])

    // Landed, not yet in the library: its import inserts it, or the next launch's sweep finishes it
    XCTAssertEqual(
      DAISYLandingJournal.load(fromBookFolder: book),
      DAISYLandingJournal(source: nil, bookDirectory: "Mountains_skip", releasesSource: false, session: DAISYLandingJournal.currentSession, isComplete: false)
    )
    XCTAssertFalse(DAISYLandingJournal.needsFinishing(bookFolder: book))
    XCTAssertTrue(DAISYLandingJournal.needsFinishing(bookFolder: book, currentSession: UUID()))
  }

  func testABookAtTheTopOfTheZipTakesItsTitle() throws {
    let root = try folder(DAISYFixtures.readyFiles(directory: ""))
    let library = try folder([:])
    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "Are_you_ready_z3986"))
    XCTAssertEqual(outcome.landed.map(\.lastPathComponent), ["ARE YOU READY?"])
    XCTAssertEqual(outcome.leftovers, [])
    XCTAssertEqual(tree(root), [])
  }

  func testNotDAISYIsLeftForTheOrdinaryImport() throws {
    let root = try folder(["Book/01.mp3": DAISYFixtures.emptyAudio, "Book/02.mp3": DAISYFixtures.emptyAudio])
    let library = try folder([:])
    XCTAssertNil(importer.importBooks(from: root, into: library, fallbackName: "Book"))
    XCTAssertFalse(importer.containsBook(in: root))
    XCTAssertEqual(tree(root), ["Book/01.mp3", "Book/02.mp3"])
    XCTAssertEqual(tree(library), [])
  }

  // MARK: - Around the books

  func testFilesBesideABookImportAsBefore() throws {
    var files = DAISYFixtures.mountainsFiles(directory: "Mountains")
    files["extra.mp3"] = DAISYFixtures.emptyAudio
    files["Notes/read me.txt"] = "hello"
    files["__MACOSX/Mountains/._ncc.html"] = "resource fork"
    files["Mountains/.DS_Store"] = "finder"
    let root = try folder(files)
    let library = try folder([:])

    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "x"))
    XCTAssertEqual(outcome.landed.count, 1)
    XCTAssertEqual(outcome.leftovers.map(\.lastPathComponent), ["extra.mp3", "Notes"])
    // The book's emptied folder, with only Finder's file left in it, is gone, and so are the Mac leftovers
    XCTAssertEqual(tree(root), ["Notes/read me.txt", "extra.mp3"])
  }

  func testEachBookLandsAndSameTitlesDontClash() throws {
    let tiny = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3"]
    )
    var files: [String: Any] = [:]
    for (path, content) in tiny {
      files["first/" + path] = content
      files["second/" + path] = content
    }
    let root = try folder(files)
    let library = try folder(["Tiny/existing.mp3": DAISYFixtures.emptyAudio])

    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "x"))
    XCTAssertEqual(outcome.failures, [])
    XCTAssertEqual(outcome.landed.map(\.lastPathComponent), ["Tiny-1", "Tiny-2"])
    XCTAssertEqual(visibleEntries(library), ["Tiny", "Tiny-1", "Tiny-2"])
  }

  func testABookInsideAnotherBooksFolderLandsOnItsOwn() throws {
    let outer = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">Outer</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3"]
    )
    var files = outer
    for (path, content) in DAISYFixtures.mountainsFiles(directory: "inner") {
      files[path] = content
    }
    let root = try folder(files)
    let library = try folder([:])

    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "x"))
    XCTAssertEqual(outcome.failures, [])
    XCTAssertEqual(Set(outcome.landed.map(\.lastPathComponent)), ["Tiny", "Climbing the Highest Mountain"])
    let outerBook = try XCTUnwrap(outcome.landed.first { $0.lastPathComponent == "Tiny" })
    // The outer book keeps its own files only
    XCTAssertEqual(tree(outerBook).filter { $0.hasPrefix(".daisy/book/") }, [".daisy/book/ncc.html", ".daisy/book/s.smil"])
    XCTAssertEqual(tree(root), [])
  }

  func testOneVolumeOfASetSaysWhichVolume() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3"],
      head: "<meta name=\"ncc:setInfo\" content=\"2 of 3\"/>"
    )
    let root = try folder(files)
    let library = try folder([:])
    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "x"))
    XCTAssertEqual(outcome.landed.map(\.lastPathComponent), ["Tiny, volume 2 of 3"])
  }

  // MARK: - Refused books

  func testARefusedBookLeavesNothingBehindAndNoLooseFiles() throws {
    var files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3"],
      head: "<meta name=\"ncc:multimediaType\" content=\"textNcc\"/>"
    )
    files["chapter.html"] = "<p>text</p>"
    let root = try folder(files)
    let library = try folder([:])

    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "Text book"))
    XCTAssertEqual(outcome.failures, [.init(name: "Text book", reason: .refused(.textOnly))])
    XCTAssertEqual(outcome.landed, [])
    // Its audio doesn't come in as a loose file
    XCTAssertEqual(outcome.leftovers, [])
    XCTAssertEqual(tree(library), [])
    // The folder it was given is the caller's to remove, even when the refused book is all of it
    XCTAssertTrue(fileManager.fileExists(atPath: root.path))
  }

  func testOneRefusedBookDoesntStopTheOthers() throws {
    var files = DAISYFixtures.mountainsFiles(directory: "good")
    files["locked/ncc.html"] = "<html><head><meta name=\"dc:title\" content=\"Locked\"/></head><body><h1><a href=\"s.smil#p1\">One</a></h1></body></html>"
    files["locked/s.smil"] = "<smil><body><seq>" + DAISYFixtures.par("p1", "a.mp3", "0", "5") + "</seq></body></smil>"
    files["locked/a.mp3"] = DAISYFixtures.emptyAudio
    files["locked/book.ppf"] = "protected"
    let root = try folder(files)
    let library = try folder([:])

    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "x"))
    XCTAssertEqual(outcome.failures, [.init(name: "locked", reason: .refused(.protected))])
    XCTAssertEqual(outcome.landed.map(\.lastPathComponent), ["Climbing the Highest Mountain"])
    XCTAssertEqual(outcome.leftovers, [])
    XCTAssertEqual(tree(root), [])
  }

  // MARK: - The source

  private let mountainsSource = DAISYLandingJournal.Source(location: .documents, relativePath: "Mountains.zip")

  func testTheSourceIsRecordedBeforeTheMoveAndReleasedAfter() throws {
    let root = try folder(DAISYFixtures.mountainsFiles())
    let library = try folder([:])
    let source = try folder(["Mountains.zip": "zip"])
    let fingerprint = try XCTUnwrap(DAISYLandingJournal.SourceFingerprint(of: source.appendingPathComponent("Mountains.zip")))
    let book = try XCTUnwrap(importer.importBooks(
      from: root,
      into: library,
      fallbackName: "x",
      source: mountainsSource,
      sourceFingerprint: fingerprint
    )?.landed.first)

    // Kept until the import says it's done with it
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: book)?.source, mountainsSource)
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: book)?.sourceFingerprint, fingerprint)
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: book)?.releasesSource, false)

    importer.releaseSource(at: source.appendingPathComponent("Mountains.zip"), books: [book])
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: book)?.source, mountainsSource)
    XCTAssertEqual(DAISYLandingJournal.load(fromBookFolder: book)?.releasesSource, true)
    XCTAssertEqual(tree(source), [])
  }

  /// The import died after the book moved in, or another book in the source didn't land, so the source
  /// was kept: importing it again doesn't bring the book in twice, nor its files as loose ones
  func testABookFromAKeptSourceIsntLandedAgain() throws {
    let library = try folder([:])
    let first = try XCTUnwrap(importer.importBooks(from: try folder(DAISYFixtures.mountainsFiles()), into: library, fallbackName: "x", source: mountainsSource)?.landed.first)

    let root = try folder(DAISYFixtures.mountainsFiles())
    let outcome = try XCTUnwrap(importer.importBooks(from: root, into: library, fallbackName: "x", source: mountainsSource))

    XCTAssertEqual(outcome.landed, [])
    XCTAssertEqual(outcome.alreadyIn.map(\.standardizedFileURL), [first.standardizedFileURL])
    XCTAssertEqual(outcome.failures, [])
    XCTAssertEqual(outcome.leftovers, [])
    XCTAssertEqual(visibleEntries(library), [first.lastPathComponent])
    XCTAssertEqual(tree(root), [])
  }

  func testOnlyTheBookAlreadyInIsSkipped() throws {
    let library = try folder([:])
    let first = try XCTUnwrap(importer.importBooks(from: try folder(DAISYFixtures.mountainsFiles(directory: "A")), into: library, fallbackName: "x", source: mountainsSource)?.landed.first)
    var both = DAISYFixtures.mountainsFiles(directory: "A")
    both.merge(DAISYFixtures.mountainsFiles(directory: "B")) { $1 }

    let outcome = try XCTUnwrap(importer.importBooks(from: try folder(both), into: library, fallbackName: "x", source: mountainsSource))

    XCTAssertEqual(outcome.alreadyIn.map(\.standardizedFileURL), [first.standardizedFileURL])
    XCTAssertEqual(outcome.landed.count, 1)
    XCTAssertEqual(visibleEntries(library).count, 2)
  }

  /// Once released, the source is gone: a file by that name later is another download, and its book lands
  func testAReleasedSourceDoesntCount() throws {
    let library = try folder([:])
    let first = try XCTUnwrap(importer.importBooks(from: try folder(DAISYFixtures.mountainsFiles()), into: library, fallbackName: "x", source: mountainsSource)?.landed.first)
    importer.releaseSource(at: try folder([:]).appendingPathComponent("Mountains.zip"), books: [first])

    let outcome = try XCTUnwrap(importer.importBooks(from: try folder(DAISYFixtures.mountainsFiles()), into: library, fallbackName: "x", source: mountainsSource))

    XCTAssertEqual(outcome.alreadyIn, [])
    XCTAssertEqual(outcome.landed.count, 1)
  }

  /// Same file name, same place in it, but another book (its own identifier): it lands
  func testAnotherBookAtTheSamePlaceLands() throws {
    let library = try folder([:])
    func tiny(_ identifier: String) -> [String: Any] {
      DAISYFixtures.tinyBook(
        ncc: "<h1><a href=\"s.smil#p1\">One</a></h1>",
        smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
        audio: ["a.mp3"],
        head: "<meta name=\"dc:identifier\" content=\"\(identifier)\"/>"
      )
    }
    _ = try XCTUnwrap(importer.importBooks(from: try folder(tiny("book-1")), into: library, fallbackName: "x", source: mountainsSource)?.landed.first)

    let outcome = try XCTUnwrap(importer.importBooks(from: try folder(tiny("book-2")), into: library, fallbackName: "x", source: mountainsSource))

    XCTAssertEqual(outcome.alreadyIn, [])
    XCTAssertEqual(outcome.landed.count, 1)
  }

  /// Neither declares an identifier: the kept zip was replaced by another book under the same name, and
  /// the other book lands
  func testAnotherBookWithNoIdentifierAtTheSamePlaceLands() throws {
    let library = try folder([:])
    func tiny(_ heading: String) -> [String: Any] {
      DAISYFixtures.tinyBook(
        ncc: "<h1><a href=\"s.smil#p1\">\(heading)</a></h1>",
        smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
        audio: ["a.mp3"]
      )
    }
    _ = try XCTUnwrap(importer.importBooks(from: try folder(tiny("One")), into: library, fallbackName: "x", source: mountainsSource)?.landed.first)

    let outcome = try XCTUnwrap(importer.importBooks(from: try folder(tiny("Another")), into: library, fallbackName: "x", source: mountainsSource))

    XCTAssertEqual(outcome.alreadyIn, [])
    XCTAssertEqual(outcome.landed.count, 1)
  }

  func testABookFromAnotherSourceLands() throws {
    let library = try folder([:])
    _ = try XCTUnwrap(importer.importBooks(from: try folder(DAISYFixtures.mountainsFiles()), into: library, fallbackName: "x", source: mountainsSource)?.landed.first)

    let other = DAISYLandingJournal.Source(location: .documents, relativePath: "Inbox/Mountains.zip")
    let outcome = try XCTUnwrap(importer.importBooks(from: try folder(DAISYFixtures.mountainsFiles()), into: library, fallbackName: "x", source: other))

    XCTAssertEqual(outcome.alreadyIn, [])
    XCTAssertEqual(outcome.landed.count, 1)
  }

  /// A journal without the fields added later reads as an import not yet done with its source, from
  /// another launch: the sweep finishes the book and keeps the source
  func testAJournalWithoutTheNewerFieldsNeverReleasesItsSource() throws {
    let book = try folder([:])
    let directory = DAISYNavigation.directory(inBookFolder: book)
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    let json = #"{"formatVersion":1,"isComplete":false,"source":{"location":"documents","relativePath":"a.zip"}}"#
    try Data(json.utf8).write(to: DAISYLandingJournal.fileURL(inBookFolder: book))

    let journal = try XCTUnwrap(DAISYLandingJournal.load(fromBookFolder: book))

    XCTAssertEqual(journal.source, .init(location: .documents, relativePath: "a.zip"))
    XCTAssertFalse(journal.releasesSource)
    XCTAssertNil(journal.session)
    XCTAssertNil(journal.bookDirectory)
    XCTAssertTrue(DAISYLandingJournal.needsFinishing(bookFolder: book))
  }

  /// Without a source of the app's to go by, nothing is matched: importing again is a copy, as for any file
  func testWithoutASourceEveryImportLands() throws {
    let library = try folder([:])
    _ = try XCTUnwrap(importer.importBooks(from: try folder(DAISYFixtures.mountainsFiles()), into: library, fallbackName: "x")?.landed.first)

    let outcome = try XCTUnwrap(importer.importBooks(from: try folder(DAISYFixtures.mountainsFiles()), into: library, fallbackName: "x"))

    XCTAssertEqual(outcome.alreadyIn, [])
    XCTAssertEqual(outcome.landed.count, 1)
  }

  /// The sweep removes a source only if it's still the file the book came from. Each check on its own:
  /// another file with the same size and date, the same file grown with its date put back, the same file
  /// with only its date changed.
  func testAFingerprintKnowsItsFileFromAnotherUnderTheSameName() throws {
    let place = try folder(["Book.zip": "one"])
    let zip = place.appendingPathComponent("Book.zip")
    let fingerprint = try XCTUnwrap(DAISYLandingJournal.SourceFingerprint(of: zip))
    let date = try XCTUnwrap(fileManager.attributesOfItem(atPath: zip.path)[.modificationDate] as? Date)
    XCTAssertTrue(fingerprint.matches(zip))

    try fileManager.removeItem(at: zip)
    try Data("two".utf8).write(to: zip)
    try fileManager.setAttributes([.modificationDate: date], ofItemAtPath: zip.path)
    XCTAssertEqual(DAISYLandingJournal.SourceFingerprint(of: zip)?.size, fingerprint.size)
    XCTAssertFalse(fingerprint.matches(zip), "another file")

    let other = try XCTUnwrap(DAISYLandingJournal.SourceFingerprint(of: zip))
    try Data("twelve".utf8).write(to: zip)
    try fileManager.setAttributes([.modificationDate: date], ofItemAtPath: zip.path)
    XCTAssertEqual(DAISYLandingJournal.SourceFingerprint(of: zip)?.fileNumber, other.fileNumber)
    XCTAssertFalse(other.matches(zip), "grown")

    let grown = try XCTUnwrap(DAISYLandingJournal.SourceFingerprint(of: zip))
    try fileManager.setAttributes([.modificationDate: date.addingTimeInterval(60)], ofItemAtPath: zip.path)
    XCTAssertFalse(grown.matches(zip), "touched")

    try fileManager.removeItem(at: zip)
    XCTAssertFalse(grown.matches(zip), "gone")
  }

  func testASourceIsRecordedRelativeToItsFolder() throws {
    let documents = URL(fileURLWithPath: "/tmp/app/Documents", isDirectory: true)
    let shared = URL(fileURLWithPath: "/tmp/group/SharedFiles", isDirectory: true)
    let inDocuments = DAISYLandingJournal.Source(url: documents.appendingPathComponent("Inbox/Book.zip"), documentsFolder: documents, sharedFilesFolder: shared)
    XCTAssertEqual(inDocuments, .init(location: .documents, relativePath: "Inbox/Book.zip"))
    XCTAssertEqual(inDocuments?.url(documentsFolder: documents, sharedFilesFolder: shared).path, "/tmp/app/Documents/Inbox/Book.zip")
    let inShared = DAISYLandingJournal.Source(url: shared.appendingPathComponent("Book"), documentsFolder: documents, sharedFilesFolder: shared)
    XCTAssertEqual(inShared, .init(location: .sharedFiles, relativePath: "Book"))
    XCTAssertNil(DAISYLandingJournal.Source(url: URL(fileURLWithPath: "/tmp/elsewhere/Book.zip"), documentsFolder: documents, sharedFilesFolder: shared))
    XCTAssertNil(DAISYLandingJournal.Source(url: documents, documentsFolder: documents, sharedFilesFolder: shared))
  }

  // MARK: - Names

  func testFolderNamesAreOneVisibleComponent() {
    XCTAssertEqual(DAISYPackageImporter.safeFileName("Cats: a/b\\c"), "Cats- a-b-c")
    XCTAssertEqual(DAISYPackageImporter.safeFileName("..hidden"), "hidden")
    XCTAssertEqual(DAISYPackageImporter.safeFileName("  Two\n lines\t"), "Two lines")
    XCTAssertEqual(DAISYPackageImporter.safeFileName("..."), "DAISY")
    XCTAssertEqual(DAISYPackageImporter.safeFileName(String(repeating: "a", count: 400)).count, 150)
  }

  func testFileTitlesComeFromHeadings() {
    func heading(_ label: String, _ file: String, _ offset: TimeInterval) -> DAISYNavigation.Heading {
      .init(id: nil, level: 1, label: label, position: .init(file: file, offset: offset))
    }
    var navigation = DAISYNavigation(
      daisyVersion: .daisy202,
      audioFiles: ["0", "1", "2", "3", "4"].map { .init(originalPath: $0, storedName: $0) }
    )
    navigation.headings = [
      // File 0 has no heading: before the first one, it keeps its own title
      heading("One", "1", 0.4),
      heading("One point one", "1", 30),
      heading("   ", "2", 0),
      // Later in a file that doesn't open with a heading: the file is still the earlier one's
      heading("Late in two", "2", 50),
      heading("Two", "3", 0),
      heading("Two, part B", "3", 0),
    ]
    XCTAssertEqual(navigation.fileTitles(continued: { "\($0), continued" }), [
      "1": "One",
      // The latest heading before it; the blank one doesn't count
      "2": "One point one, continued",
      // Two headings at its start: the first
      "3": "Two",
      "4": "Two, part B, continued",
    ])
  }
}
