//
//  DAISYLandingJournal.swift
//  BookPlayerKit
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// How far a DAISY book's arrival in the library got (fork), kept beside its navigation as
/// `.daisy/landing.json`. The import moves the finished book folder into the library in one step and only
/// then makes its library rows, binds it and titles its files. Core Data can't roll that back (a failed
/// save is a deliberate crash), so instead the landing is always finished: a book whose journal isn't
/// complete is picked up by the landing sweep at the next launch, which does whatever's missing. Every
/// step is safe to repeat.
///
/// The journal is written before the book moves in, so it always says where the book came from. The
/// source is removed only once the import says it can go (`releasesSource`); until then it's kept, and an
/// import of the same source again recognizes the book by its folder in the source and its identifier,
/// and doesn't land it twice.
public struct DAISYLandingJournal: Codable, Equatable, Sendable {
  public static let fileName = "landing.json"
  public static let currentFormatVersion = 1
  /// This launch: each journal says which launch landed its book, and the sweep only finishes landings
  /// an earlier launch left, never one an import of this launch is still in the middle of
  public static let currentSession = UUID()

  /// Where the file or folder the book came from lives. Stored relative to its folder, since the app's
  /// container path changes between installs and updates.
  public enum SourceLocation: String, Codable, Sendable {
    case documents
    case sharedFiles
  }

  public struct Source: Codable, Equatable, Sendable {
    public var location: SourceLocation
    public var relativePath: String

    public init(location: SourceLocation, relativePath: String) {
      self.location = location
      self.relativePath = relativePath
    }

    /// The source for a file inside one of the app's import folders; nil for anything else, which isn't
    /// the app's to remove
    public init?(url: URL, documentsFolder: URL, sharedFilesFolder: URL) {
      let path = url.resolvingSymlinksInPath().standardizedFileURL.path
      for (location, folder) in [(SourceLocation.documents, documentsFolder), (.sharedFiles, sharedFilesFolder)] {
        let folderPath = folder.resolvingSymlinksInPath().standardizedFileURL.path
        if path.hasPrefix(folderPath + "/") {
          self.init(location: location, relativePath: String(path.dropFirst(folderPath.count + 1)))
          return
        }
      }
      return nil
    }

    public func url(documentsFolder: URL, sharedFilesFolder: URL) -> URL {
      switch location {
      case .documents:
        return documentsFolder.appendingPathComponent(relativePath)
      case .sharedFiles:
        return sharedFilesFolder.appendingPathComponent(relativePath)
      }
    }
  }

  /// Which file the source was when the book landed: the sweep removes a source only if the file at its
  /// path is still that one, never another put there under the same name since
  public struct SourceFingerprint: Codable, Equatable, Sendable {
    public var fileNumber: UInt64
    public var size: UInt64
    public var modified: TimeInterval

    public init(fileNumber: UInt64, size: UInt64, modified: TimeInterval) {
      self.fileNumber = fileNumber
      self.size = size
      self.modified = modified
    }

    /// The file or folder at `url` now; nil when it isn't there or can't be read
    public init?(of url: URL, fileManager: FileManager = .default) {
      guard
        let attributes = try? fileManager.attributesOfItem(atPath: url.path),
        let fileNumber = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
        let size = (attributes[.size] as? NSNumber)?.uint64Value,
        let modified = attributes[.modificationDate] as? Date
      else {
        return nil
      }
      self.init(fileNumber: fileNumber, size: size, modified: modified.timeIntervalSince1970)
    }

    /// Whether the file at `url` is still this one: same file on disk, same size, untouched since
    public func matches(_ url: URL, fileManager: FileManager = .default) -> Bool {
      guard let now = SourceFingerprint(of: url, fileManager: fileManager) else {
        return false
      }
      return now.fileNumber == fileNumber && now.size == size && abs(now.modified - modified) < 0.001
    }
  }

  public var formatVersion: Int
  /// The app's own file or folder the book was imported from. Nil when it wasn't the app's (a file
  /// picked elsewhere), which is never removed.
  public var source: Source?
  /// The source as it was when the book landed. Without one the sweep never removes the source.
  public var sourceFingerprint: SourceFingerprint?
  /// The book's folder inside its source, "" when the source is the book
  public var bookDirectory: String?
  /// The import is done with the source: every book in it is in, and nothing else of it is still to
  /// come in. The sweep removes the source only then.
  public var releasesSource: Bool
  /// The launch that landed the book
  public var session: UUID?
  /// The library rows exist, the folder is bound and its files are titled and in reading order
  public var isComplete: Bool

  public init(
    source: Source? = nil,
    sourceFingerprint: SourceFingerprint? = nil,
    bookDirectory: String? = nil,
    releasesSource: Bool = false,
    session: UUID? = DAISYLandingJournal.currentSession,
    isComplete: Bool = false
  ) {
    self.formatVersion = DAISYLandingJournal.currentFormatVersion
    self.source = source
    self.sourceFingerprint = sourceFingerprint
    self.bookDirectory = bookDirectory
    self.releasesSource = releasesSource
    self.session = session
    self.isComplete = isComplete
  }

  private enum CodingKeys: String, CodingKey {
    case formatVersion, source, sourceFingerprint, bookDirectory, releasesSource, session, isComplete
  }

  /// A field it doesn't have reads as unknown: never a reason to remove the source
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    formatVersion = try container.decode(Int.self, forKey: .formatVersion)
    source = try container.decodeIfPresent(Source.self, forKey: .source)
    sourceFingerprint = try container.decodeIfPresent(SourceFingerprint.self, forKey: .sourceFingerprint)
    bookDirectory = try container.decodeIfPresent(String.self, forKey: .bookDirectory)
    releasesSource = try container.decodeIfPresent(Bool.self, forKey: .releasesSource) ?? false
    session = try container.decodeIfPresent(UUID.self, forKey: .session)
    isComplete = try container.decode(Bool.self, forKey: .isComplete)
  }

  public static func fileURL(inBookFolder folder: URL) -> URL {
    DAISYNavigation.directory(inBookFolder: folder).appendingPathComponent(fileName, isDirectory: false)
  }

  /// The journal in a book's folder; nil when there's none, it can't be read, or a newer build wrote it
  public static func load(fromBookFolder folder: URL) -> DAISYLandingJournal? {
    guard let data = try? Data(contentsOf: fileURL(inBookFolder: folder)) else {
      return nil
    }
    guard
      let journal = try? JSONDecoder().decode(DAISYLandingJournal.self, from: data),
      journal.formatVersion <= currentFormatVersion
    else {
      return nil
    }
    return journal
  }

  /// Atomic, so the sweep never reads half a journal
  public func write(toBookFolder folder: URL, fileManager: FileManager = .default) throws {
    try fileManager.createDirectory(at: DAISYNavigation.directory(inBookFolder: folder), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(self).write(to: DAISYLandingJournal.fileURL(inBookFolder: folder), options: .atomic)
  }

  /// Whether a book folder's landing was left unfinished by an earlier launch: a journal that isn't
  /// complete, from another session. A folder with no journal, or one this build can't read, is left
  /// alone, and so is a landing of this launch, whose import finishes it.
  public static func needsFinishing(bookFolder folder: URL, currentSession: UUID = DAISYLandingJournal.currentSession) -> Bool {
    guard let journal = load(fromBookFolder: folder) else {
      return false
    }
    return !journal.isComplete && journal.session != currentSession
  }
}
