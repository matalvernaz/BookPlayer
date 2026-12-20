//
//  MediaServerSourcePersistenceTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayerKit
import XCTest

/// How the provenance store keeps kinds older builds can't read apart from the ones they can (fork), so
/// going back to an older build never costs another provider's entries
final class MediaServerSourcePersistenceTests: MediaServerSourceStoreTestCase {
  private static let resolvedKey = MediaServerSourceStore.Key.resolved
  private static let shelfBook = MediaServerSourceInfo(kind: .daisyOnline, connectionId: "account-1", itemId: "120086")
  private static let absBook = MediaServerSourceInfo(kind: .audiobookshelf, connectionId: "conn-1", itemId: "li_1")

  /// The resolved map as an older build reads it: in one go, failing on any entry it can't read
  private func resolvedAsOlderBuildsRead() throws -> [String: MediaServerSourceInfo] {
    let data = try XCTUnwrap(userDefaults.data(forKey: Self.resolvedKey))
    XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(MediaServerKind.daisyOnline.rawValue))
    return try JSONDecoder().decode([String: MediaServerSourceInfo].self, from: data)
  }

  func testANewerKindIsKeptWhereOlderBuildsDontReadAndTheirEntriesStayReadable() throws {
    store.setSource(Self.absBook, for: "Dune.m4b")
    store.setSource(Self.shelfBook, for: "Aliens Stole My Body")

    XCTAssertEqual(try resolvedAsOlderBuildsRead(), ["Dune.m4b": Self.absBook])
    XCTAssertEqual(MediaServerSourceStore(userDefaults: userDefaults).allResolved, [
      "Dune.m4b": Self.absBook,
      "Aliens Stole My Body": Self.shelfBook,
    ])
  }

  func testMovesAndDeletesReachTheNewerKindsEntries() throws {
    store.setSource(Self.absBook, for: "Dune.m4b")
    store.setSource(Self.shelfBook, for: "Aliens Stole My Body")

    store.moveSources(from: "Aliens Stole My Body", to: "Kids/Aliens Stole My Body")
    XCTAssertEqual(MediaServerSourceStore(userDefaults: userDefaults).source(for: "Kids/Aliens Stole My Body"), Self.shelfBook)

    store.removeSources(under: "Kids")
    let reread = MediaServerSourceStore(userDefaults: userDefaults)
    XCTAssertEqual(reread.allResolved, ["Dune.m4b": Self.absBook])
    XCTAssertNil(userDefaults.data(forKey: MediaServerSourcePersistence.companionKey(for: Self.resolvedKey)))
    XCTAssertEqual(try resolvedAsOlderBuildsRead(), ["Dune.m4b": Self.absBook])
  }

  func testAnEntryThisBuildCantReadCostsOnlyItself() throws {
    let readable = try JSONEncoder().encode(Self.absBook)
    let unreadable = Data(#"{"kind":"fromALaterBuild","connectionId":"c","itemId":"i"}"#.utf8)
    let map = "{\"Dune.m4b\":\(String(decoding: readable, as: UTF8.self)),\"Later.m4b\":\(String(decoding: unreadable, as: UTF8.self))}"
    userDefaults.set(Data(map.utf8), forKey: Self.resolvedKey)

    XCTAssertEqual(MediaServerSourceStore(userDefaults: userDefaults).allResolved, ["Dune.m4b": Self.absBook])
  }
}
