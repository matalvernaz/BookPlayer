//
//  DAISYPackageLocator.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Finds the DAISY books in an unpacked folder (fork). A zip may hold the book at its top level, inside a
/// folder named after the book, or several books (a CD-era set with discinfo.html, one book per folder).
/// Anything that isn't DAISY (loose MP3s, an EPUB) gives no books, and the ordinary import takes it.
enum DAISYPackageLocator {
  enum Kind: Equatable {
    /// DAISY 2.02, found by its ncc.html
    case daisy202(nccPath: String)
    /// DAISY 3, found by its package file
    case daisy3(opfPath: String)
  }

  struct Book: Equatable {
    /// The book's folder, relative to the unpacked root ("" when the book is at the top)
    let directory: String
    let kind: Kind

    /// The file the book was found by: its ncc.html or its package file
    var packagePath: String {
      switch kind {
      case .daisy202(let nccPath): return nccPath
      case .daisy3(let opfPath): return opfPath
      }
    }
  }

  static func locateBooks(in index: DAISYFileIndex) -> [Book] {
    // An EPUB (even one with recorded audio) has its own player and its own rules
    if index.paths.contains(where: { $0.lowercased().hasSuffix("meta-inf/container.xml") }) {
      return []
    }

    var booksByDirectory: [String: Book] = [:]

    // DAISY 3 first: a book that ships both formats in one folder is read as DAISY 3, the richer one
    for path in index.paths where path.lowercased().hasSuffix(".opf") {
      guard isDigitalTalkingBookPackage(path, in: index) else {
        continue
      }
      let directory = DAISYFileIndex.directory(of: path)
      if booksByDirectory[directory] == nil {
        booksByDirectory[directory] = Book(directory: directory, kind: .daisy3(opfPath: path))
      }
    }

    for path in index.paths {
      let name = (path as NSString).lastPathComponent.lowercased()
      guard name == "ncc.html" || name == "ncc.htm" else {
        continue
      }
      let directory = DAISYFileIndex.directory(of: path)
      if booksByDirectory[directory] == nil {
        booksByDirectory[directory] = Book(directory: directory, kind: .daisy202(nccPath: path))
      }
    }

    return booksByDirectory.values.sorted { $0.directory.localizedStandardCompare($1.directory) == .orderedAscending }
  }

  /// Whether an OPF file is a DAISY 3 talking book's package: it says so in dc:format, or it lists an NCX.
  /// Other OPF files (an EPUB 2 package that lost its container) aren't ours.
  static func isDigitalTalkingBookPackage(_ path: String, in index: DAISYFileIndex) -> Bool {
    guard let data = index.data(at: path) else {
      return false
    }
    let document = DAISYMarkup.parse(data: data)
    let format = document.descendants(named: "format").map(\.text).joined(separator: " ").lowercased()
    if format.contains("z39.86") || format.contains("daisy") {
      return true
    }
    let items = document.descendants(named: "item")
    return items.contains { item in
      let mediaType = item.attribute("media-type")?.lowercased() ?? ""
      let href = item.attribute("href")?.lowercased() ?? ""
      return mediaType.contains("dtbncx") || href.hasSuffix(".ncx")
    }
  }

  /// Whether a book is protected with PDTB2, the DAISY copy protection we can't decrypt. The spec's own
  /// test is the "pdtb2:" metadata in the package file; a ".ppf" protected package file or a "x-pdtb"
  /// media type are just as sure. Encrypted audio keeps its ".mp3" name, so file names alone can't tell.
  static func isProtected(bookDirectory: String, packagePath: String?, in index: DAISYFileIndex) -> Bool {
    let prefix = bookDirectory.isEmpty ? "" : bookDirectory + "/"
    let bookPaths = index.paths.filter { $0.hasPrefix(prefix) }
    if bookPaths.contains(where: { $0.lowercased().hasSuffix(".ppf") }) {
      return true
    }

    guard let packagePath, let data = index.data(at: packagePath) else {
      return false
    }
    let document = DAISYMarkup.parse(data: data)
    for meta in document.descendants(named: "meta") {
      let name = meta.attribute("name")?.lowercased() ?? ""
      if name.hasPrefix("pdtb2:") {
        return true
      }
    }
    for item in document.descendants(named: "item") {
      let mediaType = item.attribute("media-type")?.lowercased() ?? ""
      if mediaType.contains("x-pdtb") {
        return true
      }
    }
    return false
  }
}
