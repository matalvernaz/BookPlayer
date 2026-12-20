//
//  DAISYOnlineBookListViewModelTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// The DAISY Online bookshelf and search results (fork)
@MainActor
final class DAISYOnlineBookListViewModelTests: DODPClientTestCase {
  func testTheBookshelfShowsIssuedBooksThenOnesWaitingToBeIssued() async {
    transport.answerContentListsByID([
      "issued": .reply(DODPFixtures.contentList("issued", ids: ["a", "b"])),
      "new": .reply(DODPFixtures.contentList("new", ids: ["b", "c"])),
    ])
    let viewModel = DAISYOnlineBookListViewModel.bookshelf(client: client)

    await viewModel.load()

    XCTAssertEqual(viewModel.state, .loaded)
    XCTAssertEqual(viewModel.books.map(\.id), ["a", "b", "c"])
    XCTAssertEqual(viewModel.books.map(\.isNew), [false, false, true])
    XCTAssertTrue(viewModel.books.allSatisfy(\.isOnShelf))
  }

  func testTheBookshelfStillShowsWhenTheNewListFails() async {
    transport.answerContentListsByID([
      "issued": .reply(DODPFixtures.contentList("issued", ids: ["a"])),
      "new": .fail(URLError(.timedOut)),
    ])
    let viewModel = DAISYOnlineBookListViewModel.bookshelf(client: client)

    await viewModel.load()

    XCTAssertEqual(viewModel.state, .loaded)
    XCTAssertEqual(viewModel.books.map(\.id), ["a"])
  }

  func testABookshelfThatCantBeReadSaysWhy() async {
    transport.answerContentListsByID([
      "issued": .fail(URLError(.notConnectedToInternet)),
      "new": .reply(DODPFixtures.contentList("new", ids: [])),
    ])
    let viewModel = DAISYOnlineBookListViewModel.bookshelf(client: client)

    await viewModel.load()

    XCTAssertEqual(viewModel.state, .failed(URLError(.notConnectedToInternet).localizedDescription))
  }

  func testSearchResultsHaveToBeBorrowed() async {
    transport.answerContentListsByID(["q1-c1-aliens stole my body": .reply(DODPFixtures.celaSearchResults)])
    let viewModel = DAISYOnlineBookListViewModel.results(client: client, listID: "q1-c1-aliens stole my body")

    await viewModel.load()

    XCTAssertEqual(viewModel.books.count, 7)
    XCTAssertEqual(viewModel.books.first?.id, "120086-searchRef-D3_AUD_D2P")
    XCTAssertTrue(viewModel.books.allSatisfy { !$0.isOnShelf && !$0.isNew })
  }

  func testABooksDetailsAreAskedForOnce() async {
    transport.script(.getContentMetadata, .reply(DODPFixtures.celaBookMetadata))
    let viewModel = DAISYOnlineBookListViewModel.bookshelf(client: client)
    let book = DAISYOnlineBookRef(item: DODPContentItem(id: "120086", label: nil, lastModifiedDate: nil), isNew: false, isOnShelf: true)

    await viewModel.loadDetails(for: book)
    await viewModel.loadDetails(for: book)

    XCTAssertEqual(viewModel.details["120086"]?.creators, ["Bruce Coville"])
    XCTAssertEqual(transport.sent(.getContentMetadata).count, 1)
  }
}
