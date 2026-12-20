//
//  BookOperation.swift
//  BookPlayer
//
//  Created by Gianni Carlo on 8/30/18.
//  Copyright © 2018 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation
import IDZSwiftCommonCrypto
import Sentry
import UniformTypeIdentifiers
import ZipArchive

/// Reference: https://www.avanderlee.com/swift/asynchronous-operations/
public class ImportOperation: Operation {
  public let files: [URL]
  public let libraryService: LibraryServiceProtocol
  public var processedFiles = [URL]()
  public var suggestedFolderName: String?
  /// A folder the files come from that this import owns, like the Transfer from Computer flow's
  /// holding folder: it never suggests a folder name, and it's removed when the import finishes.
  private let ownedSourceRoot: URL?
  /// Media-server provenance of downloaded files, brought into the library with them (fork).
  /// Nil for imports that can't carry any (Transfer from Computer) and in tests that don't need it
  private let mediaServerSourceStore: MediaServerSourceStore?
  /// The provenance of the DAISY books in a folder downloaded outside Documents (a DAISY Online loan)
  private let landingSource: MediaServerSourceInfo?
  /// What a downloaded zip's provenance goes to: each extracted audio file or wrapping folder,
  /// by its URL in the extraction folder, until it lands in the library
  private var zipExtractedSources = [URL: MediaServerSourceInfo]()
  /// What didn't import, said to the person when the import is done (fork): DAISY books refused or
  /// that couldn't be laid out, and zips that don't open
  public private(set) var failureMessages = [String]()
  /// Folders this import unpacked or copied into, removed when it finishes (fork)
  private var workFolders = [URL]()
  /// DAISY sources to remove when the import finishes (fork): every book in them is in, and the rest of
  /// what they hold is imported by then
  private var daisySourcesToRelease = [(source: URL, books: [URL])]()

  private let lockQueue = DispatchQueue(label: "com.bookplayer.asyncoperation", attributes: .concurrent)

  public override var isAsynchronous: Bool {
    return true
  }

  private var _isExecuting: Bool = false
  public override private(set) var isExecuting: Bool {
    get {
      return lockQueue.sync { () -> Bool in
        return _isExecuting
      }
    }
    set {
      willChangeValue(forKey: "isExecuting")
      lockQueue.sync(flags: [.barrier]) {
        _isExecuting = newValue
      }
      didChangeValue(forKey: "isExecuting")
    }
  }

  private var _isFinished: Bool = false
  public override private(set) var isFinished: Bool {
    get {
      return lockQueue.sync { () -> Bool in
        return _isFinished
      }
    }
    set {
      willChangeValue(forKey: "isFinished")
      lockQueue.sync(flags: [.barrier]) {
        _isFinished = newValue
      }
      didChangeValue(forKey: "isFinished")
    }
  }

  init(files: [URL],
       libraryService: LibraryServiceProtocol,
       ownedSourceRoot: URL? = nil,
       mediaServerSourceStore: MediaServerSourceStore? = nil,
       landingSource: MediaServerSourceInfo? = nil) {
    self.files = files
    self.libraryService = libraryService
    self.ownedSourceRoot = ownedSourceRoot
    self.mediaServerSourceStore = mediaServerSourceStore
    self.landingSource = landingSource
  }

  public override func start() {
    guard !isCancelled else {
      finish()
      return
    }

    isFinished = false
    isExecuting = true
    main()
  }

  func finish() {
    let sortDescriptor = NSSortDescriptor(key: "path", ascending: true, selector: #selector(NSString.localizedStandardCompare(_:)))
    let orderedSet = NSOrderedSet(array: self.processedFiles)

    if let sortedFiles = orderedSet.sortedArray(using: [sortDescriptor]) as? [URL] {
      self.processedFiles = sortedFiles
    }

    for release in daisySourcesToRelease {
      releaseDAISYSource(release.source, books: release.books)
    }
    for folder in workFolders {
      try? FileManager.default.removeItem(at: folder)
    }

    if let ownedSourceRoot {
      try? FileManager.default.removeItem(at: ownedSourceRoot)
    }

    isExecuting = false
    isFinished = true
  }

  func getInfo() -> [String: String] {
    var dictionary = [String: Int]()
    for file in self.files {
      dictionary[file.pathExtension] = (dictionary[file.pathExtension] ?? 0) + 1
    }
    var finalInfo = [String: String]()
    for (key, value) in dictionary {
      finalInfo[key] = "\(value)"
    }

    return finalInfo
  }

  func handleZip(file: URL, remainingFiles: [URL]) {
    self.suggestedFolderName = file.deletingPathExtension().lastPathComponent

    // Unzip to temporary directory
    let documentsURL = DataManager.getDocumentsFolderURL()

    let tempDirectoryURL = try! FileManager.default.url(
      for: .itemReplacementDirectory,
      in: .userDomainMask,
      appropriateFor: documentsURL,
      create: true
    )

    /// A downloaded zip's provenance goes to what's extracted from it: the zip itself is removed
    /// below and never reaches the library
    let zipSource = MediaServerSourceStore.documentsRelativePath(of: file).flatMap {
      mediaServerSourceStore?.takeLandedSource(at: $0)
    }

    SSZipArchive.unzipFile(atPath: file.path, toDestination: tempDirectoryURL.path, progressHandler: nil) { _, success, error in
      self.workFolders.append(tempDirectoryURL)

      // Fork: a zip that doesn't open is kept and said. It used to be deleted before this check, losing
      // a download that a retry, or another app, could still open.
      guard success else {
        self.restoreLandedSource(zipSource, of: file)
        self.failureMessages.append(String(format: "import_failure_unreadable_zip".localized, file.lastPathComponent))
        self.noteKeptSource(file)
        self.processFile(from: remainingFiles)
        return
      }

      // Fork: DAISY books in it land as bound books, and whatever else it holds imports as before
      if let landing = self.landDAISYBooks(
        unpackedIn: tempDirectoryURL,
        from: file,
        fallbackName: file.deletingPathExtension().lastPathComponent,
        landedSource: zipSource
      ) {
        self.processFile(from: remainingFiles + landing.leftovers)
        return
      }

      try? FileManager.default.removeItem(at: file)

      let enumerator = FileManager.default.enumerator(
        at: tempDirectoryURL,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants], errorHandler: { (url, error) -> Bool in
          print("directoryEnumerator error at \(url): ", error)
          return true
        })!

      var files = [URL]()
      for case let fileURL as URL in enumerator {
        files.append(fileURL)
      }

      if let zipSource {
        for fileURL in files where Self.carriesZipProvenance(fileURL) {
          self.zipExtractedSources[fileURL] = zipSource
        }
      }

      self.processFile(from: remainingFiles + files)
    }
  }

  /// Extracted entries that take a zip's provenance: audio files, and folders (a zip that wraps its
  /// tracks in a folder lands that folder as one item). Covers and other sidecars don't, so they
  /// leave no entries behind.
  private static func carriesZipProvenance(_ url: URL) -> Bool {
    if url.isDirectoryFolder {
      return true
    }
    return UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) ?? false
  }

  /// Records a file's provenance under the library path it landed at: a zip's, for its extracted
  /// contents, or the landed entries of a download in Documents (a folder brings its contents').
  /// `documentsRelativePath` is read before the file is copied, since an app-managed source is
  /// removed afterwards.
  private func resolveProvenance(of file: URL, documentsRelativePath: String?, at libraryRelativePath: String) {
    guard let mediaServerSourceStore else { return }

    if let zipSource = zipExtractedSources.removeValue(forKey: file) {
      mediaServerSourceStore.setSource(zipSource, for: libraryRelativePath)
    } else if let documentsRelativePath {
      mediaServerSourceStore.resolveLandedSources(from: documentsRelativePath, to: libraryRelativePath)
    }
  }

  func getNextAvailableURL(for url: URL) -> URL {
    guard FileManager.default.fileExists(atPath: url.path)  else {
      return url
    }

    let destinationBaseURL = DataManager.getProcessedFolderURL()
    let filename = url.deletingPathExtension().lastPathComponent
    let fileExt = url.pathExtension

    // set initial state for new file name
    var newFileName = ""
    var counter = 0
    var mutableURL = destinationBaseURL.appendingPathComponent(url.lastPathComponent)

    while FileManager.default.fileExists(atPath: mutableURL.path) {
      counter += 1
      newFileName = "\(filename)-\(counter)"

      if !fileExt.isEmpty {
        newFileName += ".\(fileExt)"
      }

      mutableURL = destinationBaseURL.appendingPathComponent(newFileName)
    }

    return mutableURL
  }

  private func hasExistingBook(_ fileURL: URL) -> Bool {
    guard
      let existingBook = self.libraryService.findBooks(containing: fileURL)?.first,
      let existingFileURL = existingBook.fileURL,
      !FileManager.default.fileExists(atPath: existingFileURL.path)
    else { return false }

    let documentsRelativePath = MediaServerSourceStore.documentsRelativePath(of: fileURL)
    let existingRelativePath = existingBook.relativePath

    // Add support for iCloud documents
    let accessGranted = fileURL.startAccessingSecurityScopedResource()

    defer { fileURL.stopAccessingSecurityScopedResource() }

    do {
      // create parent folder if it doesn't exist
      let parentFolder = existingFileURL.deletingLastPathComponent()

      if !FileManager.default.fileExists(atPath: parentFolder.path) {
        try FileManager.default.createDirectory(at: parentFolder, withIntermediateDirectories: true, attributes: nil)
      }

      try FileManager.default.copyItem(at: fileURL, to: existingFileURL)

      /// The file refills the existing book, so its provenance goes there too. Before the source
      /// goes, like `processFile`'s
      if let existingRelativePath {
        resolveProvenance(of: fileURL, documentsRelativePath: documentsRelativePath, at: existingRelativePath)
      }

      if DataManager.isAppManagedSource(fileURL) {
        fileURL.disableFileProtection()
        try? FileManager.default.removeItem(at: fileURL)
      }

      existingFileURL.disableFileProtection()
    } catch {
      SentrySDK.capture(error: error) { scope in
        scope.setContext(value: [
          "source": fileURL.path,
          "destination": existingFileURL.path,
          "securityScopedAccess": accessGranted
        ], key: "import")
      }
      SentrySDK.flush(timeout: 2)
      fatalError("Existing book, fail to move file from \(fileURL) to \(existingFileURL). Error: \(error.localizedDescription)")
    }

    return true
  }

  public override func main() {
    self.detectFolderOrganization()
    self.processFile(from: self.files)
  }

  private func detectFolderOrganization() {
    guard files.count > 1 else { return }

    var topLevelImportPaths: Set<String> = [
      DataManager.getDocumentsFolderURL().resolvingSymlinksInPath().path,
      DataManager.getSharedFilesFolderURL().resolvingSymlinksInPath().path,
      DataManager.getInboxFolderURL().resolvingSymlinksInPath().path,
    ]
    if let ownedSourceRoot {
      topLevelImportPaths.insert(ownedSourceRoot.resolvingSymlinksInPath().path)
    }
    var parentFolders = Set<String>()

    for file in files {
        let parentURL = file.deletingLastPathComponent()

        guard !topLevelImportPaths.contains(parentURL.resolvingSymlinksInPath().path) else { continue }

        parentFolders.insert(parentURL.lastPathComponent)
    }

    guard parentFolders.count == 1, let folderName = parentFolders.first else { return }
    suggestedFolderName = folderName
  }

  func processFile(from files: [URL]) {
    var mutableFiles = files
    guard !mutableFiles.isEmpty else {
      return self.finish()
    }

    let currentFile = mutableFiles.removeFirst()

    guard !self.hasExistingBook(currentFile) else {
      return processFile(from: mutableFiles)
    }

    NotificationCenter.default.post(name: .processingFile, object: nil, userInfo: ["filename": currentFile.lastPathComponent])

    if shouldUnzip(currentFile) {
      self.handleZip(file: currentFile, remainingFiles: mutableFiles)
      return
    }

    // Add support for iCloud documents
    let accessGranted = currentFile.startAccessingSecurityScopedResource()

    defer { currentFile.stopAccessingSecurityScopedResource() }

    // Fork: a folder holding DAISY books lands them as bound books
    if currentFile.isDirectoryFolder, let leftovers = landDAISYFolder(currentFile) {
      return processFile(from: mutableFiles + leftovers)
    }

    let destinationURL = self.getNextAvailableURL(for: currentFile)
    let documentsRelativePath = MediaServerSourceStore.documentsRelativePath(of: currentFile)

    do {
      try FileManager.default.copyItem(at: currentFile, to: destinationURL)

      /// Items land at the library root, so the landed name is the whole relativePath; a later move
      /// out of the root re-keys it in LibraryService. Recorded before the source goes, so a download
      /// folder that's gone from Documents never still holds entries the import was about to take
      /// (`MediaServerSourceTracker` lets go of a missing folder's entries).
      resolveProvenance(of: currentFile, documentsRelativePath: documentsRelativePath, at: destinationURL.lastPathComponent)

      if DataManager.isAppManagedSource(currentFile) {
        currentFile.disableFileProtection()
        try FileManager.default.removeItem(at: currentFile)
      }

      destinationURL.disableFileProtection()
    } catch {
      SentrySDK.capture(error: error) { scope in
        scope.setContext(value: [
          "source": currentFile.path,
          "destination": destinationURL.path,
          "securityScopedAccess": accessGranted
        ], key: "import")
      }
      SentrySDK.flush(timeout: 2)
      fatalError("Fail to move file from \(currentFile) to \(destinationURL). Error: \(error.localizedDescription)")
    }

    self.processedFiles.append(destinationURL)
    self.processFile(from: mutableFiles)
  }

  func shouldUnzip(_ file: URL) -> Bool {
    return file.pathExtension == "zip" || file.pathExtension == "lpf"
  }

  // MARK: - DAISY books (fork)

  /// Lands the DAISY books in an unpacked folder (see `DAISYPackageImporter`). Nil when it holds no
  /// DAISY book.
  /// - Parameters:
  ///   - source: the zip or folder it came from: removed once every book in it is in, kept otherwise so
  ///     it can be tried again
  ///   - landedSource: the source's media-server provenance, already taken from the store
  /// - Returns: what's left in it for the ordinary import, and whether the source goes
  private func landDAISYBooks(
    unpackedIn folder: URL,
    from source: URL,
    fallbackName: String,
    landedSource: MediaServerSourceInfo?
  ) -> (leftovers: [URL], sourceGoes: Bool)? {
    // Only the app's own sources are recorded, and only they are ever removed
    let recordedSource = DataManager.isAppManagedSource(source)
      ? DAISYLandingJournal.Source(
        url: source,
        documentsFolder: DataManager.getDocumentsFolderURL(),
        sharedFilesFolder: DataManager.getSharedFilesFolderURL()
      )
      : nil
    let loan = landedSource.flatMap(DAISYOnlineLoanMark.init(source:))
    guard let outcome = DAISYPackageImporter().importBooks(
      from: folder,
      into: DataManager.getProcessedFolderURL(),
      fallbackName: fallbackName,
      source: recordedSource,
      sourceFingerprint: recordedSource == nil ? nil : DAISYLandingJournal.SourceFingerprint(of: source),
      loan: loan
    ) else {
      return nil
    }

    processedFiles.append(contentsOf: outcome.landed)
    for book in outcome.landed {
      // Its hidden .daisy folder too, which the walk over the folder skips
      book.disableFileProtection()
      DAISYNavigation.directory(inBookFolder: book).disableFileProtection()
    }
    failureMessages.append(contentsOf: outcome.failures.map(Self.message(for:)))
    // Like an unpacked zip's top-level items, each book in the library is that server item's, even when
    // another of its books failed. A loan's other files stay out: nothing would tie them to the loan
    if let landedSource {
      for book in outcome.landed + outcome.alreadyIn {
        mediaServerSourceStore?.setSource(landedSource, for: book.lastPathComponent)
      }
    }
    let leftovers = loan == nil ? outcome.leftovers : []

    guard outcome.failures.isEmpty else {
      restoreLandedSource(landedSource, of: source)
      noteKeptSource(source)
      return (leftovers, false)
    }
    if let landedSource {
      for leftover in leftovers where Self.carriesZipProvenance(leftover) {
        zipExtractedSources[leftover] = landedSource
      }
    }
    if recordedSource != nil {
      let books = outcome.landed + outcome.alreadyIn
      if leftovers.isEmpty {
        // Nothing else of it is to come in: it goes now, so a kill later in the import leaves no copy
        // to be offered again
        releaseDAISYSource(source, books: books)
      } else {
        // Its other contents come in from the unpacked copy as the import goes on
        daisySourcesToRelease.append((source, books))
      }
    }
    return (leftovers, true)
  }

  /// A folder of DAISY books is copied to work in, beside the library so the moves stay on one volume,
  /// and the folder itself stays as it is until every book in it is in. Nil when it holds none.
  private func landDAISYFolder(_ folder: URL) -> [URL]? {
    guard DAISYPackageImporter().containsBook(in: folder) else {
      return nil
    }

    let copy: URL
    do {
      let workFolder = try FileManager.default.url(
        for: .itemReplacementDirectory,
        in: .userDomainMask,
        appropriateFor: DataManager.getDocumentsFolderURL(),
        create: true
      )
      workFolders.append(workFolder)
      copy = workFolder.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
      try FileManager.default.copyItem(at: folder, to: copy)
    } catch {
      failureMessages.append(String(format: "daisy_import_failed".localized, folder.lastPathComponent, error.localizedDescription))
      noteKeptSource(folder)
      return []
    }

    // A downloaded folder is one server item: its own entry goes to its books, and its files' entries
    // are dropped, since the books' files are renamed
    let documentsRelativePath = MediaServerSourceStore.documentsRelativePath(of: folder)
    let landedSource = documentsRelativePath.flatMap { mediaServerSourceStore?.takeLandedSource(at: $0) } ?? landingSource
    let landing = landDAISYBooks(
      unpackedIn: copy.deletingLastPathComponent(),
      from: folder,
      fallbackName: folder.lastPathComponent,
      landedSource: landedSource
    )
    if let documentsRelativePath, landing?.sourceGoes == true {
      mediaServerSourceStore?.removeLandedSources(under: documentsRelativePath)
    }
    return landing?.leftovers ?? []
  }

  /// Puts a source's provenance back where it was when the source is kept
  private func restoreLandedSource(_ info: MediaServerSourceInfo?, of source: URL) {
    guard let info, let documentsRelativePath = MediaServerSourceStore.documentsRelativePath(of: source) else {
      return
    }
    mediaServerSourceStore?.registerLandingSource(info, at: documentsRelativePath)
  }

  /// Says a source that didn't import is still there, when it's in a folder the app offers imports from
  private func noteKeptSource(_ source: URL) {
    guard DataManager.isAppManagedSource(source), !isInOwnedSourceRoot(source) else {
      return
    }
    failureMessages.append(String(format: "import_failure_file_kept".localized, source.lastPathComponent))
  }

  private func isInOwnedSourceRoot(_ url: URL) -> Bool {
    guard let ownedSourceRoot else {
      return false
    }
    let rootPath = ownedSourceRoot.resolvingSymlinksInPath().path
    return url.resolvingSymlinksInPath().path.hasPrefix(rootPath + "/")
  }

  /// Says in each book's journal that the source can go, then removes it (only ever an app's own source,
  /// which its books recorded). The landing sweep removes it if the app dies in between.
  private func releaseDAISYSource(_ source: URL, books: [URL]) {
    source.disableFileProtection()
    DAISYPackageImporter().releaseSource(at: source, books: books)
  }

  static func message(for failure: DAISYPackageImporter.Failure) -> String {
    switch failure.reason {
    case .refused(.textOnly):
      return String(format: "daisy_import_text_only".localized, failure.name)
    case .refused(.protected):
      return String(format: "daisy_import_protected".localized, failure.name)
    case .refused(.noAudio):
      return String(format: "daisy_import_no_audio".localized, failure.name)
    case .refused(.unreadable):
      return String(format: "daisy_import_unreadable".localized, failure.name)
    case .couldNotLand(let detail):
      return String(format: "daisy_import_failed".localized, failure.name, detail)
    }
  }
}
