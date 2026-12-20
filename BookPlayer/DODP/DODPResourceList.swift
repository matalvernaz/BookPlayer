//
//  DODPResourceList.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// The files a book is made of, from getContentResources (fork). Read strictly: a resource without an
/// address, a place in the book or a size fails the whole list, since a book downloaded without one of
/// its files would look whole and play wrong. Where each file goes is checked separately
/// (`DODPLocalPath`), when the download is planned.
struct DODPResourceList: Equatable {
  let resources: [DODPResource]
  /// When the loan ends, if the service says
  let returnBy: Date?
  let lastModifiedDate: Date?

  /// DODP 1.0 section 4.4.5.2: protected resources have MIME types starting with this
  static let protectedTypePrefix = "application/x-pdtb"

  init(response: DODPXMLElement) throws {
    guard let list = response.child("resources") else {
      throw DODPError.malformedResponse(.getContentResources, reason: "no resources")
    }
    self.resources = try list.children("resource").enumerated().map { index, element in
      try Self.resource(element, index: index)
    }
    self.returnBy = list.attributes["returnBy"].flatMap(ISO8601Date.date(from:))
    self.lastModifiedDate = list.attributes["lastModifiedDate"].flatMap(ISO8601Date.date(from:))
  }

  /// Whether any file is protected with PDTB2, which this app can't open
  var isProtected: Bool {
    resources.contains { $0.mimeType.lowercased().hasPrefix(Self.protectedTypePrefix) }
  }

  /// All the files' sizes together, in bytes
  var totalSize: Int {
    resources.reduce(0) { $0 + $1.size }
  }

  private static func resource(_ element: DODPXMLElement, index: Int) throws -> DODPResource {
    guard let uri = element.attributes["uri"], !uri.isEmpty,
      let localURI = element.attributes["localURI"], !localURI.isEmpty,
      let size = element.attributes["size"].flatMap(Int.init), size >= 0
    else {
      throw DODPError.malformedResponse(.getContentResources, reason: "resource \(index) is incomplete")
    }
    return DODPResource(
      uri: uri,
      mimeType: element.attributes["mimeType"] ?? "",
      size: size,
      localURI: localURI
    )
  }
}
