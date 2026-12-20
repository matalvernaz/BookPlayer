//
//  HummingbirdBuiltInServerMove.swift
//  BookPlayerKit
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Moves Hummingbird sign-ins saved at a typed address to the built-in server (fork). Builds before
/// December 2026 let a reader type any Hummingbird's address. There's one server now, and the same NNELS
/// name and password work there, so every saved sign-in moves to it at launch
/// (`HummingbirdConnectionData.movedToTheBuiltInServer`). One NNELS name saved at two addresses becomes
/// one sign-in: the active one if it's among them, else the first saved.
///
/// Books name the sign-in they came from by id, for their progress and returns. A move keeps the id. A
/// dropped duplicate's id is remembered as another name for the one kept, so its books still reach the
/// account.
@MainActor
struct HummingbirdBuiltInServerMove {
  /// A dropped sign-in's id → the id of the one kept for the same name
  static let aliasesDefaultsKey = "hummingbird_connection_aliases"

  struct Outcome: Equatable {
    let moved: Int
    let removed: Int
  }

  let store: IntegrationConnectionStore<HummingbirdConnectionData>
  let defaults: UserDefaults

  func run() -> Outcome {
    let activeID = store.activeConnectionID
    let activeFirst = store.connections.filter { $0.id == activeID } + store.connections.filter { $0.id != activeID }

    // Duplicates go first, so the moves below can't land on another row of the same account
    var keptIDByName: [String: String] = [:]
    var duplicates: [String: String] = [:]
    for connection in activeFirst {
      if let keptID = keptIDByName[connection.userID] {
        duplicates[connection.id] = keptID
      } else {
        keptIDByName[connection.userID] = connection.id
      }
    }
    // The aliases are saved before any row goes: stopped in between, the next launch finds the
    // duplicates still there and makes the same choice, but a row gone with no alias would cut its
    // books off for good
    if !duplicates.isEmpty {
      // An earlier alias that named a row dropped now follows it to the row kept in its place
      let earlier = Self.aliases(in: defaults).mapValues { duplicates[$0] ?? $0 }
      defaults.set(earlier.merging(duplicates) { _, new in new }, forKey: Self.aliasesDefaultsKey)
    }
    for droppedID in duplicates.keys {
      store.remove(id: droppedID)
    }

    // In place, never through upsert, which makes each row it saves the active one: a move stopped
    // part-way through would leave another account active at the next launch
    let toMove = store.connections.filter(\.needsMovingToTheBuiltInServer)
    for connection in toMove {
      store.replace(id: connection.id, with: connection.movedToTheBuiltInServer())
    }
    return Outcome(moved: toMove.count, removed: duplicates.count)
  }

  /// The id a book's sign-in goes by now: for a dropped duplicate, the one kept in its place
  static func currentID(for id: String, defaults: UserDefaults) -> String {
    aliases(in: defaults)[id] ?? id
  }

  private static func aliases(in defaults: UserDefaults) -> [String: String] {
    defaults.dictionary(forKey: aliasesDefaultsKey) as? [String: String] ?? [:]
  }
}
