//
//  ZinListCardView.swift
//  Transsend iOS
//
//  Created on 23/09/25.
//

import SwiftUI
import SwiftData

struct ZinListCardView: View {
    
    let listCard: AMSListCard
    @Environment(ZinData.self) private var zinData
    /// The form showing this card, which its entries' events walk up to
    /// (`AMSTemplate.jsEventHandler`).
    @Environment(\.displayedForm) private var displayedForm
    /// Android's "Child template missing" alert: on opening an inline card
    /// that has none, or on adding to a row card that has none.
    @State private var showingChildMissing = false
    /// An add from the list that couldn't open it: what the alert says.
    @State private var addAlert: String?
    /// What a row's delete is asking about (ListCardFragment.kt:363-402).
    @State private var pendingDelete: PendingDelete?
    /// On screen, not under a screen pushed on top.
    @State private var isShown = false
    /// A table shown while the chooser adding to it is still open, whose
    /// build waits for the chooser to close.
    @State private var tableBuildWaits = false
    @Query private var zinTemps: [ZinTemplate]

    /// A delete waiting on "Are you sure": an entry, or a row held because
    /// the child template is missing, by position.
    private enum PendingDelete {
        case entry(AMSTemplate)
        case heldRow(Int)
    }
    
    var body: some View {

        cardContent
            .scrollDismissesKeyboard(.immediately)
            // Android's search and sort menu, for this presentation alone
            // (ListCardFragment, EditMessage.java:876-884).
            .modifier(EntryRowTools(listCard: listCard, active: showsRowTools))
            .task {
                guard childTemplateStored else {
                    // Android posts DisableFabEvent and alerts as the inline
                    // card opens (ListCardRecyclerFragment.kt:205-213); a row
                    // card waits for an add, and a table says so in its place
                    // (AMSUITable.kt:42-46).
                    if showsInlineEditor { showingChildMissing = true }
                    return
                }
                // Rows held because the child template wasn't on the device
                // when the message loaded become entries now that it is (a
                // sync since): Android looks the child up afresh every time
                // it builds the card.
                hydrateHeldRows()
                // Showing the card puts its (possibly empty) list in the data
                // (entriesForListCard, ListCardRecyclerFragment.kt:99,
                // ListCardFragment.kt:137), which JS then sees as []. A table
                // only reads it (AMSUITable.kt:71): until an entry is added,
                // JS sees none.
                if !listCard.displayAsTable { listCard.showListInData() }
                // A table builds every row's cells as form fields, whatever
                // allowEdit says, each time its screen is shown — back from
                // a pushed entry or a list pick included (ListCardTableFragment
                // .kt:24-56, AMSUITable.kt:176-193). Shown while the chooser
                // adding to it is still open — a swipe back shows the screen
                // before the chooser is left — it waits: Android resumes
                // only after the rows are in (EditMessage.onActivityResult).
                tableBuildWaits = zinData.isAddingFromList(to: listCard)
                if !tableBuildWaits { renderTableRows() }
            }
            .alert(SystemEnums.DefaultStrings.ErrorTitle, isPresented: $showingChildMissing) {} message: {
                Text(SystemEnums.DefaultStrings.ChildTemplateMissing)
            }
            .alert(SystemEnums.DefaultStrings.ErrorTitle,
                   isPresented: Binding(get: { addAlert != nil }, set: { if !$0 { addAlert = nil } })) {
            } message: {
                Text(addAlert ?? "")
            }
            // The chooser left with this screen already showing: the build
            // that waited, every row once, picks or none. Left by Back, the
            // rows are in before the screen shows, and `task` builds them.
            .onChange(of: zinData.isAddingFromList(to: listCard)) { _, adding in
                guard !adding, tableBuildWaits else { return }
                tableBuildWaits = false
                if isShown { renderTableRows() }
            }
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
            // "Confirm" / "Are you sure you want to delete this entry?", Yes
            // or No (ListCardFragment.kt:363-402; strings.xml:23-24, 171-172).
            .alert(SystemEnums.DefaultStrings.DeleteEntryTitle,
                   isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                   presenting: pendingDelete) { pending in
                Button(SystemEnums.DefaultStrings.DeleteEntryYes, role: .destructive) { confirmDelete(pending) }
                Button(SystemEnums.DefaultStrings.DeleteEntryNo, role: .cancel) {}
            } message: { _ in
                Text(SystemEnums.DefaultStrings.DeleteEntryMessage)
            }

        // Android `enableFABForListCard` (EditMessageUtils.kt:1585-1592).
        if ZinListCardRows.showsInsertNew(listCard, messageEditable: rootEditable, childStored: childTemplateStored) {
            Button(action: { addEntry() }) {
                Label("Insert New", systemImage: "plus.app").font(.title2)
            }
        }

    }

    /// The card as Android's `renderCurrentCardFragment` picks its fragment
    /// (EditMessage.java:876-884): a table before anything else, whatever
    /// allowEdit says, then the inline editor or the rows.
    @ViewBuilder
    private var cardContent: some View {

        if listCard.displayAsTable && ZinSettings.listsAsConcertina {

            // The same fragment's concertina, as Settings → List Table
            // Layout chooses (ListCardTableFragment.kt:46-58): its sections'
            // fields take the message's editability, as the table's cells do.
            List {
                ZinListCardConcertinaView(listCard: listCard, editable: rootEditable)
            }

        } else if listCard.displayAsTable {

            // `ListCardTableFragment` in the screen's scroll view
            // (BaseFabFragment.addChildView): its cells take the message's
            // editability, allowEdit ignored (ListCardTableFragment.kt:32).
            ScrollView {
                ZinListCardTableView(listCard: listCard, editable: rootEditable)
                    .padding(getTableInsets())
            }

        } else {

            entryList

        }

    }

    /// The inline editor's entries, or the rows.
    private var entryList: some View {

        List {

            if listCard.isHydrated {

                if listCard.allowEdit {

                    ForEach(listCard.templates) { temp in
                        // Android picks the inline editor only when the child's
                        // root card is a form (ListCardRecyclerFragment.kt:110-126);
                        // otherwise its entries are plain title/summary rows.
                        if temp.rootCard() is AMSFormCard {
                            // Android's inline Delete needs an editable message
                            // as well as allowDelete (ListCardRecyclerFragment.kt:355).
                            // Each time an inline row comes into view — first
                            // display, scrolling back, back from a list pick
                            // in it — it is bound again, as a RecyclerView
                            // row is (ListCardRecyclerFragment.kt:241-258).
                            ZinInlineEntryView(temp: temp,
                                               onDelete: rootEditable && listCard.allowDelete ? { remove(temp) } : nil,
                                               onShow: {
                                                   temp.onInlineEntryBound(editable: rootEditable, zinData: zinData,
                                                                           displayed: displayedForm)
                                               })
                        } else {
                            // Android `ListItemAdapter` (ListCardRecyclerFragment.kt:
                            // 1862-1894): nothing to tap, no marker.
                            entryRow(temp, marksCompletion: false)
                        }
                    }

                } else {

                    // Android `ListCardItemsAdaptor3`'s rows (:76-105), filtered
                    // and sorted as its list is on every change (:153-164);
                    // each row still stands for its own entry, which a tap
                    // opens and a delete removes.
                    let shown = ZinListCardRows.shown(listCard, searchable: showsRowTools, zinData: zinData)
                    ForEach(shown) { temp in
                        Button { openEntry(temp) } label: {
                            HStack {
                                entryRow(temp, marksCompletion: true)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                            }
                            .contentShape(Rectangle())
                        }
                        .modifier(EntryDeleteMenu(enabled: listCard.allowDelete) { pendingDelete = .entry(temp) })
                    // Swipe-delete, or the row's menu for Android's long-press,
                    // which aren't gated on editability (ListCardFragment.kt:
                    // 201-224), and ask first. Inline entries are deleted with
                    // their own button, and nothing else.
                    }.onDelete(perform: listCard.allowDelete ? { indexSet in
                        if let index = indexSet.first { pendingDelete = .entry(shown[index]) }
                    } : nil)

                }

            } else if !listCard.allowEdit {

                // Rows held because the child template isn't on the device:
                // Android's row adaptor draws each as this error
                // (ListCardItemsAdaptor3.kt:107-113), and with no child to
                // render them a search finds none of them (:122-146). An
                // inline card shows none, only the alert.
                if !showsRowTools || listCard.viewState.searchQuery.isEmpty {
                    ForEach(Array(listCard.mapArrayValue.indices), id: \.self) { index in
                        Text(SystemEnums.DefaultStrings.EntryTemplateNotValid)
                            .modifier(EntryDeleteMenu(enabled: listCard.allowDelete) { pendingDelete = .heldRow(index) })
                    }.onDelete(perform: listCard.allowDelete ? { indexSet in
                        if let index = indexSet.first { pendingDelete = .heldRow(index) }
                    } : nil)
                }

            }

        }

    }

    /// Android `isCurrentMessageEditable`, as the template holding the card
    /// has it — the root, or an entry that inherited it.
    private var rootEditable: Bool {
        listCard.rootTemp?.messageEditable ?? true
    }

    /// Android's `ListCardFragment`, with its search and sort, is the one a
    /// card that neither edits inline nor is a table gets
    /// (EditMessage.java:876-884).
    private var showsRowTools: Bool {
        !listCard.allowEdit && !listCard.displayAsTable
    }

    /// Android's `ListCardRecyclerFragment`, the inline editor, is the one a
    /// card that edits inline and isn't a table gets.
    private var showsInlineEditor: Bool {
        listCard.allowEdit && !listCard.displayAsTable
    }

    /// Room between the screen's edges and a table on it.
    private func getTableInsets() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        } else {
            return EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
        }
    }

    /// Insert New (`ZinListCardRows.insertNew`). A card that doesn't edit
    /// inline opens the new entry's form, and its screen, a table's
    /// included, is built again when it shows once more (processListAddEvent,
    /// ListCardFragment.kt:419-430); a table that edits inline is reloaded
    /// with its new row, every row built again; an inline row binds as it
    /// scrolls into view. A card that adds from the list opens it, or says
    /// why it can't.
    private func addEntry() {
        switch ZinListCardRows.insertNew(into: listCard, displayed: displayedForm, zinData: zinData) {
        case .childMissing:
            showingChildMissing = true
        case .listNotFound:
            addAlert = SystemEnums.DefaultStrings.ListNotFoundAlert
        case .listHasNoItems:
            addAlert = SystemEnums.DefaultStrings.ListNoItems
        case .nothing, .choosing:
            break
        case .added(_, let opensForm):
            if !opensForm { renderTableRows() }
        }
    }

    /// A row's tap (`ZinListCardRows.open`).
    private func openEntry(_ entry: AMSTemplate) {
        ZinListCardRows.open(entry, from: listCard, zinData: zinData)
    }

    /// Yes: the entry the row stood for, by identity, or the held row.
    private func confirmDelete(_ pending: PendingDelete) {
        switch pending {
        case .entry(let entry):
            remove(entry)
        case .heldRow(let index):
            guard listCard.mapArrayValue.indices.contains(index) else { return }
            listCard.removeRows(atOffsets: IndexSet(integer: index))
        }
    }

    /// Build a table's rows, all of them, as its screen does whenever it is
    /// shown or reloaded — drawn as a table or a concertina. Nothing for any
    /// other presentation.
    private func renderTableRows() {
        guard listCard.displayAsTable else { return }
        listCard.renderRows(editable: rootEditable, zinData: zinData, displayed: displayedForm, embedded: false)
    }

    /// An entry's Delete. A table is reloaded without it, its other rows
    /// built again (ListCardFragment.kt:377-385).
    private func remove(_ entry: AMSTemplate) {
        listCard.remove(entry)
        renderTableRows()
    }

    /// Whether the card's child template is on the device at all.
    private var childTemplateStored: Bool {
        zinTemps.contains { $0.externalNumericId == listCard.childTemplateId }
    }

    /// Turn rows the card still holds into entries, if its child template
    /// can be decoded now. A no-op for a card that is already hydrated.
    private func hydrateHeldRows() {
        guard !listCard.isHydrated else { return }
        listCard.rootTemp?.hydrateListCardEntries(zinData: zinData)
    }

    /// An entry's row: the child's title template, or its name, in bold,
    /// over its summary, one line each (list_card_item.xml); and, where the
    /// card marks completion, the marker at its start
    /// (ListCardItemsAdaptor3.kt:84-103).
    private func entryRow(_ entry: AMSTemplate, marksCompletion: Bool) -> some View {
        let data = ZinListCardRows.data(of: entry, zinData: zinData)
        let summary = ZinListCardRows.summary(of: entry, data: data, zinData: zinData)
        return HStack(spacing: getCompletionMarkerGap()) {
            if marksCompletion, ZinListCardRows.isCompleted(entry) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(ZinColors.listCardCompleted)
            }
            VStack(alignment: .leading, spacing: getSummaryRowSpacing()) {
                // Colours, not the hierarchical styles, which a row that is
                // a button would tint.
                Text(ZinListCardRows.rowLine(ZinListCardRows.title(of: entry, data: data, zinData: zinData)))
                    .fontWeight(SystemEnums.UI.ListCardRowTitleWeight.fontWeight)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Text(ZinListCardRows.rowLine(summary))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
        }
    }

    /// Gap between a summary row's title and its summary line.
    private func getSummaryRowSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 2
        } else {
            return 3
        }
    }

    /// Gap between a row's completion marker and its text.
    private func getCompletionMarkerGap() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }
    
}

/// A row's delete through its menu — Android's long-press — when the card
/// allows deleting.
private struct EntryDeleteMenu: ViewModifier {
    let enabled: Bool
    let delete: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.contextMenu {
                Button(role: .destructive, action: delete) {
                    Label(SystemEnums.DefaultStrings.DeleteEntryMenu, systemImage: "trash")
                }
            }
        } else {
            content
        }
    }
}

/// Android `ListCardFragment`'s menu (ListCardFragment.kt:94-130): a search
/// that filters the rows by what they render, and an item per sort option,
/// by label. Both are the card's state for the message's session
/// (`AMSListCard.viewState`). No scan button: Android's is commented out
/// (:271-274).
private struct EntryRowTools: ViewModifier {
    let listCard: AMSListCard
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content
                .searchable(text: Binding(get: { listCard.viewState.searchQuery },
                                          set: { listCard.viewState.searchQuery = $0 }))
                .toolbar {
                    if let options = listCard.sortOptions, !options.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                // A JS option is listed and changes nothing
                                // (ListCardItemsAdaptor3.kt:194-195).
                                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                                    Button(option.label) { listCard.viewState.sortLabel = option.label }
                                }
                            } label: {
                                Label(SystemEnums.DefaultStrings.SortMenu, systemImage: "arrow.up.arrow.down")
                            }
                        }
                    }
                }
        } else {
            content
        }
    }
}

/// A list card's entry rows apart from the screen, so they can be checked on
/// their own: Android's `ListCardItemsAdaptor3` (ListCardItemsAdaptor3.kt),
/// the rows of a card that doesn't edit inline, and `ListItemAdapter`
/// (ListCardRecyclerFragment.kt:1862-1894). Each row renders the entry's own
/// data through the child template, as ParserUtils does.
@MainActor
enum ZinListCardRows {

    /// What an Insert New did, for the screen's alerts and table.
    enum Inserted {
        /// Android's "Child template missing" alert.
        case childMissing
        /// Nothing added (`AddOutcome.nothing`), or a chooser adding from
        /// the list is open already.
        case nothing
        /// Added, and its form opened when `opensForm`.
        case added(AMSTemplate, opensForm: Bool)
        /// The chooser opened, to add from the list.
        case choosing(ZinListAddition)
        /// Android's alerts for a list it can't open to add from
        /// (ListCardFragment.kt:485-533).
        case listNotFound
        case listHasNoItems
    }

    /// Whether the card's screen offers Insert New — Android's FAB,
    /// `enableFABForListCard` (EditMessageUtils.kt:1585-1592): a card that
    /// isn't embeddable (whose table adds from its title instead), allows
    /// adding, on an editable message, with room under maxEntries. The inline
    /// editor disables it as it opens without its child template
    /// (ListCardRecyclerFragment.kt:205-213); rows and a table keep it and
    /// alert on the tap.
    static func showsInsertNew(_ card: AMSListCard, messageEditable: Bool, childStored: Bool) -> Bool {
        !card.embedable && card.allowAdd && messageEditable && card.hasRoomForAnotherEntry
            && !(card.allowEdit && !card.displayAsTable && !childStored)
    }

    /// Insert New: the add (`AMSListCard.addEntry`), then, for a card that
    /// doesn't edit inline, its form opened at once (processListAddEvent,
    /// ListCardFragment.kt:419-430) unless `opensForm` is false. A card that
    /// adds from the list opens its chooser in ADD mode instead, as
    /// `displayList` does (:485-533): none when the device hasn't the list
    /// or it has no category, the category screen for more than one, the
    /// one category's rows otherwise — no category picked in advance and no
    /// initial filter (:450). `displayed` is the form whose screen the tap
    /// was on, and `embedded` whether the card is shown inside one of its
    /// form cards.
    @discardableResult
    static func insertNew(into card: AMSListCard, displayed: AMSTemplate? = nil, embedded: Bool = false,
                          opensForm: Bool = true, zinData: ZinData) -> Inserted {
        switch card.addEntry(zinData: zinData) {
        case .childMissing:
            return .childMissing
        case .nothing:
            return .nothing
        case .added(let entry, let opens):
            let opened = opens && opensForm
            if opened { open(entry, from: card, zinData: zinData) }
            return .added(entry, opensForm: opened)
        case .picksFromList(let listId, let fieldDataId):
            guard let list = zinData.listFormat(numericId: Int64(listId)) else { return .listNotFound }
            guard ZinListChooser.opening(categoryNames: list.categoryNames, preselected: nil) != .noItems else {
                return .listHasNoItems
            }
            let addition = ZinListAddition(listId: Int64(listId), fieldDataId: fieldDataId, listCard: card,
                                           displayed: displayed, embedded: embedded)
            // One chooser at a time (`openListAddition`).
            guard zinData.openListAddition(addition) else { return .nothing }
            return .choosing(addition)
        }
    }

    /// Android `viewSubFormEntry` (CardManager.java:278-290), and the add's
    /// own move: the entry's root card on top, with the card below it —
    /// which is what makes its Back check the entry first
    /// (`ZinTemplateLinks.checksOnLeaving`). A child with no root card
    /// opens nothing. The entry is the card's own instance, already built.
    @discardableResult
    static func open(_ entry: AMSTemplate, from card: AMSListCard, zinData: ZinData) -> Bool {
        guard entry.rootCard() != nil else { return false }
        entry.linkSourceListCard = card
        zinData.path.append(Route.templatesDetail(entry, nil))
        return true
    }

    /// The entry's data as a row reads it: Android's entry `IntMapWrapper`.
    static func data(of entry: AMSTemplate, zinData: ZinData?) -> ZinSummaryData {
        ZinSummaryData(items: ZinMessage.record(of: entry, zinData: zinData))
    }

    /// The child's title template when it has parts, else its name (:84-89).
    static func title(of entry: AMSTemplate, data: ZinSummaryData, zinData: ZinData?) -> String {
        guard let items = entry.titleItems, !items.isEmpty else { return entry.name }
        return ZinSummary.render(items, template: entry, data: data, zinData: zinData)
    }

    /// The child's summary template (:91-92).
    static func summary(of entry: AMSTemplate, data: ZinSummaryData, zinData: ZinData?) -> String {
        ZinSummary.render(entry.summaryItems, template: entry, data: data, zinData: zinData)
    }

    /// The title or summary line as a row draws it. Android's two TextViews
    /// are always there and, wrap_content, each still one line tall when it
    /// has nothing to show — a title template that renders blank, an empty
    /// summary (list_card_item.xml:21-37) — so every row is two lines high;
    /// an empty Text would take less, a space keeps the line.
    static func rowLine(_ text: String) -> String {
        text.isEmpty ? " " : text
    }

    /// Whether the completion marker shows: the entry holds exactly the
    /// STRING "true" at the child's completedDataId — not "True", not a
    /// boolean or a number, not nothing (:94-103).
    static func isCompleted(_ entry: AMSTemplate) -> Bool {
        guard let id = entry.completedDataId else { return false }
        return ZinSetUp.ruleValue(at: id, temp: entry) == .string("true")
    }

    /// What a search looks in (`getSearchItems`, :122-146): the search
    /// template, else the title template, else the summary — whichever the
    /// child has at all, parts or none.
    static func searchText(of entry: AMSTemplate, zinData: ZinData?) -> String {
        ZinSummary.render(entry.searchItems ?? entry.titleItems ?? entry.summaryItems,
                          template: entry, data: data(of: entry, zinData: zinData), zinData: zinData)
    }

    /// `StringContainsComparator`: the query, lower-cased, found as it is in
    /// the text, lower-cased.
    static func matches(_ text: String, query: String) -> Bool {
        text.lowercased().range(of: query.lowercased(), options: .literal) != nil
    }

    /// The rows a card shows, in order (`notifyDataSetChanged`, :153-164):
    /// its entries, those the search finds when there is a query, then
    /// sorted by the option chosen. A card without the search and sort
    /// shows its entries as they are.
    static func shown(_ card: AMSListCard, searchable: Bool, zinData: ZinData?) -> [AMSTemplate] {
        guard searchable else { return card.templates }
        let query = card.viewState.searchQuery
        var rows = card.templates
        if !query.isEmpty {
            rows = rows.filter { matches(searchText(of: $0, zinData: zinData), query: query) }
        }
        if let option = card.chosenSortOption {
            sort(&rows, by: option)
        }
        return rows
    }

    /// `filter()` (:166-198): a FIELD option sorts by the value at the child
    /// data item it names — its metadata entry, field or list card by
    /// external label, in that order (`dataItemForKey`, AMSTemplate.java:
    /// 643-663), a field by the slot its value lives at. Two values compare
    /// only when both are STRINGs, case-insensitively; any other pair is
    /// equal, and a missing completedDataId value reads as "false". Sorted
    /// with Java's own algorithm, so rows equal under that rule land where
    /// Android puts them. A JS option, or a field the child hasn't got,
    /// sorts nothing.
    static func sort(_ rows: inout [AMSTemplate], by option: AMSSortOption) {
        guard option.type == .field, let child = rows.first,
              let dataId = sortDataId(named: option.field, in: child) else { return }
        let isCompletedField = child.completedDataId == dataId
        var keyed = rows.map { (key: sortKey(at: dataId, in: $0, isCompletedField: isCompletedField), entry: $0) }
        ZinJavaSort.sort(&keyed) { lhs, rhs in
            guard let a = lhs.key, let b = rhs.key else { return 0 }
            return ZinJavaSort.compareIgnoreCase(a, b)
        }
        rows = keyed.map(\.entry)
    }

    /// The dataId `dataItemForKey(label)` resolves to.
    static func sortDataId(named label: String?, in child: AMSTemplate) -> Int? {
        guard let label else { return nil }
        if let meta = child.metaWithExLable(exLabel: label) { return meta.dataId }
        // Android keeps a field's or a card's external label only when it
        // isn't blank (AMSIO.java:484-485, 588-589), so a blank one — an
        // option with no field — names metadata or nothing.
        guard label.isNotBlank() else { return nil }
        if let field = child.fieldWithExLabel(exLabel: label) { return field.realDataId }
        return child.listCard(withExternalLabel: label)?.dataId
    }

    /// The STRING the entry holds at `dataId`, or nil where it holds
    /// another type or nothing — a missing completion value is "false".
    static func sortKey(at dataId: Int, in entry: AMSTemplate, isCompletedField: Bool) -> String? {
        switch ZinSetUp.ruleValue(at: dataId, temp: entry) {
        case .string(let value):
            return value
        case .missing:
            return isCompletedField ? "false" : nil
        case .list, .other:
            return nil
        }
    }
}

/// One entry of a list card that edits inline, as Android's
/// `ListEditItemAdapter` draws it (ListCardRecyclerFragment.kt:280-398):
/// open, with no heading — its root card's fields in order, a field set's
/// fields in one run (side by side when it is horizontal), each field shown
/// by its own rule alone; then a full-width "Delete" when the message is
/// editable and the card allows it, which removes the entry with no
/// confirmation and runs nothing; then a thin grey rule. A new entry comes
/// in at the end, open like the rest. What each field shows follows the
/// inline editor (`ZinEntryContext.inlineListCard`).
struct ZinInlineEntryView: View {

    let temp: AMSTemplate
    /// Supplied when the entry can be deleted.
    var onDelete: (() -> Void)? = nil
    /// Run each time the entry is bound: as it comes into view, and back from
    /// a screen pushed over it only after a list pick in it.
    var onShow: (() -> Void)? = nil
    @State private var presence = ZinEntryPresence()
    @Environment(\.displayScale) private var displayScale

    var body: some View {

        // The entry and what binds it, for its rows to report to.
        let _ = presence.entry = temp
        let _ = presence.bind = onShow

        if let formCard = temp.rootCard() as? AMSFormCard {

            Group {

                // Next runs on from its last text field into the next
                // entry's (`ZinFocusOrder`).
                ZinFormCardView(formCard: formCard)

                // Android adds the Delete and the rule only under a root card
                // with fields (ListCardRecyclerFragment.kt:295, 355-389): an
                // entry of one with none draws nothing, and binding it would
                // do nothing either.
                if Self.drawsFooter(formCard) {
                    Section {
                        VStack(spacing: getFooterSpacing()) {
                            if let onDelete {
                                // A plain destructive button, full width, as
                                // Android's elevated MaterialButton; bordered, it
                                // answers only in its own frame.
                                Button(role: .destructive) {
                                    onDelete()
                                } label: {
                                    Text(SystemEnums.DefaultStrings.InlineEntryDelete)
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }
                            // Android's MATCH_PARENT view, here as wide as the
                            // Delete: the card's rounded corners would clip it
                            // at the edges.
                            Rectangle()
                                .fill(ZinColors.inlineEntrySeparator)
                                .frame(maxWidth: .infinity)
                                .frame(height: SystemEnums.UI.InlineEntrySeparatorPixels / displayScale)
                        }
                        .modifier(ZinEntryPart())
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(getFooterInsets())
                    .listSectionSpacing(.custom(getEntrySpacing()))
                }

            }
            .environment(\.zinEntryContext, .inlineListCard)
            .environment(\.zinEntryPresence, presence)

        }

    }

    /// Whether the entry ends with its Delete (when allowed) and rule.
    static func drawsFooter(_ formCard: AMSFormCard) -> Bool {
        !formCard.fields.isEmpty
    }

    /// Gap between the Delete button and the rule under it.
    private func getFooterSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 12
        } else {
            return 12
        }
    }

    /// Padding round the entry's Delete and rule: a field row's sides.
    private func getFooterInsets() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20)
        } else {
            return EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20)
        }
    }

    /// Gap between one entry's rule and the next entry's first field.
    private func getEntrySpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }

}
