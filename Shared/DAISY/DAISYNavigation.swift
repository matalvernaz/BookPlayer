//
//  DAISYNavigation.swift
//  BookPlayerKit
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// What a DAISY book's navigation looks like once imported (fork): headings, pages and the other marked
/// places, each as a time in one of the book's audio files. It's written once at import as
/// `.daisy/navigation.json` inside the book's bound folder and read by the player and the library. Kept out
/// of Core Data on purpose: a fork-only model version would collide with upstream's next one.
///
/// Positions are per file, never book times: a file's start in the book is wherever the player's timeline
/// puts it (embedded chapters and all), so they're turned into book times only when the book loads.
public struct DAISYNavigation: Codable, Equatable, Sendable {
  /// The hidden folder inside the book's folder that holds this file and the book's own DAISY files
  public static let directoryName = ".daisy"
  public static let fileName = "navigation.json"
  /// Inside `.daisy`: the book's own files (NCC or OPF and NCX, SMIL, text, images) under their paths in
  /// the package, so the book can be read again later
  public static let bookFilesDirectoryName = "book"
  /// Bumped when the shape changes in a way an older build can't read; an older build then treats the
  /// book as a plain bound book rather than misreading it
  public static let currentFormatVersion = 1

  public enum DAISYVersion: String, Codable, Sendable {
    case daisy202 = "2.02"
    case daisy3 = "3"
  }

  /// A place in the book: an audio file (its name in the book's folder) and a time in it
  public struct Position: Codable, Equatable, Hashable, Sendable {
    public var file: String
    public var offset: TimeInterval

    public init(file: String, offset: TimeInterval) {
      self.file = file
      self.offset = offset
    }
  }

  /// One audio file, in reading order
  public struct AudioFile: Codable, Equatable, Sendable {
    /// Where it was in the book as published, relative to the book's root ("audio/bagw001B.mp3")
    public var originalPath: String
    /// Its name in the book's folder after import ("002 - bagw001B.mp3")
    public var storedName: String

    public init(originalPath: String, storedName: String) {
      self.originalPath = originalPath
      self.storedName = storedName
    }
  }

  public struct Heading: Codable, Equatable, Sendable {
    /// The id in the navigation file (ncc.html or the NCX), for linking back to the book's own files
    public var id: String?
    /// 1 to 6
    public var level: Int
    public var label: String
    public var position: Position

    public init(id: String?, level: Int, label: String, position: Position) {
      self.id = id
      self.level = level
      self.label = label
      self.position = position
    }
  }

  public enum PageKind: String, Codable, Sendable {
    /// Roman-numbered front matter
    case front
    case normal
    /// Anything else the publisher numbered (plates, appendix pages "A-1")
    case special
  }

  public struct Page: Codable, Equatable, Sendable {
    public var id: String?
    public var kind: PageKind
    /// As printed: "42", "iv", "A-1"
    public var label: String
    public var position: Position

    public init(id: String?, kind: PageKind, label: String, position: Position) {
      self.id = id
      self.kind = kind
      self.label = label
      self.position = position
    }
  }

  /// The kinds of passage a DAISY player lets you skip
  public enum SkippableKind: String, Codable, Sendable {
    case pageNumber
    case sidebar
    case producerNote
    case noteReference
    case note
    case annotation
    case lineNumber
    case other
  }

  /// A passage that can be skipped. Recorded at import; nothing skips them yet.
  public struct Skippable: Codable, Equatable, Sendable {
    public var kind: SkippableKind
    public var start: Position
    /// The end in the same file, when the book says where it ends
    public var end: TimeInterval?

    public init(kind: SkippableKind, start: Position, end: TimeInterval?) {
      self.kind = kind
      self.start = start
      self.end = end
    }
  }

  /// Why playing the audio files one after another won't play the book exactly as its timeline says
  public struct CompatibilityIssue: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
      /// The book skips part of a file, which plays anyway
      case gap
      /// The book plays part of a file earlier than it was recorded (a note at its reference); file by
      /// file it's heard where it was recorded. Nothing is lost.
      case reordered
      /// The book plays part of a file twice; file by file it's heard once
      case repeated
      /// The book leaves a file and comes back to it later, so the later part plays early
      case fileRevisited
    }

    public var kind: Kind
    public var file: String
    /// Where in the file it happens
    public var offset: TimeInterval
    /// How much audio it concerns, in seconds, when that's known
    public var amount: TimeInterval?

    public init(kind: Kind, file: String, offset: TimeInterval, amount: TimeInterval?) {
      self.kind = kind
      self.file = file
      self.offset = offset
      self.amount = amount
    }
  }

  /// Volume n of m, for books split across CDs
  public struct SetInfo: Codable, Equatable, Sendable {
    public var volume: Int
    public var volumeCount: Int

    public init(volume: Int, volumeCount: Int) {
      self.volume = volume
      self.volumeCount = volumeCount
    }
  }

  public var formatVersion: Int
  public var daisyVersion: DAISYVersion
  /// As the book declares it: audioFullText, audioNcc, audioOnly and so on
  public var multimediaType: String?
  public var title: String?
  public var authors: [String]
  public var narrators: [String]
  public var publisher: String?
  public var language: String?
  /// dc:identifier (DAISY 2.02) or dtb:uid (DAISY 3)
  public var identifier: String?
  public var setInfo: SetInfo?
  /// The book's own figure, which may not match the audio
  public var totalTime: TimeInterval?
  /// Every audio file the timeline uses, in reading order
  public var audioFiles: [AudioFile]
  public var headings: [Heading]
  public var pages: [Page]
  public var skippables: [Skippable]
  /// Empty when the files play the book straight through
  public var compatibilityIssues: [CompatibilityIssue]
  /// What the import noticed and worked around, in plain English, for diagnosis
  public var warnings: [String]

  public init(
    formatVersion: Int = DAISYNavigation.currentFormatVersion,
    daisyVersion: DAISYVersion,
    multimediaType: String? = nil,
    title: String? = nil,
    authors: [String] = [],
    narrators: [String] = [],
    publisher: String? = nil,
    language: String? = nil,
    identifier: String? = nil,
    setInfo: SetInfo? = nil,
    totalTime: TimeInterval? = nil,
    audioFiles: [AudioFile] = [],
    headings: [Heading] = [],
    pages: [Page] = [],
    skippables: [Skippable] = [],
    compatibilityIssues: [CompatibilityIssue] = [],
    warnings: [String] = []
  ) {
    self.formatVersion = formatVersion
    self.daisyVersion = daisyVersion
    self.multimediaType = multimediaType
    self.title = title
    self.authors = authors
    self.narrators = narrators
    self.publisher = publisher
    self.language = language
    self.identifier = identifier
    self.setInfo = setInfo
    self.totalTime = totalTime
    self.audioFiles = audioFiles
    self.headings = headings
    self.pages = pages
    self.skippables = skippables
    self.compatibilityIssues = compatibilityIssues
    self.warnings = warnings
  }

  /// Whether playing file by file differs from the book's own timeline in a way a listener would notice
  /// (shown as a lasting notice): a passage out of place, or one the book leaves out. A repeat alone
  /// doesn't count: the files play it once and nothing else moves (CELA's books repeat their legal notice)
  public var hasReducedCompatibility: Bool {
    compatibilityIssues.contains { $0.kind != .repeated }
  }

  /// The stored file names in reading order, which is the bound book's order
  public var readingOrder: [String] {
    audioFiles.map(\.storedName)
  }

  /// Each audio file's title in the library, by stored name: the heading it starts with, or else the
  /// heading playing when it starts, worded by `continued` ("Chapter 3, continued"). A file before the
  /// book's first heading has no entry (the library titles it, see `LibraryService.daisyFileTitle`).
  /// - Parameter startTolerance: a heading this close to a file's start counts as its first words
  public func fileTitles(startTolerance: TimeInterval = 1, continued: (String) -> String) -> [String: String] {
    let fileIndexes = Dictionary(readingOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    let named = headings.filter { !$0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var titles: [String: String] = [:]

    for (fileIndex, file) in readingOrder.enumerated() {
      if let opening = named.first(where: { $0.position.file == file && $0.position.offset <= startTolerance }) {
        titles[file] = opening.label
        continue
      }

      // The latest heading in an earlier file; on a tie, the later one in the book's own list
      var playing: (heading: Heading, fileIndex: Int)?
      for heading in named {
        guard let headingFileIndex = fileIndexes[heading.position.file], headingFileIndex < fileIndex else {
          continue
        }
        if let current = playing {
          let isLater = headingFileIndex > current.fileIndex
            || (headingFileIndex == current.fileIndex && heading.position.offset >= current.heading.position.offset)
          if !isLater {
            continue
          }
        }
        playing = (heading, headingFileIndex)
      }
      if let playing {
        titles[file] = continued(playing.heading.label)
      }
    }
    return titles
  }

  /// The same navigation with every position's file renamed: positions are made with the book's own
  /// paths and given the stored names once the import has picked them. A file missing from the map keeps
  /// its name.
  public func renamingFiles(_ newNames: [String: String]) -> DAISYNavigation {
    func rename(_ position: Position) -> Position {
      Position(file: newNames[position.file] ?? position.file, offset: position.offset)
    }

    var renamed = self
    renamed.audioFiles = audioFiles.map { file in
      AudioFile(originalPath: file.originalPath, storedName: newNames[file.storedName] ?? file.storedName)
    }
    renamed.headings = headings.map { heading in
      Heading(id: heading.id, level: heading.level, label: heading.label, position: rename(heading.position))
    }
    renamed.pages = pages.map { page in
      Page(id: page.id, kind: page.kind, label: page.label, position: rename(page.position))
    }
    renamed.skippables = skippables.map { skippable in
      Skippable(kind: skippable.kind, start: rename(skippable.start), end: skippable.end)
    }
    renamed.compatibilityIssues = compatibilityIssues.map { issue in
      CompatibilityIssue(kind: issue.kind, file: newNames[issue.file] ?? issue.file, offset: issue.offset, amount: issue.amount)
    }
    return renamed
  }

  // MARK: - Files

  public static func directory(inBookFolder folder: URL) -> URL {
    folder.appendingPathComponent(directoryName, isDirectory: true)
  }

  public static func fileURL(inBookFolder folder: URL) -> URL {
    directory(inBookFolder: folder).appendingPathComponent(fileName, isDirectory: false)
  }

  /// Whether a folder holds a DAISY book's navigation, without reading it
  public static func exists(inBookFolder folder: URL, fileManager: FileManager = .default) -> Bool {
    fileManager.fileExists(atPath: fileURL(inBookFolder: folder).path)
  }

  /// The navigation saved in a book's folder. Nil when there isn't any, it can't be read, or a newer
  /// build wrote it in a shape this one doesn't know.
  public static func load(fromBookFolder folder: URL) -> DAISYNavigation? {
    guard let data = try? Data(contentsOf: fileURL(inBookFolder: folder)) else {
      return nil
    }
    guard let navigation = try? JSONDecoder().decode(DAISYNavigation.self, from: data) else {
      return nil
    }
    guard navigation.formatVersion <= currentFormatVersion else {
      return nil
    }
    return navigation
  }

  /// Writes the navigation into a book's folder, creating `.daisy` if needed. Atomic, so a reader never
  /// sees half a file.
  public func write(toBookFolder folder: URL, fileManager: FileManager = .default) throws {
    let directory = DAISYNavigation.directory(inBookFolder: folder)
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(self)
    try data.write(to: DAISYNavigation.fileURL(inBookFolder: folder), options: .atomic)
  }
}
