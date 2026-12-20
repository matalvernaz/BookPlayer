//
//  DODPReadingSystemAttributes.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The kinds of answer a reading system can type into a service's question (fork)
enum DODPInputType: String, CaseIterable, Sendable {
  case textAlphanumeric = "TEXT_ALPHANUMERIC"
  case textNumeric = "TEXT_NUMERIC"
  case audio = "AUDIO"
}

/// The DAISY formats as DODP names them, in `contentFormat` and in a book's `dc:format` (fork)
enum DODPContentFormat {
  static let daisy202 = "Daisy 2.02"
  static let daisy3 = "ANSI/NISO Z39.86-2005"
}

/// What this app tells a DAISY Online service about itself in setReadingSystemAttributes (fork). A
/// service picks what it offers from these: the formats and file types named here are the ones it
/// may send. The values the protocol lets a reading system vary and we never do are written as they
/// are in `DODPEnvelope`: one choice at a time, no protection formats (a protected book is refused
/// before download), no audio labels.
struct DODPReadingSystemAttributes: Equatable, Sendable {
  let manufacturer: String
  let model: String
  let version: String
  /// A BCP 47 language tag such as "en-CA", for the language of the service's menus and messages
  let preferredUILanguage: String
  let supportedContentFormats: [String]
  /// File types beyond those the formats imply. DODP 1.0 section 6: "Content types for which support
  /// is implied by the Content formats in supportedContentFormats need not be included here."
  let supportedMimeTypes: [String]
  let supportedInputTypes: [DODPInputType]

  /// The manufacturer and model this app reports. A service may keep a list of reading systems it
  /// knows; these say plainly what we are
  static let manufacturer = "BookPlayer"
  static let model = "BookPlayer for iOS"

  /// The audio this app plays, named so a service that offers a choice of audio picks one we can
  static let playableAudioTypes = ["audio/mpeg", "audio/mp4", "audio/x-wav"]

  /// The language used when the device names none
  static let fallbackLanguage = "en"

  /// This app's attributes. `version` is the app's version; `language` the device's first preferred
  /// language, if it has one
  static func bookPlayer(version: String, language: String?) -> DODPReadingSystemAttributes {
    DODPReadingSystemAttributes(
      manufacturer: manufacturer,
      model: model,
      version: version,
      preferredUILanguage: language ?? fallbackLanguage,
      supportedContentFormats: [DODPContentFormat.daisy202, DODPContentFormat.daisy3],
      supportedMimeTypes: playableAudioTypes,
      supportedInputTypes: [.textAlphanumeric, .textNumeric]
    )
  }

  /// This app's attributes, read from the bundle and the device's settings
  static func current(bundle: Bundle = .main, preferredLanguages: [String] = Locale.preferredLanguages)
    -> DODPReadingSystemAttributes
  {
    let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    return bookPlayer(version: version ?? "0", language: preferredLanguages.first)
  }
}
