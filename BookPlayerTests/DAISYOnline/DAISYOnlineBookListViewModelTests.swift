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

  /// CELA still listed a returned book more than a minute later (2026-12-20)
  func testABookGivenBackStaysOffTheBookshelfUntilTheLibraryCatchesUp() async {
    let returned = DAISYOnlineReturnedBooks()
    returned.record(accountID: "account", bookID: "a")
    returned.record(accountID: "another", bookID: "b")
    let viewModel = DAISYOnlineBookListViewModel.bookshelf(client: client) { returned.shelf($0, accountID: "account") }

    await loadBookshelf(viewModel, issued: ["a", "b"])
    XCTAssertEqual(viewModel.books.map(\.id), ["b"], "another account's return is its own")

    await loadBookshelf(viewModel, issued: ["b"])
    await loadBookshelf(viewModel, issued: ["a", "b"])
    XCTAssertEqual(viewModel.books.map(\.id), ["a", "b"], "once the library left it out, a book on loan again shows")
  }

  private func loadBookshelf(_ viewModel: DAISYOnlineBookListViewModel, issued: [String]) async {
    transport.answerContentListsByID([
      "issued": .reply(DODPFixtures.contentList("issued", ids: issued)),
      "new": .reply(DODPFixtures.contentList("new", ids: [])),
    ])
    await viewModel.load()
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

  /// CELA lists each book's text version beside its audio one; only what can be listened to is shown
  func testSearchResultsLeaveOutTextVersionsAndHaveToBeBorrowed() async {
    transport.answerContentListsByID(["q1-c1-aliens stole my body": .reply(DODPFixtures.celaSearchResults)])
    let viewModel = DAISYOnlineBookListViewModel.results(client: client, listID: "q1-c1-aliens stole my body")

    await viewModel.load()

    XCTAssertEqual(viewModel.books.map(\.id), [
      "120086-searchRef-D3_AUD_D2P", "766399-searchRef-D3_AUD_D2P", "4847058-searchRef-D2_AUD_D2P", "6268552-searchRef-D3_AUD_D2P",
    ])
    XCTAssertTrue(viewModel.books.allSatisfy { !$0.isOnShelf && !$0.isNew })
  }

  func testOnlyCELAsTextVersionsAreLeftOut() {
    XCTAssertTrue(CELASearchRef.isTextOnly("120086-searchRef-D3_TXT_D2P"))
    XCTAssertFalse(CELASearchRef.isTextOnly("120086-searchRef-D3_AUD_D2P"))
    XCTAssertFalse(CELASearchRef.isTextOnly("4847058-searchRef-D2_AUD_D2P"))
    XCTAssertFalse(CELASearchRef.isTextOnly("120086"), "an id of another form is kept")
    XCTAssertFalse(CELASearchRef.isTextOnly("TXT-searchRef-D3"), "too short to say")
    XCTAssertFalse(CELASearchRef.isTextOnly("120086-searchRef-D3_BRL_D2P"), "content it doesn't know is kept")
    XCTAssertFalse(CELASearchRef.isTextOnly("D3_TXT_D2P"), "no marker, no format")
  }

  func testARowNamesWhoReadsTheBookAfterItsAuthors() throws {
    let narrated = String(decoding: DODPFixtures.celaBookMetadata, as: UTF8.self)
      .replacingOccurrences(of: "<ns1:narrator></ns1:narrator>", with: "<ns1:narrator>Anne Hancock</ns1:narrator>")
    let metadata = try DODPContentMetadata(
      response: DODPResponseReader.responseElement(of: Data(narrated.utf8), status: 200, operation: .getContentMetadata),
      contentID: "120086"
    )
    let subtitle = DAISYOnlineBookRow.subtitle

    XCTAssertEqual(subtitle(metadata, false), "Bruce Coville, " + String(format: "daisy_online_read_by".localized, "Anne Hancock"))
    XCTAssertEqual(
      subtitle(metadata, true),
      "Bruce Coville, " + String(format: "daisy_online_read_by".localized, "Anne Hancock") + ", " + "daisy_online_new_book".localized
    )
    XCTAssertEqual(subtitle(nil, false), "", "nothing until the metadata comes")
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
