//
//  DAISYOnlineLibrary.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// A library that lends books over DAISY Online (fork): what the sign-in screen offers by name, so a
/// reader never has to know a service address. Any other library is reached by its address.
struct DAISYOnlineLibrary: Hashable, Identifiable, Sendable {
  /// What the app calls the library. A library's own name, never translated
  let name: String
  /// Its DAISY Online service address
  let serviceURL: URL

  var id: URL { serviceURL }

  /// The protocol's name, as the Media Servers list and its screens call it. Never translated
  static let serviceName = "DAISY Online"

  /// CELA's Direct to Player service, for Canadian readers with print disabilities
  static let cela = DAISYOnlineLibrary(name: "CELA", serviceURL: URL(string: "https://dodp.celalibrary.ca/")!)

  /// The libraries offered by name, in the order shown
  static let known: [DAISYOnlineLibrary] = [cela]

  /// A library given by its address: the known one at that address, else one named after the address's
  /// host. Nil when the words aren't an https address, since the password goes in the body of the first
  /// call and must never cross the network readable
  static func at(address: String) -> DAISYOnlineLibrary? {
    let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      let url = URL(string: trimmed),
      url.scheme?.lowercased() == "https",
      let host = url.host(percentEncoded: false),
      !host.isEmpty
    else {
      return nil
    }
    if let known = known.first(where: { $0.serviceURL.canonicalDedupKey == url.canonicalDedupKey }) {
      return known
    }
    return DAISYOnlineLibrary(name: host, serviceURL: url)
  }
}
