//
//  DAISYPlaybackNavigationTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayerKit

/// Moving through a loaded DAISY book by heading, page and bookmark (fork)
final class DAISYPlaybackNavigationTests: XCTestCase {
  private typealias Nav = DAISYPlaybackNavigation

  private func position(_ file: String, _ offset: TimeInterval) -> DAISYNavigation.Position {
    DAISYNavigation.Position(file: file, offset: offset)
  }

  private func heading(_ level: Int, _ label: String, _ file: String, _ offset: TimeInterval) -> DAISYNavigation.Heading {
    DAISYNavigation.Heading(id: nil, level: level, label: label, position: position(file, offset))
  }

  private func page(
    _ label: String,
    _ file: String,
    _ offset: TimeInterval,
    kind: DAISYNavigation.PageKind = .normal
  ) -> DAISYNavigation.Page {
    DAISYNavigation.Page(id: nil, kind: kind, label: label, position: position(file, offset))
  }

  /// Three files: a.mp3 0-100, b.mp3 100-150, c.mp3 150-350
  private let spans = [
    Nav.FileSpan(file: "a.mp3", start: 0, duration: 100),
    Nav.FileSpan(file: "b.mp3", start: 100, duration: 50),
    Nav.FileSpan(file: "c.mp3", start: 150, duration: 200),
  ]

  private func book(
    headings: [DAISYNavigation.Heading]? = nil,
    pages: [DAISYNavigation.Page]? = nil,
    issues: [DAISYNavigation.CompatibilityIssue] = []
  ) -> Nav {
    let navigation = DAISYNavigation(
      daisyVersion: .daisy202,
      headings: headings ?? [
        heading(1, "Part One", "a.mp3", 0),
        heading(2, "Chapter 1", "a.mp3", 0),
        heading(2, "Chapter 2", "a.mp3", 60),
        heading(1, "Part Two", "b.mp3", 10),
        heading(2, "Chapter 3", "b.mp3", 10.2),
        heading(3, "Section 3.1", "c.mp3", 30),
        heading(2, "Chapter 4", "gone.mp3", 0),
        heading(2, "  Late  ", "c.mp3", 500),
      ],
      pages: pages ?? [
        page("i", "a.mp3", 0, kind: .front),
        page("1", "a.mp3", 5),
        page("2", "a.mp3", 70),
        page("3", "c.mp3", 0),
        page("A-1", "c.mp3", 100, kind: .special),
        page("10", "c.mp3", 150),
      ],
      compatibilityIssues: issues
    )
    return Nav(navigation: navigation, fileSpans: spans)
  }

  private func labels(_ landing: Nav.Landing?) -> [String]? {
    landing?.labels
  }

  // MARK: - Building

  func testPositionsBecomeBookTimes() {
    let nav = book()

    XCTAssertEqual(nav.headings.map(\.label), ["Part One", "Chapter 1", "Chapter 2", "Part Two", "Chapter 3", "Section 3.1", "Late"])
    XCTAssertEqual(nav.headings.map(\.time), [0, 0, 60, 110, 110.2, 180, 350])
    XCTAssertEqual(nav.headings.map(\.level), [1, 2, 2, 1, 2, 3, 2])
    XCTAssertEqual(nav.pages.map(\.time), [0, 5, 70, 150 + Nav.fileStartMargin, 250, 300])
  }

  func testAMarkInAMissingFileIsLeftOutAndIdsStayTheBooks() {
    let nav = book()

    XCTAssertFalse(nav.headings.contains { $0.label == "Chapter 4" })
    XCTAssertEqual(nav.headings.map(\.id), [0, 1, 2, 3, 4, 5, 7])
  }

  func testAFileSeenTwiceKeepsItsFirstSpan() {
    let navigation = DAISYNavigation(daisyVersion: .daisy3, headings: [heading(1, "One", "a.mp3", 10)])
    let nav = Nav(
      navigation: navigation,
      fileSpans: [Nav.FileSpan(file: "a.mp3", start: 5, duration: 100), Nav.FileSpan(file: "a.mp3", start: 500, duration: 100)]
    )

    XCTAssertEqual(nav.headings.first?.time, 15)
  }

  func testANegativeOffsetIsTheFileStart() {
    let nav = book(headings: [heading(1, "One", "b.mp3", -4)], pages: [])

    XCTAssertEqual(nav.headings.first?.time, 100 + Nav.fileStartMargin)
  }

  func testAPlaceAtALaterFilesStartIsInThatFilesChapter() {
    // Chapters timed the way the player times a bound book: each start cut to 5 decimals, each end not,
    // so a.mp3's end (12.69999) runs past b.mp3's start (12.69998)
    let first = TimeParser.truncateTime(12.7)
    let secondStart = TimeParser.truncateTime(0 + first)
    let chapters = [
      PlayableChapter(title: "a", author: "", start: 0, duration: first, relativePath: "Book/a.mp3", remoteURL: nil, externalURL: nil, index: 1),
      PlayableChapter(title: "b", author: "", start: secondStart, duration: 30, relativePath: "Book/b.mp3", remoteURL: nil, externalURL: nil, index: 2),
    ]
    XCTAssertGreaterThan(chapters[0].end, chapters[1].start, "the rounding this guards against")
    let item = PlayableItem(
      title: "Book", author: "", chapters: chapters, currentTime: 0, duration: secondStart + 30, relativePath: "Book",
      uuid: "u", parentFolder: nil, percentCompleted: 0, lastPlayDate: nil, isFinished: false, isBoundBook: true
    )
    let spans = Nav.fileSpans(
      inBookAt: "Book",
      chapters: chapters.map { chapter($0.relativePath, $0.start, $0.duration) }
    )
    let navigation = DAISYNavigation(
      daisyVersion: .daisy3,
      headings: [heading(1, "Opening", "a.mp3", 0), heading(1, "Chapter 1", "b.mp3", 0)],
      pages: [page("1", "b.mp3", 0)]
    )
    let nav = Nav(navigation: navigation, fileSpans: spans)

    XCTAssertEqual(nav.headings.map { item.getChapter(at: $0.time)?.relativePath }, ["Book/a.mp3", "Book/b.mp3"])
    XCTAssertEqual(nav.pages.map { item.getChapter(at: $0.time)?.relativePath }, ["Book/b.mp3"])
    // The book's own start has nothing before it and stays at 0
    XCTAssertEqual(nav.headings.first?.time, 0)
  }

  func testReducedCompatibilityComesFromTheBook() {
    XCTAssertFalse(book().hasReducedCompatibility)
    let issue = DAISYNavigation.CompatibilityIssue(kind: .gap, file: "a.mp3", offset: 3, amount: 2)
    XCTAssertTrue(book(issues: [issue]).hasReducedCompatibility)
  }

  // MARK: - Where the player put the files

  private func chapter(_ path: String, _ start: TimeInterval, _ duration: TimeInterval, offset: TimeInterval = 0) -> Nav.PlacedChapter {
    Nav.PlacedChapter(relativePath: path, start: start, duration: duration, offsetInFile: offset)
  }

  func testEachFileStartsWhereItsFirstChapterSays() {
    let spans = Nav.fileSpans(
      inBookAt: "Shelf/Book",
      chapters: [
        chapter("Shelf/Book/001 - a.mp3", 0, 100),
        // b.mp3 has chapters of its own: the second starts 30 s into the file
        chapter("Shelf/Book/002 - b.mp3", 100, 30),
        chapter("Shelf/Book/002 - b.mp3", 130, 20, offset: 30),
        chapter("Shelf/Book/003 - c.mp3", 150, 200),
      ]
    )

    XCTAssertEqual(spans, [
      Nav.FileSpan(file: "001 - a.mp3", start: 0, duration: 100),
      Nav.FileSpan(file: "002 - b.mp3", start: 100, duration: 50),
      Nav.FileSpan(file: "003 - c.mp3", start: 150, duration: 200),
    ])
  }

  func testAFileWhoseFirstChapterIsntItsStartIsPlacedBack() {
    // Only the second of b.mp3's chapters was kept: the file still starts 30 s before it
    let spans = Nav.fileSpans(inBookAt: "Book", chapters: [chapter("Book/b.mp3", 100, 20, offset: 30)])

    XCTAssertEqual(spans, [Nav.FileSpan(file: "b.mp3", start: 70, duration: 50)])
  }

  func testFilesOutsideTheBookAreLeftOut() {
    let spans = Nav.fileSpans(
      inBookAt: "Book",
      chapters: [
        chapter("Book/a.mp3", 0, 10),
        chapter("Book 2/b.mp3", 10, 10),
        chapter("Book/Extra/c.mp3", 20, 10),
        chapter("Other/d.mp3", 30, 10),
      ]
    )

    XCTAssertEqual(spans.map(\.file), ["a.mp3"])
  }

  func testATrailingSlashOnTheBookIsFine() {
    let spans = Nav.fileSpans(inBookAt: "Book/", chapters: [chapter("Book/a.mp3", 0, 10)])

    XCTAssertEqual(spans.map(\.file), ["a.mp3"])
  }

  // MARK: - Units

  func testUnitsOfferEachLevelThePagesAndBookmarks() {
    let nav = book()

    XCTAssertEqual(nav.levels, [1, 2, 3])
    XCTAssertEqual(
      nav.units,
      [.heading(level: nil), .heading(level: 1), .heading(level: 2), .heading(level: 3), .page, .bookmark]
    )
    XCTAssertEqual(nav.defaultUnit, .heading(level: nil))
  }

  func testOneLevelOffersNoLevelOfItsOwn() {
    let nav = book(headings: [heading(1, "One", "a.mp3", 0), heading(1, "Two", "b.mp3", 0)], pages: [])

    XCTAssertEqual(nav.units, [.heading(level: nil), .bookmark])
  }

  func testABookWithoutHeadingsStartsOnPages() {
    let nav = book(headings: [])

    XCTAssertEqual(nav.units, [.page, .bookmark])
    XCTAssertEqual(nav.defaultUnit, .page)
  }

  func testABookWithNothingMovesByBookmark() {
    let nav = book(headings: [], pages: [])

    XCTAssertEqual(nav.units, [.bookmark])
    XCTAssertEqual(nav.defaultUnit, .bookmark)
  }

  func testARememberedUnitIsKeptOnlyIfTheBookHasIt() {
    let nav = book()

    XCTAssertEqual(nav.unit(restoring: .heading(level: 3)), .heading(level: 3))
    XCTAssertEqual(nav.unit(restoring: .heading(level: 5)), .heading(level: nil))
    XCTAssertEqual(nav.unit(restoring: nil), .heading(level: nil))
    XCTAssertEqual(book(headings: []).unit(restoring: .heading(level: nil)), .page)
  }

  func testUnitsAreStoredAsShortStrings() {
    let units: [Nav.Unit] = [.heading(level: nil), .heading(level: 1), .heading(level: 6), .page, .bookmark]
    for unit in units {
      XCTAssertEqual(Nav.Unit(storageValue: unit.storageValue), unit)
    }
    XCTAssertEqual(Nav.Unit.heading(level: 4).storageValue, "heading4")
    XCTAssertNil(Nav.Unit(storageValue: "heading7"))
    XCTAssertNil(Nav.Unit(storageValue: "heading0"))
    XCTAssertNil(Nav.Unit(storageValue: "headingx"))
    XCTAssertNil(Nav.Unit(storageValue: "chapter"))
  }

  // MARK: - Next

  func testNextSkipsTheHeadingsWhereThePlayheadIs() {
    let landing = book().next(.heading(level: nil), after: 0)

    XCTAssertEqual(landing?.time, 60)
    XCTAssertEqual(labels(landing), ["Chapter 2"])
  }

  func testNextLandsOnEveryHeadingStartingTogether() {
    let landing = book().next(.heading(level: nil), after: 61)

    XCTAssertEqual(landing?.time, 110)
    XCTAssertEqual(labels(landing), ["Part Two", "Chapter 3"])
  }

  func testAPlayheadJustShortOfAMarkCountsAsThere() {
    let landing = book().next(.heading(level: nil), after: 59.6)

    XCTAssertEqual(landing?.time, 110)
  }

  func testNextByLevelOnlyStopsAtThatLevel() {
    let nav = book()

    XCTAssertEqual(labels(nav.next(.heading(level: 1), after: 0)), ["Part Two"])
    XCTAssertEqual(labels(nav.next(.heading(level: 3), after: 0)), ["Section 3.1"])
    XCTAssertEqual(labels(nav.next(.heading(level: 2), after: 60)), ["Chapter 3"])
  }

  func testNextAfterTheLastIsNothing() {
    let nav = book()

    XCTAssertNil(nav.next(.heading(level: nil), after: 350))
    XCTAssertNil(nav.next(.heading(level: 1), after: 110))
    XCTAssertNil(nav.next(.page, after: 300))
  }

  func testNextPage() {
    let nav = book()

    XCTAssertEqual(labels(nav.next(.page, after: 0)), ["1"])
    XCTAssertEqual(labels(nav.next(.page, after: 6)), ["2"])
  }

  func testBookmarksAreTakenInTimeOrder() {
    let bookmarks = [
      Nav.Mark(id: 1, label: "Later", time: 200),
      Nav.Mark(id: 2, label: "Sooner", time: 20),
    ]
    let nav = book()

    XCTAssertEqual(labels(nav.next(.bookmark, after: 0, bookmarks: bookmarks)), ["Sooner"])
    XCTAssertEqual(labels(nav.next(.bookmark, after: 20, bookmarks: bookmarks)), ["Later"])
    XCTAssertNil(nav.next(.bookmark, after: 0))
  }

  // MARK: - Previous

  func testPreviousWellIntoAHeadingGoesToItsStart() {
    let landing = book().previous(.heading(level: nil), before: 65)

    XCTAssertEqual(landing?.time, 60)
    XCTAssertEqual(labels(landing), ["Chapter 2"])
  }

  func testPreviousNearAHeadingsStartGoesToTheOneBefore() {
    let landing = book().previous(.heading(level: nil), before: 62)

    XCTAssertEqual(landing?.time, 0)
    XCTAssertEqual(labels(landing), ["Part One", "Chapter 1"])
  }

  func testPreviousExactlyAtTheThresholdStillGoesBack() {
    let landing = book().previous(.heading(level: nil), before: 63)

    XCTAssertEqual(landing?.time, 0)
  }

  func testPreviousAtTheFirstHeadingIsNothing() {
    let nav = book()

    XCTAssertNil(nav.previous(.heading(level: nil), before: 1))
    XCTAssertNil(nav.previous(.page, before: -1))
  }

  func testPreviousBeforeTheFirstHeadingIsNothing() {
    let nav = book(headings: [heading(1, "One", "a.mp3", 50)], pages: [])

    XCTAssertNil(nav.previous(.heading(level: nil), before: 20))
  }

  func testPreviousRestartLandsOnTheEarliestOfAGroup() {
    let landing = book().previous(.heading(level: nil), before: 115)

    XCTAssertEqual(landing?.time, 110)
    XCTAssertEqual(labels(landing), ["Part Two", "Chapter 3"])
  }

  func testPreviousFromJustIntoAGroupSkipsTheWholeGroup() {
    // Part Two at 110 and Chapter 3 at 110.2 are one place: previous goes to the one before both
    let landing = book().previous(.heading(level: nil), before: 111)

    XCTAssertEqual(landing?.time, 60)
    XCTAssertEqual(labels(landing), ["Chapter 2"])
  }

  func testPreviousByLevel() {
    let nav = book()

    XCTAssertEqual(labels(nav.previous(.heading(level: 1), before: 120)), ["Part Two"])
    XCTAssertEqual(labels(nav.previous(.heading(level: 1), before: 111)), ["Part One"])
    XCTAssertEqual(labels(nav.previous(.heading(level: 2), before: 200)), ["Chapter 3"])
  }

  func testPreviousBookmark() {
    let bookmarks = [Nav.Mark(id: 1, label: "Here", time: 40)]

    XCTAssertEqual(labels(book().previous(.bookmark, before: 90, bookmarks: bookmarks)), ["Here"])
    XCTAssertNil(book().previous(.bookmark, before: 41, bookmarks: bookmarks))
  }

  // MARK: - Where am I

  func testTheCurrentHeadingIsTheLatestStarted() {
    let nav = book()

    XCTAssertEqual(nav.currentHeading(at: 0)?.label, "Chapter 1")
    XCTAssertEqual(nav.currentHeading(at: 90)?.label, "Chapter 2")
    XCTAssertEqual(nav.currentHeading(at: 110.1)?.label, "Chapter 3")
    XCTAssertEqual(nav.currentHeading(at: 349)?.label, "Section 3.1")
  }

  func testNoCurrentHeadingBeforeTheFirst() {
    let nav = book(headings: [heading(1, "One", "a.mp3", 50)], pages: [])

    XCTAssertNil(nav.currentHeading(at: 10))
    XCTAssertEqual(nav.currentHeading(at: 49.8)?.label, "One")
  }

  func testTheCurrentPage() {
    let nav = book()

    XCTAssertEqual(nav.currentPage(at: 3)?.label, "i")
    XCTAssertEqual(nav.currentPage(at: 69)?.label, "1")
    XCTAssertEqual(nav.currentPage(at: 260)?.label, "A-1")
  }

  // MARK: - Go to page

  func testAPageIsFoundByItsLabel() {
    let nav = book()

    XCTAssertEqual(nav.page(matching: "2")?.time, 70)
    XCTAssertEqual(nav.page(matching: " I ")?.label, "i")
    XCTAssertEqual(nav.page(matching: "a-1")?.label, "A-1")
    XCTAssertEqual(nav.page(matching: "Page 3")?.label, "3")
    XCTAssertEqual(nav.page(matching: "p. 3")?.label, "3")
    XCTAssertEqual(nav.page(matching: "010")?.label, "10")
  }

  func testAPageThatIsntThereIsNothing() {
    let nav = book()

    XCTAssertNil(nav.page(matching: "420"))
    XCTAssertNil(nav.page(matching: "iv"))
    XCTAssertNil(nav.page(matching: ""))
    XCTAssertNil(nav.page(matching: "page"))
  }

  func testARepeatedLabelFindsTheFirst() {
    let nav = book(pages: [page("1", "a.mp3", 10), page("1", "c.mp3", 10)])

    XCTAssertEqual(nav.page(matching: "1")?.time, 10)
  }

  func testThePageRangeIsTheNumberedPages() {
    let range = book().pageRange

    XCTAssertEqual(range?.first, "1")
    XCTAssertEqual(range?.last, "10")
  }

  func testThePageRangeWithoutNumberedPagesIsAllOfThem() {
    let nav = book(pages: [page("i", "a.mp3", 0, kind: .front), page("ii", "a.mp3", 9, kind: .front)])

    XCTAssertEqual(nav.pageRange?.first, "i")
    XCTAssertEqual(nav.pageRange?.last, "ii")
    XCTAssertNil(book(pages: []).pageRange)
  }

  func testThePageRangeFollowsTheBooksOwnIds() {
    // A page in a missing file shifts nothing: kinds go by the book's own list
    let nav = book(pages: [
      page("i", "gone.mp3", 0, kind: .front),
      page("1", "a.mp3", 0),
      page("ii", "a.mp3", 9, kind: .front),
      page("2", "a.mp3", 20),
    ])

    XCTAssertEqual(nav.pageRange?.first, "1")
    XCTAssertEqual(nav.pageRange?.last, "2")
  }
}
