//
//  HummingbirdRootView.swift
//  BookPlayer
//
//  Created by Matthew Alvernaz on 2026-05-18.
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The NNELS library through the built-in Hummingbird server (fork): the bookshelf of the active account,
/// or the NNELS sign-in when there's no account or its session expired. Takes what the screen needs from the environment,
/// as the other integrations' roots do, and hands it to the screen's view models.
struct HummingbirdRootView: View {
  let connectionService: HummingbirdConnectionService

  @EnvironmentObject private var singleFileDownloadService: SingleFileDownloadService
  @Environment(\.mediaServerSourceStore) private var mediaServerSourceStore

  var body: some View {
    HummingbirdLibraryRoot(
      connectionService: connectionService,
      singleFileDownloadService: singleFileDownloadService,
      sourceStore: mediaServerSourceStore
    )
  }
}

/// The screen itself, owning its view models: built once, from the root's environment
private struct HummingbirdLibraryRoot: View {
  let connectionService: HummingbirdConnectionService

  @StateObject private var libraryViewModel: HummingbirdLibraryViewModel

  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  @State private var showSignIn = false
  /// The account a sign-in is for: the active one when its session expired, none for a first sign-in
  @State private var signingInAgain: HummingbirdConnectionData?
  @State private var showConnectionDetails = false

  init(
    connectionService: HummingbirdConnectionService,
    singleFileDownloadService: SingleFileDownloadService,
    sourceStore: MediaServerSourceStore
  ) {
    self.connectionService = connectionService
    self._libraryViewModel = .init(
      wrappedValue: HummingbirdLibraryViewModel(
        connectionService: connectionService,
        singleFileDownloadService: singleFileDownloadService,
        sourceStore: sourceStore
      )
    )
  }

  var body: some View {
    NavigationStack {
      HummingbirdLibraryView(viewModel: libraryViewModel)
        .navigationTitle(HummingbirdServer.libraryName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          IntegrationLibraryToolbar(
            onBack: { dismiss() },
            onConnectionDetails: { showConnectionDetails = true },
            tint: theme.linkColor
          )
        }
    }
    .tint(theme.linkColor)
    .alert(
      "error_title".localized,
      isPresented: .init(
        get: { libraryViewModel.sessionExpiredError != nil },
        set: { if !$0 { libraryViewModel.sessionExpiredError = nil } }
      ),
      actions: {
        // The NNELS sign-in with the account's name filled in
        Button("integration_sign_in_button".localized) {
          libraryViewModel.sessionExpiredError = nil
          signingInAgain = connectionService.connection
          showSignIn = true
        }
        Button("cancel_button".localized, role: .cancel) {
          libraryViewModel.sessionExpiredError = nil
          dismiss()
        }
      },
      message: { Text(libraryViewModel.sessionExpiredError?.localizedDescription ?? "") }
    )
    .sheet(isPresented: $showSignIn) {
      NNELSSignInSheet(service: connectionService, replacing: signingInAgain, onCancel: cancelSignIn) {
        showSignIn = false
        Task { await libraryViewModel.loadBookshelf() }
      }
      .environmentObject(theme)
    }
    .sheet(isPresented: $showConnectionDetails) {
      if let accountID = connectionService.connection?.id {
        NavigationStack {
          NNELSAccountDetailsView(service: connectionService, accountID: accountID)
        }
        .tint(theme.linkColor)
        .environmentObject(theme)
      }
    }
    .environmentObject(theme)
    .onChange(of: connectionService.connection?.id) { oldValue, newValue in
      // Signed out from the details screen, or another account active now: this bookshelf isn't its
      if HummingbirdLibraryViewModel.mustClose(previousAccount: oldValue, currentAccount: newValue) {
        dismiss()
      }
    }
    .task {
      if connectionService.connections.isEmpty {
        signingInAgain = nil
        showSignIn = true
      } else {
        await libraryViewModel.loadBookshelf()
      }
    }
  }

  /// Without an account there's nothing here to browse, so cancelling the first sign-in closes the library
  private func cancelSignIn() {
    showSignIn = false
    if connectionService.connections.isEmpty {
      dismiss()
    }
  }
}
