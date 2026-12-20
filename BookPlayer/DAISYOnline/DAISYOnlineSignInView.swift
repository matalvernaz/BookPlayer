//
//  DAISYOnlineSignInView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The sign-in form for a DAISY Online library (fork): which library, then the name and password it gave
/// the reader. Draws and forwards; `DAISYOnlineSignInViewModel` decides.
struct DAISYOnlineSignInView: View {
  @StateObject private var viewModel: DAISYOnlineSignInViewModel
  /// Called once the library has taken the name and password and the account is saved
  let onSignedIn: () -> Void

  /// - Parameter replacing: an account to sign in again, whose library and name are filled in
  init(service: DAISYOnlineService, replacing: DAISYOnlineConnectionData? = nil, onSignedIn: @escaping () -> Void) {
    _viewModel = StateObject(wrappedValue: DAISYOnlineSignInViewModel(service: service, replacing: replacing))
    self.onSignedIn = onSignedIn
  }

  @EnvironmentObject private var theme: ThemeViewModel

  var body: some View {
    CredentialsSignInForm(model: viewModel, onSignedIn: onSignedIn) {
      librarySection
    }
  }

  /// No heading: the picker is already called Library, and VoiceOver would say it twice
  private var librarySection: some View {
    ThemedSection {
      Picker("library_title".localized, selection: $viewModel.choice) {
        ForEach(viewModel.knownLibraries) { library in
          Text(library.name)
            .tag(DAISYOnlineSignInViewModel.LibraryChoice.known(library))
        }
        Text("daisy_online_other_library".localized)
          .tag(DAISYOnlineSignInViewModel.LibraryChoice.other)
      }
      if viewModel.choice == .other {
        ClearableTextField("daisy_online_address_placeholder".localized, text: $viewModel.address)
          .keyboardType(.URL)
          .textContentType(.URL)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
      }
    } footer: {
      Text(
        viewModel.isAddressRefused
          ? "daisy_online_error_insecure_address".localized
          : "daisy_online_sign_in_footer".localized
      )
      .foregroundStyle(theme.secondaryColor)
    }
  }
}
