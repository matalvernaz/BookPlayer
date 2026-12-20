//
//  LibraryService+DAISY.swift
//  BookPlayerKit
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import CoreData
import Foundation

/// DAISY books in the library (fork). A DAISY book is a bound folder holding `.daisy/navigation.json`; its
/// audio files play in the book's reading order, which every saved time in it depends on, so that order is
/// set when it lands and again whenever it's bound, and nothing sorts it.
extension LibraryService {
  /// Makes a DAISY book's folder a bound book with its files titled by the headings they start with,
  /// credited to the book's authors when their tags name nobody, and in reading order. Done where a
  /// folder is inserted (an import, or a repair registering it) and by the landing sweep. Safe to repeat.
  /// Doesn't save.
  /// - Returns: whether the folder is a DAISY book, bound now
  @MainActor
  @discardableResult
  func applyDAISYLanding(to item: LibraryItem, at folderURL: URL) -> Bool {
    guard
      let folder = item as? Folder,
      let navigation = DAISYNavigation.load(fromBookFolder: folderURL),
      let books = Self.daisyBooks(in: folder)
    else {
      return false
    }

    let titles = navigation.fileTitles { label in
      String.localizedStringWithFormat("daisy_heading_continued".localized, label)
    }
    for book in books {
      let title = Self.daisyFileTitle(
        fileName: Self.fileName(of: book),
        currentTitle: book.title,
        headingTitles: titles,
        bookTitle: navigation.title
      )
      if let title {
        book.title = title
      }
      if let author = Self.daisyFileAuthor(currentDetails: book.details, bookAuthors: navigation.authors) {
        book.details = author
      }
    }
    Self.putInReadingOrder(books, navigation: navigation)
    folder.type = .bound
    return true
  }

  /// Marks landings complete once their rows are saved: the sweep leaves them alone from then on
  func markDAISYLandingsComplete(_ folderURLs: [URL]) {
    for folderURL in folderURLs {
      guard var journal = DAISYLandingJournal.load(fromBookFolder: folderURL), !journal.isComplete else {
        continue
      }
      journal.isComplete = true
      try? journal.write(toBookFolder: folderURL)
    }
  }

  /// Finishes the landing of a DAISY book the app moved into the library folder but didn't get to save
  /// (it died in between): registers whatever rows it's missing, binds it, titles its files and puts them
  /// in reading order, then saves. Safe to repeat. The caller releases the source and marks the journal
  /// complete. Nil when the folder isn't in the library folder.
  @MainActor
  public func finishDAISYLanding(at folderURL: URL) async -> SimpleLibraryItem? {
    await registerExistingProcessedItems(at: [folderURL])

    let relativePath = folderURL.relativePath(to: DataManager.getProcessedFolderURL())
    guard let folder = getItemReference(with: relativePath) as? Folder else {
      return nil
    }
    applyDAISYLanding(to: folder, at: folderURL)
    dataManager.saveContext()
    return SimpleLibraryItem(from: folder)
  }

  /// Whether the item at a path is a bound DAISY book, whose files' order nothing may change
  public func isBoundDAISYBook(at relativePath: String?) -> Bool {
    guard
      let relativePath,
      let item = getItemReference(with: relativePath),
      item.type == .bound
    else {
      return false
    }
    return DAISYNavigation.exists(inBookFolder: DataManager.getProcessedFolderURL().appendingPathComponent(relativePath))
  }

  /// Binding a folder that holds DAISY navigation puts its files back in reading order: after an unbind
  /// and a reorder by hand, a rebind still plays the book as it was made. Returns the books whose place
  /// changed, for sync. Empty for any other folder.
  func applyDAISYReadingOrderOnBind(_ folder: Folder) -> [Book] {
    guard
      let relativePath = folder.relativePath,
      let navigation = DAISYNavigation.load(fromBookFolder: DataManager.getProcessedFolderURL().appendingPathComponent(relativePath)),
      let books = Self.daisyBooks(in: folder)
    else {
      return []
    }
    let ranksBefore = books.map(\.orderRank)
    Self.putInReadingOrder(books, navigation: navigation)
    return zip(books, ranksBefore).filter { $0.orderRank != $1 }.map(\.0)
  }

  // MARK: - Helpers

  /// The folder's books, or nil when it holds anything else: a bound book holds books only
  private static func daisyBooks(in folder: Folder) -> [Book]? {
    let items = (folder.items?.allObjects as? [LibraryItem]) ?? []
    let books = items.compactMap { $0 as? Book }
    guard !books.isEmpty, books.count == items.count else {
      return nil
    }
    return books
  }

  /// The title a DAISY book's file gets: the heading it starts with or continues; else, for a file before
  /// the first heading that the import could only name by its file name ("001 - speechgen0001.mp3", read
  /// out as it is), the book's own title. Nil keeps the title it has, such as one from the file's tags.
  static func daisyFileTitle(
    fileName: String,
    currentTitle: String?,
    headingTitles: [String: String],
    bookTitle: String?
  ) -> String? {
    if let heading = headingTitles[fileName] {
      return heading
    }
    let isNamedByFile = currentTitle.map {
      $0.isEmpty || $0 == fileName || $0 == (fileName as NSString).deletingPathExtension
    } ?? true
    guard isNamedByFile, let bookTitle, !bookTitle.isEmpty else {
      return nil
    }
    return bookTitle
  }

  /// The author a DAISY book's file gets: the book's own authors, for a file whose tags name nobody (the
  /// import calls it "Unknown author", which the player then shows for the whole book). Nil keeps the one
  /// it has, such as an artist from the file's tags.
  static func daisyFileAuthor(currentDetails: String?, bookAuthors: [String]) -> String? {
    let isUnnamed = currentDetails.map { $0.isEmpty || $0 == "voiceover_unknown_author".localized } ?? true
    let author = bookAuthors
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .joined(separator: ", ")
    guard isUnnamed, !author.isEmpty else {
      return nil
    }
    return author
  }

  private static func fileName(of book: Book) -> String {
    ((book.relativePath ?? "") as NSString).lastPathComponent
  }

  /// Ranks in the book's reading order; files the book doesn't list (added by hand) follow, in the order
  /// they had
  private static func putInReadingOrder(_ books: [Book], navigation: DAISYNavigation) {
    let readingPositions = Dictionary(
      navigation.readingOrder.enumerated().map { ($1, $0) },
      uniquingKeysWith: { first, _ in first }
    )
    let ordered = books.sorted { lhs, rhs in
      let lhsPosition = readingPositions[fileName(of: lhs)] ?? Int.max
      let rhsPosition = readingPositions[fileName(of: rhs)] ?? Int.max
      if lhsPosition != rhsPosition {
        return lhsPosition < rhsPosition
      }
      return lhs.orderRank < rhs.orderRank
    }
    for (rank, book) in ordered.enumerated() {
      book.orderRank = Int16(clamping: rank)
    }
  }
}
