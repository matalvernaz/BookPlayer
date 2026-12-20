//
//  DODPRequest.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// One answer to a service's question, as getQuestions sends it (fork)
struct DODPUserResponse: Equatable, Sendable {
  let questionID: String
  /// The chosen choice's id, or the text typed. None for the reserved questions, which have no answer
  let value: String?

  init(questionID: String, value: String? = nil) {
    self.questionID = questionID
    self.value = value
  }

  /// DODP 1.0's reserved question ids. "default" asks for the service's main menu, "search" for its
  /// search menu and "back" for the menu before, where the service keeps one
  enum ReservedQuestion {
    static let mainMenu = "default"
    static let search = "search"
    static let back = "back"
  }

  /// The first question of a browse: the service's main menu
  static let mainMenu = DODPUserResponse(questionID: ReservedQuestion.mainMenu)
}

/// The content lists every DODP service keeps under these ids (fork). A dynamic menu can lead to more,
/// named by its `contentListRef`
enum DODPContentListID {
  /// The user's bookshelf: what's on loan to them
  static let issued = "issued"
  static let new = "new"
  static let expired = "expired"
}

/// One request to a DAISY Online service, its parameters typed (fork)
enum DODPRequest: Equatable, Sendable {
  case logOn(username: String, password: String)
  case logOff
  case getServiceAttributes
  case setReadingSystemAttributes(DODPReadingSystemAttributes)
  /// `firstItem` and `lastItem` count from 0; a `lastItem` of -1 asks for everything from `firstItem` on
  case getContentList(id: String, firstItem: Int, lastItem: Int)
  case getContentMetadata(contentID: String)
  case getContentResources(contentID: String)
  case issueContent(contentID: String)
  case returnContent(contentID: String)
  case getQuestions([DODPUserResponse])

  /// The whole of a content list
  static func wholeContentList(_ id: String) -> DODPRequest {
    .getContentList(id: id, firstItem: 0, lastItem: wholeListEnd)
  }

  /// The `lastItem` that asks for the rest of a list
  static let wholeListEnd = -1

  var operation: DODPOperation {
    switch self {
    case .logOn: .logOn
    case .logOff: .logOff
    case .getServiceAttributes: .getServiceAttributes
    case .setReadingSystemAttributes: .setReadingSystemAttributes
    case .getContentList: .getContentList
    case .getContentMetadata: .getContentMetadata
    case .getContentResources: .getContentResources
    case .issueContent: .issueContent
    case .returnContent: .returnContent
    case .getQuestions: .getQuestions
    }
  }
}

extension DODPRequest: CustomStringConvertible, CustomDebugStringConvertible {
  /// What a log may say about the request: the operation, and which part of a list. Never the password,
  /// what someone typed into a search, or which book or list it's about: those say what the reader borrows
  /// and looks for
  var description: String {
    switch self {
    case .getContentList(_, let firstItem, let lastItem):
      "\(operation.rawValue)(\(firstItem)...\(lastItem))"
    case .logOn, .logOff, .getServiceAttributes, .setReadingSystemAttributes, .getQuestions, .getContentMetadata,
      .getContentResources, .issueContent, .returnContent:
      operation.rawValue
    }
  }

  var debugDescription: String { description }
}
