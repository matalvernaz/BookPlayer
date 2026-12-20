//
//  DAISYOnlineBookListView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// A list of books at a DAISY Online library (fork): the bookshelf, or what a search found. Read again
/// each time it shows, so a book borrowed from a search is on the bookshelf on the way back
struct DAISYOnlineBookListView: View {
  @ObservedObject var viewModel: DAISYOnlineBookListViewModel

  @EnvironmentObject private var theme: ThemeViewModel

  var body: some View {
    List {
      ForEach(viewModel.books) { book in
        NavigationLink(value: DAISYOnlineRoute.book(book)) {
          DAISYOnlineBookRow(book: book, metadata: viewModel.details[book.id])
        }
        .task { await viewModel.loadDetails(for: book) }
      }
    }
    .applyListStyle(with: theme, background: theme.systemBackgroundColor)
    .overlay { emptyState }
    .refreshable { await viewModel.load() }
    .task { await viewModel.load() }
  }

  @ViewBuilder
  private var emptyState: some View {
    switch viewModel.state {
    case .loading:
      ProgressView()
    case .failed(let message):
      DAISYOnlineFailureView(message: message) {
        Task { await viewModel.load() }
      }
    case .loaded:
      if viewModel.books.isEmpty {
        ContentUnavailableView(viewModel.emptyMessage, systemImage: "books.vertical")
      }
    }
  }
}
