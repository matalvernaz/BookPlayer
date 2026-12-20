//
//  DAISYCompatibilityCheck.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// How playing a DAISY book's audio files one after another differs from the book's own clips (fork).
/// The player plays the files straight through; the book may skip, reorder or repeat parts of them.
struct DAISYCompatibilityCheck {
  typealias Clip = DAISYTimeline.Clip

  /// Audio the clips skip over, longer than this, plays anyway when the files play straight through, so
  /// it's reported. Shorter skips are trimmed breaths and pauses.
  static let gapThreshold: TimeInterval = 1.0
  /// A clip that starts this much before the previous one in its file ended goes back in the file. Small
  /// overlaps are rounding in the clip times.
  static let backwardThreshold: TimeInterval = 0.5

  let clips: [Clip]
  let audioFilesInReadingOrder: [String]

  init(timeline: DAISYTimeline) {
    self.clips = timeline.clips
    self.audioFilesInReadingOrder = timeline.audioFilesInReadingOrder
  }

  /// Where file-by-file playback will differ from the clips. Each file is checked on its own:
  /// - audio no clip plays (at its start, between clips, at its end) will be heard anyway: a gap
  /// - clips that go back in a file to audio not heard yet will be heard in file order instead: reordered.
  ///   That's the usual footnote: the book plays the note at its reference, but it was recorded after the
  ///   paragraph, so file by file it comes at the paragraph's end. Every bit is still heard once.
  /// - clips that go back to audio already heard won't be heard twice: repeated
  /// - a file the clips leave and come back to for audio not heard yet plays that part early: revisited.
  ///   Coming back only for audio heard already (CELA plays its legal notice at the start and again
  ///   after the first chapter) is a repeat, not a revisit: file by file nothing moves.
  func issues(audioDuration: (String) -> TimeInterval? = { _ in nil }) -> [DAISYNavigation.CompatibilityIssue] {
    var issues = revisits()

    for file in audioFilesInReadingOrder {
      let fileClips = clips.filter { $0.file == file }
      issues += orderIssues(in: fileClips, file: file)
      issues += gaps(in: fileClips, file: file, duration: audioDuration(file))
    }
    return issues
  }

  /// Each run of clips that comes back to a file played before, when the run reaches audio of that file
  /// not heard yet
  private func revisits() -> [DAISYNavigation.CompatibilityIssue] {
    var issues: [DAISYNavigation.CompatibilityIssue] = []
    var heardByFile: [String: HeardAudio] = [:]
    var runStart = 0
    while runStart < clips.count {
      let file = clips[runStart].file
      var runEnd = runStart
      while runEnd + 1 < clips.count, clips[runEnd + 1].file == file {
        runEnd += 1
      }
      let run = clips[runStart...runEnd]
      if let heard = heardByFile[file], run.contains(where: { !Self.wasHeard($0, in: heard) }) {
        issues.append(.init(kind: .fileRevisited, file: file, offset: clips[runStart].begin, amount: nil))
      }
      for clip in run {
        heardByFile[file, default: HeardAudio()].add(clip)
      }
      runStart = runEnd + 1
    }
    return issues
  }

  /// Whether all of `clip` was heard already, give or take the rounding a book's times carry
  private static func wasHeard(_ clip: Clip, in heard: HeardAudio) -> Bool {
    let length = (clip.end ?? clip.begin) - clip.begin
    return length - heard.amount(of: clip) <= Self.backwardThreshold
  }

  /// Going back in a file: to audio not heard yet (reordered) or to audio already heard (repeated)
  private func orderIssues(in fileClips: [Clip], file: String) -> [DAISYNavigation.CompatibilityIssue] {
    var issues: [DAISYNavigation.CompatibilityIssue] = []
    var heard = HeardAudio()
    var previousEnd: TimeInterval?

    for clip in fileClips {
      let end = clip.end ?? clip.begin
      if let previousEnd, clip.begin < previousEnd - Self.backwardThreshold {
        let alreadyHeard = heard.amount(of: clip)
        if alreadyHeard > Self.backwardThreshold {
          issues.append(.init(kind: .repeated, file: file, offset: clip.begin, amount: alreadyHeard))
        } else {
          issues.append(.init(kind: .reordered, file: file, offset: clip.begin, amount: end - clip.begin))
        }
      }
      heard.add(clip)
      previousEnd = end
    }
    return issues
  }

  /// Stretches of a file no clip covers, longer than the gap threshold
  private func gaps(in fileClips: [Clip], file: String, duration: TimeInterval?) -> [DAISYNavigation.CompatibilityIssue] {
    var issues: [DAISYNavigation.CompatibilityIssue] = []
    let intervals = fileClips.map { (begin: $0.begin, end: $0.end ?? $0.begin) }.sorted { $0.begin < $1.begin }
    var coveredTo: TimeInterval = 0

    for interval in intervals {
      if interval.begin - coveredTo > Self.gapThreshold {
        issues.append(.init(kind: .gap, file: file, offset: coveredTo, amount: interval.begin - coveredTo))
      }
      coveredTo = max(coveredTo, interval.end)
    }
    // A clip without an end ran to the end of the file (that's how its end was filled when unknown)
    let lastClipIsOpen = fileClips.contains { $0.end == nil }
    if let duration, !lastClipIsOpen, duration - coveredTo > Self.gapThreshold {
      issues.append(.init(kind: .gap, file: file, offset: coveredTo, amount: duration - coveredTo))
    }
    return issues
  }
}

/// The parts of one audio file heard so far, kept sorted and merged, so audio heard twice counts once
private struct HeardAudio {
  private var stretches: [(begin: TimeInterval, end: TimeInterval)] = []

  mutating func add(_ clip: DAISYTimeline.Clip) {
    let end = clip.end ?? clip.begin
    guard end > clip.begin else {
      return
    }
    let first = firstIndex(endingAtOrAfter: clip.begin)
    var last = first
    var merged = (begin: clip.begin, end: end)
    while last < stretches.count, stretches[last].begin <= end {
      merged = (min(merged.begin, stretches[last].begin), max(merged.end, stretches[last].end))
      last += 1
    }
    stretches.replaceSubrange(first..<last, with: [merged])
  }

  /// How much of `clip` was heard
  func amount(of clip: DAISYTimeline.Clip) -> TimeInterval {
    let end = clip.end ?? clip.begin
    var total: TimeInterval = 0
    var index = firstIndex(endingAtOrAfter: clip.begin)
    while index < stretches.count, stretches[index].begin < end {
      total += min(end, stretches[index].end) - max(clip.begin, stretches[index].begin)
      index += 1
    }
    return total
  }

  /// The first stretch that ends at or after `time`. Stretches don't overlap, so their ends are in
  /// order too, and a book's clips mostly come in order, so this is usually the last one
  private func firstIndex(endingAtOrAfter time: TimeInterval) -> Int {
    var low = 0
    var high = stretches.count
    while low < high {
      let middle = (low + high) / 2
      if stretches[middle].end < time {
        low = middle + 1
      } else {
        high = middle
      }
    }
    return low
  }
}
