//
//  DAISYFileIndex.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Every file of an unpacked DAISY book, so links can find them (fork). Links in real books don't match
/// the files exactly: "BAGW0001.SMIL" for bagw0001.smil (made on Windows), "my%20book.mp3", "audio\001.mp3",
/// accents composed differently after a trip through a Mac. So a link is cleaned up and looked up ignoring
/// case and Unicode composition, after an exact match is tried.
struct DAISYFileIndex {
  let root: URL
  /// Every file, relative to the root, "/"-separated, as named on disk
  let paths: [String]
  private let pathsByKey: [String: String]

  /// Folders that zip tools add and that are never part of a book
  static let ignoredDirectoryNames: Set<String> = ["__macosx"]

  init(root: URL, fileManager: FileManager = .default) {
    self.root = root
    var found: [String] = []

    if let enumerator = fileManager.enumerator(atPath: root.path) {
      while let relative = enumerator.nextObject() as? String {
        let name = (relative as NSString).lastPathComponent
        let isDirectory = (enumerator.fileAttributes?[.type] as? FileAttributeType) == .typeDirectory

        // Hidden entries (".DS_Store", "._" AppleDouble files, our own .daisy) and the __MACOSX folder
        if name.hasPrefix(".") || DAISYFileIndex.ignoredDirectoryNames.contains(name.lowercased()) {
          if isDirectory {
            enumerator.skipDescendants()
          }
          continue
        }
        if !isDirectory {
          found.append(relative)
        }
      }
    }

    self.paths = found.sorted()
    var keys: [String: String] = [:]
    for path in self.paths {
      let key = DAISYFileIndex.key(for: path)
      if keys[key] == nil {
        keys[key] = path
      }
    }
    self.pathsByKey = keys
  }

  private static func key(for path: String) -> String {
    path.precomposedStringWithCanonicalMapping.lowercased()
  }

  /// The file at a relative path, as it's named on disk: exactly, else ignoring case and composition
  func file(at relativePath: String) -> String? {
    if paths.contains(relativePath) {
      return relativePath
    }
    return pathsByKey[DAISYFileIndex.key(for: relativePath)]
  }

  func url(for relativePath: String) -> URL {
    root.appendingPathComponent(relativePath, isDirectory: false)
  }

  func data(at relativePath: String) -> Data? {
    try? Data(contentsOf: url(for: relativePath))
  }

  /// A link in the file at `documentPath`, split into the file it names (cleaned up, relative to the root,
  /// not checked against the index) and its fragment. Nil for a link to another site or one that climbs
  /// out of the book with "..".
  static func resolve(_ href: String, from documentPath: String) -> (path: String, fragment: String?)? {
    var linkText = href.trimmingCharacters(in: .whitespacesAndNewlines)
    var fragment: String?

    if let hash = linkText.firstIndex(of: "#") {
      let rawFragment = String(linkText[linkText.index(after: hash)...])
      fragment = rawFragment.removingPercentEncoding ?? rawFragment
      linkText = String(linkText[..<hash])
    }
    if let query = linkText.firstIndex(of: "?") {
      linkText = String(linkText[..<query])
    }

    // A scheme means another site or a file outside the book ("http:", "file:"); "C:" is a Windows drive
    if let colon = linkText.firstIndex(of: ":"), !linkText[..<colon].contains("/") {
      return nil
    }

    // Percent-decoding never turns "+" into a space: that's only for form data, and "+" is a legal file name
    let decoded = linkText.removingPercentEncoding ?? linkText
    let slashed = decoded.replacingOccurrences(of: "\\", with: "/")

    // A link with no file part is to the document itself
    if slashed.isEmpty {
      return (documentPath, fragment)
    }

    // Relative to the document's folder, or to the book's root for a link starting with "/"
    var components: [String] = []
    if !slashed.hasPrefix("/") {
      components = Array(documentPath.split(separator: "/").map(String.init).dropLast())
    }
    for component in slashed.split(separator: "/", omittingEmptySubsequences: true) {
      switch component {
      case ".":
        continue
      case "..":
        guard !components.isEmpty else {
          return nil
        }
        components.removeLast()
      default:
        components.append(String(component))
      }
    }
    guard !components.isEmpty else {
      return nil
    }
    return (components.joined(separator: "/"), fragment)
  }

  /// Resolves a link and finds its file in the index
  func resolveFile(_ href: String, from documentPath: String) -> (path: String, fragment: String?)? {
    guard let resolved = DAISYFileIndex.resolve(href, from: documentPath),
          let path = file(at: resolved.path) else {
      return nil
    }
    return (path, resolved.fragment)
  }

  /// The folder part of a relative path, "" at the root
  static func directory(of path: String) -> String {
    let components = path.split(separator: "/")
    return components.dropLast().joined(separator: "/")
  }
}
