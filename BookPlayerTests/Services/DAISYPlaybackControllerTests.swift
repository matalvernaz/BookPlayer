//
//  DAISYPlaybackControllerTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Combine
import Foundation
import XCTest

@testable import BookPlayer
@testable import BookPlayerKit

/// Following the playing DAISY book and moving through it (fork), including the remote's next and
/// previous track, which fall back to skipping for every other book
@MainActor
final class DAISYPlaybackControllerTests: XCTestCase {
  private var sut: DAISYPlaybackController!
  private var items: PassthroughSubject<PlayableItem?, Never>!
  /// The player's item right now: set the moment an item is sent, as the player's own property is,
  /// while the controller hears of it a moment later
  private var livePath: String?
  private var liveWatch: AnyCancellable?
  private var ticks: PassthroughSubject<Void, Never>!
  private var time: TimeInterval?
  private var jumps: [(time: TimeInterval, recordBookmark: Bool)] = []
  private var announcements: [String] = []
  private var bookmarks: [SimpleBookmark] = []
  private var navigations: [String: DAISYNavigation] = [:]
  private var loadedFolders: [URL] = []
  private var defaults: UserDefaults!
  private let suiteName = "DAISYPlaybackControllerTests"

  override func setUp() {
    super.setUp()
    UserDefaults().removePersistentDomain(forName: suiteName)
    defaults = UserDefaults(suiteName: suiteName)
    items = PassthroughSubject()
    livePath = nil
    liveWatch = items.sink { [unowned self] in self.livePath = $0?.relativePath }
    ticks = PassthroughSubject()
    time = 0
    jumps = []
    announcements = []
    bookmarks = []
    navigations = [:]
    loadedFolders = []
    sut = DAISYPlaybackController()
    sut.setup(dependencies: dependencies())
  }

  override func tearDown() {
    sut = nil
    liveWatch = nil
    UserDefaults().removePersistentDomain(forName: suiteName)
    super.tearDown()
  }

  private func dependencies(
    loadNavigation: ((URL) async -> DAISYNavigation?)? = nil
  ) -> DAISYPlaybackController.Dependencies {
    .init(
      currentItem: items.eraseToAnyPublisher(),
      currentItemPath: { [unowned self] in self.livePath },
      ticks: ticks.eraseToAnyPublisher(),
      currentTime: { [unowned self] in self.time },
      jump: { [unowned self] time, recordBookmark in
        self.jumps.append((time, recordBookmark))
        self.time = time
      },
      bookmarks: { [unowned self] _ in self.bookmarks },
      loadNavigation: loadNavigation ?? { [unowned self] folder in
        self.loadedFolders.append(folder)
        return self.navigations[folder.lastPathComponent]
      },
      processedFolder: { URL(fileURLWithPath: "/Processed", isDirectory: true) },
      announce: { [unowned self] in self.announcements.append($0) },
      defaults: defaults
    )
  }

  // MARK: - Fixtures

  /// A bound book of two files: a.mp3 0-100 and b.mp3 100-200 (a.mp3's length can be changed)
  private func boundItem(
    _ name: String = "Tiny",
    uuid: String = "uuid-tiny",
    isBound: Bool = true,
    firstFileDuration: TimeInterval = 100
  ) -> PlayableItem {
    let chapters = [
      PlayableChapter(
        title: "a", author: "", start: 0, duration: firstFileDuration, relativePath: "\(name)/a.mp3",
        remoteURL: nil, externalURL: nil, index: 1
      ),
      PlayableChapter(
        title: "b", author: "", start: firstFileDuration, duration: 100, relativePath: "\(name)/b.mp3",
        remoteURL: nil, externalURL: nil, index: 2
      ),
    ]
    return PlayableItem(
      title: name, author: "", chapters: chapters, currentTime: 0, duration: firstFileDuration + 100, relativePath: name,
      uuid: uuid, parentFolder: nil, percentCompleted: 0, lastPlayDate: nil, isFinished: false,
      isBoundBook: isBound
    )
  }

  private func navigation() -> DAISYNavigation {
    DAISYNavigation(
      daisyVersion: .daisy202,
      audioFiles: [
        .init(originalPath: "a.mp3", storedName: "a.mp3"),
        .init(originalPath: "b.mp3", storedName: "b.mp3"),
      ],
      headings: [
        .init(id: nil, level: 1, label: "Chapter 1", position: .init(file: "a.mp3", offset: 0)),
        .init(id: nil, level: 2, label: "Section 1.1", position: .init(file: "a.mp3", offset: 40)),
        .init(id: nil, level: 1, label: "Chapter 2", position: .init(file: "b.mp3", offset: 0)),
      ],
      pages: [
        .init(id: nil, kind: .normal, label: "1", position: .init(file: "a.mp3", offset: 0)),
        .init(id: nil, kind: .normal, label: "2", position: .init(file: "a.mp3", offset: 70)),
        .init(id: nil, kind: .normal, label: "3", position: .init(file: "b.mp3", offset: 30)),
      ]
    )
  }

  private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
    for _ in 0..<200 where !condition() {
      try? await Task.sleep(nanoseconds: 10_000_000)
    }
    XCTAssertTrue(condition(), "timed out", file: file, line: line)
  }

  /// Plays the DAISY fixture and waits for its navigation
  private func playDAISYBook() async {
    navigations["Tiny"] = navigation()
    items.send(boundItem())
    await waitUntil { sut.isActive }
  }

  // MARK: - Following the player

  func testABoundDAISYBookIsPlacedOnTheTimeline() async {
    await playDAISYBook()

    XCTAssertEqual(loadedFolders.map(\.path), ["/Processed/Tiny"])
    XCTAssertEqual(sut.book?.uuid, "uuid-tiny")
    XCTAssertEqual(sut.book?.navigation.headings.map(\.time), [0, 40, 100 + DAISYPlaybackNavigation.fileStartMargin])
    XCTAssertEqual(sut.book?.navigation.pages.map(\.time), [0, 70, 130])
    XCTAssertEqual(sut.unit, .heading(level: nil))
    XCTAssertEqual(sut.currentHeading?.label, "Chapter 1")
  }

  func testABookThatIsntBoundIsntRead() async {
    navigations["Tiny"] = navigation()
    items.send(boundItem(isBound: false))
    try? await Task.sleep(nanoseconds: 50_000_000)

    XCTAssertFalse(sut.isActive)
    XCTAssertTrue(loadedFolders.isEmpty)
  }

  func testABoundBookWithoutNavigationIsntDAISY() async {
    items.send(boundItem())
    await waitUntil { !loadedFolders.isEmpty }
    try? await Task.sleep(nanoseconds: 20_000_000)

    XCTAssertFalse(sut.isActive)
  }

  func testAnotherBookStopsFollowingTheFirst() async {
    await playDAISYBook()

    items.send(nil)
    await waitUntil { !sut.isActive }

    XCTAssertNil(sut.currentHeading)
    XCTAssertNil(sut.currentPage)
  }

  func testANavigationReadAfterTheBookChangedIsDropped() async {
    var release: CheckedContinuation<Void, Never>?
    let navigation = navigation()
    sut.setup(dependencies: dependencies(loadNavigation: { _ in
      await withCheckedContinuation { release = $0 }
      return navigation
    }))

    items.send(boundItem())
    await waitUntil { release != nil }
    items.send(nil)
    try? await Task.sleep(nanoseconds: 20_000_000)
    release?.resume()
    try? await Task.sleep(nanoseconds: 50_000_000)

    XCTAssertFalse(sut.isActive)
  }

  /// The player moved on while the navigation was being read, and the news hasn't reached the controller
  func testANavigationReadAfterThePlayerMovedOnIsDropped() async {
    let navigation = navigation()
    sut.setup(dependencies: dependencies(loadNavigation: { [unowned self] _ in
      self.livePath = "Other"
      return navigation
    }))

    items.send(boundItem())
    try? await Task.sleep(nanoseconds: 100_000_000)

    XCTAssertFalse(sut.isActive)
  }

  /// A remote command in the moment between the player loading another book and the controller hearing of
  /// it: the new book skips as before, never moved by the old book's marks
  func testATrackCommandBeforeTheNewsOfAnotherBookSkipsAsBefore() async {
    await playDAISYBook()
    var skipped = false

    items.send(boundItem("Plain", uuid: "uuid-plain", isBound: false))
    sut.nextTrack { skipped = true }

    XCTAssertTrue(skipped)
    XCTAssertTrue(jumps.isEmpty)
    XCTAssertTrue(announcements.isEmpty)
  }

  /// Nor do the rotors, Contents or Go to page in that moment
  func testNothingElseMovesTheNewBookByTheOldOnesMarks() async throws {
    await playDAISYBook()
    let mark = try XCTUnwrap(sut.book?.navigation.headings.last)

    items.send(boundItem("Plain", uuid: "uuid-plain", isBound: false))

    XCTAssertNil(sut.move(by: .heading(level: nil), forward: true))
    sut.jump(to: mark)
    XCTAssertNil(sut.goToPage("2"))
    XCTAssertTrue(jumps.isEmpty)
  }

  /// The same book reloaded (its first file now longer) while its navigation was still being read: the
  /// read for the reload wins, whichever finishes last
  func testAReloadOfTheSameBookKeepsTheNewerTimeline() async {
    var releases: [CheckedContinuation<Void, Never>] = []
    let navigation = navigation()
    sut.setup(dependencies: dependencies(loadNavigation: { _ in
      await withCheckedContinuation { releases.append($0) }
      return navigation
    }))

    items.send(boundItem())
    await waitUntil { releases.count == 1 }
    items.send(boundItem(firstFileDuration: 150))
    await waitUntil { releases.count == 2 }
    releases[1].resume()
    await waitUntil { sut.isActive }
    releases[0].resume()
    try? await Task.sleep(nanoseconds: 50_000_000)

    XCTAssertEqual(sut.book?.navigation.headings.map(\.time), [0, 40, 150 + DAISYPlaybackNavigation.fileStartMargin])
  }

  /// Likewise a tick: the new book's time isn't placed among the old book's headings
  func testATickBeforeTheNewsOfAnotherBookPlacesNothing() async {
    await playDAISYBook()

    items.send(boundItem("Plain", uuid: "uuid-plain", isBound: false))
    time = 50
    sut.refreshPosition()

    XCTAssertEqual(sut.currentHeading?.label, "Chapter 1")
    XCTAssertEqual(sut.currentPage?.label, "1")
  }

  func testTicksKeepTheHeadingAndPageCurrent() async {
    await playDAISYBook()

    time = 75
    ticks.send(())
    await waitUntil { sut.currentPage?.label == "2" }

    XCTAssertEqual(sut.currentHeading?.label, "Section 1.1")
    XCTAssertEqual(sut.positionDescription, "Section 1.1, " + String(format: "daisy_page_title".localized, "2"))
  }

  // MARK: - The remote's next and previous track

  func testNextTrackInADAISYBookGoesToTheNextHeading() async {
    await playDAISYBook()
    var skipped = false

    sut.nextTrack { skipped = true }

    XCTAssertFalse(skipped)
    XCTAssertEqual(jumps.map(\.time), [40])
    XCTAssertEqual(jumps.map(\.recordBookmark), [false])
    XCTAssertEqual(announcements, ["Section 1.1"])
    XCTAssertEqual(sut.currentHeading?.label, "Section 1.1")
  }

  func testPreviousTrackInADAISYBookGoesBack() async {
    await playDAISYBook()
    time = 101
    var skipped = false

    sut.previousTrack { skipped = true }

    XCTAssertFalse(skipped)
    XCTAssertEqual(jumps.map(\.time), [40])
    XCTAssertEqual(announcements, ["Section 1.1"])
  }

  func testNextTrackInAnyOtherBookSkipsAsBefore() async {
    items.send(boundItem(isBound: false))
    try? await Task.sleep(nanoseconds: 20_000_000)
    var skipped = false

    sut.nextTrack { skipped = true }

    XCTAssertTrue(skipped)
    XCTAssertTrue(jumps.isEmpty)
    XCTAssertTrue(announcements.isEmpty)
  }

  func testPreviousTrackInAnyOtherBookSkipsAsBefore() async {
    items.send(boundItem(isBound: false))
    try? await Task.sleep(nanoseconds: 20_000_000)
    var skipped = false

    sut.previousTrack { skipped = true }

    XCTAssertTrue(skipped)
    XCTAssertTrue(jumps.isEmpty)
  }

  func testTrackCommandsWithNothingLoadedSkipAsBefore() {
    var skips = 0

    sut.nextTrack { skips += 1 }
    sut.previousTrack { skips += 1 }

    XCTAssertEqual(skips, 2)
  }

  func testNextTrackFollowsTheChosenUnit() async {
    await playDAISYBook()
    sut.setUnit(.page)

    sut.nextTrack {}

    XCTAssertEqual(jumps.map(\.time), [70])
    XCTAssertEqual(announcements, [String(format: "daisy_page_title".localized, "2")])
  }

  func testNothingFurtherIsSaidAndNothingMoves() async {
    await playDAISYBook()
    time = 150
    var skipped = false

    sut.nextTrack { skipped = true }

    XCTAssertFalse(skipped)
    XCTAssertTrue(jumps.isEmpty)
    XCTAssertEqual(announcements, ["daisy_no_next_heading".localized])
  }

  // MARK: - Units

  func testTheUnitIsRememberedPerBook() async {
    await playDAISYBook()
    sut.setUnit(.heading(level: 2))

    items.send(nil)
    await waitUntil { !sut.isActive }
    navigations["Other"] = navigation()
    items.send(boundItem("Other", uuid: "uuid-other"))
    await waitUntil { sut.isActive }
    XCTAssertEqual(sut.unit, .heading(level: nil))

    items.send(boundItem())
    await waitUntil { sut.book?.uuid == "uuid-tiny" }
    XCTAssertEqual(sut.unit, .heading(level: 2))
  }

  func testAUnitTheBookDoesntHaveIsRefused() async {
    await playDAISYBook()

    sut.setUnit(.heading(level: 4))

    XCTAssertEqual(sut.unit, .heading(level: nil))
  }

  func testCyclingGoesRoundTheUnits() async {
    await playDAISYBook()
    XCTAssertEqual(sut.availableUnits, [.heading(level: nil), .heading(level: 1), .heading(level: 2), .page, .bookmark])

    sut.cycleUnit(forward: false)
    XCTAssertEqual(sut.unit, .bookmark)
    sut.cycleUnit(forward: true)
    XCTAssertEqual(sut.unit, .heading(level: nil))
    sut.cycleUnit(forward: true)
    XCTAssertEqual(sut.unit, .heading(level: 1))
  }

  func testBookmarksAreSaidByTheirNoteOrTime() async {
    await playDAISYBook()
    bookmarks = [
      SimpleBookmark(time: 50, note: "Good bit", type: .user, relativePath: "Tiny", uuid: "uuid-tiny"),
      SimpleBookmark(time: 150, note: "  ", type: .user, relativePath: "Tiny", uuid: "uuid-tiny"),
    ]
    sut.setUnit(.bookmark)

    sut.next()
    sut.next()

    XCTAssertEqual(jumps.map(\.time), [50, 150])
    XCTAssertEqual(
      announcements,
      ["Good bit", String(format: "daisy_bookmark_at".localized, TimeParser.formatTime(150))]
    )
  }

  // MARK: - Contents and go to page

  func testPickingFromContentsPlaysFromThere() async {
    await playDAISYBook()
    let chapter2 = sut.book!.navigation.headings[2]

    sut.jump(to: chapter2)

    XCTAssertEqual(jumps.map(\.time), [100 + DAISYPlaybackNavigation.fileStartMargin])
    XCTAssertEqual(sut.currentHeading?.label, "Chapter 2")
  }

  func testGoToPageKeepsABookmarkOfWhereItWas() async {
    await playDAISYBook()

    let result = sut.goToPage(" 3 ")

    XCTAssertEqual(result, .moved(sut.book!.navigation.pages[2]))
    XCTAssertEqual(jumps.map(\.time), [130])
    XCTAssertEqual(jumps.map(\.recordBookmark), [true])
    XCTAssertEqual(sut.currentPage?.label, "3")
  }

  func testAPageThatIsntThereSaysWhichAre() async {
    await playDAISYBook()

    let result = sut.goToPage("420")

    XCTAssertEqual(result, .notFound(String(format: "daisy_page_not_found_range".localized, "420", "1", "3")))
    XCTAssertTrue(jumps.isEmpty)
  }

  func testGoToPageWithoutADAISYBookDoesNothing() {
    XCTAssertNil(sut.goToPage("3"))
    XCTAssertTrue(jumps.isEmpty)
  }
}
