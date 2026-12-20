//
//  DAISYOnlineBookDownload.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Downloads one book from a DAISY Online library into a folder (fork): issues it, asks for its files,
/// refuses a book this app can't play, then fetches each
/// file. A file already in the folder at its full size is kept, so a download that stopped carries on
/// where it was. Each file is fetched into a staging folder outside the book's, so no name the book
/// uses can meet it, and moved into place only once its size is right.
struct DAISYOnlineBookDownload: BPLogger {
  /// Why a file was thrown away
  enum Failure: DODPLogSafeError, Equatable {
    /// It arrived at another size than the library said
    case incomplete
    /// The library still hadn't got the book ready after `notReadyAsks` more asks
    case notReady
  }

  /// How far a download has got
  enum Step: Equatable {
    /// The library is getting the book ready; it's asked again every `notReadyPause`
    case waitingForLibrary
    /// `done` of `total` files are in
    case files(done: Int, total: Int)
  }

  /// The pause before asking again for a book the library hasn't got ready. CELA had a book's files
  /// 72 s after issuing it (2026-12-20)
  static let notReadyPause: Duration = .seconds(30)
  /// How many more times it's asked before the reader is told to try later: about 5 minutes, more when
  /// the library is slow to answer
  static let notReadyAsks = 10

  let client: DODPClient
  let fetcher: DAISYOnlineFileFetching
  var pause: DODPPause = DODPPauses.real

  /// Downloads `book` into `folder`, staging each file in `staging` (outside `folder`), telling `report`
  /// how far it has got
  func run(
    _ book: DAISYOnlineBookRef,
    into folder: URL,
    staging: URL,
    report: @MainActor (Step) -> Void
  ) async throws {
    let plan = try DAISYOnlineDownloadPlan(resources: try await readyFiles(of: book, report: report))
    await report(.files(done: 0, total: plan.files.count))
    for (index, file) in plan.files.enumerated() {
      try Task.checkCancellation()
      try await fetch(file, into: folder, stagedAs: staging.appendingPathComponent(String(index)))
      await report(.files(done: index + 1, total: plan.files.count))
    }
  }

  /// The book's files, once the library has them ready. The book is issued first, on the bookshelf
  /// already or not: a service must answer true for a book it has issued (DODP 1.0, 5.1.4), and CELA
  /// builds a lent book's files again when it's issued. It drops them some hours after the borrow and
  /// then answers "Resource for '<id>' is not found", with the book still on the bookshelf; after an
  /// issue the files came 72 s later, and an issue asked while it built them took 31 s to say no
  /// (2026-12-20). So while the book isn't issued or its files aren't there, the reader is told the
  /// library is getting it ready, once, and it's asked again every `notReadyPause`, up to
  /// `notReadyAsks` times. Once issued it isn't issued again, which could only hold the library up. A
  /// cancel ends the wait. A book from the "new" list that's refused wasn't lent, and says so at once.
  private func readyFiles(of book: DAISYOnlineBookRef, report: @MainActor (Step) -> Void) async throws -> DODPResourceList {
    var isIssued = false
    for ask in 0...Self.notReadyAsks {
      if ask > 0 {
        try await pause(Self.notReadyPause)
      }
      if !isIssued {
        isIssued = try await issued(book)
      }
      if isIssued, let files = try await builtFiles(of: book) {
        return files
      }
      if ask == 0 {
        Self.logger.info("DAISY Online: the library is getting a book ready, waiting for it")
        await report(.waitingForLibrary)
      }
    }
    throw Failure.notReady
  }

  /// Whether the library issued the book. False only for a book on the bookshelf it said no to, which it
  /// may be getting ready; a book from the "new" list it refused throws
  private func issued(_ book: DAISYOnlineBookRef) async throws -> Bool {
    do {
      try await client.issue(book.id)
      return true
    } catch DODPError.refused(.issueContent) where !book.isNew {
      return false
    }
  }

  /// The book's files, or nil while the library says they aren't there
  private func builtFiles(of book: DAISYOnlineBookRef) async throws -> DODPResourceList? {
    do {
      return try await client.resources(book.id)
    } catch let error as DODPError where error.faultKind == .invalidOperation {
      return nil
    }
  }

  private func fetch(_ file: DAISYOnlineDownloadPlan.File, into folder: URL, stagedAs part: URL) async throws {
    let destination = file.pathComponents.reduce(folder) { $0.appendingPathComponent($1) }
    if Self.size(of: destination) == file.size {
      return
    }
    for needed in [destination.deletingLastPathComponent(), part.deletingLastPathComponent()] {
      try FileManager.default.createDirectory(at: needed, withIntermediateDirectories: true)
    }
    var request = URLRequest(url: file.source)
    // Only a file at the library's own address gets its session cookie
    client.cookies.apply(to: &request)
    try await fetcher.fetch(request, to: part)
    guard Self.size(of: part) == file.size else {
      try? FileManager.default.removeItem(at: part)  // Thrown away whatever happens; the failure says why
      throw Failure.incomplete
    }
    if FileManager.default.fileExists(atPath: destination.path) {
      try FileManager.default.removeItem(at: destination)
    }
    try FileManager.default.moveItem(at: part, to: destination)
  }

  private static func size(of url: URL) -> Int? {
    (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int  // Nil when it's not there
  }
}
