//
//  DAISYOnlineBookActionsSection.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// What can be done with a DAISY Online book (fork): Borrow when it was found by a search; Download, how
/// the download is going, and Return, when it's on the bookshelf
struct DAISYOnlineBookActionsSection: View {
  @ObservedObject var viewModel: DAISYOnlineBookViewModel

  @EnvironmentObject private var theme: ThemeViewModel

  var body: some View {
    ThemedSection {
      if viewModel.book.isOnShelf {
        downloadRows
      } else {
        borrowButton
      }
    } footer: {
      Text(footer)
        .foregroundStyle(theme.secondaryColor)
    }
    .onChange(of: viewModel.downloadPhase) { old, new in
      if let words = DAISYOnlineBookViewModel.announcement(from: old, to: new) {
        AccessibilityNotification.Announcement(words).post()
      }
    }
    .alert(
      viewModel.returnConfirmation?.title ?? "",
      isPresented: .init(
        get: { viewModel.returnConfirmation != nil },
        set: { if !$0 { viewModel.returnConfirmation = nil } }
      ),
      actions: {
        Button("daisy_online_return_button".localized, role: .destructive) {
          Task { await viewModel.returnBook() }
        }
        Button("cancel_button".localized, role: .cancel) {}
      },
      message: { Text(viewModel.returnConfirmation?.message ?? "") }
    )
  }

  @ViewBuilder
  private var downloadRows: some View {
    if let status = viewModel.downloadStatus {
      Text(status)
        .foregroundStyle(theme.primaryColor)
    }
    if viewModel.isDownloading {
      Button("cancel_button".localized, role: .destructive) {
        viewModel.cancelDownload()
      }
    } else if viewModel.canDownload {
      Button("download_title".localized) {
        viewModel.download()
      }
    }
    if viewModel.canReturn || viewModel.isReturning {
      returnButton
    }
  }

  private var returnButton: some View {
    Button(role: .destructive) {
      Task { await viewModel.askToReturn() }
    } label: {
      busyLabel("daisy_online_return_button".localized, isBusy: viewModel.isReturning)
    }
    .disabled(viewModel.isReturning)
  }

  private var borrowButton: some View {
    Button {
      Task { await viewModel.borrow() }
    } label: {
      busyLabel("daisy_online_borrow_button".localized, isBusy: viewModel.isBorrowing)
    }
    .disabled(viewModel.isBorrowing)
  }

  /// A button's words, with a spinner beside them while what it started runs
  private func busyLabel(_ words: String, isBusy: Bool) -> some View {
    HStack {
      Text(words)
      Spacer()
      ProgressView()
        .opacity(isBusy ? 1 : 0)
        .accessibilityHidden(true)
    }
  }

  private var footer: String {
    if viewModel.metadata?.isProtected == true {
      return "daisy_online_error_protected".localized
    }
    return viewModel.book.isOnShelf ? "" : "daisy_online_borrow_footer".localized
  }
}
