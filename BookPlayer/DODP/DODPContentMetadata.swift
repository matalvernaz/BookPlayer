//
//  DODPContentMetadata.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// What a service says about one book, from getContentMetadata (fork). Dublin Core fields are matched
/// by local name, so any prefix the service picks for them reads the same.
struct DODPContentMetadata: Equatable, Sendable {
  let contentID: String
  let title: String
  /// "Daisy 2.02", "ANSI/NISO Z39.86-2005", or whatever else the service offers
  let format: String?
  let creators: [String]
  let narrators: [String]
  let publisher: String?
  let descriptions: [String]
  let languages: [String]
  /// The book's size in bytes, all files together
  let size: Int64?
  /// Whether the book has to be given back (a loan) rather than kept (a purchase or a free book)
  let requiresReturn: Bool
  let category: String?
  /// The service's `meta` elements, name to content
  let meta: [String: String]

  /// DODP 1.0 section 4.4.5.2: a protected book carries this meta, value "2005-1"
  static let protectionMetaName = "pdtb2:specVersion"

  /// The suffix of the meta a DAISY book uses to say what it holds: dtb:multimediaType in DAISY 3,
  /// ncc:multimediaType in 2.02. Whether a service passes it on isn't known yet
  static let multimediaTypeMetaSuffix = "multimediatype"

  init(response: DODPXMLElement, contentID: String) throws {
    guard let metadataContainer = response.child("contentMetadata"),
      let metadata = metadataContainer.child("metadata")
    else {
      throw DODPError.malformedResponse(.getContentMetadata, reason: "no contentMetadata")
    }
    self.contentID = metadata.childText("identifier") ?? contentID
    // The title is required; a book without one is still listed, under its id
    self.title = metadata.childText("title") ?? contentID
    self.format = metadata.childText("format")
    self.creators = Self.texts(of: "creator", in: metadata)
    self.narrators = Self.texts(of: "narrator", in: metadata)
    self.publisher = metadata.childText("publisher")
    self.descriptions = Self.texts(of: "description", in: metadata)
    self.languages = Self.texts(of: "language", in: metadata)
    self.size = metadata.childText("size").flatMap(Int64.init)
    // Required by the schema. Left out, the book is treated as a loan, so Return stays on offer
    self.requiresReturn = DODPResponseReader.boolean(metadataContainer.attributes["requiresReturn"]) ?? true
    self.category = metadataContainer.attributes["category"]
    var meta = [String: String]()
    for element in metadata.children("meta") {
      guard let name = element.attributes["name"], let content = element.attributes["content"] else {
        continue
      }
      meta[name] = content
    }
    self.meta = meta
  }

  /// Whether the service says the book is protected with PDTB2, which this app can't open
  var isProtected: Bool {
    meta[Self.protectionMetaName] != nil
  }

  /// The book's multimedia type when the service passes it on ("audioFullText", "textNCX"...)
  var multimediaType: String? {
    meta.first { $0.key.lowercased().hasSuffix(Self.multimediaTypeMetaSuffix) }?.value
  }

  private static func texts(of name: String, in element: DODPXMLElement) -> [String] {
    element.children(name).map(\.trimmedText).filter { !$0.isEmpty }
  }
}
