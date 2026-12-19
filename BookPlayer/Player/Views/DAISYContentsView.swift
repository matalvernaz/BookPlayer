//
//  DAISYContentsView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// A DAISY book's contents (fork): its headings, with VoiceOver heading levels matching the book's so the
/// Headings rotor works inside the list, its pages, and the chapter list every book has. Picking a heading
/// or page plays from there. Whatever shows it provides the navigation stack and the way out.
struct DAISYContentsView<Chapters: View>: View {
  enum Tab: Hashable {
    case headings
    case pages
    case chapters
  }

  @StateObject private var theme = ThemeViewModel()
  @ObservedObject var controller: DAISYPlaybackController
  /// Called after a heading or page is picked, e.g. to close the sheet
  var onSelect: () -> Void = {}
  @ViewBuilder var chapters: () -> Chapters

  @State private var tab: Tab = .headings
  @State private var showsGoToPage = false

  private var navigation: DAISYPlaybackNavigation? {
    controller.book?.navigation
  }

  private var tabs: [Tab] {
    var tabs: [Tab] = []
    if navigation?.headings.isEmpty == false {
      tabs.append(.headings)
    }
    if navigation?.pages.isEmpty == false {
      tabs.append(.pages)
    }
    tabs.append(.chapters)
    return tabs
  }

  /// The tab picked, or the first the book has
  private var shownTab: Tab {
    tabs.contains(tab) ? tab : tabs[0]
  }

  var body: some View {
    VStack(spacing: 0) {
      /// Under the bar, not in it: between Close and Go to page there's no room for three titles,
      /// which came out cut ("eadings", "Chapter")
      Picker(selection: $tab) {
        ForEach(tabs, id: \.self) { tab in
          Text(title(of: tab))
            .tag(tab)
        }
      } label: {
        Text("daisy_contents_title".localized)
      }
      .pickerStyle(.segmented)
      .padding(.horizontal)
      .padding(.vertical, 8)

      if navigation?.hasReducedCompatibility == true {
        Text("daisy_reduced_compatibility_notice".localized)
          .bpFont(.footnote)
          .foregroundStyle(theme.secondaryColor)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal)
          .padding(.vertical, 8)
      }

      switch shownTab {
      case .headings:
        markList(navigation?.headings ?? [], current: controller.currentHeading, isHeadings: true)
      case .pages:
        markList(navigation?.pages ?? [], current: controller.currentPage, isHeadings: false)
      case .chapters:
        chapters()
      }
    }
    .background(theme.systemBackgroundColor)
    .navigationTitle("daisy_contents_title".localized)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      /// Always there, dimmed in a book without pages: an `if` in toolbar content crashes before iOS 27
      ToolbarItem(placement: .primaryAction) {
        Button("daisy_go_to_page".localized) {
          showsGoToPage = true
        }
        .foregroundStyle(theme.linkColor)
        .disabled(navigation?.pageRange == nil)
      }
    }
    .daisyGoToPage(isPresented: $showsGoToPage, controller: controller, onMoved: onSelect)
  }

  private func title(of tab: Tab) -> String {
    switch tab {
    case .headings: return "daisy_unit_headings".localized
    case .pages: return "daisy_unit_pages".localized
    case .chapters: return "chapters_title".localized
    }
  }

  private func markList(
    _ marks: [DAISYPlaybackNavigation.Mark],
    current: DAISYPlaybackNavigation.Mark?,
    isHeadings: Bool
  ) -> some View {
    ScrollViewReader { proxy in
      List {
        ForEach(marks) { mark in
          markRow(mark, isCurrent: mark == current, isHeading: isHeadings)
            .id(mark.id)
        }
      }
      .listStyle(.plain)
      .applyListStyle(with: theme, background: theme.systemBackgroundColor)
      .onAppear {
        if let current {
          proxy.scrollTo(current.id, anchor: .center)
        }
      }
    }
  }

  private func markRow(_ mark: DAISYPlaybackNavigation.Mark, isCurrent: Bool, isHeading: Bool) -> some View {
    let label = isHeading
      ? DAISYPlaybackController.headingLabel(mark)
      : String.localizedStringWithFormat("daisy_page_title".localized, mark.label)
    /// Deeper headings sit further in, up to level 4
    let indent = CGFloat(min(max((mark.level ?? 1) - 1, 0), 3)) * 16

    return Button {
      controller.jump(to: mark)
      onSelect()
    } label: {
      HStack {
        Text(label)
          .bpFont(isHeading && mark.level == 1 ? .title : .titleRegular)
          .foregroundStyle(theme.primaryColor)
          .multilineTextAlignment(.leading)
          .padding(.leading, isHeading ? indent : 0)
        Spacer()
        Image(systemName: "checkmark")
          .foregroundStyle(theme.linkColor)
          .opacity(isCurrent ? 1 : 0)
          .accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .listRowBackground(theme.systemBackgroundColor)
    .accessibilityAddTraits(isHeading ? .isHeader : [])
    .accessibilityHeading(isHeading ? Self.headingLevel(mark.level) : .unspecified)
    .accessibilityAddTraits(isCurrent ? .isSelected : [])
  }

  static func headingLevel(_ level: Int?) -> AccessibilityHeadingLevel {
    switch level {
    case 1: return .h1
    case 2: return .h2
    case 3: return .h3
    case 4: return .h4
    case 5: return .h5
    case 6: return .h6
    default: return .unspecified
    }
  }
}

extension View {
  /// Go to page (fork): asks for a page as printed in the book and plays from it, or says it isn't there
  /// and which pages are
  func daisyGoToPage(
    isPresented: Binding<Bool>,
    controller: DAISYPlaybackController,
    onMoved: @escaping () -> Void = {}
  ) -> some View {
    modifier(DAISYGoToPageModifier(isPresented: isPresented, controller: controller, onMoved: onMoved))
  }
}

private struct DAISYGoToPageModifier: ViewModifier {
  @Binding var isPresented: Bool
  let controller: DAISYPlaybackController
  let onMoved: () -> Void

  @State private var input = ""
  /// The second alert, when the page isn't there: its own, not the first one's contents changed
  @State private var notFoundMessage: String?

  func body(content: Content) -> some View {
    content
      .alert("daisy_go_to_page".localized, isPresented: $isPresented) {
        TextField("daisy_page_field".localized, text: $input)
          .keyboardType(.numbersAndPunctuation)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        Button("cancel_button".localized, role: .cancel) {
          input = ""
        }
        Button("daisy_go_button".localized) {
          let wanted = input
          input = ""
          switch controller.goToPage(wanted) {
          case .moved:
            onMoved()
          case .notFound(let message):
            notFoundMessage = message
          case nil:
            break
          }
        }
      }
      .alert(
        notFoundMessage ?? "",
        isPresented: Binding(
          get: { notFoundMessage != nil },
          set: { if !$0 { notFoundMessage = nil } }
        )
      ) {
        Button("ok_button".localized, role: .cancel) {}
      }
  }
}
