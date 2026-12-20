//
//  MediaServersView.swift
//  BookPlayer
//
//  Created by Gianni Carlo on 5/26/26.
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import SwiftUI
import BookPlayerKit

/// Unified screen for media-server integrations. Has two presentation styles:
///
/// - `.libraryEntry`: sheet presented from the Library tab. Tap a row to activate
///   that server and open its library; `(i)` row accessory opens Connection Details
///   without changing the active connection.
/// - `.settings`: pushed into the Settings navigation stack. Row tap opens
///   Connection Details directly (no library entry from here); `(i)` is hidden
///   because the whole row is the same action.
///
/// In both styles: one list of the accounts actually signed in, each row naming its service, and one
/// Add Server menu offering every service with a line about it. A service with no account takes no
/// room on the list, so offering more services only lengthens that menu. Edit mode + swipe-to-delete
/// remove accounts.
struct MediaServersView: View {
  enum Style {
    /// Sheet from Library tab. Row tap activates + opens library. `(i)` is visible.
    case libraryEntry
    /// Pushed into Settings nav stack. Row tap opens Connection Details. `(i)` hidden.
    case settings
  }

  let jellyfinService: JellyfinConnectionService
  let audiobookshelfService: AudiobookShelfConnectionService
  let style: Style

  init(
    jellyfinService: JellyfinConnectionService,
    audiobookshelfService: AudiobookShelfConnectionService,
    style: Style = .libraryEntry
  ) {
    self.jellyfinService = jellyfinService
    self.audiobookshelfService = audiobookshelfService
    self.style = style
  }

  /// Single sheet-presentation state, driven by an enum so SwiftUI only ever sees
  /// one `.sheet(item:)` modifier. Stacking multiple sibling `.sheet(item:)` lets
  /// the second presentation drop silently when state changes happen back-to-back.
  @State private var presentedSheet: SheetRoute?

  /// Which integration finished signing in inside the Add Server sheet. Recorded there and consumed
  /// in the sheet's `onDismiss`, so the freshly added library presents *after* the dismissal has
  /// completed — presenting alongside it is the classic present-while-dismissing race, and the
  /// library sheet would silently never appear.
  @State private var completedSignInKind: IntegrationKind?
  @State private var editMode: EditMode = .inactive

  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss
  /// Hummingbird and SoundBooth (fork), from the environment so the init and its call sites stay
  /// upstream's
  @Environment(\.hummingbirdService) private var hummingbirdService
  @Environment(\.soundboothService) private var soundboothService
  /// DAISY Online libraries such as CELA (fork)
  @Environment(\.daisyOnlineService) private var daisyOnlineService

  /// Every signed-in account, grouped by service
  private var accounts: [MediaServerAccountRow] {
    MediaServerAccountRow.list([
      .jellyfin: jellyfinService.connections.map(MediaServerRow.init),
      .audiobookshelf: audiobookshelfService.connections.map(MediaServerRow.init),
      .hummingbird: hummingbirdService.connections.map(MediaServerRow.init),
      .soundbooth: soundboothService.connections.map(MediaServerRow.init),
      .daisyOnline: daisyOnlineService.accounts.connections.map(MediaServerRow.init),
    ])
  }

  var body: some View {
    let accounts = self.accounts
    Form {
      ThemedSection {
        if accounts.isEmpty {
          Text("integration_no_servers_message".localized)
            .foregroundStyle(theme.secondaryColor)
        } else {
          ForEach(accounts) { account in
            rowView(account)
          }
          .onDelete { indexSet in
            for index in indexSet {
              delete(accounts[index])
            }
          }
        }
      }
    }
    .applyListStyle(with: theme, background: theme.systemBackgroundColor)
    .navigationTitle("media_servers_title".localized)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if style == .libraryEntry {
        // In settings, the parent NavigationStack provides a back button — no X needed.
        ToolbarItem(placement: .cancellationAction) {
          Button { dismiss() } label: {
            Image(systemName: "xmark")
              .foregroundStyle(theme.linkColor)
          }
        }
      }
      if !accounts.isEmpty {
        ToolbarItem(placement: .primaryAction) {
          EditButton()
        }
      }
      ToolbarItem(placement: .primaryAction) {
        addMenu
      }
    }
    .environment(\.editMode, $editMode)
    // Deleting the last account takes the Edit button away, so editing would have no way to end
    .onChange(of: accounts.isEmpty) { _, isEmpty in
      if isEmpty { editMode = .inactive }
    }
    .tint(theme.linkColor)
    .sheet(
      item: $presentedSheet,
      onDismiss: {
        if let kind = completedSignInKind {
          completedSignInKind = nil
          presentedSheet = .library(kind)
        }
      }
    ) { route in
      switch route {
      case .addServer(let kind):
        addServerSheet(for: kind)
      case .library(let kind):
        librarySheet(for: kind)
      case .connectionDetails(let connectionId, let kind):
        connectionDetailsSheet(connectionId: connectionId, kind: kind)
      }
    }
  }

  // MARK: - Add menu

  /// Every service, each with a line saying what it brings in
  private var addMenu: some View {
    Menu {
      ForEach(IntegrationKind.allCases) { kind in
        Button {
          presentedSheet = .addServer(kind)
        } label: {
          Text(kind.displayName)
          Text(kind.addMenuSummary)
        }
      }
    } label: {
      Label("integration_add_server_button".localized, systemImage: "plus")
        .foregroundStyle(theme.linkColor)
    }
  }

  @ViewBuilder
  private func rowView(_ account: MediaServerAccountRow) -> some View {
    let server = account.server
    let kind = account.kind
    HStack {
      Button {
        switch style {
        case .libraryEntry:
          select(server, kind: kind)
        case .settings:
          // In Settings we don't navigate into the server; the row IS the
          // Connection Details action.
          presentedSheet = .connectionDetails(connectionId: server.id, kind: kind)
        }
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(server.serverName)
            .foregroundStyle(theme.primaryColor)
          Text(account.detail)
            .font(.caption)
            .foregroundStyle(theme.secondaryColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      if style == .libraryEntry {
        Button {
          // Show Connection Details scoped to THIS server (without activating it,
          // so the user's current active connection isn't changed by tapping info).
          presentedSheet = .connectionDetails(connectionId: server.id, kind: kind)
        } label: {
          Image(systemName: "info.circle")
            .imageScale(.large)
            .foregroundStyle(theme.linkColor)
        }
        .buttonStyle(.borderless)
        .accessibilityHidden(true)
      }
    }
    .swipeActions(edge: .trailing) {
      Button(role: .destructive) {
        delete(account)
      } label: {
        Label("logout_title".localized, systemImage: "trash")
      }
    }
    // In `.libraryEntry` mode, VoiceOver merges the row's main button + trailing
    // `(i)` button into a single element, hiding the info action. Surface it via
    // the actions rotor. (In `.settings`, row tap already opens Connection Details.)
    .accessibilityActions {
      if style == .libraryEntry {
        Button("integration_connection_details_title".localized) {
          presentedSheet = .connectionDetails(connectionId: server.id, kind: kind)
        }
      }
    }
  }

  // MARK: - Actions

  private func select(_ server: MediaServerRow, kind: IntegrationKind) {
    switch kind {
    case .jellyfin:
      jellyfinService.activateConnection(id: server.id)
    case .audiobookshelf:
      audiobookshelfService.activateConnection(id: server.id)
    case .hummingbird:
      hummingbirdService.activateConnection(id: server.id)
    case .soundbooth:
      soundboothService.activateConnection(id: server.id)
    case .daisyOnline:
      daisyOnlineService.accounts.activate(id: server.id)
    }
    presentedSheet = .library(kind)
  }

  private func delete(_ account: MediaServerAccountRow) {
    let server = account.server
    switch account.kind {
    case .jellyfin:
      jellyfinService.deleteConnection(id: server.id)
    case .audiobookshelf:
      audiobookshelfService.deleteConnection(id: server.id)
    case .hummingbird:
      hummingbirdService.deleteConnection(id: server.id)
    case .soundbooth:
      soundboothService.deleteConnection(id: server.id)
    case .daisyOnline:
      Task { await daisyOnlineService.remove(id: server.id) }
    }
  }

  // MARK: - Sheets

  @ViewBuilder
  private func addServerSheet(for kind: IntegrationKind) -> some View {
    switch kind {
    case .jellyfin:
      AddServerJellyfinSheet(connectionService: jellyfinService) {
        completedSignInKind = .jellyfin
      }
      .environmentObject(theme)
    case .audiobookshelf:
      AddServerAudiobookShelfSheet(connectionService: audiobookshelfService) {
        completedSignInKind = .audiobookshelf
      }
      .environmentObject(theme)
    case .hummingbird:
      AddServerHummingbirdSheet(connectionService: hummingbirdService) {
        completedSignInKind = .hummingbird
      }
      .environmentObject(theme)
    case .soundbooth:
      AddServerSoundBoothSheet(connectionService: soundboothService) {
        completedSignInKind = .soundbooth
      }
      .environmentObject(theme)
    case .daisyOnline:
      DAISYOnlineAddAccountSheet(service: daisyOnlineService) {
        completedSignInKind = .daisyOnline
      }
      .environmentObject(theme)
    }
  }

  @ViewBuilder
  private func librarySheet(for kind: IntegrationKind) -> some View {
    switch kind {
    case .jellyfin:
      JellyfinRootView(connectionService: jellyfinService)
    case .audiobookshelf:
      AudiobookShelfRootView(connectionService: audiobookshelfService)
    case .hummingbird:
      HummingbirdRootView(connectionService: hummingbirdService)
    case .soundbooth:
      SoundBoothRootView(connectionService: soundboothService)
    case .daisyOnline:
      DAISYOnlineRootView(service: daisyOnlineService)
    }
  }

  @ViewBuilder
  private func connectionDetailsSheet(connectionId: String, kind: IntegrationKind) -> some View {
    switch kind {
    case .jellyfin:
      ConnectionDetailsJellyfinSheet(
        connectionService: jellyfinService,
        connectionId: connectionId
      )
      .environmentObject(theme)
    case .audiobookshelf:
      ConnectionDetailsAudiobookShelfSheet(
        connectionService: audiobookshelfService,
        connectionId: connectionId
      )
      .environmentObject(theme)
    case .hummingbird:
      ConnectionDetailsHummingbirdSheet(
        connectionService: hummingbirdService,
        connectionId: connectionId
      )
      .environmentObject(theme)
    case .soundbooth:
      ConnectionDetailsSoundBoothSheet(
        connectionService: soundboothService,
        connectionId: connectionId
      )
      .environmentObject(theme)
    case .daisyOnline:
      NavigationStack {
        DAISYOnlineAccountDetailsView(service: daisyOnlineService, accountID: connectionId)
      }
      .environmentObject(theme)
    }
  }
}

/// Unified route enum driving the single `.sheet(item:)` modifier on MediaServersView.
private enum SheetRoute: Identifiable {
  case addServer(IntegrationKind)
  case library(IntegrationKind)
  case connectionDetails(connectionId: String, kind: IntegrationKind)

  var id: String {
    switch self {
    case .addServer(let kind):
      return "add-\(kind.rawValue)"
    case .library(let kind):
      return "lib-\(kind.rawValue)"
    case .connectionDetails(let connectionId, let kind):
      return "details-\(kind.rawValue)-\(connectionId)"
    }
  }
}

// MARK: - Add Server sheets
// Each wraps the pushed flow with a fresh VM constructed in `.addServer` mode, so its in-flight
// state is fully isolated from the active library session. `onSignedIn` fires BEFORE dismiss so the
// parent can record which library to present once the dismissal completes — presenting alongside a
// dismissal is the classic present-while-dismissing race, and the modal silently never appears.

private struct AddServerJellyfinSheet: View {
  let connectionService: JellyfinConnectionService
  @StateObject private var viewModel: JellyfinConnectionViewModel
  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  var onSignedIn: () -> Void

  init(connectionService: JellyfinConnectionService, onSignedIn: @escaping () -> Void) {
    self.connectionService = connectionService
    self.onSignedIn = onSignedIn
    self._viewModel = .init(
      wrappedValue: JellyfinConnectionViewModel(
        connectionService: connectionService,
        mode: .addServer
      )
    )
  }

  var body: some View {
    IntegrationConnectionFlowView(viewModel: viewModel, kind: .jellyfin, integrationName: "Jellyfin")
      .environmentObject(theme)
      .onChange(of: viewModel.signInCompletedAt) { _, newValue in
        guard newValue != nil else { return }
        onSignedIn()
        dismiss()
      }
  }
}

private struct AddServerAudiobookShelfSheet: View {
  let connectionService: AudiobookShelfConnectionService
  @StateObject private var viewModel: AudiobookShelfConnectionViewModel
  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  var onSignedIn: () -> Void

  init(connectionService: AudiobookShelfConnectionService, onSignedIn: @escaping () -> Void) {
    self.connectionService = connectionService
    self.onSignedIn = onSignedIn
    self._viewModel = .init(
      wrappedValue: AudiobookShelfConnectionViewModel(
        connectionService: connectionService,
        mode: .addServer
      )
    )
  }

  var body: some View {
    IntegrationConnectionFlowView(viewModel: viewModel, kind: .audiobookshelf, integrationName: "Audiobookshelf")
      .environmentObject(theme)
      .onChange(of: viewModel.signInCompletedAt) { _, newValue in
        guard newValue != nil else { return }
        onSignedIn()
        dismiss()
      }
  }
}

private struct AddServerHummingbirdSheet: View {
  let connectionService: HummingbirdConnectionService
  @StateObject private var viewModel: HummingbirdConnectionViewModel
  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  var onSignedIn: () -> Void

  init(connectionService: HummingbirdConnectionService, onSignedIn: @escaping () -> Void) {
    self.connectionService = connectionService
    self.onSignedIn = onSignedIn
    self._viewModel = .init(
      wrappedValue: HummingbirdConnectionViewModel(
        connectionService: connectionService,
        mode: .addServer
      )
    )
  }

  var body: some View {
    IntegrationConnectionFlowView(viewModel: viewModel, kind: .hummingbird, integrationName: "Hummingbird")
      .environmentObject(theme)
      .onChange(of: viewModel.signInCompletedAt) { _, newValue in
        guard newValue != nil else { return }
        onSignedIn()
        dismiss()
      }
  }
}

// MARK: - Connection details sheets (per-server, scoped via `connectionId`)
// Reuses `IntegrationConnectionView`'s saved-list rendering (signInFlow == nil),
// but the VM is initialized with a specific `connectionId` so the form data and
// the destructive actions (logout, customHeaders update) target THAT server
// rather than the service's active connection.

private struct ConnectionDetailsJellyfinSheet: View {
  let connectionService: JellyfinConnectionService
  @StateObject private var viewModel: JellyfinConnectionViewModel
  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  init(connectionService: JellyfinConnectionService, connectionId: String) {
    self.connectionService = connectionService
    self._viewModel = .init(
      wrappedValue: JellyfinConnectionViewModel(
        connectionService: connectionService,
        mode: .viewDetails,
        connectionId: connectionId
      )
    )
  }

  var body: some View {
    NavigationStack {
      IntegrationConnectionView(viewModel: viewModel, integrationName: "Jellyfin")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("done_title".localized) { dismiss() }
              .foregroundStyle(theme.linkColor)
          }
        }
    }
    .tint(theme.linkColor)
    .environmentObject(theme)
  }
}

private struct ConnectionDetailsAudiobookShelfSheet: View {
  let connectionService: AudiobookShelfConnectionService
  @StateObject private var viewModel: AudiobookShelfConnectionViewModel
  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  init(connectionService: AudiobookShelfConnectionService, connectionId: String) {
    self.connectionService = connectionService
    self._viewModel = .init(
      wrappedValue: AudiobookShelfConnectionViewModel(
        connectionService: connectionService,
        mode: .viewDetails,
        connectionId: connectionId
      )
    )
  }

  var body: some View {
    NavigationStack {
      IntegrationConnectionView(viewModel: viewModel, integrationName: "Audiobookshelf")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("done_title".localized) { dismiss() }
              .foregroundStyle(theme.linkColor)
          }
        }
    }
    .tint(theme.linkColor)
    .environmentObject(theme)
  }
}

private struct ConnectionDetailsHummingbirdSheet: View {
  let connectionService: HummingbirdConnectionService
  @StateObject private var viewModel: HummingbirdConnectionViewModel
  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  init(connectionService: HummingbirdConnectionService, connectionId: String) {
    self.connectionService = connectionService
    self._viewModel = .init(
      wrappedValue: HummingbirdConnectionViewModel(
        connectionService: connectionService,
        mode: .viewDetails,
        connectionId: connectionId
      )
    )
  }

  var body: some View {
    NavigationStack {
      IntegrationConnectionView(viewModel: viewModel, integrationName: "Hummingbird")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("done_title".localized) { dismiss() }
              .foregroundStyle(theme.linkColor)
          }
        }
    }
    .tint(theme.linkColor)
    .environmentObject(theme)
  }
}

// MARK: - SoundBooth sheets (fork)
// SoundBooth signs in with an emailed code, not the shared server-and-password flow, so its sheets
// show its own screens.

private struct AddServerSoundBoothSheet: View {
  let connectionService: SoundBoothConnectionService
  @StateObject private var viewModel: SoundBoothConnectionViewModel
  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  var onSignedIn: () -> Void

  init(connectionService: SoundBoothConnectionService, onSignedIn: @escaping () -> Void) {
    self.connectionService = connectionService
    self.onSignedIn = onSignedIn
    self._viewModel = .init(wrappedValue: SoundBoothConnectionViewModel(connectionService: connectionService))
  }

  var body: some View {
    NavigationStack {
      SoundBoothConnectionView(viewModel: viewModel)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("cancel_button".localized) { dismiss() }
              .foregroundStyle(theme.linkColor)
          }
        }
    }
    .tint(theme.linkColor)
    .environmentObject(theme)
    .onChange(of: viewModel.signInCompletedAt) { _, newValue in
      guard newValue != nil else { return }
      // Recorded first, so the new account's library opens once this sheet has closed
      onSignedIn()
      dismiss()
    }
  }
}

private struct ConnectionDetailsSoundBoothSheet: View {
  let connectionService: SoundBoothConnectionService
  let connectionId: String
  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      SoundBoothAccountDetailsView(connectionService: connectionService, connectionId: connectionId) {
        dismiss()
      }
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("done_title".localized) { dismiss() }
            .foregroundStyle(theme.linkColor)
        }
      }
    }
    .tint(theme.linkColor)
    .environmentObject(theme)
  }
}
