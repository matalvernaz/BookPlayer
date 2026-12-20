//
//  DAISYOnlineQuestionsView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// Finding books at a DAISY Online library (fork): the library's questions, then the books they lead
/// to. Draws and forwards; `DAISYOnlineQuestionsViewModel` decides.
struct DAISYOnlineQuestionsView: View {
  @StateObject var viewModel: DAISYOnlineQuestionsViewModel
  let client: DODPClient

  @EnvironmentObject private var theme: ThemeViewModel

  var body: some View {
    content
      .navigationTitle("daisy_online_find_books".localized)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button("daisy_online_start_again".localized) {
            Task { await viewModel.start() }
          }
          .disabled(viewModel.step == .loading)
        }
      }
      .task {
        if viewModel.step == .loading {
          await viewModel.start()
        }
      }
  }

  @ViewBuilder
  private var content: some View {
    switch viewModel.step {
    case .loading:
      ProgressView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .asking(let questions):
      DAISYOnlineQuestionsForm(viewModel: viewModel, questions: questions)
    case .results(let listID):
      DAISYOnlineResultsView(client: client, listID: listID)
        .id(listID)
    case .message(let words):
      ContentUnavailableView {
        Text(words)
      } actions: {
        Button("daisy_online_start_again".localized) {
          Task { await viewModel.start() }
        }
      }
    case .failed(let message):
      DAISYOnlineFailureView(message: message) {
        Task { await viewModel.start() }
      }
    }
  }
}

/// The books a search or browse led to, in a list of their own
private struct DAISYOnlineResultsView: View {
  @StateObject private var viewModel: DAISYOnlineBookListViewModel

  init(client: DODPClient, listID: String) {
    _viewModel = StateObject(wrappedValue: .results(client: client, listID: listID))
  }

  var body: some View {
    DAISYOnlineBookListView(viewModel: viewModel)
  }
}
