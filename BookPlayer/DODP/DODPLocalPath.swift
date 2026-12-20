//
//  DODPLocalPath.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Where a downloaded file goes inside its book, from the resource's `localURI` (fork). The service
/// chooses that path, so it's treated as hostile: only a plain relative path made of ordinary names is
/// accepted. Anything that could climb out of the book's folder ("..", an absolute path, a backslash,
/// a drive letter or scheme) or land on the files the import writes for itself (a name starting with
/// ".", such as `.daisy/`) is refused, and the book with it.
enum DODPLocalPath {
  /// More folders deep than any DAISY book goes
  static let maximumDepth = 16
  /// The longest file name APFS takes, in bytes of UTF-8
  static let maximumNameBytes = 255

  /// The path's names in order, or nil when it isn't a safe relative path
  static func components(of localURI: String) -> [String]? {
    // A query or a fragment has no place in a file's path; checked before decoding, since an
    // encoded "?" or "#" is part of a name
    guard !localURI.contains("?"), !localURI.contains("#"),
      let decoded = localURI.removingPercentEncoding,
      !decoded.isEmpty,
      !decoded.hasPrefix("/"),
      !decoded.contains("\\"),
      !decoded.contains(":")
    else {
      return nil
    }
    let names = decoded.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard names.count <= maximumDepth, names.allSatisfy(isOrdinaryName) else {
      return nil
    }
    return names
  }

  private static func isOrdinaryName(_ name: String) -> Bool {
    !name.isEmpty
      && !name.hasPrefix(".")
      && name.utf8.count <= maximumNameBytes
      && !name.unicodeScalars.contains { $0.properties.generalCategory == .control }
  }
}
