//
//  DAISYPackageImporter.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Lands the DAISY books found in an unpacked folder (a zip's contents, or a copy of an imported folder)
/// in the library folder, each as a folder that becomes a bound book (fork).
///
/// Everything that can fail happens inside the unpacked folder first: the parse, the audio files renamed
/// into reading order (`001 - name.mp3`, bytes untouched), the book's other files moved under
/// `.daisy/book/`, the navigation and the landing journal written. Then each book is one directory move
/// into the library folder. After that move the book is in: its library rows, bind and titles come from
/// `LibraryService` when the import is inserted, and the landing sweep finishes them if the app dies first.
/// The journal names the source before the move, so a source kept by an import that died, or by one where
/// another of its books didn't land, never brings the same book in twice when it's imported again.
///
/// The unpacked folder must be the import's own: files are moved out of it, and what's left of a book
/// that failed is deleted from it.
struct DAISYPackageImporter {
  struct Failure: Equatable {
    enum Reason: Equatable {
      /// The book was read and can't be played here
      case refused(DAISYParseError)
      /// Moving its files failed (a full disk, say)
      case couldNotLand(String)
    }

    /// The book's title if known, else its folder's or the source's name
    let name: String
    let reason: Reason
  }

  struct Outcome {
    /// The book folders now in the library folder
    var landed: [URL] = []
    /// Books of the same source an earlier import landed, and kept the source: not landed again
    var alreadyIn: [URL] = []
    var failures: [Failure] = []
    /// The unpacked folder's top-level entries that belong to no book, for the ordinary import
    var leftovers: [URL] = []
  }

  /// Hidden, so nothing that lists the unpacked folder (or the library) ever sees a half-built book
  static let stagingDirectoryName = ".daisy-landing"

  let fileManager: FileManager
  /// "volume 2 of 3", for the folder name of one volume of a set
  let volumeLabel: (_ volume: Int, _ count: Int) -> String

  init(
    fileManager: FileManager = .default,
    volumeLabel: @escaping (_ volume: Int, _ count: Int) -> String = { volume, count in
      String.localizedStringWithFormat("daisy_volume_label".localized, volume, count)
    }
  ) {
    self.fileManager = fileManager
    self.volumeLabel = volumeLabel
  }

  /// Whether a folder holds any DAISY book, for a quick look before copying it anywhere
  func containsBook(in folder: URL) -> Bool {
    !DAISYPackageLocator.locateBooks(in: DAISYFileIndex(root: folder, fileManager: fileManager)).isEmpty
  }

  /// Lands every DAISY book in `root` in `libraryFolder`. Nil when there's no DAISY book in it, so it
  /// imports as it always has.
  /// - Parameters:
  ///   - fallbackName: the name to give a book with no title of its own and no folder (the zip's)
  ///   - source: the app's file or folder `root` was unpacked or copied from, recorded in each book's
  ///     journal; nil when it isn't the app's
  ///   - sourceFingerprint: which file that source is now, recorded with it
  ///   - loan: the DAISY Online loan the books came from, marked in each of them
  func importBooks(
    from root: URL,
    into libraryFolder: URL,
    fallbackName: String,
    source: DAISYLandingJournal.Source? = nil,
    sourceFingerprint: DAISYLandingJournal.SourceFingerprint? = nil,
    loan: DAISYOnlineLoanMark? = nil
  ) -> Outcome? {
    let index = DAISYFileIndex(root: root, fileManager: fileManager)
    let books = DAISYPackageLocator.locateBooks(in: index)
    guard !books.isEmpty else {
      return nil
    }

    var outcome = Outcome()
    /// Books whose files stay out of the ordinary import: refused, failed, or already in
    var droppedDirectories: [String] = []
    let allDirectories = books.map(\.directory)

    // Every book is read before any file moves, so one that can't be played never leaves anything behind
    var parsedBooks: [DAISYParsedBook] = []
    for book in books {
      do {
        parsedBooks.append(try DAISYBookParser.parse(book, index: index))
      } catch {
        let reason = (error as? DAISYParseError) ?? .unreadable
        outcome.failures.append(Failure(name: Self.displayName(directory: book.directory, fallbackName: fallbackName), reason: .refused(reason)))
        droppedDirectories.append(book.directory)
      }
    }

    let earlierLandings = source.map { landingsKeepingSource($0, in: libraryFolder) } ?? []
    let landing = Landing(
      root: root,
      libraryFolder: libraryFolder,
      fallbackName: fallbackName,
      journalSource: source,
      sourceFingerprint: sourceFingerprint,
      loan: loan
    )
    for parsed in parsedBooks {
      if let earlier = earlierLandings.first(where: { $0.matches(parsed) }) {
        outcome.alreadyIn.append(earlier.folder)
        droppedDirectories.append(parsed.directory)
        continue
      }
      do {
        let landed = try land(parsed, index: index, landing: landing, otherBookDirectories: allDirectories.filter { $0 != parsed.directory })
        outcome.landed.append(landed)
      } catch {
        let name = parsed.navigation.title.map(Self.trimmed).flatMap { $0.isEmpty ? nil : $0 }
          ?? Self.displayName(directory: parsed.directory, fallbackName: fallbackName)
        outcome.failures.append(Failure(name: name, reason: .couldNotLand(error.localizedDescription)))
        droppedDirectories.append(parsed.directory)
      }
    }

    try? fileManager.removeItem(at: root.appendingPathComponent(Self.stagingDirectoryName, isDirectory: true))
    outcome.leftovers = leftovers(in: root, droppedDirectories: droppedDirectories)
    return outcome
  }

  /// Says in each book's journal that the import is done with the source, then removes it: from here on
  /// the sweep removes it if the app dies before this does. Call it only when every book in the source is
  /// in (landed now, or already) and nothing else of it is still to come in.
  func releaseSource(at sourceURL: URL, books: [URL]) {
    for folder in books {
      guard var journal = DAISYLandingJournal.load(fromBookFolder: folder) else {
        continue
      }
      journal.releasesSource = true
      try? journal.write(toBookFolder: folder, fileManager: fileManager)
    }
    try? fileManager.removeItem(at: sourceURL)
  }

  // MARK: - Books an earlier import landed

  /// A book landed from a source that was kept
  private struct EarlierLanding {
    let folder: URL
    let bookDirectory: String
    /// Its saved navigation, as landing wrote it
    let navigation: DAISYNavigation?

    /// The same book: from the same place in the source, and with exactly the navigation landing it
    /// would write now (title, identifier, every file, heading and page, to the clip). The landed names
    /// are worked out the same way each time, so a kept source parses to the same navigation, while
    /// another book saved under the source's name doesn't, identifier or not.
    func matches(_ parsed: DAISYParsedBook) -> Bool {
      bookDirectory == parsed.directory
        && navigation == parsed.navigation.renamingFiles(DAISYPackageImporter.storedNames(for: parsed.navigation))
    }
  }

  /// The books at the top of the library folder that came from `source` while it was kept. Once the
  /// source is released they no longer count: a file by that name later on is another download.
  private func landingsKeepingSource(_ source: DAISYLandingJournal.Source, in libraryFolder: URL) -> [EarlierLanding] {
    let entries = (try? fileManager.contentsOfDirectory(
      at: libraryFolder,
      includingPropertiesForKeys: nil,
      options: [.skipsHiddenFiles]
    )) ?? []
    return entries.compactMap { folder in
      guard
        let journal = DAISYLandingJournal.load(fromBookFolder: folder),
        journal.source == source,
        !journal.releasesSource,
        let bookDirectory = journal.bookDirectory
      else {
        return nil
      }
      return EarlierLanding(
        folder: folder,
        bookDirectory: bookDirectory,
        navigation: DAISYNavigation.load(fromBookFolder: folder)
      )
    }
  }

  // MARK: - Landing one book

  /// What every book of one import lands with: where from and to, and what it's marked with
  private struct Landing {
    let root: URL
    let libraryFolder: URL
    let fallbackName: String
    let journalSource: DAISYLandingJournal.Source?
    let sourceFingerprint: DAISYLandingJournal.SourceFingerprint?
    let loan: DAISYOnlineLoanMark?
  }

  private func land(_ parsed: DAISYParsedBook, index: DAISYFileIndex, landing: Landing, otherBookDirectories: [String]) throws -> URL {
    let root = landing.root
    let navigation = parsed.navigation
    let name = folderName(for: navigation, directory: parsed.directory, fallbackName: landing.fallbackName)
    let staging = root
      .appendingPathComponent(Self.stagingDirectoryName, isDirectory: true)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
      .appendingPathComponent(name, isDirectory: true)
    try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)

    let bookPrefix = parsed.directory.isEmpty ? "" : parsed.directory + "/"

    // The audio, numbered in reading order, which is the order the bound book plays
    let storedNames = Self.storedNames(for: navigation)
    var movedAudio = Set<String>()
    for audio in navigation.audioFiles {
      // Book-relative as parsed; a file outside the book's folder is still relative to the unpacked root
      let inBook = bookPrefix + audio.originalPath
      let rootPath = fileManager.fileExists(atPath: root.appendingPathComponent(inBook).path) ? inBook : audio.originalPath
      let storedName = storedNames[audio.storedName] ?? audio.storedName
      try fileManager.moveItem(at: root.appendingPathComponent(rootPath), to: staging.appendingPathComponent(storedName, isDirectory: false))
      movedAudio.insert(rootPath)
    }

    // Everything else of the book's, under its own path, out of the library's sight
    let bookFiles = DAISYNavigation.directory(inBookFolder: staging)
      .appendingPathComponent(DAISYNavigation.bookFilesDirectoryName, isDirectory: true)
    for path in index.paths where path.hasPrefix(bookPrefix) && !movedAudio.contains(path) {
      let isInAnotherBook = otherBookDirectories.contains { other in
        other.count > parsed.directory.count && path.hasPrefix(other + "/")
      }
      if isInAnotherBook {
        continue
      }
      let destination = bookFiles.appendingPathComponent(String(path.dropFirst(bookPrefix.count)), isDirectory: false)
      try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
      try fileManager.moveItem(at: root.appendingPathComponent(path), to: destination)
    }

    try navigation.renamingFiles(storedNames).write(toBookFolder: staging, fileManager: fileManager)
    // Before the move, so a landed book always says where it came from
    let journal = DAISYLandingJournal(source: landing.journalSource, sourceFingerprint: landing.sourceFingerprint, bookDirectory: parsed.directory)
    try journal.write(toBookFolder: staging, fileManager: fileManager)
    try landing.loan?.write(toBookFolder: staging, fileManager: fileManager)

    let destination = Self.availableURL(for: name, in: landing.libraryFolder, fileManager: fileManager)
    try fileManager.moveItem(at: staging, to: destination)
    return destination
  }

  // MARK: - Names

  /// Each audio file's name in the library, by its name as parsed: numbered in reading order
  /// (`001 - name.mp3`), so the folder lists in the order the book plays
  static func storedNames(for navigation: DAISYNavigation) -> [String: String] {
    let width = max(3, String(navigation.audioFiles.count).count)
    var names: [String: String] = [:]
    for (position, audio) in navigation.audioFiles.enumerated() {
      let originalName = (audio.originalPath as NSString).lastPathComponent
      names[audio.storedName] = String(format: "%0\(width)d", position + 1) + " - " + originalName
    }
    return names
  }

  /// The book's folder name: its title, with the volume for one volume of a set
  func folderName(for navigation: DAISYNavigation, directory: String, fallbackName: String) -> String {
    var base = Self.trimmed(navigation.title ?? "")
    if base.isEmpty {
      base = Self.displayName(directory: directory, fallbackName: fallbackName)
    }
    if let set = navigation.setInfo, set.volumeCount > 1 {
      base += ", " + volumeLabel(set.volume, set.volumeCount)
    }
    return Self.safeFileName(base)
  }

  static func displayName(directory: String, fallbackName: String) -> String {
    let folder = (directory as NSString).lastPathComponent
    return folder.isEmpty ? fallbackName : folder
  }

  static func trimmed(_ text: String) -> String {
    DAISYMarkupElement.collapseWhitespace(text).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// A name that's a single visible path component: no slashes or colons, no control characters, not
  /// starting with a dot (a hidden folder would vanish from the library), and not too long
  static func safeFileName(_ name: String) -> String {
    var safe = String(name.unicodeScalars.map { scalar -> Character in
      if scalar == "/" || scalar == ":" || scalar == "\\" {
        return "-"
      }
      if CharacterSet.controlCharacters.contains(scalar) {
        return " "
      }
      return Character(scalar)
    })
    safe = trimmed(safe)
    while safe.hasPrefix(".") {
      safe.removeFirst()
    }
    safe = trimmed(safe)
    if safe.count > 150 {
      safe = trimmed(String(safe.prefix(150)))
    }
    return safe.isEmpty ? "DAISY" : safe
  }

  /// `name`, or `name-1`, `name-2`... when it's taken, as the import names files
  static func availableURL(for name: String, in folder: URL, fileManager: FileManager) -> URL {
    var candidate = folder.appendingPathComponent(name, isDirectory: true)
    var counter = 0
    while fileManager.fileExists(atPath: candidate.path) {
      counter += 1
      candidate = folder.appendingPathComponent("\(name)-\(counter)", isDirectory: true)
    }
    return candidate
  }

  // MARK: - What's left

  /// The top-level entries left once the books are out: the files of a book that didn't land here are
  /// removed (one that can't be played, or that's already in, never comes in as loose files), and so is
  /// anything left empty or holding only hidden files and Mac zip leftovers.
  private func leftovers(in root: URL, droppedDirectories: [String]) -> [URL] {
    if droppedDirectories.contains("") {
      // That book is the whole folder
      return []
    }
    for directory in droppedDirectories {
      try? fileManager.removeItem(at: root.appendingPathComponent(directory, isDirectory: true))
    }

    let entries = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
    var kept: [URL] = []
    for entry in entries where !entry.lastPathComponent.hasPrefix(".") {
      if entry.lastPathComponent.lowercased() == "__macosx" {
        try? fileManager.removeItem(at: entry)
        continue
      }
      if pruneIfEmpty(entry) {
        continue
      }
      kept.append(entry)
    }
    return kept.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
  }

  /// Removes a folder that holds nothing visible, after pruning its subfolders. True when it's gone.
  private func pruneIfEmpty(_ url: URL) -> Bool {
    var isDirectory: ObjCBool = false
    guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
      return false
    }
    let children = (try? fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
    var hasVisible = false
    for child in children {
      if child.lastPathComponent.hasPrefix(".") {
        continue
      }
      if child.lastPathComponent.lowercased() == "__macosx" {
        try? fileManager.removeItem(at: child)
        continue
      }
      if !pruneIfEmpty(child) {
        hasVisible = true
      }
    }
    if hasVisible {
      return false
    }
    try? fileManager.removeItem(at: url)
    return true
  }
}
