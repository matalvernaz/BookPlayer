//
//  DAISY3Reader.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// DAISY 3 (ANSI/NISO Z39.86-2005): the OPF for metadata and reading order (its spine), the NCX for
/// navigation
struct DAISY3Reader: DAISYBookReader {
  let version = DAISYNavigation.DAISYVersion.daisy3
  private(set) var metadata = DAISYBookMetadata()
  private(set) var smilOrder: [String] = []
  private(set) var headings: [DAISYNavigationEntry] = []
  private(set) var pages: [DAISYNavigationEntry] = []
  private(set) var customTestKinds: [String: DAISYNavigation.SkippableKind] = [:]
  private(set) var warnings: [String] = []

  init(opfPath: String, index: DAISYFileIndex) throws {
    guard let data = index.data(at: opfPath) else {
      throw DAISYParseError.unreadable
    }
    let opf = DAISYMarkup.parse(data: data)
    readMetadata(opf)

    // The manifest names every file; the spine puts the SMIL files in reading order
    var itemsByID: [String: (href: String, mediaType: String)] = [:]
    for item in opf.descendants(named: "item") {
      guard let id = item.id, let href = item.attribute("href") else {
        continue
      }
      itemsByID[id] = (href, item.attribute("media-type")?.lowercased() ?? "")
    }

    var seen = Set<String>()
    for itemref in opf.descendants(named: "itemref") {
      guard let idref = itemref.attribute("idref"), let item = itemsByID[idref] else {
        warnings.append("The spine names an item the manifest doesn't have (\(itemref.attribute("idref") ?? "no id"))")
        continue
      }
      guard item.mediaType.contains("smil") || item.href.lowercased().hasSuffix(".smil") else {
        continue
      }
      guard let target = index.resolveFile(item.href, from: opfPath) else {
        warnings.append("The spine names \(item.href), which isn't in the book")
        continue
      }
      if !seen.contains(target.path) {
        seen.insert(target.path)
        smilOrder.append(target.path)
      }
    }

    // The NCX: the manifest's, else any .ncx beside the OPF
    let ncxItem = itemsByID.values.first { $0.mediaType.contains("ncx") || $0.href.lowercased().hasSuffix(".ncx") }
    var ncxPath = ncxItem.flatMap { index.resolveFile($0.href, from: opfPath)?.path }
    if ncxPath == nil {
      let directory = DAISYFileIndex.directory(of: opfPath)
      ncxPath = index.paths.first { DAISYFileIndex.directory(of: $0) == directory && $0.lowercased().hasSuffix(".ncx") }
    }
    guard let ncxPath, let ncxData = index.data(at: ncxPath) else {
      warnings.append("No NCX, so no headings or pages; the book plays from the start")
      return
    }
    readNCX(DAISYMarkup.parse(data: ncxData), ncxPath: ncxPath)
  }

  private mutating func readMetadata(_ opf: DAISYMarkupDocument) {
    let metadataElement = opf.firstElement(named: "metadata") ?? opf.root

    func texts(_ name: String) -> [String] {
      metadataElement.descendants(named: name).compactMap { nonEmpty($0.text) }
    }

    metadata.title = texts("title").first
    metadata.authors = texts("creator")
    metadata.publisher = texts("publisher").first
    metadata.language = texts("language").first

    // The package's unique identifier is the one it names; any identifier will do otherwise
    if let uniqueID = opf.documentElement?.attribute("unique-identifier"),
       let element = opf.element(withID: uniqueID), let identifier = nonEmpty(element.text) {
      metadata.identifier = identifier
    } else {
      metadata.identifier = texts("identifier").first
    }

    var values: [String: [String]] = [:]
    for meta in metadataElement.descendants(named: "meta") {
      guard let name = meta.attribute("name")?.lowercased(), let content = nonEmpty(meta.attribute("content")) else {
        continue
      }
      values[name, default: []].append(content)
    }
    metadata.multimediaType = values["dtb:multimediatype"]?.first
    metadata.totalTime = DAISYClockValue.seconds(from: values["dtb:totaltime"]?.first)
    metadata.narrators = values["dtb:narrator"] ?? []
  }

  private mutating func readNCX(_ ncx: DAISYMarkupDocument, ncxPath: String) {
    let head = ncx.firstElement(named: "head")
    for meta in head?.descendants(named: "meta") ?? [] {
      let name = meta.attribute("name")?.lowercased()
      if name == "dtb:uid", metadata.identifier == nil {
        metadata.identifier = nonEmpty(meta.attribute("content"))
      }
    }
    for test in ncx.descendants(named: "smilCustomTest") {
      guard let id = test.id, let bookStruct = test.attribute("bookStruct") else {
        continue
      }
      customTestKinds[id] = DAISYTimeline.kind(forBookStruct: bookStruct)
    }

    if metadata.title == nil {
      metadata.title = nonEmpty(ncx.firstElement(named: "docTitle")?.firstDescendant(named: "text")?.text)
    }
    if metadata.authors.isEmpty, let author = nonEmpty(ncx.firstElement(named: "docAuthor")?.firstDescendant(named: "text")?.text) {
      metadata.authors = [author]
    }

    // navMap: navPoints nest, and their depth is the heading level
    if let navMap = ncx.firstElement(named: "navMap") {
      readNavPoints(in: navMap, depth: 1, ncxPath: ncxPath)
    }

    for target in ncx.firstElement(named: "pageList")?.descendants(named: "pageTarget") ?? [] {
      guard let link = target.firstDescendant(named: "content")?.attribute("src") else {
        warnings.append("A page in the NCX has no link, left out")
        continue
      }
      let label = nonEmpty(target.firstDescendant(named: "navLabel")?.firstDescendant(named: "text")?.text)
        ?? nonEmpty(target.attribute("value"))
      guard let label else {
        warnings.append("A page in the NCX has no number, left out")
        continue
      }
      let kind: DAISYNavigation.PageKind
      switch target.attribute("type")?.lowercased() {
      case "front":
        kind = .front
      case "special":
        kind = .special
      default:
        kind = .normal
      }
      pages.append(.init(id: target.id, level: 0, kind: kind, label: label, link: link, linkSource: ncxPath))
    }
  }

  private mutating func readNavPoints(in parent: DAISYMarkupElement, depth: Int, ncxPath: String) {
    for point in parent.children(named: "navPoint") {
      let label = nonEmpty(point.children(named: "navLabel").first?.firstDescendant(named: "text")?.text)
        ?? "Heading \(headings.count + 1)"
      if let link = point.children(named: "content").first?.attribute("src") {
        headings.append(.init(id: point.id, level: depth, kind: .normal, label: label, link: link, linkSource: ncxPath))
      } else {
        warnings.append("Heading \"\(label)\" has no link, left out")
      }
      readNavPoints(in: point, depth: depth + 1, ncxPath: ncxPath)
    }
  }
}
