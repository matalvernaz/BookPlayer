//
//  DAISYOnlineLibraryScreen.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// One DAISY Online account's library (fork): its bookshelf first, with Find Books, and the screens
/// they lead to
struct DAISYOnlineLibraryScreen: View {
  let account: DAISYOnlineConnectionData
  let client: DODPClient
  let downloads: DAISYOnlineDownloads
  let loans: DAISYOnlineLoans?

  @StateObject private var bookshelf: DAISYOnlineBookListViewModel

  init(account: DAISYOnlineConnectionData, client: DODPClient, downloads: DAISYOnlineDownloads, loans: DAISYOnlineLoans?) {
    self.account = account
    self.client = client
    self.downloads = downloads
    self.loans = loans
    let accountID = account.id
    // A book given back here stays off the bookshelf while the library still lists it
    _bookshelf = StateObject(wrappedValue: .bookshelf(client: client) { [loans] books in
      loans?.returnedBooks.shelf(books, accountID: accountID) ?? books
    })
  }

  var body: some View {
    DAISYOnlineBookListView(viewModel: bookshelf)
      .navigationTitle(account.serverName)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          NavigationLink(value: DAISYOnlineRoute.find) {
            Label("daisy_online_find_books".localized, systemImage: "magnifyingglass")
          }
        }
      }
      .navigationDestination(for: DAISYOnlineRoute.self) { route in
        switch route {
        case .book(let book):
          DAISYOnlineBookView(
            viewModel: DAISYOnlineBookViewModel(
              book: book,
              client: client,
              accountID: account.id,
              libraryName: account.serverName,
              downloads: downloads,
              loans: loans
            )
          )
        case .find:
          DAISYOnlineQuestionsView(viewModel: DAISYOnlineQuestionsViewModel(client: client), client: client)
        }
      }
  }
}
