//
//  HummingbirdServer.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The one Hummingbird server BookPlayer signs in to (fork): COBD's, which serves NNELS. Built in so a
/// reader only ever signs in to NNELS with the name and password NNELS gave them, and never types a
/// server address. Moving the server means a new build of the app.
public enum HummingbirdServer {
  /// COBD's Hummingbird, running the NNELS plugin (cobdfamily/hummingbird and cobdfamily/nnels)
  public static let url = URL(string: "https://hummingbird.apps.blindhub.ca/")!

  /// The library the server serves, as the app names it: on the Media Servers list, the sign-in
  /// screen and the saved account. A library's own name, never translated
  public static let libraryName = "NNELS"

  /// Whether `address` is on the built-in server: https, its host and port, and no name or password
  /// of its own. Only such an address gets the reader's NNELS password
  public static func isOnTheServer(_ address: URL) -> Bool {
    address.scheme?.lowercased() == "https"
      && address.host?.lowercased() == url.host?.lowercased()
      && (address.port ?? httpsPort) == (url.port ?? httpsPort)
      && address.user == nil
      && address.password == nil
  }

  private static let httpsPort = 443
}
