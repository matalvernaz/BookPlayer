//
//  MediaServerSourcePersistence.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation
import os

/// How `MediaServerSourceStore` keeps each stage's map in UserDefaults (fork).
///
/// Entries of the kinds older builds know stay under the stage's own key, in its July 2026 shape. Newer
/// kinds go under a companion key that older builds never read: an older build decodes a stage's map in
/// one go, so a single entry of a kind it doesn't know would make it read the whole map as empty, and its
/// next save would wipe every provider's entries. Keeping them apart means going back to an older build
/// costs only the newer kinds' entries.
///
/// Both keys are read entry by entry, so an entry this build can't read (a kind from a later build, a
/// damaged entry) is skipped and logged, and costs only itself.
struct MediaServerSourcePersistence: BPLogger {
  let userDefaults: UserDefaults

  /// Where a stage keeps the entries older builds can't read
  static func companionKey(for key: String) -> String {
    key + companionSuffix
  }

  private static let companionSuffix = ".newerKinds"

  /// The stage's map: both keys, merged
  func read(_ key: String) -> [String: MediaServerSourceInfo] {
    let older = decode(userDefaults.data(forKey: key), key: key)
    let newer = decode(userDefaults.data(forKey: Self.companionKey(for: key)), key: key)
    return older.merging(newer) { olderEntry, _ in olderEntry }
  }

  /// Saves the stage's map, each entry under the key its kind belongs to. False when it couldn't be
  /// encoded, and nothing was saved
  @discardableResult
  func write(_ map: [String: MediaServerSourceInfo], to key: String) -> Bool {
    let older = map.filter { $0.value.kind.isReadableByOlderBuilds }
    let newer = map.filter { !$0.value.kind.isReadableByOlderBuilds }
    guard
      let olderData = try? JSONEncoder().encode(older),
      let newerData = try? JSONEncoder().encode(newer)
    else {
      Self.logger.error("media server sources: a map couldn't be encoded, nothing saved")
      return false
    }
    userDefaults.set(olderData, forKey: key)
    if newer.isEmpty {
      userDefaults.removeObject(forKey: Self.companionKey(for: key))
    } else {
      userDefaults.set(newerData, forKey: Self.companionKey(for: key))
    }
    return true
  }

  private func decode(_ data: Data?, key: String) -> [String: MediaServerSourceInfo] {
    guard let data else {
      return [:]
    }
    guard let entries = try? JSONDecoder().decode([String: LossyEntry].self, from: data) else {
      Self.logger.error("media server sources: \(key, privacy: .public) is unreadable, read as empty")
      return [:]
    }
    let readable = entries.compactMapValues(\.info)
    if readable.count < entries.count {
      Self.logger.warning("media server sources: skipped \(entries.count - readable.count) unreadable entries in \(key, privacy: .public)")
    }
    return readable
  }

  /// One entry, or nil when it can't be read
  private struct LossyEntry: Decodable {
    let info: MediaServerSourceInfo?

    init(from decoder: Decoder) throws {
      info = try? MediaServerSourceInfo(from: decoder)
    }
  }
}
