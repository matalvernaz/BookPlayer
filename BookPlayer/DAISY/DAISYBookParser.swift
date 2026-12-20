//
//  DAISYBookParser.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Why a DAISY book can't be imported, said to the person importing it
enum DAISYParseError: Error, Equatable {
  /// Text with no recording to play (or only a little), which needs a reader with speech, not an audiobook player
  case textOnly
  /// Locked with PDTB2, DAISY's copy protection, which only the library's own players can open
  case protected
  /// It says it's recorded, but none of its audio is in the package
  case noAudio
  /// Its navigation file is missing or can't be read
  case unreadable
}

/// A DAISY book read from an unpacked folder, ready to import
struct DAISYParsedBook {
  /// The book's folder, relative to the unpacked root
  let directory: String
  /// ncc.html or the OPF, relative to the unpacked root
  let packagePath: String
  /// Positions and audio files are relative to the book's folder at this point; the import renames them
  let navigation: DAISYNavigation
}

/// Reads a DAISY 2.02 or DAISY 3 book's navigation and audio timeline into a `DAISYNavigation` (fork).
/// The behaviour follows the DAISY players we studied (Kolibre, daisy-player, Thorium, AMIS); the code is
/// our own. One broken heading or page is dropped with a warning; only a book with nothing to play fails.
enum DAISYBookParser {
  /// - Parameter audioDuration: a file's length (path relative to the unpacked root), when known. Used for
  ///   clips that don't say where they end and to spot unplayed audio at the end of a file.
  static func parse(
    _ book: DAISYPackageLocator.Book,
    index: DAISYFileIndex,
    audioDuration: (String) -> TimeInterval? = { _ in nil }
  ) throws -> DAISYParsedBook {
    let packagePath = book.packagePath
    if DAISYPackageLocator.isProtected(bookDirectory: book.directory, packagePath: packagePath, in: index) {
      throw DAISYParseError.protected
    }

    let reader = try makeReader(for: book, index: index)
    let timeline = DAISYTimeline(
      smilOrder: reader.smilOrder,
      index: index,
      customTestKinds: reader.customTestKinds,
      audioDuration: audioDuration
    )
    try refuseUnplayable(declaredType: reader.metadata.multimediaType, timeline: timeline)

    var warnings = reader.warnings + timeline.warnings
    let folder = BookFolder(directory: book.directory)

    let headings = place(reader.headings, named: "Heading", on: timeline, in: folder, warnings: &warnings).map { entry, position in
      DAISYNavigation.Heading(id: entry.id, level: min(max(entry.level, 1), 6), label: entry.label, position: position)
    }
    let pages = place(reader.pages, named: "Page", on: timeline, in: folder, warnings: &warnings).map { entry, position in
      DAISYNavigation.Page(id: entry.id, kind: entry.kind, label: entry.label, position: position)
    }
    let skippables = timeline.skippablePassages.map { passage in
      DAISYNavigation.Skippable(kind: passage.kind, start: folder.position(passage.start), end: passage.end)
    }

    let audioPaths = timeline.audioFilesInReadingOrder
    let unplayedAudio = index.paths.filter { path in
      folder.contains(path) && isAudioFile(path) && !audioPaths.contains(path)
    }
    if !unplayedAudio.isEmpty {
      warnings.append("\(unplayedAudio.count) audio file(s) no clip uses, kept with the book's files but not played: \(unplayedAudio.map(folder.relative).joined(separator: ", "))")
    }

    let issues = DAISYCompatibilityCheck(timeline: timeline).issues(audioDuration: audioDuration).map { issue in
      DAISYNavigation.CompatibilityIssue(kind: issue.kind, file: folder.relative(issue.file), offset: issue.offset, amount: issue.amount)
    }

    let metadata = reader.metadata
    let navigation = DAISYNavigation(
      daisyVersion: reader.version,
      multimediaType: metadata.multimediaType,
      title: metadata.title,
      authors: metadata.authors,
      narrators: metadata.narrators,
      publisher: metadata.publisher,
      language: metadata.language,
      identifier: metadata.identifier,
      setInfo: metadata.setInfo,
      totalTime: metadata.totalTime,
      audioFiles: audioPaths.map { DAISYNavigation.AudioFile(originalPath: folder.relative($0), storedName: folder.relative($0)) },
      headings: headings,
      pages: pages,
      skippables: skippables,
      compatibilityIssues: issues,
      warnings: warnings
    )
    return DAISYParsedBook(directory: book.directory, packagePath: packagePath, navigation: navigation)
  }

  private static func makeReader(for book: DAISYPackageLocator.Book, index: DAISYFileIndex) throws -> any DAISYBookReader {
    switch book.kind {
    case .daisy202(let nccPath):
      return try DAISY202Reader(nccPath: nccPath, index: index)
    case .daisy3(let opfPath):
      return try DAISY3Reader(opfPath: opfPath, index: index)
    }
  }

  /// Multimedia types that say the book is text, recorded or not
  private static let textTypes: Set<String> = ["textncc", "textncx", "textpartaudio"]

  /// Refuses what we can't play, saying which kind of problem it is
  private static func refuseUnplayable(declaredType: String?, timeline: DAISYTimeline) throws {
    let declaredType = declaredType?.lowercased() ?? ""
    if textTypes.contains(declaredType) {
      throw DAISYParseError.textOnly
    }
    if timeline.clips.isEmpty {
      // Nothing recorded at all. A book that claims audio but has none in the package was damaged on the way.
      let claimsAudio = declaredType.hasPrefix("audio")
      throw claimsAudio ? DAISYParseError.noAudio : DAISYParseError.textOnly
    }
  }

  /// Where each heading or page plays from, in the book's folder. One whose link plays nothing is left out
  /// with a warning that calls it by `kind`.
  private static func place(
    _ entries: [DAISYNavigationEntry],
    named kind: String,
    on timeline: DAISYTimeline,
    in folder: BookFolder,
    warnings: inout [String]
  ) -> [(DAISYNavigationEntry, DAISYNavigation.Position)] {
    entries.compactMap { entry in
      guard let clipIndex = timeline.clipIndex(forLink: entry.link, from: entry.linkSource) else {
        warnings.append("\(kind) \"\(entry.label)\" links to nothing that plays (\(entry.link)), left out")
        return nil
      }
      return (entry, folder.position(timeline.position(ofClip: clipIndex)))
    }
  }

  /// The book's folder in the unpacked package: what the parser hands on is relative to it
  private struct BookFolder {
    let prefix: String

    init(directory: String) {
      prefix = directory.isEmpty ? "" : directory + "/"
    }

    func contains(_ path: String) -> Bool {
      path.hasPrefix(prefix)
    }

    func relative(_ path: String) -> String {
      contains(path) ? String(path.dropFirst(prefix.count)) : path
    }

    func position(_ position: DAISYNavigation.Position) -> DAISYNavigation.Position {
      DAISYNavigation.Position(file: relative(position.file), offset: position.offset)
    }
  }

  /// Audio formats DAISY books use (the specs allow MP3, MP4/AAC and WAV; real books add a few)
  static let audioExtensions: Set<String> = ["mp3", "mp4", "m4a", "aac", "wav", "mp2", "ogg", "opus", "flac", "aif", "aiff"]

  static func isAudioFile(_ path: String) -> Bool {
    audioExtensions.contains((path as NSString).pathExtension.lowercased())
  }
}
