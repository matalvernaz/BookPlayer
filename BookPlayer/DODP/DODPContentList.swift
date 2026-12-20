//
//  DODPContentList.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// One book in a content list (fork)
struct DODPContentItem: Equatable, Sendable, Identifiable {
  let id: String
  /// Usually the title
  let label: DODPLabel?
  let lastModifiedDate: Date?
}

/// A content list from getContentList: the bookshelf ("issued"), or the results a menu led to (fork)
struct DODPContentList: Equatable, Sendable {
  let id: String
  let label: DODPLabel?
  /// How many items the whole list has, whatever part of it was asked for
  let totalItems: Int
  let firstItem: Int?
  let lastItem: Int?
  let items: [DODPContentItem]

  init(id: String, label: DODPLabel?, totalItems: Int, firstItem: Int? = nil, lastItem: Int? = nil, items: [DODPContentItem]) {
    self.id = id
    self.label = label
    self.totalItems = totalItems
    self.firstItem = firstItem
    self.lastItem = lastItem
    self.items = items
  }

  init(response: DODPXMLElement) throws {
    guard let list = response.child("contentList") else {
      throw DODPError.malformedResponse(.getContentList, reason: "no contentList")
    }
    let items = list.children("contentItem").compactMap(Self.item)
    self.id = list.attributes["id"] ?? ""
    self.label = DODPLabel(element: list.child("label"))
    self.items = items
    self.totalItems = list.attributes["totalItems"].flatMap(Int.init) ?? items.count
    self.firstItem = list.attributes["firstItem"].flatMap(Int.init)
    self.lastItem = list.attributes["lastItem"].flatMap(Int.init)
  }

  /// A service that sends a total but no items for a request with no upper bound (lastItem -1), as
  /// KADOS-based services have been seen to, needs asking again for the range by number
  var isEmptyWithTotal: Bool {
    items.isEmpty && totalItems > 0
  }

  /// An item without an id can't be asked about or downloaded, so it isn't listed
  private static func item(_ element: DODPXMLElement) -> DODPContentItem? {
    guard let id = element.attributes["id"], !id.isEmpty else {
      return nil
    }
    return DODPContentItem(
      id: id,
      label: DODPLabel(element: element.child("label")),
      lastModifiedDate: element.attributes["lastModifiedDate"].flatMap(ISO8601Date.date(from:))
    )
  }
}
