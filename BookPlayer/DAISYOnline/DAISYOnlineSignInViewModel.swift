//
//  DAISYOnlineSignInViewModel.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Signing in to a DAISY Online library (fork): a library picked by name, or any other by its address,
/// then the reader's name and password. The account is saved only once the library takes them.
@MainActor
final class DAISYOnlineSignInViewModel: ObservableObject {
  /// Which library the reader picked
  enum LibraryChoice: Hashable {
    case known(DAISYOnlineLibrary)
    /// Another library, reached by the address typed in `address`
    case other
  }

  @Published var choice: LibraryChoice
  @Published var address = ""
  @Published var userName = ""
  @Published var password = ""
  @Published private(set) var isSigningIn = false
  /// What went wrong with the last try, in words for the reader
  @Published var errorMessage: String?

  private let service: DAISYOnlineService
  /// The account being signed in again, when there is one
  private let replacing: DAISYOnlineConnectionData?

  /// - Parameter replacing: an account to sign in again, whose library and name are filled in
  init(service: DAISYOnlineService, replacing: DAISYOnlineConnectionData? = nil) {
    self.service = service
    self.replacing = replacing
    guard let replacing else {
      self.choice = DAISYOnlineLibrary.known.first.map(LibraryChoice.known) ?? .other
      return
    }
    let library = DAISYOnlineLibrary.at(address: replacing.url.absoluteString)
    if let library, DAISYOnlineLibrary.known.contains(library) {
      self.choice = .known(library)
    } else {
      self.choice = .other
      self.address = replacing.url.absoluteString
    }
    self.userName = replacing.userName
  }

  /// The libraries offered by name
  var knownLibraries: [DAISYOnlineLibrary] { DAISYOnlineLibrary.known }

  /// The library the sign-in goes to: the one picked, or the one at the typed address when that's https
  var library: DAISYOnlineLibrary? {
    switch choice {
    case .known(let library):
      return library
    case .other:
      return DAISYOnlineLibrary.at(address: address)
    }
  }

  /// Whether the typed address is one the sign-in can't use: shown only once something is typed
  var isAddressRefused: Bool {
    choice == .other && !address.trimmingCharacters(in: .whitespaces).isEmpty && library == nil
  }

  var canSignIn: Bool {
    library != nil
      && !userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !password.isEmpty
      && !isSigningIn
  }

  /// Signs in and saves the account. True when the library took the name and password
  func signIn() async -> Bool {
    guard let library else {
      errorMessage = "daisy_online_error_insecure_address".localized
      return false
    }
    isSigningIn = true
    defer { isSigningIn = false }
    do {
      try await service.signIn(to: library, userName: userName, password: password, replacingID: replacing?.id)
      return true
    } catch {
      errorMessage = DAISYOnlineErrorMessage.text(for: error)
      return false
    }
  }
}
