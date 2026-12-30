//
//  ZinListIndexView.swift
//  Transsend iOS
//
//  Created on 2/07/24.
//

import SwiftUI
import SwiftData
import UIKit

extension Color {
    init(hex: UInt, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 08) & 0xff) / 255,
            blue: Double((hex >> 00) & 0xff) / 255,
            opacity: opacity
        )
    }
}

/// The list chooser as a tap opens it: Android's `displayList`
/// (ListCardFragment.kt:485-529). A list with more than one category and
/// none picked in advance opens the category screen (ViewListActivity);
/// otherwise the rows of the one category, or the one picked
/// (ViewListItemsActivity). A list with no category never gets here: the
/// field or list row that opens it says so instead.
///
/// Opened to pick for a list field, to browse, or to add a list card's
/// entries by picking rows (`addition`, Android's ADD mode), which opens
/// with no category picked in advance and no initial filter
/// (ListCardFragment.kt:444-451).
struct ZinListIndexView: View {

    @Environment(ZinData.self) var zinData
    /// The list's numeric id, never the ZinList itself: a list sync deletes
    /// every ZinList, and reading a deleted model traps. Looked up on each
    /// use (Android's ViewListItemsActivity resolves by id), drawn from the
    /// renderer's copy (`ZinData.listFormat`).
    let listId: Int64

    let listField: AMSListField?
    /// The add from the list this chooser is for, if it is one.
    var addition: ZinListAddition? = nil
    /// What the tap worked out, once, as the chooser first shows.
    @State private var opened: Opened?
    /// Whether this chooser has saved the message it picks for.
    @State private var savedOpenMessage = false

    private struct Opened {
        /// The category the field's Selected Category Template names.
        let preselected: String?
        /// The field's Initial Filter Template rendered, "" for none.
        let initialFilter: String
    }

    /// The list as the renderer keeps it, once per list sync: a fetched
    /// ZinList decodes every row, and this is read on every pass.
    private var list: ZinData.ListFormat? {
        zinData.listFormat(numericId: listId)
    }

    var body: some View {

        // Read so a sync that replaces the lists works the screen out again.
        let _ = zinData.listsVersion

        VStack(spacing: 0) {

            if let list {

                if let opened {

                    let names = zinData.listCategories(numericId: listId)?.map(\.name) ?? []
                    // A sync may have taken the picked category away.
                    let preselected = opened.preselected.flatMap { ZinListChooser.category(named: $0, in: names) }

                    switch ZinListChooser.opening(categoryNames: names, preselected: preselected) {
                    case .categories:
                        ZinListCategoriesView(listId: listId, listField: listField, addition: addition,
                                              initialFilter: opened.initialFilter)
                    case .items(let category):
                        ZinListItemsView(listId: listId, category: category, listField: listField, addition: addition,
                                         initialFilter: opened.initialFilter, popsOnPick: 1)
                    case .noItems:
                        // Only a sync under an open chooser, or a route
                        // pushed straight here, reaches it.
                        Text(SystemEnums.DefaultStrings.ListNoItems)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .navigationTitle(list.name)
                    }

                } else {

                    ProgressView("Processing…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .navigationTitle(list.name)

                }

            } else {

                // Android ViewListItemsActivity.java:155.
                Text(SystemEnums.DefaultStrings.ListNotFound).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

            }

        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Opened to pick or add for a form: Android's chooser is an
            // activity of its own, and EditMessage saves its message as it
            // goes behind it (EditMessage.java:471-476). Once, as the chooser
            // opens; the category screen's items screen is over the chooser
            // already.
            if listField != nil || addition != nil, !savedOpenMessage {
                savedOpenMessage = true
                zinData.persistOpenMessage()
            }
        }
        .task {
            if opened == nil, list != nil {
                open()
            }
        }
        // A list that wasn't there when the chooser opened, arriving with a
        // sync, opens as it would have.
        .onChange(of: zinData.listsVersion) { _, _ in
            if opened == nil, list != nil {
                open()
            }
        }

    }

    /// Android works both out at the tap, from the form as it stands
    /// (AMSUIListField.kt:180-203), and hands them to whichever screen opens.
    private func open() {
        let names = zinData.listCategories(numericId: listId)?.map(\.name) ?? []
        let preselected = listField.flatMap { ZinListChooser.preselectedCategory(for: $0, names: names, zinData: zinData) }
        opened = Opened(preselected: preselected, initialFilter: resolveInitialFilter())
    }

    /// A chooser row's title (ListItemsAdaptor.java:63-93): the list's item
    /// label template when it has one, rendered even when that comes out
    /// blank, and otherwise the row's identity value. A row with no identity
    /// value reads "Error".
    static func rowLabel(list: ZinList, items: [MessageItem], zinData: ZinData?) -> String {
        let data = ZinSummaryData(items: items)
        guard let identity = data[Int(list.identityFieldId)] else { return SystemEnums.DefaultStrings.ListRowError }
        guard list.usesItemLabelTemplate else { return ZinSummary.javaString(identity) }
        return ZinSummary.render(list.itemLabelParts, template: zinData?.listTemplate(of: list), data: data, zinData: zinData)
    }

    /// A chooser row's detail: the list's summary template when it has one,
    /// otherwise its template's, rendered once whatever comes out. Nothing
    /// for a row with no identity value.
    static func rowSummary(list: ZinList, items: [MessageItem], zinData: ZinData?) -> String {
        let data = ZinSummaryData(items: items)
        guard data[Int(list.identityFieldId)] != nil else { return "" }
        let parts = list.usesSummaryTemplate ? list.summaryParts : list.tempSummaryParts
        return ZinSummary.render(parts, template: zinData?.listTemplate(of: list), data: data, zinData: zinData)
    }

    /// The list field's Initial Filter Template rendered as the chooser
    /// opens (AMSUIListField.kt:196-201, ListCardRecyclerFragment.kt:1851):
    /// ParserUtils over the form the field is on and its data as it stands,
    /// e.g. {JobNo.JobDescription} -> the selected job's description. None
    /// without a template.
    private func resolveInitialFilter() -> String {
        guard let listField else { return "" }
        return Self.initialFilter(for: listField, zinData: zinData) ?? ""
    }

    @MainActor
    static func initialFilter(for listField: AMSListField, zinData: ZinData?) -> String? {
        guard let items = listField.initialFilterItems, let form = listField.rootTemp else { return nil }
        // The form's whole data map, Android's `cm.currentData()`: every
        // field, metadata entry, entry and unowned key, a choice group as
        // its indices.
        let data = ZinSummaryData(items: ZinMessage.remoteLoadItems(of: form, zinData: zinData))
        return ZinSummary.render(items, template: form, data: data, zinData: zinData)
    }

}

/// Android's ViewListActivity: the list's categories, "Name (count)", those
/// with a row to offer, by name, searched by name. Picking one opens its
/// rows with the initial filter the chooser opened with (:189-208).
struct ZinListCategoriesView: View {

    @Environment(ZinData.self) private var zinData
    let listId: Int64
    let listField: AMSListField?
    var addition: ZinListAddition? = nil
    let initialFilter: String
    @State private var searchText = ""

    var body: some View {

        let categories = ZinListChooser.listed(zinData.listCategories(numericId: listId) ?? [], matching: searchText)

        VStack {

            Spacer()

            List(categories) { category in
                NavigationLink(value: route(for: category)) {
                    Text("\(category.name) (\(category.rows.count))")
                }
            }
            .frame(maxWidth: .infinity)
            .edgesIgnoringSafeArea(.all)
            .listStyle(.plain)
            .scrollDismissesKeyboard(.immediately)

        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(zinData.listFormat(numericId: listId)?.name ?? "")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // Android leaves this search without a hint (:265).
                ZinListSearchField(text: $searchText, prompt: nil, takesNumber: false)
            }
        }

    }

    /// A category's rows, for the add this screen is part of when it is one.
    private func route(for category: ZinListCategory) -> Route {
        if let addition { return .listAddCategory(addition, category: category.name) }
        return .listCategory(listId: listId, category: category.name, listField, initialFilter: initialFilter)
    }

}

/// Android's ViewListItemsActivity: one category's rows, titled
/// "List - Category" (:134-135), searched by the list's filter columns.
/// Picking a row for a list field puts it there and leaves the chooser;
/// browsing a list opens the row's record instead; adding from the list
/// takes the row and stays (:322-345).
struct ZinListItemsView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(ZinData.self) private var zinData
    let listId: Int64
    let category: String
    let listField: AMSListField?
    /// The add from the list these rows are picked for, if it is one.
    var addition: ZinListAddition? = nil
    /// The search the chooser opened with.
    let initialFilter: String
    /// How many screens a pick leaves: this one, or this and the category
    /// screen under it, through which Android hands the pick back
    /// (ViewListActivity.java:167-171).
    let popsOnPick: Int

    @State private var searchText = ""
    /// The category's rows, their text rendered once as they load.
    @State private var rows: [Row] = []
    /// Those the search keeps.
    @State private var shown: [Row] = []
    @State private var style = Style()
    /// Until the rows have been read, the screen says it is working; after,
    /// no rows or no matches is an empty list under the search.
    @State private var hasLoaded = false
    @State private var html = ZinListHTMLCache()
    /// What the "Added Item" alert says about the row just taken.
    @State private var addedMessage: String?

    /// One chooser row with its text already rendered, so drawing it — which
    /// a lazy List does whenever it likes — never goes back to the model.
    private struct Row: Identifiable {
        let item: ListItem
        let title: String
        let detail: String
        var id: UUID { item.id }
    }

    /// The list's settings as the rows loaded, read from the model once.
    private struct Style {
        var singleLine = false
        var processHtml = false
        var prompt: String?
        var takesNumber = false
        var search = ZinListChooser.Search(fields: [], type: .contains)
    }

    var body: some View {

        VStack {

            if !hasLoaded {

                ProgressView("Processing…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

            } else {

                Spacer()

                List(shown) { row in
                    rowView(row)
                }
                .frame(maxWidth: .infinity)
                .edgesIgnoringSafeArea(.all)
                .listStyle(.plain)
                .scrollDismissesKeyboard(.immediately)

            }

        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("\(zinData.listFormat(numericId: listId)?.name ?? "") - \(category)")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ZinListSearchField(text: $searchText, prompt: style.prompt, takesNumber: style.takesNumber)
            }
        }
        .alert(SystemEnums.DefaultStrings.ListItemAddedTitle,
               isPresented: Binding(get: { addedMessage != nil }, set: { if !$0 { addedMessage = nil } })) {
        } message: {
            Text(addedMessage ?? "")
        }
        .task {
            if !hasLoaded {
                // Opened already filtered by the Initial Filter Template, so
                // a child list opens on the parent selection's rows.
                if searchText.isEmpty {
                    searchText = initialFilter
                }
                load()
            }
        }
        .onChange(of: searchText) { _, _ in
            refilter()
        }
        // A sync replaced the lists: the rows were built from rows that are
        // gone, so build them again from the new list.
        .onChange(of: zinData.listsVersion) { _, _ in
            load()
        }

    }

    @ViewBuilder
    private func rowView(_ row: Row) -> some View {

        let text = ZinListRowText(title: row.title, detail: style.singleLine ? nil : row.detail,
                                  html: style.processHtml ? html : nil)

        if let addition {

            // Each tap takes the row, the same one again too, and says so;
            // the entries are made when the chooser is left.
            text
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    let list = zinData.getListByNumeric(numericId: Int(listId))
                    addedMessage = addition.pick(row.item, in: list, zinData: zinData)
                }

        } else if listField == nil {

            NavigationLink(value: Route.listDetail(listId: listId, row.item, true)) {
                text
            }

        } else {

            // Full width, so the whole row picks, as Android's does
            // (ViewListItemsActivity.java:310-364), not just its text.
            text
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    // The row with its typed id, which is what the message
                    // holds — or, for a dynamic list, the row itself
                    // (CardManager.java:199-213). Every pick raises its
                    // value change, the same row again included
                    // (`AMSListField.confirmPick`).
                    let list = zinData.getListByNumeric(numericId: Int(listId))
                    listField?.confirmPick(row.item, in: list, zinData: zinData)
                    leave()
                }

        }

    }

    private func leave() {
        if popsOnPick > 1, zinData.path.count >= popsOnPick {
            zinData.path.removeLast(popsOnPick)
        } else {
            dismiss()
        }
    }

    private func load() {
        // Looked up on every run: the list this screen opened on may have
        // been replaced by a sync since.
        guard let list = zinData.getListByNumeric(numericId: Int(listId)) else {
            rows = []
            shown = []
            hasLoaded = true
            return
        }
        let offered = zinData.listCategories(numericId: listId)?
            .first { $0.name.utf16.elementsEqual(category.utf16) }?.rows ?? []
        let singleLine = list.singleLine
        rows = offered.map { item in
            Row(item: item,
                title: ZinListIndexView.rowLabel(list: list, items: item.items, zinData: zinData),
                detail: singleLine ? "" : ZinListIndexView.rowSummary(list: list, items: item.items, zinData: zinData))
        }
        style = Style(singleLine: singleLine,
                      processHtml: list.processHtml,
                      prompt: ZinListChooser.searchPrompt(filterFieldId: list.filterFieldId, filterHint: list.filterHint,
                                                          template: zinData.listTemplate(of: list)),
                      takesNumber: ZinListChooser.searchTakesNumber(filterFieldId: list.filterFieldId,
                                                                    identityFieldId: list.identityFieldId,
                                                                    identityType: list.identityClassType),
                      search: ZinListChooser.Search(list))
        refilter()
        hasLoaded = true
    }

    private func refilter() {
        let search = style.search
        shown = rows.filter { ZinListChooser.matches(searchText, items: $0.item.items, search: search, title: $0.title) }
    }

}

/// A chooser row's text: its title, and under it in grey its detail unless
/// the list's rows are single-line (ListItemsAdaptor.java:35-97). A list
/// marked HTML shows both as HTML renders, each converted the first time
/// its row shows and kept.
private struct ZinListRowText: View {

    let title: String
    /// Nil for a single-line list.
    let detail: String?
    let html: ZinListHTMLCache?
    /// Moves once the row's HTML is converted, to draw it.
    @State private var converted = false

    var body: some View {

        let _ = converted

        VStack(alignment: .leading) {
            line(title)
            if let detail {
                line(detail).foregroundStyle(.gray)
            }
        }
        .task {
            // Not while the body is built, nor in onAppear, which a List runs
            // while it is putting its cells up: the HTML import runs WebKit,
            // which turns the run loop over. A task starts after that pass.
            guard let html else { return }
            html.convert([title, detail].compactMap { $0 })
            converted = true
        }

    }

    @ViewBuilder
    private func line(_ source: String) -> some View {
        if let html {
            Text(html.text(for: source) ?? AttributedString())
        } else {
            Text(source)
        }
    }

}

/// The row text of a list marked HTML, converted once each. The conversion
/// is slow and main-thread only, so it runs per row as rows show, never for
/// the whole list at once.
final class ZinListHTMLCache {

    private var converted: [String: AttributedString] = [:]

    func text(for source: String) -> AttributedString? {
        converted[source]
    }

    @MainActor
    func convert(_ sources: [String]) {
        for source in sources where converted[source] == nil {
            converted[source] = ZinListHTML.attributed(source)
        }
    }

}

/// Android's `Html.fromHtml` for a list row (ListItemsAdaptor.java:74-87):
/// the text HTML renders, bold, italic, underline, strike-through and
/// colour kept, in the row's own font. Plain text when the import fails.
enum ZinListHTML {

    @MainActor
    static func attributed(_ source: String) -> AttributedString {
        guard !source.isEmpty,
              let imported = try? NSAttributedString(data: Data(source.utf8),
                                                     options: [.documentType: NSAttributedString.DocumentType.html,
                                                               .characterEncoding: String.Encoding.utf8.rawValue],
                                                     documentAttributes: nil) else {
            return AttributedString(source)
        }
        var result = AttributedString()
        imported.enumerateAttributes(in: NSRange(location: 0, length: imported.length)) { attributes, range, _ in
            // Rebuilt in SwiftUI's own attributes: Text draws those, not
            // UIKit's fonts. The import's font is Times; only its weight and
            // slant are the HTML's.
            var piece = AttributedString(imported.attributedSubstring(from: range).string)
            var intent: InlinePresentationIntent = []
            if let font = attributes[.font] as? UIFont {
                let traits = font.fontDescriptor.symbolicTraits
                if traits.contains(.traitBold) { intent.insert(.stronglyEmphasized) }
                if traits.contains(.traitItalic) { intent.insert(.emphasized) }
            }
            if !intent.isEmpty {
                piece.inlinePresentationIntent = intent
            }
            // The import colours every run; black is its default, left to
            // the row so a detail stays grey.
            if let color = attributes[.foregroundColor] as? UIColor, !isImportDefault(color) {
                piece.swiftUI.foregroundColor = Color(uiColor: color)
            }
            if let underline = attributes[.underlineStyle] as? Int, underline != 0 {
                piece.swiftUI.underlineStyle = .single
            }
            if let strike = attributes[.strikethroughStyle] as? Int, strike != 0 {
                piece.swiftUI.strikethroughStyle = .single
            }
            result += piece
        }
        // The import ends its last block with a newline Html.fromHtml
        // doesn't give plain text.
        while let last = result.characters.last, last.isNewline {
            result.characters.removeLast()
        }
        return result
    }

    private static func isImportDefault(_ color: UIColor) -> Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return false }
        return red == 0 && green == 0 && blue == 0 && alpha == 1
    }

}

/// The chooser's search box in the navigation bar, behind a magnifying
/// glass as Android's search view is, so it shows where it is with no hint.
private struct ZinListSearchField: View {

    @Binding var text: String
    let prompt: String?
    /// Android's signed-number input (ViewListItemsActivity.java:196-198).
    let takesNumber: Bool

    var body: some View {
        HStack(spacing: getIconGap()) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(ZinColors.listFilterPrompt)
            TextField("", text: $text, prompt: prompt.map { Text($0).foregroundColor(ZinColors.listFilterPrompt) })
                .keyboardType(takesNumber ? .numbersAndPunctuation : .default)
                .foregroundColor(.primary)
                .frame(minWidth: getMinWidth())
                .autocorrectionDisabled(true)
        }
        .padding(getPadding())
    }

    /// Room around the box inside the bar.
    private func getPadding() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
        } else {
            return EdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
        }
    }

    /// The narrowest the box gets, so a short hint still has room to show.
    private func getMinWidth() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 100
        } else {
            return 100
        }
    }

    /// Between the magnifying glass and the text.
    private func getIconGap() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 4
        } else {
            return 4
        }
    }

}
