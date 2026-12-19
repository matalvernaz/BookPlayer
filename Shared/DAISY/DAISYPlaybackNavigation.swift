//
//  DAISYPlaybackNavigation.swift
//  BookPlayerKit
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// A DAISY book's headings and pages as times in the loaded book (fork), and moving between them the way
/// DAISY players do: by heading (any, or one level), by page, or by bookmark.
///
/// Built when the book loads, from its navigation and where the player put each of its files. A heading or
/// page whose file isn't in the loaded book (the file was deleted) is left out.
public struct DAISYPlaybackNavigation: Equatable, Sendable {
  /// Where the player put one audio file: its start in the book and how long it plays
  public struct FileSpan: Equatable, Sendable {
    /// The file's name in the book's folder, as the navigation names it
    public var file: String
    public var start: TimeInterval
    public var duration: TimeInterval

    public init(file: String, start: TimeInterval, duration: TimeInterval) {
      self.file = file
      self.start = start
      self.duration = duration
    }
  }

  /// One of the loaded book's chapters, as the player placed it
  public struct PlacedChapter: Equatable, Sendable {
    /// The chapter's file, relative to the library's folder ("Book/003 - b.mp3")
    public var relativePath: String
    /// In the book
    public var start: TimeInterval
    public var duration: TimeInterval
    /// Where the chapter starts in its file, for a file with chapters of its own
    public var offsetInFile: TimeInterval

    public init(relativePath: String, start: TimeInterval, duration: TimeInterval, offsetInFile: TimeInterval) {
      self.relativePath = relativePath
      self.start = start
      self.duration = duration
      self.offsetInFile = offsetInFile
    }
  }

  /// Where the player put each of the book's own files: a bound book's chapters are its files, or the
  /// chapters inside them, one after another. Files outside the book's folder are left out.
  /// - Parameter bookPath: the bound book's folder, relative to the library's folder
  public static func fileSpans(inBookAt bookPath: String, chapters: [PlacedChapter]) -> [FileSpan] {
    let prefix = bookPath.hasSuffix("/") ? bookPath : bookPath + "/"
    var order: [String] = []
    var starts: [String: TimeInterval] = [:]
    var ends: [String: TimeInterval] = [:]

    for chapter in chapters {
      guard chapter.relativePath.hasPrefix(prefix) else {
        continue
      }
      let file = String(chapter.relativePath.dropFirst(prefix.count))
      guard !file.isEmpty, !file.contains("/") else {
        continue
      }
      if starts[file] == nil {
        order.append(file)
        starts[file] = chapter.start - chapter.offsetInFile
      }
      ends[file] = max(ends[file] ?? 0, chapter.start + chapter.duration)
    }

    return order.compactMap { file in
      guard let start = starts[file], let end = ends[file] else {
        return nil
      }
      return FileSpan(file: file, start: start, duration: max(0, end - start))
    }
  }

  /// A heading, page or bookmark at a time in the book
  public struct Mark: Equatable, Hashable, Sendable, Identifiable {
    /// Unique among marks of its kind: the place in the book's own list
    public var id: Int
    public var label: String
    public var time: TimeInterval
    /// 1 to 6 for a heading, nil otherwise
    public var level: Int?

    public init(id: Int, label: String, time: TimeInterval, level: Int? = nil) {
      self.id = id
      self.label = label
      self.time = time
      self.level = level
    }
  }

  /// What previous and next move by
  public enum Unit: Hashable, Codable, Sendable {
    /// Any heading when the level is nil, else only headings of that level
    case heading(level: Int?)
    case page
    case bookmark

    /// Kept per book as a short string, so a stored value survives the enum changing shape
    public var storageValue: String {
      switch self {
      case .heading(let level?): return "heading\(level)"
      case .heading(nil): return "heading"
      case .page: return "page"
      case .bookmark: return "bookmark"
      }
    }

    public init?(storageValue: String) {
      switch storageValue {
      case "heading": self = .heading(level: nil)
      case "page": self = .page
      case "bookmark": self = .bookmark
      default:
        guard storageValue.hasPrefix("heading"),
          let level = Int(storageValue.dropFirst("heading".count)),
          (1...6).contains(level)
        else {
          return nil
        }
        self = .heading(level: level)
      }
    }
  }

  /// Where a move landed: the time, and every mark of the unit there (a part and its first chapter often
  /// start together, and both are said)
  public struct Landing: Equatable, Sendable {
    public var time: TimeInterval
    public var marks: [Mark]

    public init(time: TimeInterval, marks: [Mark]) {
      self.time = time
      self.marks = marks
    }
  }

  /// Marks this close count as the same place, and a playhead this close past a mark is at it: a seek
  /// lands near its target, not on it
  public static let tolerance: TimeInterval = 0.5
  /// Further than this into a heading or page, previous goes back to its start instead of the one before,
  /// like the previous chapter button
  public static let restartThreshold: TimeInterval = 3
  /// How far past a later file's start its places go (see `init`): far beyond the player's rounding
  /// (0.00001 s), far below anything heard
  public static let fileStartMargin: TimeInterval = 0.001

  /// In the book's own order, which is also the Contents order
  public let headings: [Mark]
  /// In the book's own order
  public let pages: [Mark]
  /// The book plays file by file, which isn't exactly its own timeline
  public let hasReducedCompatibility: Bool

  public init(navigation: DAISYNavigation, fileSpans: [FileSpan]) {
    var spans: [String: FileSpan] = [:]
    for span in fileSpans where spans[span.file] == nil {
      spans[span.file] = span
    }

    func time(of position: DAISYNavigation.Position) -> TimeInterval? {
      guard let span = spans[position.file] else {
        return nil
      }
      /// A place at a later file's very start goes a hair inside it: the player cuts each chapter's start
      /// to 5 decimals but not the end of the one before, so that end can run past the start, and a jump to
      /// exactly the start lands at the end of the previous file
      let earliest = span.start > 0 ? Self.fileStartMargin : 0
      /// The book's times can run past the audio a little (rounded durations, a last clip's end)
      let offset = min(max(earliest, position.offset), span.duration)
      return span.start + offset
    }

    var headings: [Mark] = []
    for (index, heading) in navigation.headings.enumerated() {
      guard let time = time(of: heading.position) else {
        continue
      }
      let label = heading.label.trimmingCharacters(in: .whitespacesAndNewlines)
      headings.append(Mark(id: index, label: label, time: time, level: min(max(heading.level, 1), 6)))
    }

    var pages: [Mark] = []
    for (index, page) in navigation.pages.enumerated() {
      guard let time = time(of: page.position) else {
        continue
      }
      let label = page.label.trimmingCharacters(in: .whitespacesAndNewlines)
      pages.append(Mark(id: index, label: label, time: time))
    }

    self.headings = headings
    self.pages = pages
    self.headingsInTimeOrder = Self.inTimeOrder(headings)
    self.pagesInTimeOrder = Self.inTimeOrder(pages)
    self.hasReducedCompatibility = navigation.hasReducedCompatibility
    self.pageKinds = Dictionary(
      navigation.pages.enumerated().map { ($0.offset, $0.element.kind) },
      uniquingKeysWith: { first, _ in first }
    )
  }

  /// Each page's kind by its id, for the page range
  private let pageKinds: [Int: DAISYNavigation.PageKind]
  /// Sorted once: the current heading and page are looked up on every tick of the player
  private let headingsInTimeOrder: [Mark]
  private let pagesInTimeOrder: [Mark]

  /// The heading levels the book has, lowest first
  public var levels: [Int] {
    Array(Set(headings.compactMap(\.level))).sorted()
  }

  /// What previous and next can move by in this book: any heading, each level when there's more than one,
  /// pages when there are any, and bookmarks
  public var units: [Unit] {
    var units: [Unit] = []
    if !headings.isEmpty {
      units.append(.heading(level: nil))
      let levels = levels
      if levels.count > 1 {
        units.append(contentsOf: levels.map { Unit.heading(level: $0) })
      }
    }
    if !pages.isEmpty {
      units.append(.page)
    }
    units.append(.bookmark)
    return units
  }

  /// The unit to start a book on: any heading, or pages in a book without headings
  public var defaultUnit: Unit {
    units[0]
  }

  /// A remembered unit if the book still has it, else the default
  public func unit(restoring stored: Unit?) -> Unit {
    guard let stored, units.contains(stored) else {
      return defaultUnit
    }
    return stored
  }

  /// The marks a unit moves between, in time order
  /// - Parameter bookmarks: the book's bookmarks, used by `.bookmark`
  public func marks(for unit: Unit, bookmarks: [Mark] = []) -> [Mark] {
    switch unit {
    case .heading(nil):
      return headingsInTimeOrder
    case .heading(let level?):
      return headingsInTimeOrder.filter { $0.level == level }
    case .page:
      return pagesInTimeOrder
    case .bookmark:
      return Self.inTimeOrder(bookmarks)
    }
  }

  /// The first place after `time` with a mark of the unit, nil at the last one
  public func next(_ unit: Unit, after time: TimeInterval, bookmarks: [Mark] = []) -> Landing? {
    let marks = marks(for: unit, bookmarks: bookmarks)
    guard let first = marks.first(where: { $0.time > time + Self.tolerance }) else {
      return nil
    }
    return landing(at: first.time, in: marks)
  }

  /// The start of the current mark of the unit when the playhead is well into it, else the one before.
  /// Nil before the first.
  public func previous(_ unit: Unit, before time: TimeInterval, bookmarks: [Mark] = []) -> Landing? {
    let marks = marks(for: unit, bookmarks: bookmarks)
    guard let current = marks.last(where: { $0.time <= time + Self.tolerance }) else {
      return nil
    }
    if time - current.time > Self.restartThreshold {
      return landing(at: current.time, in: marks)
    }
    guard let earlier = marks.last(where: { $0.time < current.time - Self.tolerance }) else {
      return nil
    }
    return landing(at: earlier.time, in: marks)
  }

  /// The heading being read at `time`: the latest one started, and of those starting together the last
  /// in the book (the chapter, not the part it opens)
  public func currentHeading(at time: TimeInterval) -> Mark? {
    Self.current(inTimeOrder: headingsInTimeOrder, at: time)
  }

  public func currentPage(at time: TimeInterval) -> Mark? {
    Self.current(inTimeOrder: pagesInTimeOrder, at: time)
  }

  /// The page someone asked for: its label as printed ("42", "iv", "A-1"), ignoring case, spacing and a
  /// leading "page", and leading zeros in a number. The first in the book when labels repeat.
  public func page(matching input: String) -> Mark? {
    var wanted = Self.normalizedPageLabel(input)
    for prefix in ["page ", "p. ", "p "] where wanted.hasPrefix(prefix) {
      wanted = String(wanted.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
      break
    }
    guard !wanted.isEmpty else {
      return nil
    }
    if let exact = pages.first(where: { Self.normalizedPageLabel($0.label) == wanted }) {
      return exact
    }
    guard let number = Int(wanted) else {
      return nil
    }
    return pages.first { Int(Self.normalizedPageLabel($0.label)) == number }
  }

  /// The first and last page labels to tell someone, for "pages run 1 to 310": the numbered pages when the
  /// book has them, else all of them. Nil without pages.
  public var pageRange: (first: String, last: String)? {
    let normal = pages.filter { pageKinds[$0.id] == .normal }
    let shown = normal.isEmpty ? pages : normal
    guard let first = shown.first, let last = shown.last else {
      return nil
    }
    return (first.label, last.label)
  }

  // MARK: - Helpers

  /// Lands on the earliest of the marks together at `time`
  private func landing(at time: TimeInterval, in marks: [Mark]) -> Landing {
    let together = marks.filter { abs($0.time - time) <= Self.tolerance }
    return Landing(time: together.map(\.time).min() ?? time, marks: together)
  }

  private static func current(inTimeOrder marks: [Mark], at time: TimeInterval) -> Mark? {
    marks.last { $0.time <= time + tolerance }
  }

  /// By time, keeping the book's order for marks at the same time
  private static func inTimeOrder(_ marks: [Mark]) -> [Mark] {
    marks.enumerated()
      .sorted { lhs, rhs in
        lhs.element.time == rhs.element.time ? lhs.offset < rhs.offset : lhs.element.time < rhs.element.time
      }
      .map(\.element)
  }

  private static func normalizedPageLabel(_ label: String) -> String {
    label
      .lowercased()
      .split(whereSeparator: \.isWhitespace)
      .joined(separator: " ")
  }
}

extension DAISYPlaybackNavigation.Landing {
  /// The labels to say, in the book's order, with blank ones left out
  public var labels: [String] {
    marks.map(\.label).filter { !$0.isEmpty }
  }
}
