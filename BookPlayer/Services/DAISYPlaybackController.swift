//
//  DAISYPlaybackController.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Combine
import Foundation
import UIKit

/// Moving through the playing DAISY book by heading, page or bookmark, the way DAISY players do (fork).
///
/// Follows the player: when a bound book with DAISY navigation loads, it reads the navigation, places it
/// on the book's timeline and keeps track of the heading and page being read. What previous and next
/// move by (`unit`) is remembered per book. The player screen, the Contents sheet, the rotors and the
/// remote's next and previous track commands all go through here; for any other book the remote
/// commands keep skipping as before.
@MainActor
final class DAISYPlaybackController: ObservableObject {
  typealias Navigation = DAISYPlaybackNavigation

  struct Dependencies {
    /// `PlayerManager.currentItemPublisher()`
    var currentItem: AnyPublisher<PlayableItem?, Never>
    /// The player's item right now, by its path. `currentItem`'s news reaches the controller a moment
    /// after the player changes book, so everything that moves or reads the playhead checks this first.
    var currentItemPath: () -> String?
    /// The playhead moved: the player's tick (`.bookPlaying`) and its skips (`.listeningProgressChanged`)
    var ticks: AnyPublisher<Void, Never>
    /// The loaded book's time, nil without one
    var currentTime: () -> TimeInterval?
    /// `PlayerManager.jumpTo(_:recordBookmark:)`
    var jump: (_ time: TimeInterval, _ recordBookmark: Bool) -> Void
    /// The book's own bookmarks (`.user`), by its path
    var bookmarks: (_ relativePath: String) -> [SimpleBookmark]
    /// Reads a book folder's navigation, off the main thread
    var loadNavigation: (_ bookFolder: URL) async -> DAISYNavigation?
    var processedFolder: () -> URL
    /// Said by VoiceOver when it's running
    var announce: (String) -> Void
    var defaults: UserDefaults
  }

  /// The book being followed: its navigation on the loaded timeline
  struct Book: Equatable {
    var uuid: String
    var relativePath: String
    var navigation: Navigation
  }

  enum PageResult: Equatable {
    case moved(Navigation.Mark)
    /// What to tell someone: the page isn't there, and which pages are
    case notFound(String)
  }

  static let unitDefaultsPrefix = "daisy_navigation_unit_"

  @Published private(set) var book: Book?
  @Published private(set) var unit: Navigation.Unit = .heading(level: nil)
  @Published private(set) var currentHeading: Navigation.Mark?
  @Published private(set) var currentPage: Navigation.Mark?

  private var dependencies: Dependencies?
  private var itemSubscription: AnyCancellable?
  private var tickSubscription: AnyCancellable?
  private var loadTask: Task<Void, Never>?

  /// Whether the playing book is a DAISY book with its navigation read
  var isActive: Bool {
    book != nil
  }

  /// The followed book while the player still has it. Between the player changing book and the change
  /// reaching `follow`, a remote command or a tick would otherwise move or place the new book by the old
  /// one's marks.
  private var playingBook: Book? {
    guard let book, dependencies?.currentItemPath() == book.relativePath else {
      return nil
    }
    return book
  }

  func setup(dependencies: Dependencies) {
    self.dependencies = dependencies

    itemSubscription?.cancel()
    itemSubscription = dependencies.currentItem
      .removeDuplicates()
      .receive(on: DispatchQueue.main)
      .sink { [weak self] item in
        self?.follow(item)
      }

    tickSubscription?.cancel()
    tickSubscription = dependencies.ticks
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in
        self?.refreshPosition()
      }
  }

  // MARK: - Following the player

  private func follow(_ item: PlayableItem?) {
    loadTask?.cancel()
    loadTask = nil
    book = nil
    currentHeading = nil
    currentPage = nil

    guard let item, item.isBoundBook, let dependencies else {
      return
    }

    let uuid = item.uuid
    let relativePath = item.relativePath
    let chapters = item.chapters.map {
      Navigation.PlacedChapter(
        relativePath: $0.relativePath,
        start: $0.start,
        duration: $0.duration,
        offsetInFile: $0.chapterOffset
      )
    }
    let folder = dependencies.processedFolder().appendingPathComponent(relativePath, isDirectory: true)

    loadTask = Task { [weak self] in
      // Cancelled by the next `follow`; and the player may have moved on before that reached here
      guard
        let navigation = await dependencies.loadNavigation(folder),
        !Task.isCancelled,
        dependencies.currentItemPath() == relativePath
      else {
        return
      }
      self?.start(
        Book(
          uuid: uuid,
          relativePath: relativePath,
          navigation: Navigation(
            navigation: navigation,
            fileSpans: Navigation.fileSpans(inBookAt: relativePath, chapters: chapters)
          )
        )
      )
    }
  }

  private func start(_ book: Book) {
    let stored = dependencies?.defaults.string(forKey: Self.unitDefaultsPrefix + book.uuid)
      .flatMap(Navigation.Unit.init(storageValue:))
    unit = book.navigation.unit(restoring: stored)
    self.book = book
    refreshPosition()
  }

  /// Updates the heading and page being read, publishing only a change: this runs on every tick
  func refreshPosition(at time: TimeInterval? = nil) {
    guard let navigation = playingBook?.navigation, let time = time ?? dependencies?.currentTime() else {
      return
    }
    let heading = navigation.currentHeading(at: time)
    let page = navigation.currentPage(at: time)
    if heading != currentHeading {
      currentHeading = heading
    }
    if page != currentPage {
      currentPage = page
    }
  }

  // MARK: - What previous and next move by

  func setUnit(_ newUnit: Navigation.Unit) {
    guard let book, book.navigation.units.contains(newUnit) else {
      return
    }
    unit = newUnit
    dependencies?.defaults.set(newUnit.storageValue, forKey: Self.unitDefaultsPrefix + book.uuid)
  }

  /// The next unit, or the previous one, going round: swiping up and down on Navigate by
  func cycleUnit(forward: Bool) {
    guard let units = book?.navigation.units, !units.isEmpty else {
      return
    }
    let index = units.firstIndex(of: unit) ?? 0
    let next = forward ? (index + 1) % units.count : (index - 1 + units.count) % units.count
    setUnit(units[next])
  }

  var availableUnits: [Navigation.Unit] {
    book?.navigation.units ?? []
  }

  // MARK: - Moving

  /// Moves to the next place with a mark of the current unit and says what's there, or says there's
  /// none. False when the playing book isn't a DAISY book.
  @discardableResult
  func next() -> Bool {
    moveIfDAISY(forward: true)
  }

  @discardableResult
  func previous() -> Bool {
    moveIfDAISY(forward: false)
  }

  /// The remote's next track: by the current unit in a DAISY book, else `fallback` (the skip forward
  /// the command has always done)
  func nextTrack(fallback: () -> Void) {
    if !next() {
      fallback()
    }
  }

  func previousTrack(fallback: () -> Void) {
    if !previous() {
      fallback()
    }
  }

  /// Moves by a given unit, for the rotors, which each move by their own. Returns where it landed, nil
  /// when there's nothing that way (said) or no DAISY book.
  @discardableResult
  func move(by unit: Navigation.Unit, forward: Bool, announces: Bool = true) -> Navigation.Landing? {
    guard let book = playingBook, let time = dependencies?.currentTime() else {
      return nil
    }
    let bookmarks = bookmarkMarks(for: book)
    let landing = forward
      ? book.navigation.next(unit, after: time, bookmarks: bookmarks)
      : book.navigation.previous(unit, before: time, bookmarks: bookmarks)

    guard let landing else {
      if announces {
        dependencies?.announce(Self.noMoreMessage(for: unit, forward: forward))
      }
      return nil
    }

    dependencies?.jump(landing.time, false)
    refreshPosition(at: landing.time)
    if announces {
      dependencies?.announce(Self.description(of: landing, unit: unit))
    }
    return landing
  }

  /// By the current unit; false without a DAISY book playing
  private func moveIfDAISY(forward: Bool) -> Bool {
    guard playingBook != nil, dependencies?.currentTime() != nil else {
      return false
    }
    move(by: unit, forward: forward)
    return true
  }

  /// Plays from a heading or page picked in Contents
  func jump(to mark: Navigation.Mark) {
    guard playingBook != nil else {
      return
    }
    dependencies?.jump(mark.time, false)
    refreshPosition(at: mark.time)
  }

  /// Go to page: by its label as printed. Keeps a skip bookmark of where playback was, like a jump on
  /// the slider.
  func goToPage(_ input: String) -> PageResult? {
    guard let navigation = playingBook?.navigation, navigation.pageRange != nil else {
      return nil
    }
    let wanted = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let page = navigation.page(matching: wanted) else {
      return .notFound(Self.pageNotFoundMessage(wanted, range: navigation.pageRange))
    }
    dependencies?.jump(page.time, true)
    refreshPosition(at: page.time)
    dependencies?.announce(String.localizedStringWithFormat("daisy_page_title".localized, page.label))
    return .moved(page)
  }

  // MARK: - Words

  /// "Chapter 3, page 42": where playback is, for the player and on request
  var positionDescription: String? {
    guard book != nil else {
      return nil
    }
    let heading = currentHeading.map(Self.headingLabel)
    let page = currentPage.map { String.localizedStringWithFormat("daisy_page_title".localized, $0.label) }
    let parts = [heading, page].compactMap { $0 }
    guard !parts.isEmpty else {
      return "daisy_position_start".localized
    }
    return parts.joined(separator: ", ")
  }

  /// "Headings", "Level 2", "Pages", "Bookmarks"
  static func title(of unit: Navigation.Unit) -> String {
    switch unit {
    case .heading(nil): return "daisy_unit_headings".localized
    case .heading(let level?): return String.localizedStringWithFormat("daisy_unit_level".localized, level)
    case .page: return "daisy_unit_pages".localized
    case .bookmark: return "daisy_unit_bookmarks".localized
    }
  }

  /// The previous and next buttons' names: "Next heading", "Next level 2 heading", "Next page"
  static func buttonTitle(for unit: Navigation.Unit, forward: Bool) -> String {
    switch (unit, forward) {
    case (.heading(nil), true): return "daisy_next_heading".localized
    case (.heading(nil), false): return "daisy_previous_heading".localized
    case (.heading(let level?), true): return String.localizedStringWithFormat("daisy_next_level".localized, level)
    case (.heading(let level?), false):
      return String.localizedStringWithFormat("daisy_previous_level".localized, level)
    case (.page, true): return "daisy_next_page".localized
    case (.page, false): return "daisy_previous_page".localized
    case (.bookmark, true): return "daisy_next_bookmark".localized
    case (.bookmark, false): return "daisy_previous_bookmark".localized
    }
  }

  static func noMoreMessage(for unit: Navigation.Unit, forward: Bool) -> String {
    switch (unit, forward) {
    case (.heading(nil), true): return "daisy_no_next_heading".localized
    case (.heading(nil), false): return "daisy_no_previous_heading".localized
    case (.heading(let level?), true): return String.localizedStringWithFormat("daisy_no_next_level".localized, level)
    case (.heading(let level?), false):
      return String.localizedStringWithFormat("daisy_no_previous_level".localized, level)
    case (.page, true): return "daisy_no_next_page".localized
    case (.page, false): return "daisy_no_previous_page".localized
    case (.bookmark, true): return "daisy_no_next_bookmark".localized
    case (.bookmark, false): return "daisy_no_previous_bookmark".localized
    }
  }

  /// What a move says: the headings there ("Part Two, Chapter 3"), the page, or the bookmark
  static func description(of landing: Navigation.Landing, unit: Navigation.Unit) -> String {
    switch unit {
    case .heading:
      let labels = landing.marks.map(headingLabel)
      return labels.joined(separator: ", ")
    case .page:
      let labels = landing.marks.map { String.localizedStringWithFormat("daisy_page_title".localized, $0.label) }
      return labels.joined(separator: ", ")
    case .bookmark:
      return landing.marks.map(\.label).joined(separator: ", ")
    }
  }

  /// A heading's label, or "Untitled heading" for a blank one
  static func headingLabel(_ mark: Navigation.Mark) -> String {
    mark.label.isEmpty ? "daisy_heading_untitled".localized : mark.label
  }

  static func pageNotFoundMessage(_ input: String, range: (first: String, last: String)?) -> String {
    guard let range else {
      return String.localizedStringWithFormat("daisy_page_not_found".localized, input)
    }
    return String.localizedStringWithFormat("daisy_page_not_found_range".localized, input, range.first, range.last)
  }

  private func bookmarkMarks(for book: Book) -> [Navigation.Mark] {
    guard let dependencies else {
      return []
    }
    return dependencies.bookmarks(book.relativePath).enumerated().map { index, bookmark in
      let note = bookmark.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let label = note.isEmpty
        ? String.localizedStringWithFormat("daisy_bookmark_at".localized, TimeParser.formatTime(bookmark.time))
        : note
      return Navigation.Mark(id: index, label: label, time: bookmark.time)
    }
  }
}

extension DAISYPlaybackController.Dependencies {
  /// The app's own: the player, the library, VoiceOver
  @MainActor
  static func live(playerManager: PlayerManager, libraryService: LibraryService) -> Self {
    let ticks = Publishers.Merge(
      NotificationCenter.default.publisher(for: .bookPlaying),
      NotificationCenter.default.publisher(for: .listeningProgressChanged)
    )
    .map { _ in () }
    .eraseToAnyPublisher()

    return .init(
      currentItem: playerManager.currentItemPublisher(),
      currentItemPath: { [weak playerManager] in playerManager?.currentItem?.relativePath },
      ticks: ticks,
      currentTime: { [weak playerManager] in playerManager?.currentItem?.currentTime },
      jump: { [weak playerManager] time, recordBookmark in
        playerManager?.jumpTo(time, recordBookmark: recordBookmark)
      },
      bookmarks: { libraryService.getBookmarks(of: .user, relativePath: $0) ?? [] },
      loadNavigation: { folder in
        await Task.detached(priority: .userInitiated) {
          DAISYNavigation.load(fromBookFolder: folder)
        }.value
      },
      processedFolder: { DataManager.getProcessedFolderURL() },
      announce: { message in
        guard UIAccessibility.isVoiceOverRunning else {
          return
        }
        UIAccessibility.post(notification: .announcement, argument: message)
      },
      defaults: .standard
    )
  }
}
