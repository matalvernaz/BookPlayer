//
//  CredentialsSignIn.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// What's typed into a name-and-password sign-in and how the last try went (fork). Shared by the
/// libraries that sign in that way (DAISY Online, NNELS); `CredentialsSignInForm` draws it.
struct CredentialsSignInState {
  var userName = ""
  var password = ""
  /// Set only by `CredentialsSignInModel.signIn()`, below
  fileprivate(set) var isSigningIn = false
  /// What went wrong with the last try, in words for the reader
  var errorMessage: String?

  /// A name that isn't only spaces, and any password: a password can be spaces, and is sent as typed
  var hasCredentials: Bool {
    !userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
  }
}

/// A view model for a name-and-password sign-in (fork). It supplies the call and the words for its
/// failures; signing in, the busy state and the error message are shared, below.
@MainActor
protocol CredentialsSignInModel: ObservableObject {
  var credentials: CredentialsSignInState { get set }
  /// Whether there's somewhere to send the name and password yet (a typed address may not be usable)
  var hasDestination: Bool { get }
  /// What the two fields are called
  var fieldLabels: CredentialsFieldLabels { get }
  /// Sends the name and password; returns once they're taken and the account is saved
  func submit(userName: String, password: String) async throws
  /// The reader's words for a failed try
  func message(for error: Error) -> String
}

extension CredentialsSignInModel {
  var hasDestination: Bool { true }

  var fieldLabels: CredentialsFieldLabels { .standard }

  var canSignIn: Bool {
    hasDestination && credentials.hasCredentials && !credentials.isSigningIn
  }

  /// Signs in. True when the name and password were taken; otherwise `credentials.errorMessage` says why
  func signIn() async -> Bool {
    credentials.isSigningIn = true
    defer { credentials.isSigningIn = false }
    do {
      try await submit(userName: credentials.userName, password: credentials.password)
      return true
    } catch {
      // A sign-in cancelled with its sheet has nobody left to tell
      if !Task.isCancelled {
        credentials.errorMessage = message(for: error)
      }
      return false
    }
  }
}
