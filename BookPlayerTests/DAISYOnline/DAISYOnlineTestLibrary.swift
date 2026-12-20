//
//  DAISYOnlineTestLibrary.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import BookPlayerKit
import Foundation

/// A library on disk for DAISY Online return tests (fork): a folder of book folders, a stand-in library
/// service that lists each folder there and deletes it with its folder, and loans that return books from
/// it through the fake library's client, for the account "account"
@MainActor
final class DAISYOnlineTestLibrary {
  /// The library's own folder
  let folder: URL
  let service = LibraryServiceProtocolMock()

  init(in scratch: URL) throws {
    let folder = scratch.appendingPathComponent("Processed", isDirectory: true)
    self.folder = folder
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    service.getSimpleItemWithClosure = { path in
      FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path) ? Self.item(at: path) : nil
    }
    service.deleteModeClosure = { items, _ in
      try items.forEach { try FileManager.default.removeItem(at: folder.appendingPathComponent($0.relativePath)) }
    }
  }

  func copies() -> DAISYOnlineLibraryCopies {
    DAISYOnlineLibraryCopies(
      libraryFolder: folder,
      libraryService: service,
      remover: LibraryItemRemover(
        libraryService: service,
        playerManager: PlayerManagerProtocolMock(),
        syncService: SyncServiceProtocolMock()
      )
    )
  }

  func loans(downloads: DAISYOnlineDownloads, client: DODPClient) -> DAISYOnlineLoans {
    DAISYOnlineLoans(downloads: downloads, copies: copies()) { accountID in
      accountID == "account" ? client : nil
    }
  }

  /// A book folder at `path`, marked with `mark` when there is one
  func placeCopy(at path: String, mark: DAISYOnlineLoanMark?) throws {
    let bookFolder = folder.appendingPathComponent(path, isDirectory: true)
    try FileManager.default.createDirectory(at: bookFolder, withIntermediateDirectories: true)
    try mark?.write(toBookFolder: bookFolder)
  }

  func exists(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path)
  }

  /// The fake library has the book with content id `id` on loan to the reader, as CELA's "Aliens Stole My
  /// Body", and wants it back unless `requiresReturn` is false
  static func scriptOnLoan(_ id: String, requiresReturn: Bool = true, at transport: DODPFakeTransport) {
    transport.answerContentListsByID([DODPContentListID.issued: .reply(DODPFixtures.contentList(ids: [id]))])
    let metadata = String(decoding: DODPFixtures.celaBookMetadata, as: UTF8.self)
      .replacingOccurrences(of: "requiresReturn=\"true\"", with: "requiresReturn=\"\(requiresReturn)\"")
    transport.script(.getContentMetadata, .reply(Data(metadata.utf8)))
  }

  /// The library's row for the bound book at `path`
  static func item(at path: String) -> SimpleLibraryItem {
    SimpleLibraryItem(
      title: (path as NSString).lastPathComponent,
      details: "",
      speed: 1,
      currentTime: 0,
      duration: 100,
      percentCompleted: 0,
      isFinished: false,
      relativePath: path,
      remoteURL: nil,
      artworkURL: nil,
      orderRank: 0,
      parentFolder: nil,
      originalFileName: path,
      lastPlayDate: nil,
      type: .bound,
      uuid: path,
      externalResources: nil
    )
  }
}
