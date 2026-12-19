//
//  DAISY202Reader.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// DAISY 2.02: ncc.html for navigation and metadata, master.smil (or the NCC's links) for reading order
struct DAISY202Reader: DAISYBookReader {
  let version = DAISYNavigation.DAISYVersion.daisy202
  private(set) var metadata = DAISYBookMetadata()
  private(set) var smilOrder: [String] = []
  private(set) var headings: [DAISYNavigationEntry] = []
  private(set) var pages: [DAISYNavigationEntry] = []
  let customTestKinds: [String: DAISYNavigation.SkippableKind] = [:]
  private(set) var warnings: [String] = []

  init(nccPath: String, index: DAISYFileIndex) throws {
    guard let data = index.data(at: nccPath) else {
      throw DAISYParseError.unreadable
    }
    let ncc = DAISYMarkup.parse(data: data)
    readMetadata(ncc)
    readNavigation(ncc, nccPath: nccPath)
    readReadingOrder(ncc, nccPath: nccPath, index: index)
  }

  private mutating func readMetadata(_ ncc: DAISYMarkupDocument) {
    var values: [String: [String]] = [:]
    for meta in ncc.descendants(named: "meta") {
      guard let name = meta.attribute("name")?.lowercased(), let content = nonEmpty(meta.attribute("content")) else {
        continue
      }
      values[name, default: []].append(content)
    }

    metadata.title = values["dc:title"]?.first ?? nonEmpty(ncc.firstElement(named: "title")?.text)
    metadata.authors = values["dc:creator"] ?? []
    metadata.narrators = values["ncc:narrator"] ?? []
    metadata.publisher = values["dc:publisher"]?.first
    metadata.language = values["dc:language"]?.first
    metadata.identifier = values["dc:identifier"]?.first
    metadata.multimediaType = values["ncc:multimediatype"]?.first
    metadata.totalTime = DAISYClockValue.seconds(from: values["ncc:totaltime"]?.first)
    metadata.setInfo = parseSetInfo(values["ncc:setinfo"]?.first)
  }

  private mutating func readNavigation(_ ncc: DAISYMarkupDocument, nccPath: String) {
    let body = ncc.firstElement(named: "body") ?? ncc.root
    for element in body.descendants {
      let name = element.localName

      // h1 to h6, as they come; a skipped level stays what the book says
      if name.count == 2, name.hasPrefix("h"), let level = Int(name.dropFirst()), (1...6).contains(level) {
        guard let link = element.firstDescendant(named: "a")?.attribute("href") ?? element.attribute("href") else {
          warnings.append("Heading \"\(element.text)\" has no link, left out")
          continue
        }
        let label = nonEmpty(element.text) ?? "Heading \(headings.count + 1)"
        headings.append(.init(id: element.id, level: level, kind: .normal, label: label, link: link, linkSource: nccPath))
        continue
      }

      // Page numbers: a span (or div) whose class says which kind
      let classes = (element.attribute("class") ?? "").lowercased().split(whereSeparator: \.isWhitespace)
      let pageKind: DAISYNavigation.PageKind?
      if classes.contains("page-normal") {
        pageKind = .normal
      } else if classes.contains("page-front") {
        pageKind = .front
      } else if classes.contains("page-special") {
        pageKind = .special
      } else {
        pageKind = nil
      }
      if let pageKind {
        guard let link = element.firstDescendant(named: "a")?.attribute("href") ?? element.attribute("href"),
              let label = nonEmpty(element.text) else {
          warnings.append("A page in the NCC has no link or number, left out")
          continue
        }
        pages.append(.init(id: element.id, level: 0, kind: pageKind, label: label, link: link, linkSource: nccPath))
      }
    }
  }

  private mutating func readReadingOrder(_ ncc: DAISYMarkupDocument, nccPath: String, index: DAISYFileIndex) {
    var seen = Set<String>()
    func add(_ path: String) -> Bool {
      guard !seen.contains(path) else {
        return false
      }
      seen.insert(path)
      smilOrder.append(path)
      return true
    }

    let directory = DAISYFileIndex.directory(of: nccPath)
    let prefix = directory.isEmpty ? "" : directory + "/"

    // master.smil, when there is one, is the reading order the book's producer wrote down
    let masterPath = index.file(at: prefix + "master.smil")
    if let masterPath, let masterData = index.data(at: masterPath) {
      let master = DAISYMarkup.parse(data: masterData)
      for reference in master.descendants(named: "ref") {
        guard let src = reference.attribute("src"), let target = index.resolveFile(src, from: masterPath) else {
          continue
        }
        _ = add(target.path)
      }
    }

    // Otherwise, and for anything master.smil missed: the order the NCC first links to each SMIL file
    var addedFromNCC = 0
    for anchor in ncc.descendants(named: "a") {
      guard let href = anchor.attribute("href"), let target = index.resolveFile(href, from: nccPath),
            target.path.lowercased().hasSuffix(".smil"), target.path != masterPath else {
        continue
      }
      if add(target.path) {
        addedFromNCC += 1
      }
    }
    if masterPath != nil && addedFromNCC > 0 {
      warnings.append("master.smil leaves out \(addedFromNCC) SMIL file(s) the NCC links to; they follow in the NCC's order")
    }

    // SMIL files nothing links to go at the end, by name, since there's no better order for them. Only
    // the NCC's own folder: a 2.02 book is one flat folder, and a subfolder can hold another book.
    let leftovers = index.paths.filter { path in
      DAISYFileIndex.directory(of: path) == directory && path.lowercased().hasSuffix(".smil")
        && path != masterPath && !seen.contains(path)
    }
    let sortedLeftovers = leftovers.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    for path in sortedLeftovers {
      _ = add(path)
    }
    if !sortedLeftovers.isEmpty {
      warnings.append("\(sortedLeftovers.count) SMIL file(s) nothing links to were put at the end: \(sortedLeftovers.joined(separator: ", "))")
    }
  }
}
