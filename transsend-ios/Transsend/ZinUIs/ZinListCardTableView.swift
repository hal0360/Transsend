//
//  ZinListCardTableView.swift
//  Transsend iOS
//
//  Created on 28/09/26.
//

import SwiftUI

/// A list card with displayAsTable, as Android's `buildTableView` lays it out
/// (AMSUITable.kt:31-131): a header of the child's field labels, then one row
/// per entry whose cells are the entry's fields, side by side and scrolling
/// sideways as one. Android routes a table here before anything else — on
/// the card's own screen (`ListCardTableFragment`, EditMessage.java:876-884)
/// and embedded in a form card (AMSUIEmbeddedListCard.kt:35-39) — whatever
/// allowEdit says.
///
/// Rows aren't tappable: a row is its cells (AMSUITable.kt:185-190). The
/// rows are built — defaults put, their value changes run — by whoever shows
/// the table (`AMSTemplate.renderTableRows`): the card's screen as it shows,
/// the form card embedding it as that card is built, and this view again
/// after its own add or delete. Cells raise their JS events as any entry
/// field does, through the entry rule (`AMSTemplate.jsEventHandler`).
struct ZinListCardTableView: View {

    let listCard: AMSListCard
    /// The field embedding the card in a form card; nil on the card's own
    /// screen.
    var embeddedField: AMSEmbeddedListCardField? = nil
    /// Whether the cells take input: the message's on the card's own screen
    /// (ListCardTableFragment.kt:32), and the container's and allowEdit
    /// embedded (AMSUIEmbeddedListCard.kt:33). A cell's editableDataId still
    /// has the last word (AMSUI.kt:191-196).
    let editable: Bool

    @Environment(ZinData.self) private var zinData
    /// The form this table's screen shows, for the entry rule and the adds.
    @Environment(\.displayedForm) private var displayedForm
    /// The header, once the child template has been looked up.
    @State private var columns: ZinListCardTable.Columns?
    /// Whether the rows end in a cell of the entry's command buttons, read
    /// from the child template as the header is.
    @State private var commandColumn = false
    /// The entry whose X is asking "Are you sure".
    @State private var pendingDelete: AMSTemplate?
    /// What an add from the title's "+" couldn't do.
    @State private var addAlert: String?
    /// The width the table's scroll view offers, which the columns stretch
    /// to fill (`isStretchAllColumns`, AMSUITable.kt:56).
    @State private var viewportWidth: CGFloat = 0

    var body: some View {

        VStack(alignment: .leading, spacing: getTitleSpacing()) {

            switch columns {
            case .none:
                // Looked up as the table first shows.
                EmptyView()
            case .childMissing:
                // Android's text in place of the table when the device hasn't
                // the child template (AMSUITable.kt:42-46).
                Text(SystemEnums.DefaultStrings.ListCardTemplateNotFound)
                    .padding(getCellPadding())
            case .labels(let labels):
                if ZinListCardTable.showsTitle(listCard, embeddedField: embeddedField) {
                    title
                }
                ScrollView(.horizontal) {
                    table(labels)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewportWidth = $0 }
            }

        }
        // In a form card's row, every button answers only in its own frame
        // rather than the row firing them all; ones that set their own style
        // keep it.
        .buttonStyle(.borderless)
        // Any card embedded in an entry takes the table's editability
        // (AMSUI.kt:246-249).
        .environment(\.zinEntryContext, .table)
        .environment(\.listEntriesReadOnly, !editable)
        .onAppear { lookUpColumns() }
        // "Confirm" / "Are you sure you want to delete this entry?", Yes or
        // No (ListCardFragment.kt:363-402; AMSUIEmbeddedListCard.kt:65-88).
        .alert(SystemEnums.DefaultStrings.DeleteEntryTitle,
               isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { entry in
            Button(SystemEnums.DefaultStrings.DeleteEntryYes, role: .destructive) { delete(entry) }
            Button(SystemEnums.DefaultStrings.DeleteEntryNo, role: .cancel) {}
        } message: { _ in
            Text(SystemEnums.DefaultStrings.DeleteEntryMessage)
        }
        .alert(SystemEnums.DefaultStrings.ErrorTitle,
               isPresented: Binding(get: { addAlert != nil }, set: { if !$0 { addAlert = nil } })) {
        } message: {
            Text(addAlert ?? "")
        }

    }

    /// The header row, shown with no entries too, then a row per entry
    /// (AMSUITable.kt:66-93), each under a rule.
    private func table(_ labels: [String]) -> some View {
        let columnCount = labels.count + (commandColumn ? 1 : 0) + (listCard.allowDelete ? 1 : 0)
        return ZinTableLayout(columnCount: columnCount, minWidth: viewportWidth,
                              columnSpacing: getColumnSpacing(), rowSpacing: getRowSpacing()) {
            ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                Text(label)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)
                    .padding(getCellPadding())
            }
            // The buttons column's empty heading (AMSUITable.kt:281-287 on
            // GRADLE_9_CHILDLISTS 86e7dd0d), then the delete column's.
            if commandColumn {
                ZinTableEmptyCell()
            }
            if listCard.allowDelete {
                ZinTableEmptyCell()
            }
            ForEach(listCard.templates) { entry in
                Divider()
                    .layoutValue(key: ZinTableRuleKey.self, value: true)
                ZinListCardTableRow(entry: entry, editable: editable,
                                    columnCount: labels.count, commandColumn: commandColumn,
                                    onDelete: listCard.allowDelete ? { pendingDelete = entry } : nil)
            }
        }
    }

    /// Android's embeddable title (`getTitleLabel`, AMSUITable.kt:155-174),
    /// embedded the field's label (`ZinListCardTable.titleText`).
    private var title: some View {
        ZinListCardTitle(text: ZinListCardTable.titleText(listCard, embeddedField: embeddedField),
                         offersAdd: ZinListCardTable.offersAdd(listCard), add: add)
    }

    /// The header's labels from the child template, as Android reads them
    /// from the device's own copy (AMSUITable.kt:38-40, 59) — never the
    /// entries, which may be none. Looked up here, not while the body is
    /// built.
    private func lookUpColumns() {
        let child = zinData.templateFor(numericId: listCard.childTemplateId)
        columns = ZinListCardTable.columns(of: child)
        commandColumn = ZinListCardTable.hasCommandColumn(child)
    }

    /// The title's "+" (`ZinListCardTable.add`), with Android's alerts for
    /// what it couldn't do.
    private func add() {
        switch ZinListCardTable.add(to: listCard, embedded: embeddedField != nil, editable: editable,
                                    displayed: displayedForm, zinData: zinData) {
        case .childMissing:
            addAlert = SystemEnums.DefaultStrings.ChildTemplateMissing
        case .listNotFound:
            addAlert = SystemEnums.DefaultStrings.ListNotFoundAlert
        case .listHasNoItems:
            addAlert = SystemEnums.DefaultStrings.ListNoItems
        case .nothing, .choosing, .added:
            break
        }
    }

    /// Yes (`ZinListCardTable.delete`).
    private func delete(_ entry: AMSTemplate) {
        ZinListCardTable.delete(entry, from: listCard, editable: editable, displayed: displayedForm, zinData: zinData,
                                embedded: embeddedField != nil)
    }

    /// Padding round a heading, and round the missing-child text: Android's
    /// 10,5,10,5 pixels (AMSUITable.kt:45, 264).
    private func getCellPadding() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4)
        } else {
            return EdgeInsets(top: 4, leading: 5, bottom: 4, trailing: 5)
        }
    }

    /// Gap between one column and the next.
    private func getColumnSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }

    /// Gap between a row and the rule on either side of it.
    private func getRowSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 6
        } else {
            return 8
        }
    }

    /// Gap between the title and the table.
    private func getTitleSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 6
        } else {
            return 8
        }
    }
}

/// A list card's group title, over its table or its concertina
/// (`getTitleLabel`, AMSUITable.kt:155-174): the text in bold, the "+" at its
/// end when the card takes another entry, the whole title then being what
/// adds (`setAddBtn`, :134-153). No editability check, as there.
struct ZinListCardTitle: View {
    let text: String
    let offersAdd: Bool
    let add: () -> Void

    @ViewBuilder
    var body: some View {
        let label = HStack(spacing: getTitleSpacing()) {
            Text(text)
                .fontWeight(.bold)
            Spacer(minLength: getTitleSpacing())
            if offersAdd {
                Image(systemName: "plus")
                    .foregroundStyle(.tint)
            }
        }
        .padding(.vertical, getTitlePadding())
        if offersAdd {
            Button(action: add) {
                label.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            label
        }
    }

    /// Gap between the title's text and its "+".
    private func getTitleSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 6
        } else {
            return 8
        }
    }

    /// Padding above and below the title: Android's padding_small, 8dp.
    private func getTitlePadding() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 6
        } else {
            return 8
        }
    }
}

/// One entry's row (`row`, AMSUITable.kt:175-246): a cell for each of the
/// entry's fields, every form card's, in the header's columns, then the
/// cell of its command buttons when the table has that column, then its X
/// when the card allows deleting — not only on an editable message.
private struct ZinListCardTableRow: View {

    let entry: AMSTemplate
    let editable: Bool
    /// The header's field column count, which a row's cells never go past.
    let columnCount: Int
    /// Whether the table has the buttons column.
    var commandColumn = false
    var onDelete: (() -> Void)? = nil

    @Environment(\.commandAction) private var commandAction

    /// The row's cells, one per column, laid out by the table's layout.
    var body: some View {
        let fields = Array(entry.getAllFields().prefix(columnCount))
        ForEach(fields) { field in
            // Exactly one of the layout's subviews per cell, whatever the
            // field draws: a media field with nothing to show draws no view
            // at all, which would pull every later cell of the row a column
            // to the left.
            ZStack {
                cell(field)
            }
        }
        // A child with fewer fields than the header still fills its row.
        ForEach(fields.count..<columnCount, id: \.self) { _ in
            ZinTableEmptyCell()
        }
        if commandColumn {
            commandCell
        }
        if let onDelete {
            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .foregroundStyle(Color.primary)
                    .padding(getDeletePadding())
                    .contentShape(Rectangle())
            }
        }
    }

    /// A field with no label, Section or required marker (`viewForField`
    /// with isTable, AMSUI.kt:211-231), shown by its own rule alone: a table
    /// has no field sets. A hidden one leaves its column empty, as a GONE
    /// view in a TableRow does. Next runs along the row and on into the
    /// next row's cells (`ZinFocusOrder`).
    @ViewBuilder
    private func cell(_ field: AMSField) -> some View {
        if field.ownVisibility() {
            ZinFieldView(field: field,
                         editable: field.isEditable(in: entry, container: editable),
                         showsCharacterCount: false)
                .frame(minWidth: getInputMinWidth(field), maxWidth: .infinity)
        } else {
            ZinTableEmptyCell()
        }
    }

    /// The entry's command buttons, stacked, grouped by the card they belong
    /// to so each card's rule shows or hides its own, every button by its
    /// own rule too (AMSUITable.kt:221-245 on GRADLE_9_CHILDLISTS 86e7dd0d).
    /// Each acts on this entry.
    private var commandCell: some View {
        VStack(spacing: getButtonSpacing()) {
            ForEach(entry.childFormCards.filter(ZinCommandButtonList.hasButtons), id: \.cardId) { formCard in
                if ZinSetUp.getVisibility(vConfig: formCard.visibilityConfig, temp: entry) {
                    ForEach(ZinCommandButtonList.shown(on: formCard)) { cmd in
                        Button(cmd.label) {
                            ZinCommandButtonList.tap(cmd, action: commandAction)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding(getCommandPadding())
    }

    /// Gap between stacked buttons in the cell.
    private func getButtonSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 4
        } else {
            return 6
        }
    }

    /// Padding round the buttons cell: Android's 10,5,10,5 pixels.
    private func getCommandPadding() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4)
        } else {
            return EdgeInsets(top: 4, leading: 5, bottom: 4, trailing: 5)
        }
    }

    /// The least a cell that takes typing or sliding is given, so an empty
    /// box or a slider, which have no width of their own, stays wide enough
    /// to use; anything else takes the width of what it shows.
    private func getInputMinWidth(_ field: AMSField) -> CGFloat? {
        let input = (field as? AMSTextField).map { !$0.isNonEditable } ?? (field is AMSRangeField)
        guard input else { return nil }
        if #available(iOS 26.0, *) {
            return 110
        } else {
            return 120
        }
    }

    /// Room round the X, so it is easy to hit.
    private func getDeletePadding() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 6
        } else {
            return 8
        }
    }
}


/// A column with nothing in it for this row.
private struct ZinTableEmptyCell: View {
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
    }
}

/// Marks a rule between rows, which spans the table.
private struct ZinTableRuleKey: LayoutValueKey {
    static let defaultValue = false
}

/// Android's TableLayout with every column stretched (AMSUITable.kt:54-56),
/// in a fill-viewport HorizontalScrollView (:115-118). Its subviews are the
/// cells, row after row, `columnCount` to a row, and the rules between rows
/// (`ZinTableRuleKey`). A column is as wide as its widest cell; a table
/// narrower than `minWidth`, the scroll view's width, shares what is left
/// equally between its columns, and a wider one scrolls. A row is as tall
/// as its tallest cell, each cell centred in its place (Gravity
/// CENTER_VERTICAL, :200) and offered its column's width.
private struct ZinTableLayout: Layout {
    let columnCount: Int
    let minWidth: CGFloat
    let columnSpacing: CGFloat
    let rowSpacing: CGFloat

    /// A row of cells, by subview index, or a rule.
    private enum Item {
        case row(Range<Int>)
        case rule(Int)
    }

    struct Metrics {
        var columnWidths: [CGFloat] = []
        var itemHeights: [CGFloat] = []
        var size: CGSize = .zero
    }

    private func items(_ subviews: Subviews) -> [Item] {
        var items: [Item] = []
        var index = subviews.startIndex
        while index < subviews.endIndex {
            if subviews[index][ZinTableRuleKey.self] {
                items.append(.rule(index))
                index += 1
            } else {
                var end = index
                while end < subviews.endIndex, end - index < columnCount, !subviews[end][ZinTableRuleKey.self] {
                    end += 1
                }
                // A row takes at least one subview, so a table of no
                // columns still moves on.
                end = max(end, index + 1)
                items.append(.row(index..<end))
                index = end
            }
        }
        return items
    }

    private func metrics(_ subviews: Subviews) -> Metrics {
        let items = items(subviews)
        var widths = [CGFloat](repeating: 0, count: columnCount)
        for case .row(let cells) in items {
            for (column, index) in cells.enumerated() where column < columnCount {
                widths[column] = max(widths[column], subviews[index].sizeThatFits(.unspecified).width)
            }
        }
        let spacing = columnSpacing * CGFloat(max(columnCount - 1, 0))
        let natural = widths.reduce(0, +) + spacing
        let width = max(natural, minWidth)
        if columnCount > 0 {
            let extra = (width - natural) / CGFloat(columnCount)
            widths = widths.map { $0 + extra }
        }
        let heights = items.map { item -> CGFloat in
            switch item {
            case .row(let cells):
                return cells.enumerated().filter { $0.offset < columnCount }.map { column, index in
                    subviews[index].sizeThatFits(ProposedViewSize(width: widths[column], height: nil)).height
                }.max() ?? 0
            case .rule(let index):
                return subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            }
        }
        let height = heights.reduce(0, +) + rowSpacing * CGFloat(max(heights.count - 1, 0))
        return Metrics(columnWidths: widths, itemHeights: heights, size: CGSize(width: width, height: height))
    }

    func makeCache(subviews: Subviews) -> Metrics { metrics(subviews) }

    func updateCache(_ cache: inout Metrics, subviews: Subviews) { cache = metrics(subviews) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Metrics) -> CGSize {
        cache.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Metrics) {
        var y = bounds.minY
        for (item, height) in zip(items(subviews), cache.itemHeights) {
            switch item {
            case .row(let cells):
                var x = bounds.minX
                for (column, index) in cells.enumerated() where column < columnCount {
                    let width = cache.columnWidths[column]
                    subviews[index].place(at: CGPoint(x: x + width / 2, y: y + height / 2), anchor: .center,
                                          proposal: ProposedViewSize(width: width, height: nil))
                    x += width + columnSpacing
                }
            case .rule(let index):
                subviews[index].place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: bounds.width, height: height))
            }
            y += height + rowSpacing
        }
    }
}

/// A table's rules apart from the screen, so they can be checked on their
/// own (AMSUITable.kt, ListCardTableFragment.kt, AMSUIEmbeddedListCard.kt).
@MainActor
enum ZinListCardTable {

    /// What heads the table.
    enum Columns: Equatable {
        /// The child's field labels, in order.
        case labels([String])
        /// The device hasn't the child template.
        case childMissing
    }

    /// One column per field of the child, every form card's, headed by its
    /// label as the template gives it (`childTemplate.allFields()`,
    /// `f.label`, AMSUITable.kt:59, 234-243) — hidden fields included.
    static func columns(of child: AMSTemplate?) -> Columns {
        guard let child else { return .childMissing }
        return .labels(child.getAllFields().map(\.label))
    }

    /// Whether the rows end in a cell of the entry's command buttons: when a
    /// form card of the child has a command shown as a button, read from the
    /// device's copy as the header is (`commandCards`, AMSUITable.kt:62-68 on
    /// GRADLE_9_CHILDLISTS 86e7dd0d).
    static func hasCommandColumn(_ child: AMSTemplate?) -> Bool {
        child?.childFormCards.contains(where: ZinCommandButtonList.hasButtons) ?? false
    }

    /// Whether the table has its title, and so its "+": only an embeddable
    /// card's (AMSUITable.kt:97-113) — always on its own screen, whose
    /// fragment asks for one (ListCardTableFragment.kt:34), and embedded
    /// only when the embedding field's showLabel is set
    /// (AMSUIEmbeddedListCard.kt:39). A card that isn't embeddable has none,
    /// embedded or not; on its own screen it adds through Insert New.
    static func showsTitle(_ card: AMSListCard, embeddedField: AMSEmbeddedListCardField?) -> Bool {
        card.embedable && (embeddedField?.showLabel ?? true)
    }

    /// The title's text (`getTitleLabel`'s `label ?: listCard.label`,
    /// AMSUITable.kt:157-158): embedded, the embedding field's own label,
    /// which heads the group (AMSUIEmbeddedListCard.kt:50); on the card's own
    /// screen, the card's name.
    static func titleText(_ card: AMSListCard, embeddedField: AMSEmbeddedListCardField?) -> String {
        embeddedField?.label ?? card.name
    }

    /// Whether the title offers "+" (`setAddBtn`, AMSUITable.kt:75-76,
    /// 133-134): the card allows adding and maxEntries leaves room. Not
    /// whether the message is editable.
    static func offersAdd(_ card: AMSListCard) -> Bool {
        card.allowAdd && card.hasRoomForAnotherEntry
    }

    /// The title's "+" (`ListCardUtils.addListCardEntry`, ListCardFragment.kt:
    /// 441-483): the card's add, shared with Insert New
    /// (`ZinListCardRows.insertNew`). On the card's own screen an entry that
    /// doesn't edit inline opens at once (processListAddEvent, :419-430);
    /// embedded, nothing reloads the screen, so the form stays showing (see
    /// `ZinEmbeddedView`'s entries). An entry that stays on screen is shown
    /// at once, every row built again for it (ReloadUIEvent;
    /// AddedListCardEntryEvent, AMSUIEmbeddedListCard.kt:56-58); one whose
    /// form opened is built as the table shows again. An add from the list
    /// builds them when the chooser is left. The same for a concertina's
    /// "+", whose rows are built as the table's are.
    @discardableResult
    static func add(to card: AMSListCard, embedded: Bool, editable: Bool, displayed: AMSTemplate?,
                    zinData: ZinData) -> ZinListCardRows.Inserted {
        let inserted = ZinListCardRows.insertNew(into: card, displayed: displayed, embedded: embedded,
                                                 opensForm: !embedded, zinData: zinData)
        if case .added(_, let opensForm) = inserted, !opensForm {
            card.renderRows(editable: editable, zinData: zinData, displayed: displayed, embedded: embedded)
        }
        return inserted
    }

    /// The X's Yes: the entry it stood for, by identity, then every row left
    /// built again (ReloadUIEvent, ListCardFragment.kt:377-385; `refreshView`,
    /// AMSUIEmbeddedListCard.kt:77-92) — a table's or a concertina's.
    static func delete(_ entry: AMSTemplate, from card: AMSListCard, editable: Bool, displayed: AMSTemplate?,
                       zinData: ZinData?, embedded: Bool = false) {
        card.remove(entry)
        card.renderRows(editable: editable, zinData: zinData, displayed: displayed, embedded: embedded)
    }

}
