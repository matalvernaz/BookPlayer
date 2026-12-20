//
//  DAISYOnlineRoute.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The screens a DAISY Online library's navigation stack pushes (fork)
enum DAISYOnlineRoute: Hashable {
  /// One book's details
  case book(DAISYOnlineBookRef)
  /// The library's menus, search and browse as the library asks them, then the books they lead to
  case find
}
