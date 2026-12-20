//
//  DAISYOnlineBookListViewModel.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// A list of books at a DAISY Online library (fork): the reader's bookshelf, or what a search found.
/// Each book's authors and details come from its metadata, asked for when its row shows.
@MainActor
final class DAISYOnlineBookListViewModel: ObservableObject, BPLogger {
  enum LoadState: Equatable {
    case loading
    case loaded
    case failed(String)
  }

  @Published private(set) var books: [DAISYOnlineBookRef] = []
  @Published private(set) var state: LoadState = .loading
  /// Each book's metadata, by id, once it has come
  @Published private(set) var details: [String: DODPContentMetadata] = [:]
  /// What's shown when the list is empty
  let emptyMessage: String

  private let client: DODPClient
  private let fetch: (DODPClient) async throws -> [DAISYOnlineBookRef]
  /// What's shown of the books the library listed
  private let shown: @MainActor ([DAISYOnlineBookRef]) -> [DAISYOnlineBookRef]
  /// Ids whose metadata is being asked for, so a row shown twice asks once
  private var detailsAsked: Set<String> = []

  init(
    client: DODPClient,
    emptyMessage: String,
    shown: @escaping @MainActor ([DAISYOnlineBookRef]) -> [DAISYOnlineBookRef] = { $0 },
    fetch: @escaping (DODPClient) async throws -> [DAISYOnlineBookRef]
  ) {
    self.client = client
    self.emptyMessage = emptyMessage
    self.shown = shown
    self.fetch = fetch
  }

  /// The reader's bookshelf: what's issued to them, then what's lent and waiting to be issued (CELA puts
  /// a book borrowed from a search there while it makes it ready). `shown` takes out what the library
  /// lists but the reader has given back
  static func bookshelf(
    client: DODPClient,
    shown: @escaping @MainActor ([DAISYOnlineBookRef]) -> [DAISYOnlineBookRef] = { $0 }
  ) -> DAISYOnlineBookListViewModel {
    DAISYOnlineBookListViewModel(client: client, emptyMessage: "hummingbird_bookshelf_empty".localized, shown: shown) { client in
      async let issued = client.contentList(DODPContentListID.issued)
      let waiting = await newList(from: client)
      return books(issued: try await issued, new: waiting)
    }
  }

  /// The books a search or browse led to, which have to be borrowed before they download. CELA's
  /// text-only versions are left out: there's nothing in them to listen to
  static func results(client: DODPClient, listID: String) -> DAISYOnlineBookListViewModel {
    DAISYOnlineBookListViewModel(client: client, emptyMessage: "hummingbird_search_no_results".localized) { client in
      try await client.contentList(listID).items
        .filter { !CELASearchRef.isTextOnly($0.id) }
        .map { DAISYOnlineBookRef(item: $0, isNew: false, isOnShelf: false) }
    }
  }

  /// Reads the list. A list already shown stays on screen while it's read again
  func load() async {
    if books.isEmpty {
      state = .loading
    }
    do {
      let listed = try await fetch(client)
      books = shown(listed)
      state = .loaded
    } catch {
      state = .failed(DAISYOnlineErrorMessage.text(for: error))
    }
  }

  /// Asks for a book's metadata the first time its row shows. A failure leaves the row with its title
  /// only, and is asked again when the row shows again
  func loadDetails(for book: DAISYOnlineBookRef) async {
    guard details[book.id] == nil, detailsAsked.insert(book.id).inserted else {
      return
    }
    defer { detailsAsked.remove(book.id) }
    do {
      details[book.id] = try await client.metadata(book.id)
    } catch {
      // A row scrolled away cancels its ask: nothing went wrong
      guard !Self.wasCancelled(error) else {
        return
      }
      Self.logger.warning("DAISY Online: no metadata for a listed book: \(DODPLogDescription.of(error), privacy: .public)")
    }
  }

  /// Issued books in the library's order, then waiting ones not also issued
  static func books(issued: DODPContentList, new: DODPContentList?) -> [DAISYOnlineBookRef] {
    let issuedIDs = Set(issued.items.map(\.id))
    let waiting = (new?.items ?? []).filter { !issuedIDs.contains($0.id) }
    return issued.items.map { DAISYOnlineBookRef(item: $0, isNew: false, isOnShelf: true) }
      + waiting.map { DAISYOnlineBookRef(item: $0, isNew: true, isOnShelf: true) }
  }

  /// The "new" list, or nil when the library won't give it: a bookshelf is still worth showing without
  /// the books waiting to be issued
  private static func newList(from client: DODPClient) async -> DODPContentList? {
    do {
      return try await client.contentList(DODPContentListID.new)
    } catch {
      // The screen left before the list came: nothing went wrong
      if !wasCancelled(error) {
        logger.warning("DAISY Online: no \"new\" list: \(DODPLogDescription.of(error), privacy: .public)")
      }
      return nil
    }
  }

  /// Whether an ask ended because what asked went away
  private static func wasCancelled(_ error: Error) -> Bool {
    Task.isCancelled || error is CancellationError
  }
}
