//
//  DAISYOnlineBookActionsSection.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// What can be done with a DAISY Online book (fork): Borrow when it was found by a search; Download, and
/// how the download is going, when it's on the bookshelf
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
  }

  private var borrowButton: some View {
    Button {
      Task { await viewModel.borrow() }
    } label: {
      HStack {
        Text("daisy_online_borrow_button".localized)
        Spacer()
        ProgressView()
          .opacity(viewModel.isBorrowing ? 1 : 0)
          .accessibilityHidden(true)
      }
    }
    .disabled(viewModel.isBorrowing)
  }

  private var footer: String {
    if viewModel.metadata?.isProtected == true {
      return "daisy_online_error_protected".localized
    }
    return viewModel.book.isOnShelf ? "" : "daisy_online_borrow_footer".localized
  }
}
