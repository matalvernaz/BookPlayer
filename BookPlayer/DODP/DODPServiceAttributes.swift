//
//  DODPServiceAttributes.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The optional operations a service can offer (fork)
enum DODPOptionalOperation: String, CaseIterable, Sendable {
  case setBookmarks = "SET_BOOKMARKS"
  case getBookmarks = "GET_BOOKMARKS"
  case dynamicMenus = "DYNAMIC_MENUS"
  case serviceAnnouncements = "SERVICE_ANNOUNCEMENTS"
  case pdtb2KeyProvision = "PDTB2_KEY_PROVISION"
}

/// How a service lets people choose books (fork): elsewhere, such as its website ("out of band"), or by
/// browsing its menus from the reading system
enum DODPContentSelectionMethod: String, CaseIterable, Sendable {
  case outOfBand = "OUT_OF_BAND"
  case browse = "BROWSE"
}

/// What a service says it can do, from getServiceAttributes (fork). CELA, asked on 2026-12-19: books
/// chosen out of band, search, dynamic menus, no server-side back, no audio labels, nothing else.
///
/// Read leniently: a yes-or-no the service leaves out reads as no, and names this client doesn't know
/// are skipped, so a feature is only used when the service clearly offers it.
struct DODPServiceAttributes: Equatable, Sendable {
  let serviceProviderID: String?
  let serviceProviderName: String?
  let serviceID: String?
  let serviceName: String?
  let contentSelectionMethods: Set<DODPContentSelectionMethod>
  let supportsServerSideBack: Bool
  let supportsSearch: Bool
  let supportsAudioLabels: Bool
  let optionalOperations: Set<DODPOptionalOperation>

  init(response: DODPXMLElement) throws {
    guard let attributes = response.child("serviceAttributes") else {
      throw DODPError.malformedResponse(.getServiceAttributes, reason: "no serviceAttributes")
    }
    let provider = attributes.child("serviceProvider")
    let service = attributes.child("service")
    serviceProviderID = provider?.attributes["id"]
    serviceProviderName = DODPLabel(element: provider?.child("label"))?.text
    // CELA sends an empty <service/> without the id the schema requires
    serviceID = service?.attributes["id"]
    serviceName = DODPLabel(element: service?.child("label"))?.text
    contentSelectionMethods = Set(
      attributes.child("supportedContentSelectionMethods")?.children("method")
        .compactMap { DODPContentSelectionMethod(rawValue: $0.trimmedText) } ?? []
    )
    supportsServerSideBack = DODPResponseReader.boolean(attributes.childText("supportsServerSideBack")) ?? false
    supportsSearch = DODPResponseReader.boolean(attributes.childText("supportsSearch")) ?? false
    supportsAudioLabels = DODPResponseReader.boolean(attributes.childText("supportsAudioLabels")) ?? false
    optionalOperations = Set(
      attributes.child("supportedOptionalOperations")?.children("operation")
        .compactMap { DODPOptionalOperation(rawValue: $0.trimmedText) } ?? []
    )
  }

  func supports(_ operation: DODPOptionalOperation) -> Bool {
    optionalOperations.contains(operation)
  }
}
