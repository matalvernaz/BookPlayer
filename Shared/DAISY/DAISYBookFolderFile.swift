//
//  DAISYBookFolderFile.swift
//  BookPlayerKit
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The small JSON files a DAISY book keeps in its hidden `.daisy` folder (fork): its navigation, its
/// landing journal, the loan it came from. Read and written the same way, so a fix reaches all of them
public enum DAISYBookFolderFile {
  /// Where the file called `name` lives in a book's folder
  public static func url(named name: String, inBookFolder folder: URL) -> URL {
    DAISYNavigation.directory(inBookFolder: folder).appendingPathComponent(name, isDirectory: false)
  }

  /// The file's contents, or nil when there's none or it can't be read as `Value`
  public static func read<Value: Decodable>(_ type: Value.Type, named name: String, fromBookFolder folder: URL) -> Value? {
    guard let data = try? Data(contentsOf: url(named: name, inBookFolder: folder)) else {
      return nil
    }
    return try? JSONDecoder().decode(type, from: data)
  }

  /// Writes the file in one piece, making the `.daisy` folder if it isn't there
  public static func write<Value: Encodable>(
    _ value: Value,
    named name: String,
    toBookFolder folder: URL,
    fileManager: FileManager = .default
  ) throws {
    try fileManager.createDirectory(at: DAISYNavigation.directory(inBookFolder: folder), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(value).write(to: url(named: name, inBookFolder: folder), options: .atomic)
  }
}
