//
//  DAISYOnlineDownloadPlan.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Where each of a book's files comes from and goes (fork), checked before anything downloads: a book
/// this app can't play, or one with a file that would land outside its folder, is refused whole
struct DAISYOnlineDownloadPlan: Equatable {
  struct File: Equatable {
    let source: URL
    /// The file's path inside the book's folder, one name per folder
    let pathComponents: [String]
    /// Its size in bytes, as the library gave it
    let size: Int
  }

  /// Why a book can't be downloaded
  enum Refusal: DODPLogSafeError, Equatable {
    /// Protected with PDTB2, which this app can't open
    case protected
    /// No audio: a text-only book, which this app can't play
    case noAudio
    /// A file whose place in the book isn't a safe path inside its folder
    case unsafePath
    /// A file whose address isn't https: it may carry the reader's name and password
    case insecureFile
    /// Two files that would land in the same place, or a file where another file's folder goes: one
    /// would replace the other
    case duplicatePath
  }

  let files: [File]

  var totalSize: Int {
    files.reduce(0) { $0 + $1.size }
  }

  init(resources: DODPResourceList) throws {
    guard !resources.isProtected else {
      throw Refusal.protected
    }
    guard resources.resources.contains(where: { $0.mimeType.lowercased().hasPrefix(Self.audioTypePrefix) }) else {
      throw Refusal.noAudio
    }
    // Case folded: two names that differ only in case are one file on a case-insensitive volume
    var taken: Set<String> = []
    var folders: Set<String> = []
    self.files = try resources.resources.map { resource in
      guard let components = DODPLocalPath.components(of: resource.localURI) else {
        throw Refusal.unsafePath
      }
      guard let source = URL(string: resource.uri), source.scheme?.lowercased() == Self.secureScheme else {
        throw Refusal.insecureFile
      }
      let folded = components.map { $0.lowercased() }
      guard taken.insert(folded.joined(separator: "/")).inserted else {
        throw Refusal.duplicatePath
      }
      for depth in folded.indices.dropFirst() {
        folders.insert(folded.prefix(depth).joined(separator: "/"))
      }
      return File(source: source, pathComponents: components, size: resource.size)
    }
    guard taken.isDisjoint(with: folders) else {
      throw Refusal.duplicatePath
    }
  }

  private static let audioTypePrefix = "audio/"
  private static let secureScheme = "https"
}
