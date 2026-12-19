//
//  DAISYTimeline.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// A DAISY book's audio as its SMIL files lay it out (fork): every clip, in reading order, with the file
/// and the times it plays. Navigation links point at SMIL elements; this turns them into clips, and so
/// into a file and a time. It also says whether playing the audio files one after another plays the book
/// the way the clips do, which is how BookPlayer will play it.
struct DAISYTimeline {
  /// One audio clip
  struct Clip: Equatable {
    /// The audio file, relative to the unpacked root
    var file: String
    var begin: TimeInterval
    /// Nil only when the book doesn't say and the file's length isn't known
    var end: TimeInterval?
    /// The SMIL file it's in
    var smilPath: String
    /// The skippable passage it belongs to, if any
    var skippable: DAISYNavigation.SkippableKind?
    /// Identifies the element that made it skippable, so one passage of several clips stays one passage
    var skippableGroup: Int?
  }

  /// Audio the clips skip over, longer than this, plays anyway when the files play straight through, so
  /// it's reported. Shorter skips are trimmed breaths and pauses.
  static let gapThreshold: TimeInterval = 1.0
  /// A clip that starts this much before the previous one in its file ended goes back in the file. Small
  /// overlaps are rounding in the clip times.
  static let backwardThreshold: TimeInterval = 0.5

  private(set) var clips: [Clip] = []
  private(set) var warnings: [String] = []
  /// The SMIL files in reading order
  let smilOrder: [String]

  private let index: DAISYFileIndex
  private var documents: [String: DAISYMarkupDocument] = [:]
  /// For each SMIL file, each audio element's place among its elements and its clip
  private var audioPlacesBySMIL: [String: [(elementIndex: Int, clipIndex: Int)]] = [:]
  private var clipIndexByElement: [ObjectIdentifier: Int] = [:]
  private var elementIndexByElement: [ObjectIdentifier: Int] = [:]
  private var skippableKinds: [String: DAISYNavigation.SkippableKind]

  /// - Parameters:
  ///   - smilOrder: the SMIL files in reading order, relative to the unpacked root
  ///   - customTestKinds: DAISY 3's custom test ids and what they mark, from the NCX ("pagenum" → page number)
  ///   - audioDuration: a file's length when known, for clips that don't say where they end
  init(
    smilOrder: [String],
    index: DAISYFileIndex,
    customTestKinds: [String: DAISYNavigation.SkippableKind] = [:],
    audioDuration: (String) -> TimeInterval? = { _ in nil }
  ) {
    self.smilOrder = smilOrder
    self.index = index
    self.skippableKinds = customTestKinds
    var nextGroup = 0

    for smilPath in smilOrder {
      guard let data = index.data(at: smilPath) else {
        warnings.append("Couldn't read \(smilPath)")
        continue
      }
      let document = DAISYMarkup.parse(data: data)
      documents[smilPath] = document
      let elements = document.allElements
      var places: [(elementIndex: Int, clipIndex: Int)] = []
      var groupByElement: [ObjectIdentifier: Int] = [:]

      for (elementIndex, element) in elements.enumerated() {
        elementIndexByElement[ObjectIdentifier(element)] = elementIndex
        guard element.localName == "audio" else {
          continue
        }
        guard let src = element.attribute("src"), let resolved = index.resolveFile(src, from: smilPath) else {
          warnings.append("\(smilPath): an audio clip names a file that isn't in the book (\(element.attribute("src") ?? "no file"))")
          continue
        }

        let (begin, end) = clipTimes(of: element, in: smilPath)
        var clip = Clip(file: resolved.path, begin: begin, end: end, smilPath: smilPath, skippable: nil, skippableGroup: nil)
        if let (kind, marker) = skippable(around: element) {
          clip.skippable = kind
          let markerID = ObjectIdentifier(marker)
          if let group = groupByElement[markerID] {
            clip.skippableGroup = group
          } else {
            nextGroup += 1
            groupByElement[markerID] = nextGroup
            clip.skippableGroup = nextGroup
          }
        }

        clipIndexByElement[ObjectIdentifier(element)] = clips.count
        places.append((elementIndex, clips.count))
        clips.append(clip)
      }
      audioPlacesBySMIL[smilPath] = places
    }

    fillMissingEnds(audioDuration: audioDuration)
  }

  /// Where an audio element's clip starts and ends in its file. An unreadable start is the file's start,
  /// and an end before the start is no end, each with a warning
  private mutating func clipTimes(of element: DAISYMarkupElement, in smilPath: String) -> (begin: TimeInterval, end: TimeInterval?) {
    let beginText = element.attribute("clip-begin", "clipbegin")
    let endText = element.attribute("clip-end", "clipend")
    var begin = DAISYClockValue.seconds(from: beginText) ?? 0
    if beginText != nil && DAISYClockValue.seconds(from: beginText) == nil {
      warnings.append("\(smilPath): unreadable clip start \"\(beginText ?? "")\", taken as the start of the file")
      begin = 0
    }
    var end = DAISYClockValue.seconds(from: endText)
    if let readEnd = end, readEnd < begin {
      warnings.append("\(smilPath): a clip ends before it starts (\(beginText ?? "") to \(endText ?? "")), its end is ignored")
      end = nil
    }
    return (begin, end)
  }

  /// A clip without an end runs to the next clip that starts later in the same file, or to the end of the
  /// file. Never dropped: Thorium dropped such clips once and lost a footnote with them.
  private mutating func fillMissingEnds(audioDuration: (String) -> TimeInterval?) {
    for clipIndex in clips.indices where clips[clipIndex].end == nil {
      let clip = clips[clipIndex]
      let next = clips[(clipIndex + 1)...].first { $0.file == clip.file && $0.begin > clip.begin }
      if let next {
        clips[clipIndex].end = next.begin
      } else if let duration = audioDuration(clip.file), duration >= clip.begin {
        clips[clipIndex].end = duration
      }
    }
  }

  /// The skippable kind marked on the element or the par or seq around it, and the element carrying the mark
  private func skippable(around element: DAISYMarkupElement) -> (DAISYNavigation.SkippableKind, DAISYMarkupElement)? {
    var current: DAISYMarkupElement? = element
    while let candidate = current, candidate.localName != "body" {
      // DAISY 2.02: system-required="pagenumber-on" and friends
      if let required = candidate.attribute("system-required") {
        return (DAISYTimeline.kind(forSystemRequired: required), candidate)
      }
      // DAISY 3: customTest="pagenum", an id the NCX's smilCustomTest gives a meaning
      if let test = candidate.attribute("customTest") {
        let firstTest = test.split(separator: " ").first.map(String.init) ?? test
        return (skippableKinds[firstTest] ?? DAISYTimeline.kind(guessedFromTestID: firstTest), candidate)
      }
      current = candidate.parent
    }
    return nil
  }

  static func kind(forSystemRequired value: String) -> DAISYNavigation.SkippableKind {
    switch value.lowercased() {
    case "pagenumber-on":
      return .pageNumber
    case "sidebar-on":
      return .sidebar
    case "prodnote-on":
      return .producerNote
    case "footnote-on":
      return .note
    default:
      return .other
    }
  }

  /// DAISY 3's bookStruct names, as in the NCX's smilCustomTest
  static func kind(forBookStruct value: String) -> DAISYNavigation.SkippableKind {
    switch value.uppercased() {
    case "PAGE_NUMBER":
      return .pageNumber
    case "NOTE":
      return .note
    case "NOTE_REFERENCE":
      return .noteReference
    case "ANNOTATION":
      return .annotation
    case "LINE_NUMBER":
      return .lineNumber
    case "OPTIONAL_SIDEBAR":
      return .sidebar
    case "OPTIONAL_PRODUCER_NOTE":
      return .producerNote
    default:
      return .other
    }
  }

  /// When the NCX doesn't say what a custom test is, its id usually does
  static func kind(guessedFromTestID id: String) -> DAISYNavigation.SkippableKind {
    let lowered = id.lowercased()
    if lowered.contains("page") {
      return .pageNumber
    }
    if lowered.contains("noteref") {
      return .noteReference
    }
    if lowered.contains("note") && lowered.contains("prod") {
      return .producerNote
    }
    if lowered.contains("note") {
      return .note
    }
    if lowered.contains("sidebar") {
      return .sidebar
    }
    if lowered.contains("annot") {
      return .annotation
    }
    if lowered.contains("line") {
      return .lineNumber
    }
    return .other
  }

  // MARK: - Links

  /// The clip a navigation link lands on. A link names an element in a SMIL file: a par, the text inside
  /// one, or an audio element. From a text or nested seq it climbs to the par around it and takes the
  /// par's first audio; a par with no audio (a heading with no recording) takes the next clip in reading
  /// order. A link to a SMIL file with no fragment lands on its first clip.
  func clipIndex(forLink href: String, from documentPath: String) -> Int? {
    guard let target = index.resolveFile(href, from: documentPath) else {
      return nil
    }
    guard let document = documents[target.path] else {
      // The link names a SMIL file that isn't in the reading order, so nothing of it plays
      return nil
    }

    guard let fragment = target.fragment, !fragment.isEmpty else {
      return firstClip(atOrAfterSMIL: target.path)
    }
    guard let element = document.element(withID: fragment) else {
      return nil
    }

    if let clipIndex = clipIndexByElement[ObjectIdentifier(element)] {
      return clipIndex
    }

    let container = element.ancestorOrSelf(named: "par") ?? element
    for audio in container.descendants(named: "audio") {
      if let clipIndex = clipIndexByElement[ObjectIdentifier(audio)] {
        return clipIndex
      }
    }

    // Nothing recorded here: the next clip after it in the same file, then in the files that follow
    let containerIndex = elementIndexByElement[ObjectIdentifier(container)] ?? -1
    if let place = audioPlacesBySMIL[target.path]?.first(where: { $0.elementIndex > containerIndex }) {
      return place.clipIndex
    }
    guard let smilPosition = smilOrder.firstIndex(of: target.path) else {
      return nil
    }
    for laterSMIL in smilOrder[(smilPosition + 1)...] {
      if let first = audioPlacesBySMIL[laterSMIL]?.first {
        return first.clipIndex
      }
    }
    return nil
  }

  private func firstClip(atOrAfterSMIL smilPath: String) -> Int? {
    guard let smilPosition = smilOrder.firstIndex(of: smilPath) else {
      return nil
    }
    for laterSMIL in smilOrder[smilPosition...] {
      if let first = audioPlacesBySMIL[laterSMIL]?.first {
        return first.clipIndex
      }
    }
    return nil
  }

  // MARK: - Audio files and playback

  /// The audio files in the order the book first plays them
  var audioFilesInReadingOrder: [String] {
    var seen = Set<String>()
    var ordered: [String] = []
    for clip in clips where !seen.contains(clip.file) {
      seen.insert(clip.file)
      ordered.append(clip.file)
    }
    return ordered
  }

  /// Skippable passages: the clips of one marked element, joined while they stay in one file
  var skippablePassages: [DAISYNavigation.Skippable] {
    var passages: [DAISYNavigation.Skippable] = []
    var currentGroup: Int?
    for clip in clips {
      guard let kind = clip.skippable, let group = clip.skippableGroup else {
        currentGroup = nil
        continue
      }
      if group == currentGroup, var last = passages.last, last.start.file == clip.file {
        last.end = clip.end ?? last.end
        passages[passages.count - 1] = last
        continue
      }
      passages.append(DAISYNavigation.Skippable(kind: kind, start: DAISYNavigation.Position(file: clip.file, offset: clip.begin), end: clip.end))
      currentGroup = group
    }
    return passages
  }

  /// Where file-by-file playback will differ from the clips. Each file is checked on its own:
  /// - audio no clip plays (at its start, between clips, at its end) will be heard anyway: a gap
  /// - clips that go back in a file to audio not heard yet will be heard in file order instead: reordered.
  ///   That's the usual footnote: the book plays the note at its reference, but it was recorded after the
  ///   paragraph, so file by file it comes at the paragraph's end. Every bit is still heard once.
  /// - clips that go back to audio already heard won't be heard twice: repeated
  /// - a file the clips leave and come back to plays its later part early: revisited
  func compatibilityIssues(audioDuration: (String) -> TimeInterval? = { _ in nil }) -> [DAISYNavigation.CompatibilityIssue] {
    var issues: [DAISYNavigation.CompatibilityIssue] = []

    // Files the clips come back to after playing other files
    var filesPlayed = Set<String>()
    var previousFile: String?
    for clip in clips {
      if clip.file != previousFile {
        if filesPlayed.contains(clip.file) {
          issues.append(.init(kind: .fileRevisited, file: clip.file, offset: clip.begin, amount: nil))
        }
        filesPlayed.insert(clip.file)
        previousFile = clip.file
      }
    }

    for file in audioFilesInReadingOrder {
      let fileClips = clips.filter { $0.file == file }
      issues += orderIssues(in: fileClips, file: file)
      issues += gaps(in: fileClips, file: file, duration: audioDuration(file))
    }
    return issues
  }

  /// Going back in a file: to audio not heard yet (reordered) or to audio already heard (repeated)
  private func orderIssues(in fileClips: [Clip], file: String) -> [DAISYNavigation.CompatibilityIssue] {
    var issues: [DAISYNavigation.CompatibilityIssue] = []
    var heard: [(begin: TimeInterval, end: TimeInterval)] = []
    var previousEnd: TimeInterval?

    for clip in fileClips {
      let end = clip.end ?? clip.begin
      if let previousEnd, clip.begin < previousEnd - DAISYTimeline.backwardThreshold {
        // How much of this clip was heard already
        let alreadyHeard = heard.reduce(0) { total, interval in
          total + max(0, min(end, interval.end) - max(clip.begin, interval.begin))
        }
        if alreadyHeard > DAISYTimeline.backwardThreshold {
          issues.append(.init(kind: .repeated, file: file, offset: clip.begin, amount: alreadyHeard))
        } else {
          issues.append(.init(kind: .reordered, file: file, offset: clip.begin, amount: end - clip.begin))
        }
      }
      heard.append((clip.begin, end))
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
      if interval.begin - coveredTo > DAISYTimeline.gapThreshold {
        issues.append(.init(kind: .gap, file: file, offset: coveredTo, amount: interval.begin - coveredTo))
      }
      coveredTo = max(coveredTo, interval.end)
    }
    // A clip without an end ran to the end of the file (that's how its end was filled when unknown)
    let lastClipIsOpen = fileClips.contains { $0.end == nil }
    if let duration, !lastClipIsOpen, duration - coveredTo > DAISYTimeline.gapThreshold {
      issues.append(.init(kind: .gap, file: file, offset: coveredTo, amount: duration - coveredTo))
    }
    return issues
  }

  /// A clip's start as a navigation position (file paths are still the book's own here)
  func position(ofClip clipIndex: Int) -> DAISYNavigation.Position {
    let clip = clips[clipIndex]
    return DAISYNavigation.Position(file: clip.file, offset: clip.begin)
  }
}
