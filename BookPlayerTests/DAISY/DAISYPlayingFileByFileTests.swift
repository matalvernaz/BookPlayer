//
//  DAISYPlayingFileByFileTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer
@testable import BookPlayerKit

/// Where playing a DAISY book's audio files straight through differs from the book's own clips (fork)
final class DAISYPlayingFileByFileTests: DAISYParsingTestCase {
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

  /// CELA's books play the library's legal notice (a file of its own) at the start, and the whole of it
  /// again after the first chapter. File by file it's heard once, at the start; nothing else moves.
  private let legalNoticeTwice = DAISYFixtures.par("notice", "a.mp3", "0", "10")
    + DAISYFixtures.par("p1", "b.mp3", "0", "5")
    + DAISYFixtures.par("p2", "b.mp3", "5", "9")
    + DAISYFixtures.par("notice2", "a.mp3", "0", "10")

  func testHearingAWholeFileAgainIsARepeatNotARevisit() throws {
    XCTAssertEqual(try issues(legalNoticeTwice), [.init(kind: .repeated, file: "a.mp3", offset: 0, amount: 10)])
  }

  func testARepeatAloneDoesNotReduceCompatibility() throws {
    let files = DAISYFixtures.tinyBook(
      ncc: "<h1><a href=\"s.smil\">One</a></h1>",
      smil: ["s.smil": legalNoticeTwice],
      audio: ["a.mp3", "b.mp3"]
    )
    XCTAssertFalse(try parseOnlyBook(files).navigation.hasReducedCompatibility)
  }

  func testAudioHeardTwiceCountsOnceWhenComingBack() throws {
    // 0 to 10 is heard twice, then the run back goes on to 20: 10 to 20 is new, so it plays early
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "10")
      + DAISYFixtures.par("p2", "a.mp3", "0", "10")
      + DAISYFixtures.par("p3", "b.mp3", "0", "5")
      + DAISYFixtures.par("p4", "a.mp3", "0", "20")
    XCTAssertEqual(try issues(clips), [
      .init(kind: .fileRevisited, file: "a.mp3", offset: 0, amount: nil),
      .init(kind: .repeated, file: "a.mp3", offset: 0, amount: 10),
      .init(kind: .repeated, file: "a.mp3", offset: 0, amount: 10),
    ])
  }

  func testComingBackForAudioNotHeardYetIsStillARevisit() throws {
    // The run back in a.mp3 starts with audio heard already, then goes on past it
    let clips = DAISYFixtures.par("p1", "a.mp3", "0", "10")
      + DAISYFixtures.par("p2", "b.mp3", "0", "5")
      + DAISYFixtures.par("p3", "a.mp3", "0", "10")
      + DAISYFixtures.par("p4", "a.mp3", "10", "15")
    XCTAssertEqual(try issues(clips), [
      .init(kind: .fileRevisited, file: "a.mp3", offset: 0, amount: nil),
      .init(kind: .repeated, file: "a.mp3", offset: 0, amount: 10),
    ])
  }
}
