//
//  DAISYBookParserTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer
@testable import BookPlayerKit

/// Reading whole DAISY books: navigation, reading order, timelines, refusals (fork)
final class DAISYBookParserTests: XCTestCase {
  private var folders: [URL] = []

  override func tearDown() {
    for folder in folders {
      try? FileManager.default.removeItem(at: folder)
    }
    folders = []
    super.tearDown()
  }

  private func index(_ files: [String: Any]) throws -> DAISYFileIndex {
    let root = try DAISYFixtures.makeFolder(files)
    folders.append(root)
    return DAISYFileIndex(root: root)
  }

  private func parseOnlyBook(_ files: [String: Any], audioDuration: (String) -> TimeInterval? = { _ in nil }) throws -> DAISYParsedBook {
    let fileIndex = try index(files)
    let books = DAISYPackageLocator.locateBooks(in: fileIndex)
    XCTAssertEqual(books.count, 1)
    let book = try XCTUnwrap(books.first)
    return try DAISYBookParser.parse(book, index: fileIndex, audioDuration: audioDuration)
  }

  private func position(_ file: String, _ offset: TimeInterval) -> DAISYNavigation.Position {
    DAISYNavigation.Position(file: file, offset: offset)
  }

  // MARK: - DAISY 2.02

  func testMountainsHeadingsLevelsAndPositions() throws {
    let book = try parseOnlyBook(DAISYFixtures.mountainsFiles())
    let navigation = book.navigation
    XCTAssertEqual(book.directory, "Mountains_skip")
    XCTAssertEqual(navigation.daisyVersion, .daisy202)

    XCTAssertEqual(navigation.headings.map(\.label), [
      "Climbing the Highest Mountain",
      "Chapter 1: The Norwegian mountains",
      "1.1 How and when did they get there?",
      // windows-1252 quotes and ø decoded
      "1.3 The \u{201C}Galdh\u{00F8}piggen\u{201D}",
      "Chapter 2: Travelling to Norway",
    ])
    // h3 straight after h2, then back to h1
    XCTAssertEqual(navigation.headings.map(\.level), [1, 1, 2, 3, 1])
    XCTAssertEqual(navigation.headings.map(\.id), ["h_1", "h_2", "h_3", "h_4", "h_5"])
    // Links name the text element in the par; each lands on that par's audio. The last link's file is
    // written in capitals (D.SMIL).
    XCTAssertEqual(navigation.headings.map(\.position), [
      position("bagw0014.mp3", 0),
      position("bagw001A.mp3", 0),
      position("bagw001B.mp3", 0),
      position("bagw0002.mp3", 0),
      position("bagw0010.mp3", 0),
    ])
  }

  func testMountainsPages() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.mountainsFiles()).navigation
    XCTAssertEqual(navigation.pages.map(\.label), ["1", "2"])
    XCTAssertEqual(navigation.pages.map(\.kind), [.normal, .normal])
    XCTAssertEqual(navigation.pages.map(\.position), [position("bagw0014.mp3", 9), position("bagw001B.mp3", 6.269)])
  }

  func testMountainsSkippablePassages() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.mountainsFiles()).navigation
    XCTAssertEqual(navigation.skippables, [
      .init(kind: .producerNote, start: position("bagw0014.mp3", 3.5), end: 9),
      .init(kind: .pageNumber, start: position("bagw0014.mp3", 9), end: 10),
      .init(kind: .pageNumber, start: position("bagw001B.mp3", 6.269), end: 7),
      // Two clips of one sidebar, the first with the broken "16.4ss" start, make one passage
      .init(kind: .sidebar, start: position("bagw001B.mp3", 16.4), end: 28.8),
    ])
  }

  func testMountainsReadingOrderIsMasterSMILNotFileNames() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.mountainsFiles()).navigation
    XCTAssertEqual(navigation.readingOrder, ["bagw0014.mp3", "bagw001A.mp3", "bagw001B.mp3", "bagw0002.mp3", "bagw0010.mp3"])
    XCTAssertEqual(navigation.audioFiles.map(\.originalPath), navigation.readingOrder)
  }

  func testWithoutMasterSMILTheNCCLinkOrderIsTheReadingOrder() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.mountainsFiles(includeMaster: false)).navigation
    XCTAssertEqual(navigation.readingOrder, ["bagw0014.mp3", "bagw001A.mp3", "bagw001B.mp3", "bagw0002.mp3", "bagw0010.mp3"])
  }

  func testMountainsMetadata() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.mountainsFiles()).navigation
    XCTAssertEqual(navigation.title, "Climbing the Highest Mountain")
    XCTAssertEqual(navigation.authors, ["Per Sennels"])
    XCTAssertEqual(navigation.narrators, ["Joan Dahm-Simonsen"])
    XCTAssertEqual(navigation.identifier, "skipdemo-amsterdam")
    XCTAssertEqual(navigation.language, "en")
    XCTAssertEqual(navigation.multimediaType, "audioNcc")
    XCTAssertEqual(navigation.totalTime, 327)
    XCTAssertEqual(navigation.setInfo, .init(volume: 1, volumeCount: 1))
  }

  func testMountainsPlaysStraightThrough() throws {
    let durations = ["Mountains_skip/bagw0014.mp3": 20.5, "Mountains_skip/bagw001A.mp3": 12.25, "Mountains_skip/bagw001B.mp3": 40, "Mountains_skip/bagw0002.mp3": 30, "Mountains_skip/bagw0010.mp3": 4.2]
    let navigation = try parseOnlyBook(DAISYFixtures.mountainsFiles(), audioDuration: { durations[$0] }).navigation
    XCTAssertEqual(navigation.compatibilityIssues, [])
    XCTAssertFalse(navigation.hasReducedCompatibility)
  }

  // MARK: - DAISY 3

  func testReadyHeadingsFromNestedNavPoints() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.readyFiles()).navigation
    XCTAssertEqual(navigation.daisyVersion, .daisy3)
    XCTAssertEqual(navigation.headings.map(\.label), ["A SHORT MANUAL ON DISASTER PREPAREDNESS", "CONTENTS", "Steps", "Title page"])
    XCTAssertEqual(navigation.headings.map(\.level), [1, 2, 3, 1])
    XCTAssertEqual(navigation.headings.map(\.position), [
      position("speechgen0002.mp3", 0),
      position("speechgen0003.mp3", 0),
      // A link to the text element inside a par
      position("speechgen0003.mp3", 4.065),
      // A link to a SMIL file with no fragment: its first clip
      position("speechgen0001.mp3", 0),
    ])
  }

  func testReadyPagesAndCustomTestSkippables() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.readyFiles()).navigation
    XCTAssertEqual(navigation.pages.map(\.label), ["1", "ii"])
    XCTAssertEqual(navigation.pages.map(\.kind), [.normal, .front])
    XCTAssertEqual(navigation.pages.map(\.position), [position("speechgen0002.mp3", 27.571), position("speechgen0003.mp3", 20)])
    XCTAssertEqual(navigation.skippables, [
      .init(kind: .pageNumber, start: position("speechgen0002.mp3", 27.571), end: 28.2),
      .init(kind: .pageNumber, start: position("speechgen0003.mp3", 20), end: 21),
    ])
  }

  func testReadyMetadataAndSpineOrder() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.readyFiles()).navigation
    XCTAssertEqual(navigation.title, "ARE YOU READY?")
    XCTAssertEqual(navigation.authors, ["WikiHow"])
    XCTAssertEqual(navigation.publisher, "DAISY India")
    XCTAssertEqual(navigation.narrators, ["DAISY Pipeline Narrator"])
    // The package's unique identifier, not the first identifier listed
    XCTAssertEqual(navigation.identifier, "AUTO-UID-4767990567747899000")
    XCTAssertEqual(navigation.multimediaType, "audioFullText")
    XCTAssertEqual(navigation.totalTime ?? 0, 3027.083, accuracy: 0.0005)
    XCTAssertEqual(navigation.readingOrder, ["speechgen0001.mp3", "speechgen0002.mp3", "speechgen0003.mp3"])
  }

  func testBothFormatsInOneFolderReadsDAISY3() throws {
    var files = DAISYFixtures.readyFiles(directory: "")
    files["ncc.html"] = "<html><body><h1><a href=\"speechgen0001.smil\">x</a></h1></body></html>"
    let fileIndex = try index(files)
    XCTAssertEqual(DAISYPackageLocator.locateBooks(in: fileIndex), [.init(directory: "", kind: .daisy3(opfPath: "speechgen.opf"))])
  }

  // MARK: - Refusals

  func testTextOnlyBookIsRefused() throws {
    // Like the WIPO sample: SMIL with text and no audio, no multimedia type declared
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">Treaty</a></h1>",
      smil: ["s.smil": "<par id=\"p1\"><text src=\"t.html#a\"/></par>"],
      audio: []
    )
    XCTAssertThrowsError(try parseOnlyBook(files)) { error in
      XCTAssertEqual(error as? DAISYParseError, .textOnly)
    }
  }

  func testMostlyTextBookIsRefusedEvenWithSomeAudio() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3"],
      head: "<meta name=\"ncc:multimediaType\" content=\"textPartAudio\"/>"
    )
    XCTAssertThrowsError(try parseOnlyBook(files)) { error in
      XCTAssertEqual(error as? DAISYParseError, .textOnly)
    }
  }

  func testRecordedBookWithItsAudioMissingSaysSo() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "missing.mp3", "0", "5")],
      audio: [],
      head: "<meta name=\"ncc:multimediaType\" content=\"audioFullText\"/>"
    )
    XCTAssertThrowsError(try parseOnlyBook(files)) { error in
      XCTAssertEqual(error as? DAISYParseError, .noAudio)
    }
  }

  func testProtectedBookIsRefusedByItsMetadata() throws {
    var files = DAISYFixtures.readyFiles()
    let opf = DAISYFixtures.readyOPF.replacingOccurrences(of: "</x-metadata>", with: "<meta name=\"pdtb2:specVersion\" content=\"2005-1\"/></x-metadata>")
    files["Are_you_ready_z3986/speechgen.opf"] = opf
    XCTAssertThrowsError(try parseOnlyBook(files)) { error in
      XCTAssertEqual(error as? DAISYParseError, .protected)
    }
  }

  func testProtectedBookIsRefusedByItsProtectedPackageFile() throws {
    var files = DAISYFixtures.readyFiles()
    files["Are_you_ready_z3986/speechgen.ppf"] = "<package/>"
    XCTAssertThrowsError(try parseOnlyBook(files)) { error in
      XCTAssertEqual(error as? DAISYParseError, .protected)
    }
  }

  // MARK: - Finding books

  func testNotDAISYGivesNoBooks() throws {
    XCTAssertEqual(DAISYPackageLocator.locateBooks(in: try index(["01.mp3": Data(), "02.mp3": Data(), "cover.jpg": Data()])), [])
    // An EPUB, even one with audio
    let epub = try index(["META-INF/container.xml": "<container/>", "OEBPS/content.opf": DAISYFixtures.readyOPF, "OEBPS/ncc.html": "<html/>"])
    XCTAssertEqual(DAISYPackageLocator.locateBooks(in: epub), [])
    // An OPF that isn't a talking book's
    let plainOPF = try index(["content.opf": "<package><metadata><dc:format>application/epub+zip</dc:format></metadata><manifest><item href=\"a.xhtml\" id=\"a\" media-type=\"application/xhtml+xml\"/></manifest></package>"])
    XCTAssertEqual(DAISYPackageLocator.locateBooks(in: plainOPF), [])
  }

  func testSeveralBooksAndMacZipLeftovers() throws {
    var files = DAISYFixtures.mountainsFiles(directory: "Disc 2/Book")
    files.merge(DAISYFixtures.readyFiles(directory: "Disc 1")) { _, new in new }
    files["__MACOSX/Disc 1/._speechgen.opf"] = "junk"
    files["Disc 1/.DS_Store"] = "junk"
    files["discinfo.html"] = "<html/>"
    let fileIndex = try index(files)
    XCTAssertFalse(fileIndex.paths.contains { $0.contains("__MACOSX") || $0.contains(".DS_Store") })
    XCTAssertEqual(DAISYPackageLocator.locateBooks(in: fileIndex), [
      .init(directory: "Disc 1", kind: .daisy3(opfPath: "Disc 1/speechgen.opf")),
      .init(directory: "Disc 2/Book", kind: .daisy202(nccPath: "Disc 2/Book/ncc.html")),
    ])
  }

  func testBookAtTheTopLevel() throws {
    let book = try parseOnlyBook(DAISYFixtures.mountainsFiles(directory: ""))
    XCTAssertEqual(book.directory, "")
    XCTAssertEqual(book.packagePath, "ncc.html")
    XCTAssertEqual(book.navigation.headings.first?.position, position("bagw0014.mp3", 0))
  }

  // MARK: - Links and clips

  func testLinkToAParWithNoAudioLandsOnTheNextClip() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: """
        <h1 id="h1"><a href="one.smil#silent">Silent heading</a></h1>
        <h1 id="h2"><a href="one.smil#lastSilent">Silent at the end of a file</a></h1>
        <h1 id="h3"><a href="two.smil#p3">Third</a></h1>
        """,
      smil: [
        "one.smil": "<par id=\"silent\"><text src=\"x.html#a\"/></par>" + DAISYFixtures.par("p1", "a.mp3", "0", "5") + "<par id=\"lastSilent\"><text src=\"x.html#b\"/></par>",
        "two.smil": DAISYFixtures.par("p3", "b.mp3", "2", "9"),
      ],
      audio: ["a.mp3", "b.mp3"]
    )
    let navigation = try parseOnlyBook(files).navigation
    XCTAssertEqual(navigation.headings.map(\.position), [position("a.mp3", 0), position("b.mp3", 2), position("b.mp3", 2)])
  }

  func testLinkToANestedSeqAndToAnAudioElement() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: """
        <h1 id="h1"><a href="s.smil#inner">Seq</a></h1>
        <h1 id="h2"><a href="s.smil#clip3">Audio</a></h1>
        """,
      smil: ["s.smil": """
        <par id="p1"><text src="x.html#a"/><audio src="a.mp3" clip-begin="npt=0s" clip-end="npt=4s"/></par>
        <par id="p2"><text src="x.html#b"/><seq id="inner"><audio src="a.mp3" clip-begin="npt=4s" clip-end="npt=6s"/><audio id="clip3" src="a.mp3" clip-begin="npt=6s" clip-end="npt=8s"/></seq></par>
        """],
      audio: ["a.mp3"]
    )
    let navigation = try parseOnlyBook(files).navigation
    XCTAssertEqual(navigation.headings.map(\.position), [position("a.mp3", 4), position("a.mp3", 6)])
  }

  func testLinksWithEncodingCaseAndBackslashes() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: """
        <h1 id="h1"><a href="My%20Part.SMIL#P1">Encoded and capitals</a></h1>
        <h1 id="h2"><a href="sub\\Part+Two.smil#p2">Backslash and plus</a></h1>
        """,
      smil: [
        "my part.smil": DAISYFixtures.par("p1", "Audio%20One.mp3", "0", "5"),
        "sub/Part+Two.smil": DAISYFixtures.par("p2", "../audio one.mp3", "5", "9"),
      ],
      audio: ["audio one.mp3"]
    )
    let navigation = try parseOnlyBook(files).navigation
    XCTAssertEqual(navigation.headings.map(\.position), [position("audio one.mp3", 0), position("audio one.mp3", 5)])
  }

  func testLinkToTheTextOfAParWhoseAudioComesFirst() throws {
    // The par's audio is written before its text; the link names the text
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#t1\">One</a></h1>",
      smil: ["s.smil": """
        <par id="p1"><audio src="a.mp3" clip-begin="npt=3s" clip-end="npt=6s"/><text id="t1" src="x.html#a"/></par>
        """ + DAISYFixtures.par("p2", "a.mp3", "6", "9")],
      audio: ["a.mp3"]
    )
    let navigation = try parseOnlyBook(files).navigation
    XCTAssertEqual(navigation.headings.map(\.position), [position("a.mp3", 3)])
  }

  func testBrokenHeadingsAreLeftOutWithAWarning() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: """
        <h1 id="good"><a href="s.smil#p1">Good</a></h1>
        <h1 id="noTarget"><a href="s.smil#nowhere">Missing target</a></h1>
        <h1 id="noFile"><a href="gone.smil#p1">Missing file</a></h1>
        <h1 id="noLink">No link</h1>
        <h2 id="good2"><a href="s.smil#p2">Still read</a></h2>
        """,
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5") + DAISYFixtures.par("p2", "a.mp3", "5", "9")],
      audio: ["a.mp3"]
    )
    let navigation = try parseOnlyBook(files).navigation
    XCTAssertEqual(navigation.headings.map(\.id), ["good", "good2"])
    XCTAssertEqual(navigation.warnings.filter { $0.contains("Missing target") || $0.contains("Missing file") || $0.contains("No link") }.count, 3)
  }

  func testMissingClipEndsAreFilledNotDropped() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">One</a></h1><span class=\"page-normal\"><a href=\"s.smil#p3\">3</a></span>",
      smil: ["s.smil":
        DAISYFixtures.par("p1", "a.mp3", "0", nil, attributes: "system-required=\"sidebar-on\"")
        + DAISYFixtures.par("p2", "b.mp3", "0", "3")
        + DAISYFixtures.par("p3", "a.mp3", "7", nil, attributes: "system-required=\"pagenumber-on\"")
        + DAISYFixtures.par("p4", "b.mp3", "3", nil, attributes: "system-required=\"prodnote-on\""),
      ],
      audio: ["a.mp3", "b.mp3"]
    )
    // a.mp3's length is known, b.mp3's isn't
    let navigation = try parseOnlyBook(files, audioDuration: { $0 == "a.mp3" ? 12 : nil }).navigation
    XCTAssertEqual(navigation.skippables, [
      // Runs to the next clip that starts later in the same file
      .init(kind: .sidebar, start: position("a.mp3", 0), end: 7),
      // The last clip in a file runs to its end
      .init(kind: .pageNumber, start: position("a.mp3", 7), end: 12),
      // Unknown when the file's length isn't known, but still there
      .init(kind: .producerNote, start: position("b.mp3", 3), end: nil),
    ])
    XCTAssertEqual(navigation.pages.map(\.position), [position("a.mp3", 7)])
  }

  func testAClipWithoutAnEndDoesNotRunIntoTheNextFile() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil":
        DAISYFixtures.par("p1", "a.mp3", "2", nil, attributes: "system-required=\"sidebar-on\"")
        + DAISYFixtures.par("p2", "b.mp3", "5", "9"),
      ],
      audio: ["a.mp3", "b.mp3"]
    )
    // b.mp3's clip starts later, but in another file, so it says nothing about where a.mp3's clip ends
    XCTAssertEqual(try parseOnlyBook(files).navigation.skippables, [.init(kind: .sidebar, start: position("a.mp3", 2), end: nil)])
    XCTAssertEqual(try parseOnlyBook(files, audioDuration: { $0 == "a.mp3" ? 30 : nil }).navigation.skippables, [
      .init(kind: .sidebar, start: position("a.mp3", 2), end: 30),
    ])
  }

  func testAClipEndingBeforeItStartsLosesItsEnd() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1 id=\"h1\"><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "5", "2", attributes: "system-required=\"sidebar-on\"")],
      audio: ["a.mp3"]
    )
    let navigation = try parseOnlyBook(files).navigation
    XCTAssertEqual(navigation.skippables, [.init(kind: .sidebar, start: position("a.mp3", 5), end: nil)])
    XCTAssertTrue(navigation.warnings.contains { $0.contains("ends before it starts") })
  }

  func testReadingOrderFillsInWhatMasterSMILMissesAndLeftovers() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1><a href=\"b.smil#p1\">B</a></h1><h1><a href=\"a.smil#p2\">A</a></h1>",
      smil: [
        "b.smil": DAISYFixtures.par("p1", "1.mp3", "0", "5"),
        "a.smil": DAISYFixtures.par("p2", "2.mp3", "0", "5"),
        "z.smil": DAISYFixtures.par("p3", "3.mp3", "0", "5"),
      ],
      audio: ["1.mp3", "2.mp3", "3.mp3"],
      extra: ["master.smil": "<smil><body><ref src=\"a.smil\"/></body></smil>"]
    )
    let navigation = try parseOnlyBook(files).navigation
    // master.smil first, then the NCC's other link, then the file nothing links to
    XCTAssertEqual(navigation.readingOrder, ["2.mp3", "1.mp3", "3.mp3"])
    XCTAssertTrue(navigation.warnings.contains { $0.contains("master.smil leaves out 1") })
    XCTAssertTrue(navigation.warnings.contains { $0.contains("z.smil") })
  }

  func testABookInASubfolderIsntPartOfTheOuterBook() throws {
    var files = DAISYFixtures.tinyBook(
      ncc: "<h1><a href=\"s.smil#p1\">Outer</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3"]
    )
    files.merge(DAISYFixtures.mountainsFiles(directory: "inner")) { _, new in new }
    let fileIndex = try index(files)
    let books = DAISYPackageLocator.locateBooks(in: fileIndex)
    XCTAssertEqual(books.map(\.directory), ["", "inner"])
    let outer = try DAISYBookParser.parse(try XCTUnwrap(books.first), index: fileIndex)
    // None of the inner book's SMIL files is taken as a stray of the outer one
    XCTAssertEqual(outer.navigation.readingOrder, ["a.mp3"])
    XCTAssertFalse(outer.navigation.warnings.contains { $0.contains("SMIL file(s) nothing links to") })
  }

  func testAudioNoClipUsesIsReportedNotPlayed() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1><a href=\"s.smil#p1\">One</a></h1>",
      smil: ["s.smil": DAISYFixtures.par("p1", "a.mp3", "0", "5")],
      audio: ["a.mp3", "outtakes.mp3"]
    )
    let navigation = try parseOnlyBook(files).navigation
    XCTAssertEqual(navigation.readingOrder, ["a.mp3"])
    XCTAssertTrue(navigation.warnings.contains { $0.contains("outtakes.mp3") })
  }

  func testNCXHeadingsDeeperThanSixAreLevelSix() throws {
    var points = ""
    for depth in 1...8 {
      points += "<navPoint id=\"n\(depth)\"><navLabel><text>Level \(depth)</text></navLabel><content src=\"speechgen0001.smil#tcp1\"/>"
    }
    points += String(repeating: "</navPoint>", count: 8)
    var files = DAISYFixtures.readyFiles(directory: "")
    files["speechgen.ncx"] = "<ncx><navMap>\(points)</navMap></ncx>"
    let navigation = try parseOnlyBook(files).navigation
    XCTAssertEqual(navigation.headings.map(\.level), [1, 2, 3, 4, 5, 6, 6, 6])
  }

  // MARK: - Playing file by file

  private func issues(_ clips: String, durations: [String: TimeInterval] = [:]) throws -> [DAISYNavigation.CompatibilityIssue] {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1><a href=\"s.smil\">One</a></h1>",
      smil: ["s.smil": clips],
      audio: ["a.mp3", "b.mp3"]
    )
    return try parseOnlyBook(files, audioDuration: { durations[$0] }).navigation.compatibilityIssues
  }

  func testTouchingClipsAndSmallPausesPlayStraightThrough() throws {
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "5")
      // 40 ms apart: rounding
      + DAISYFixtures.par("p2", "a.mp3", "5.04", "9")
      // half a second skipped: a trimmed pause
      + DAISYFixtures.par("p3", "a.mp3", "9.5", "12")
      + DAISYFixtures.par("p4", "b.mp3", "0.3", "8")
    XCTAssertEqual(try issues(clips, durations: ["a.mp3": 12.4, "b.mp3": 8]), [])
  }

  func testGapsInAFileAreReported() throws {
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "5") + DAISYFixtures.par("p2", "a.mp3", "8", "12")
    XCTAssertEqual(try issues(clips), [.init(kind: .gap, file: "a.mp3", offset: 5, amount: 3)])
  }

  func testUnplayedAudioAtTheStartAndEndOfAFileIsReported() throws {
    let clips = DAISYFixtures.par("p1", "a.mp3", "2", "10") + DAISYFixtures.par("p2", "b.mp3", "0", "5")
    XCTAssertEqual(try issues(clips, durations: ["a.mp3": 10, "b.mp3": 9]), [
      .init(kind: .gap, file: "a.mp3", offset: 0, amount: 2),
      .init(kind: .gap, file: "b.mp3", offset: 5, amount: 4),
    ])
  }

  func testPlayingAudioAgainIsReportedAsRepeated() throws {
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "10") + DAISYFixtures.par("p2", "a.mp3", "4", "6")
    XCTAssertEqual(try issues(clips), [.init(kind: .repeated, file: "a.mp3", offset: 4, amount: 2)])
  }

  func testAShortClipInsideALongerOneLeavesNoGap() throws {
    // 2 to 3 is heard twice; nothing is skipped, so there's no gap after it
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "10")
      + DAISYFixtures.par("p2", "a.mp3", "2", "3")
      + DAISYFixtures.par("p3", "a.mp3", "10", "15")
    XCTAssertEqual(try issues(clips), [.init(kind: .repeated, file: "a.mp3", offset: 2, amount: 1)])
  }

  func testANoteRecordedAfterItsParagraphIsReorderedNotAGap() throws {
    // As in the Mountains sample's last chapter: the paragraph to 18.4, the note (recorded at 29 to 39.4)
    // at its reference, back for the rest of the paragraph, then on after the note
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "18.432")
      + DAISYFixtures.par("note1", "a.mp3", "29.032", "39.432")
      + DAISYFixtures.par("p2", "a.mp3", "18.432", "29.032")
      + DAISYFixtures.par("p3", "a.mp3", "39.432", "55.969")
    let found = try issues(clips, durations: ["a.mp3": 56])
    XCTAssertEqual(found.map(\.kind), [.reordered])
    XCTAssertEqual(found.first?.offset ?? 0, 18.432, accuracy: 0.0005)
  }

  func testComingBackToAFileIsReported() throws {
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "5") + DAISYFixtures.par("p2", "b.mp3", "0", "5") + DAISYFixtures.par("p3", "a.mp3", "5", "9")
    XCTAssertEqual(try issues(clips), [.init(kind: .fileRevisited, file: "a.mp3", offset: 5, amount: nil)])
  }

  func testGapsBetweenClipsOutOfOrderCountWhatWasNeverPlayed() throws {
    // 10 to 20 is played (late), 20 to 25 never is
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "10")
      + DAISYFixtures.par("p2", "a.mp3", "25", "30")
      + DAISYFixtures.par("p3", "a.mp3", "10", "20")
    let found = try issues(clips)
    XCTAssertEqual(found, [
      .init(kind: .reordered, file: "a.mp3", offset: 10, amount: 10),
      .init(kind: .gap, file: "a.mp3", offset: 20, amount: 5),
    ])
  }

  // MARK: - The saved navigation

  func testNavigationRoundTripsAndRenames() throws {
    let navigation = try parseOnlyBook(DAISYFixtures.mountainsFiles()).navigation
    let folder = try DAISYFixtures.makeFolder([:])
    folders.append(folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    let renamed = navigation.renamingFiles(["bagw0014.mp3": "001 - bagw0014.mp3", "bagw001B.mp3": "003 - bagw001B.mp3"])
    try renamed.write(toBookFolder: folder)
    XCTAssertTrue(DAISYNavigation.exists(inBookFolder: folder))
    let loaded = try XCTUnwrap(DAISYNavigation.load(fromBookFolder: folder))
    XCTAssertEqual(loaded, renamed)
    XCTAssertEqual(loaded.readingOrder.first, "001 - bagw0014.mp3")
    XCTAssertEqual(loaded.audioFiles.first?.originalPath, "bagw0014.mp3")
    XCTAssertEqual(loaded.pages.last?.position.file, "003 - bagw001B.mp3")
    // A file the map doesn't name keeps its name
    XCTAssertEqual(loaded.headings[1].position.file, "bagw001A.mp3")
  }

  func testNavigationFromANewerBuildIsNotRead() throws {
    var navigation = DAISYNavigation(daisyVersion: .daisy3)
    navigation.formatVersion = DAISYNavigation.currentFormatVersion + 1
    let folder = try DAISYFixtures.makeFolder([:])
    folders.append(folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try navigation.write(toBookFolder: folder)
    XCTAssertNil(DAISYNavigation.load(fromBookFolder: folder))
  }
}
