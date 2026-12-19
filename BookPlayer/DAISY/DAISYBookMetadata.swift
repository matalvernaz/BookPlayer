//
//  DAISYBookMetadata.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Book details, as either format declares them
struct DAISYBookMetadata {
  var title: String?
  var authors: [String] = []
  var narrators: [String] = []
  var publisher: String?
  var language: String?
  var identifier: String?
  var multimediaType: String?
  var totalTime: TimeInterval?
  var setInfo: DAISYNavigation.SetInfo?
}
