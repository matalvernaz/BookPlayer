//
//  DAISYBookReader.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// What each format's reader gives the parser
protocol DAISYBookReader {
  var version: DAISYNavigation.DAISYVersion { get }
  var metadata: DAISYBookMetadata { get }
  /// SMIL files in reading order, relative to the unpacked root
  var smilOrder: [String] { get }
  var headings: [DAISYNavigationEntry] { get }
  var pages: [DAISYNavigationEntry] { get }
  var customTestKinds: [String: DAISYNavigation.SkippableKind] { get }
  var warnings: [String] { get }
}

/// Reading text both formats' readers need
extension DAISYBookReader {
  /// The text with its whitespace collapsed, or nil when that leaves nothing
  func nonEmpty(_ text: String?) -> String? {
    guard let text else {
      return nil
    }
    let trimmed = DAISYMarkupElement.collapseWhitespace(text)
    return trimmed.isEmpty ? nil : trimmed
  }

  /// "1 of 3", "Volume 1 of 3"
  func parseSetInfo(_ text: String?) -> DAISYNavigation.SetInfo? {
    guard let text else {
      return nil
    }
    let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    guard numbers.count >= 2, numbers[0] >= 1, numbers[1] >= numbers[0] else {
      return nil
    }
    return DAISYNavigation.SetInfo(volume: numbers[0], volumeCount: numbers[1])
  }
}
