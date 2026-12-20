//
//  MediaServerAccountRowTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import BookPlayerKit
import XCTest

/// Media Servers lists only signed-in accounts, one row each, grouped by service. The list and the
/// line under each row are what tell services apart now that there are no per-service sections.
final class MediaServerAccountRowTests: XCTestCase {
  private let detailFormatKey = "integration_account_detail_format"

  private func hummingbird(id: String, name: String, user: String = "matt") -> MediaServerRow {
    MediaServerRow(
      HummingbirdConnectionData(
        id: id,
        url: URL(string: "https://hummingbird.example.org")!,
        serverName: name,
        userName: user,
        password: "secret"
      )
    )
  }

  private func library(id: String, name: String) -> MediaServerRow {
    MediaServerRow(
      DAISYOnlineConnectionData(
        id: id,
        url: URL(string: "https://dodp.example.org/")!,
        serverName: name,
        userName: "reader",
        password: "secret"
      )
    )
  }

  func testListsNothingWhenNoServiceHasAnAccount() {
    XCTAssertTrue(MediaServerAccountRow.list([:]).isEmpty)
    XCTAssertTrue(MediaServerAccountRow.list([.jellyfin: [], .daisyOnline: []]).isEmpty)
  }

  func testGroupsByServiceInTheAddMenuOrderAndKeepsEachServicesOwnOrder() {
    let rows = MediaServerAccountRow.list([
      .daisyOnline: [library(id: "1", name: "CELA")],
      .hummingbird: [hummingbird(id: "2", name: "Second"), hummingbird(id: "3", name: "First")],
    ])

    XCTAssertEqual(rows.map(\.kind), [.hummingbird, .hummingbird, .daisyOnline])
    XCTAssertEqual(rows.map(\.server.serverName), ["Second", "First", "CELA"])
  }

  func testIdsStayUniqueWhenTwoServicesUseTheSameAccountId() {
    let rows = MediaServerAccountRow.list([
      .hummingbird: [hummingbird(id: "same", name: "NNELS")],
      .daisyOnline: [library(id: "same", name: "CELA")],
    ])

    XCTAssertEqual(Set(rows.map(\.id)).count, 2)
  }

  func testDetailNamesTheServiceThenTheUser() throws {
    let format = detailFormatKey.localized
    XCTAssertNotEqual(format, detailFormatKey, "the detail format string is missing")
    let row = try XCTUnwrap(MediaServerAccountRow.list([.daisyOnline: [library(id: "1", name: "CELA")]]).first)

    XCTAssertEqual(row.detail, String(format: format, IntegrationKind.daisyOnline.displayName, "reader"))
    XCTAssertTrue(row.detail.hasPrefix(IntegrationKind.daisyOnline.displayName))
    XCTAssertTrue(row.detail.hasSuffix("reader"))
  }

  /// NNELS's row is named NNELS, so saying NNELS again under it would only make VoiceOver repeat itself
  func testAServerNamedAfterItsServiceIsNotNamedTwice() throws {
    let row = try XCTUnwrap(
      MediaServerAccountRow.list([.hummingbird: [hummingbird(id: "1", name: HummingbirdServer.libraryName)]]).first
    )

    XCTAssertEqual(row.detail, "matt")
  }

  func testDetailIsJustTheServiceWithoutAUserName() throws {
    let row = try XCTUnwrap(
      MediaServerAccountRow.list([.hummingbird: [hummingbird(id: "1", name: "NNELS", user: "")]]).first
    )

    XCTAssertEqual(row.detail, HummingbirdServer.libraryName)
  }

  /// `.localized` hands back the key itself when the entry is missing, which the Add menu would show
  func testEveryServiceHasASummaryForTheAddMenu() {
    for kind in IntegrationKind.allCases {
      XCTAssertFalse(kind.addMenuSummary.isEmpty, "\(kind)")
      XCTAssertFalse(kind.addMenuSummary.hasPrefix("integration_"), "\(kind) has no summary string")
    }
  }
}
