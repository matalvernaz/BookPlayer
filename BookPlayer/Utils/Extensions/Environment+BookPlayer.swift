//
//  Environment+BookPlayer.swift
//  BookPlayer
//
//  Created by Gianni Carlo on 21/7/25.
//  Copyright © 2025 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

extension EnvironmentValues {
  @Entry var libraryService: LibraryService = .init()
  @Entry var accountService: AccountService = .init()
  @Entry var syncService: SyncService = .init()
  @Entry var playerLoaderService: PlayerLoaderService = .init()
  @Entry var playbackService: PlaybackService = .init()
  @Entry var syncQueueService: SyncQueueService = .init()
  /// The continued background upload task (placeholder: offers nothing until injected)
  @Entry var uploadContinuation: UploadContinuationController = .init()
  @Entry var jellyfinService: JellyfinConnectionService = .init()
  @Entry var audiobookshelfService: AudiobookShelfConnectionService = .init()
  /// Hummingbird (fork). Read by `MediaServersView` from here rather than taken in its init, so
  /// upstream's three call sites stay as they are
  @Entry var hummingbirdService: HummingbirdConnectionService = .init()
  /// SoundBooth (fork), read by `MediaServersView` the same way
  @Entry var soundboothService: SoundBoothConnectionService = .init()
  /// DAISY Online libraries (fork): the accounts and their sessions, and the books downloading
  @Entry var daisyOnlineService: DAISYOnlineService = .init()
  @Entry var daisyOnlineDownloads: DAISYOnlineDownloads = .init()
  /// Gives DAISY Online books back. Nil until `MainCoordinator` injects the real one, so a screen without
  /// it offers no Return rather than one that does nothing
  @Entry var daisyOnlineLoans: DAISYOnlineLoans? = nil
  /// Which library items came from a media server (fork). Unlike the placeholders here, the default
  /// is the real store: a second instance would cache what it read and miss the other's writes.
  /// `MainCoordinator` injects the same one
  @Entry var mediaServerSourceStore: MediaServerSourceStore = .shared
  /// Closes the whole media-server flow: Media Servers and the server browser on top of it. Set
  /// by whoever presents Media Servers (the library's sheet, an item's details), so the browser's
  /// Close, and the close after a confirmed import, end the flow they belong to.
  @Entry var closeMediaServers = CloseMediaServersAction {}
  @Entry var hardcoverService: HardcoverService = .init()
  @Entry var loadingState: LoadingOverlayState = .init()
  @Entry var playerState: PlayerState = .init()
  @Entry var passkeyService: PasskeyServiceProtocol = PasskeyService()
  /// Sticky-sort prefs service. The default is a placeholder shell; the real
  /// instance is injected by `MainCoordinator` after `AppServices` calls
  /// `setup(...)` on it.
  @Entry var preferencesService: PreferencesSyncService = .init()
}

extension EnvironmentValues {
  @Entry var listState: ListStateManager = .init()
  /// Cached path for containing folder of playing item in relation to a list path
  @Entry var playingItemParentPath: String?
  @Entry var libraryNode: LibraryNode?
  @Entry var importOperationState: ImportOperationState = .init()
}

/// Called like SwiftUI's `DismissAction`: `closeMediaServers()`
struct CloseMediaServersAction {
  let action: () -> Void

  func callAsFunction() {
    action()
  }
}
