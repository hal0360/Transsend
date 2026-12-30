//
//  ZinFormCardView.swift
//  Transsend iOS
//
//  Created on 24/06/24.
//

import SwiftUI
import CodeScanner
import AVFoundation

/// Where a field is being drawn. Android builds each with its own code, and
/// they differ in what a field shows:
/// - `form`: a form card, a pushed entry's form, a list row's record, and
///   an entry drawn in place as its child form — an open concertina
///   section, an embedded card's entry that isn't a table —
///   `buildLayout` and `viewForField` (AMSUI.kt:96-277; `childFormViews`
///   on GRADLE_9_CHILDLISTS 86e7dd0d).
/// - `inlineListCard`: an entry of a list card that edits inline, Android's
///   `ListEditItemAdapter` (ListCardRecyclerFragment.kt:280-756).
/// - `table`: a table row's cells (`ZinListCardTableView`), Android's
///   `viewForField` with isTable (AMSUITable.kt:191-193): no label, and
///   each field type's own table branch.
enum ZinEntryContext {
    case form, inlineListCard, table

    /// Whether field sets group the card's fields into runs, a horizontal
    /// set's side by side: a form's do (unless the caller lays every field
    /// out on its own), and so do the inline editor's (ListCardRecyclerFragment
    /// .kt:307-338).
    func groupsFieldSets(_ formDefault: Bool) -> Bool {
        switch self {
        case .form, .table:   return formDefault
        case .inlineListCard: return true
        }
    }

    /// Whether a field shows. On a form its field set's rule counts too
    /// (AMSUI.kt:145-150). The inline editor's field-set visibility is
    /// commented out (ListCardRecyclerFragment.kt:326-331), and a table cell
    /// has no field set at all, so there only the field's own rule counts
    /// (:556-584).
    func isShown(_ field: AMSField, groupsFieldSets: Bool) -> Bool {
        self == .form && groupsFieldSets ? field.getVisibility() : field.ownVisibility()
    }

    /// Whether a field gets a label over it: Android `shouldCreateLabelView`
    /// (AMSUI.kt:279-292) — a label to show, none for an embedded card or a
    /// display-type media field (`getShowLabel`). A separator draws its own,
    /// once, over its rule (`ZinFieldView`). The inline editor puts an input's
    /// label in the box instead, with no required marker (et.hint,
    /// ListCardRecyclerFragment.kt:702); text it only shows is labelled. The
    /// label and its marker follow the field's dynamic ids everywhere (#245:
    /// Android's inline editor reads only the static ones).
    func showsLabel(_ field: AMSField, editable: Bool) -> Bool {
        guard field.getShowLabel(), field.displayLabel(in: field.rootTemp).isNotBlank(),
              !(field is AMSSeparatorField) else { return false }
        if self == .inlineListCard, let text = field as? AMSTextField {
            return text.isNonEditable || !editable
        }
        return true
    }

    /// A text field's leading icon, scan button and dial button. The inline
    /// editor builds a bare TextView or EditText (ListCardRecyclerFragment.kt:
    /// 610-633, 693-713); a scannable field there can only be typed into.
    var showsTextAccessories: Bool { self != .inlineListCard }

    /// Android's `n/maxSize` counter goes under form fields — a form card's
    /// and an entry's child form (isTable = false) — never under a table
    /// cell (AMSUITextField.kt:215-218) or in the inline editor
    /// (ListCardRecyclerFragment.kt:689-707).
    var showsCharacterCount: Bool { self == .form }

    /// Whether an input's label, which its empty box always shows (Android's
    /// hint, showLabel or not: AMSUITextField.kt:199-209,
    /// ListCardRecyclerFragment.kt:702), floats above the input once it has
    /// focus or text, as a TextInputLayout's hint does: wherever no label is
    /// drawn over the input — the inline editor, a table cell
    /// (AMSUITextField.kt:190-205), a field whose showLabel is off. Where
    /// one is, it says what the field is.
    func floatsLabel(_ field: AMSTextField, editable: Bool) -> Bool {
        self == .table || !showsLabel(field, editable: editable)
    }

    /// Whether a switch group's label goes on the switch's row, beside it,
    /// rather than over the field: on a form or an entry's child form while
    /// its container takes input (`showAsSwitch() && isEditable`, AMSUI.kt:
    /// 197-229), only where the switch is drawn — a group that takes no
    /// input shows its selection under its label; a table cell has no
    /// label. The inline editor lays out a WRAP_CONTENT horizontal row for
    /// any group whose `showAsSwitch()` holds — displayAsSwitch and two
    /// template choices — whatever its type or editability, the label
    /// followed by the switch, the popup, the checkboxes, or the selection
    /// as text (ListCardRecyclerFragment.kt:417-428, 1305-1567).
    func labelsBesideSwitch(_ group: AMSChoiceGroupField, editable: Bool, containerEditable: Bool) -> Bool {
        if self == .inlineListCard { return group.showAsSwitch }
        guard editable, group.drawsSwitch(choiceCount: group.currentChoices(in: group.rootTemp).count) else { return false }
        switch self {
        case .form:                   return containerEditable
        case .inlineListCard, .table: return false
        }
    }

    /// Whether a group labelled on its own row sits right after its label
    /// rather than a switch at the row's end: the inline editor's row wraps
    /// its content (a WRAP_CONTENT horizontal LinearLayout holding the label
    /// and then the group's views, a WRAP_CONTENT SwitchMaterial among them,
    /// ListCardRecyclerFragment.kt:418-428, 1365-1366). Elsewhere only a
    /// switch goes on that row, and it is MATCH_PARENT, its thumb at the end
    /// (AMSUIChoiceGroup.kt:99-102).
    var switchFollowsLabel: Bool { self == .inlineListCard }

    /// A table cell centres what it shows: text, a choice group other than
    /// a switch, a date's row (AMSUITextField.kt:139-141,
    /// AMSUIChoiceGroup.kt:165-167, 187-188; AMSUIDateField.kt:40-42).
    var centresValue: Bool { self == .table }

    /// Read-only text with nothing to show is a single space in a table
    /// cell, so the row keeps its height (AMSUITextField.kt:130).
    var padsBlankText: Bool { self == .table }

    /// A table cell's date: its value, tapped, opens the picker while the
    /// field takes input, and each part's Set goes once it has a value
    /// (AMSUIDateField.kt:63-67, 107-111, 135-139, 180-184).
    var setsDateFromValue: Bool { self == .table }

    /// A table cell's list field has no Clear button: a long press on the
    /// field clears it (AMSUIListField.kt:101-111, 205-213).
    var clearsListFromMenu: Bool { self == .table }

    /// A multi-line input starts one line high and grows with its text, as
    /// a table cell's wrap-content EditText does (AMSUITable.kt:199), rather
    /// than the form's fixed-height editor.
    var growsMultilineInput: Bool { self == .table }

    /// A separator's rule spans the screen's container; in a table cell,
    /// whose container is the table's sideways scroll, it spans its cell,
    /// as Android's MATCH_PARENT line does there.
    var separatorSpansContainer: Bool { self != .table }

    /// A separator draws its label over its rule, but not in a table cell,
    /// whose column heading is the only label (`labelView` is skipped for
    /// isTable, AMSUI.kt:211-231; `separatorFieldView` is the line alone,
    /// AMSUISeparator.kt:9-14).
    var labelsSeparator: Bool { self != .table }

    /// Text shown read-only is only what the entry holds, never the default
    /// text (`AMSTextField.inlineDisplayText`).
    var showsStoredTextOnly: Bool { self == .inlineListCard }

    /// Text shown read-only has its addresses, numbers and links tappable
    /// (`Linkify.ALL`, AMSUITextField.kt:135-136), except in the inline
    /// editor's plain TextView (ListCardRecyclerFragment.kt:610-620).
    var linkifiesText: Bool { self != .inlineListCard }

    /// Whether a list field whose list the device hasn't got says so: only
    /// the inline editor's does (ListCardRecyclerFragment.kt:848-884 via
    /// `listItemDetailText`, AMSUIListField.kt:55-57); a form's, an entry's
    /// and a table cell's show nothing.
    var showsMissingList: Bool { self == .inlineListCard }

    /// Whether a list field shows the picked row's record under it. The
    /// inline editor never does, whatever showDetailForSelection says: only
    /// the selection's text and Clear (ListCardRecyclerFragment.kt:839-879).
    func showsListDetail(_ listField: AMSListField) -> Bool {
        self == .inlineListCard ? false : listField.showDetailForSelection
    }
}

/// A Form row, by the field it is drawn for: a field's own, a horizontal
/// field set's by its first field. Next scrolls to it before it moves on
/// (`ZinScreenFocus.moveOn`): a Form's scroll proxy finds a row by its own
/// id only, not by one inside it.
struct ZinFocusRow: Hashable {
    private let id: ObjectIdentifier

    init(_ field: AMSField) {
        id = ObjectIdentifier(field)
    }
}

/// The order the keyboard's Next takes through a screen's text fields.
///
/// Android's action key (IME_ACTION_NEXT, AMSUITextField.kt:225) searches
/// forward from the field through the whole window for the next view that
/// takes focus in touch mode — an EditText that shows and takes typing —
/// in layout order: each container's children top to bottom, a row's left
/// to right (FocusFinder over `ViewGroup.addFocusables`). So it runs on
/// from an embedded entry's last field into the next entry and then the
/// form's next field, from a table row into the next row, and from one
/// inline entry into the next (the RecyclerView lays the next one out to
/// find it). From the last field it goes round to the first
/// (`getNextFocusable`). Each field shows and takes typing as its layout
/// has it (`ZinEntryContext`, `ZinEmbeddedView.entriesEditable`).
@MainActor
enum ZinFocusOrder {

    /// A text field in the order, where it is drawn.
    struct Stop {
        let field: AMSTextField
        /// The Form row holding it. A table on its own screen is in a plain
        /// scroll view, which finds the field itself.
        let row: ZinFocusRow
        /// The inline entry it is part of, a row a RecyclerView lays out
        /// only while it shows; nil anywhere else, where every field is laid
        /// out.
        let entry: AMSTemplate?
    }

    /// The field after `field`, or nil past the last or for a field that
    /// isn't in the order.
    static func next(after field: AMSField, in order: [AMSTextField]) -> AMSTextField? {
        guard let index = order.firstIndex(where: { $0 === field }), index + 1 < order.count else { return nil }
        return order[index + 1]
    }

    /// Where Next lands from `field`: FocusFinder's `getNextFocusable` —
    /// the stop after it, and past the last, or from one no longer in the
    /// order, the window's first input, the forward search running round.
    /// In the inline editor that is the first entry the RecyclerView has
    /// laid out (`laidOut`), the rows above it having no views to search.
    /// Nil with fewer than two: there is nowhere else to go.
    static func nextStop(from field: AMSTextField, in stops: [Stop], laidOut: (AMSTemplate) -> Bool) -> Stop? {
        guard stops.count >= 2 else { return nil }
        if let index = stops.firstIndex(where: { $0.field === field }), index + 1 < stops.count {
            return stops[index + 1]
        }
        return stops.first { $0.entry.map(laidOut) ?? true } ?? stops[0]
    }

    /// A form card's screen: its fields, embedded entries and table rows
    /// included.
    static func form(_ card: AMSFormCard) -> [AMSTextField] {
        formStops(card).map(\.field)
    }

    static func formStops(_ card: AMSFormCard) -> [Stop] {
        var order: [Stop] = []
        collect(card, context: .form, entriesReadOnly: false, row: nil, entry: nil, into: &order)
        return order
    }

    /// A list card's own screen: the inline editor's entries, or a table's
    /// rows, with the message's editability (ListCardTableFragment.kt:32).
    /// A card of rows has nothing to type in.
    static func listCardScreen(_ card: AMSListCard) -> [AMSTextField] {
        listCardScreenStops(card).map(\.field)
    }

    static func listCardScreenStops(_ card: AMSListCard) -> [Stop] {
        var order: [Stop] = []
        if card.displayAsTable && ZinSettings.listsAsConcertina {
            concertina(card, embedded: false, editable: card.rootTemp?.messageEditable ?? true, row: nil, entry: nil,
                       into: &order)
        } else if card.displayAsTable {
            table(card, editable: card.rootTemp?.messageEditable ?? true, row: nil, entry: nil, into: &order)
        } else if card.allowEdit, card.isHydrated {
            for entry in card.templates {
                guard let root = entry.rootCard() as? AMSFormCard else { continue }
                collect(root, context: .inlineListCard, entriesReadOnly: false, row: nil, entry: entry, into: &order)
            }
        }
        return order
    }

    /// One form card laid out in `context`, inside entries that take no
    /// edits when `entriesReadOnly` (`listEntriesReadOnly`).
    static func fields(of card: AMSFormCard, context: ZinEntryContext, entriesReadOnly: Bool = false) -> [AMSTextField] {
        var order: [Stop] = []
        collect(card, context: context, entriesReadOnly: entriesReadOnly, row: nil, entry: nil, into: &order)
        return order.map(\.field)
    }

    /// As `ZinFormCardView` lays the card out: the fields it shows, in
    /// order, each in its own row, or its horizontal set's, or — `row` —
    /// the one the whole card is drawn inside.
    private static func collect(_ card: AMSFormCard, context: ZinEntryContext, entriesReadOnly: Bool,
                                row: ZinFocusRow?, entry: AMSTemplate?, into order: inout [Stop]) {
        let groups = context.groupsFieldSets(true)
        let runs = groups ? card.fieldRuns() : card.fields.map { AMSFieldRun(fieldSet: nil, fields: [$0]) }
        for run in runs {
            let runRow = run.isHorizontal ? run.fields.first.map(ZinFocusRow.init) : nil
            for field in run.fields where context.isShown(field, groupsFieldSets: groups) {
                // `ZinFormCardView.containerEditable`.
                let container = (field.rootTemp?.messageEditable ?? true) && !entriesReadOnly
                add(field, container: container, entriesReadOnly: entriesReadOnly,
                    sharedRow: row ?? runRow, entry: entry, into: &order)
            }
        }
    }

    /// A text field that takes typing, or an embedded card's entries: an
    /// entry's fields each in a row of their own, a table's cells in the
    /// field's.
    private static func add(_ field: AMSField, container: Bool, entriesReadOnly: Bool,
                            sharedRow: ZinFocusRow?, entry: AMSTemplate?, into order: inout [Stop]) {
        let row = sharedRow ?? ZinFocusRow(field)
        if let text = field as? AMSTextField {
            if !text.isNonEditable && text.isEditable(in: text.rootTemp, container: container) {
                order.append(Stop(field: text, row: row, entry: entry))
            }
        } else if let embedded = field as? AMSEmbeddedListCardField, let card = embedded.listCard {
            let editable = ZinEmbeddedView.entriesEditable(messageEditable: embedded.rootTemp?.messageEditable ?? true,
                                                           containerReadOnly: entriesReadOnly, allowEdit: card.allowEdit)
            if card.displayAsTable && ZinSettings.listsAsConcertina {
                concertina(card, embedded: true, editable: editable, row: sharedRow, entry: entry, into: &order)
            } else if card.displayAsTable {
                table(card, editable: editable, row: row, entry: entry, into: &order)
            } else {
                for child in card.templates {
                    childForm(child, editable: editable, row: sharedRow, entry: entry, into: &order)
                }
            }
        }
    }

    /// A table's rows, each cell by its own rule, every form card's fields
    /// (`ZinListCardTableRow`), taking the table's editability, all in the
    /// row the table is drawn in — none on a list card's own screen, whose
    /// scroll view finds each cell's field itself.
    private static func table(_ card: AMSListCard, editable: Bool, row: ZinFocusRow?, entry: AMSTemplate?,
                              into order: inout [Stop]) {
        for child in card.templates {
            for field in child.getAllFields() where field.ownVisibility() {
                add(field, container: editable, entriesReadOnly: !editable, sharedRow: row, entry: entry, into: &order)
            }
        }
    }

    /// A concertina's open sections, each its entry's child form. A closed
    /// section's fields have no views, so Next passes over them, as
    /// Android's focus search passes over a GONE body.
    private static func concertina(_ card: AMSListCard, embedded: Bool, editable: Bool, row: ZinFocusRow?,
                                   entry: AMSTemplate?, into order: inout [Stop]) {
        for child in card.templates where card.isConcertinaSectionOpen(child, embedded: embedded) {
            childForm(child, editable: editable, row: row, entry: entry, into: &order)
        }
    }

    /// An entry drawn as its child form (`ZinEntryChildForm`): each card
    /// showing by its rule, laid out as a form, a horizontal set's fields
    /// sharing a row — or all in the row the entry shares.
    private static func childForm(_ child: AMSTemplate, editable: Bool, row: ZinFocusRow?, entry: AMSTemplate?,
                                  into order: inout [Stop]) {
        for formCard in child.childFormCards
        where ZinSetUp.getVisibility(vConfig: formCard.visibilityConfig, temp: child) {
            collect(formCard, context: .form, entriesReadOnly: !editable, row: row, entry: entry, into: &order)
        }
    }
}

private struct ZinEntryContextKey: EnvironmentKey {
    static let defaultValue: ZinEntryContext = .form
}

/// Whether the list-card entries a view sits in take no edits, whatever the
/// message allows: an embedded card whose own allowEdit is off, or one
/// inside such an entry. Android hands each nested card the editability of
/// the one holding it (`listIsEditable = isEditable && lc.allowEdit()`,
/// AMSUIEmbeddedListCard.kt:33; AMSUI.kt:246-249). Only the inputs go
/// read-only; the entries themselves always show.
private struct ListEntriesReadOnlyKey: EnvironmentKey {
    static let defaultValue = false
}

/// The inline entry a row belongs to (`ZinInlineEntryView`), which is bound
/// as any of its rows comes into view.
private struct ZinEntryPresenceKey: EnvironmentKey {
    static let defaultValue: ZinEntryPresence? = nil
}

/// Whether a field shares its Form row with others: a horizontal field
/// set's, each a column of the row as a Flexbox child is on Android
/// (AMSUI.kt:113-121), an embedded card's entries in such a column
/// included. The row's width is then not the field's.
private struct FieldSharesRowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var zinEntryContext: ZinEntryContext {
        get { self[ZinEntryContextKey.self] }
        set { self[ZinEntryContextKey.self] = newValue }
    }
    var listEntriesReadOnly: Bool {
        get { self[ListEntriesReadOnlyKey.self] }
        set { self[ListEntriesReadOnlyKey.self] = newValue }
    }
    var zinEntryPresence: ZinEntryPresence? {
        get { self[ZinEntryPresenceKey.self] }
        set { self[ZinEntryPresenceKey.self] = newValue }
    }
    var fieldSharesRow: Bool {
        get { self[FieldSharesRowKey.self] }
        set { self[FieldSharesRowKey.self] = newValue }
    }
}

struct ZinFormCardView: View {

    let formCard: AMSFormCard
    /// Whether field sets shape the card, as a form's do. A list row's record
    /// lays every field out on its own and shows it by its own rule alone:
    /// Android builds it field by field, with no field sets
    /// (AMSUIListField.kt:78-88). An entry's layout decides for itself
    /// (`ZinEntryContext.groupsFieldSets`).
    var groupsFieldSets: Bool = true
    @Environment(\.zinEntryContext) private var context
    @Environment(\.listEntriesReadOnly) private var entriesReadOnly
    @State private var firstSepu = true

    var body: some View {

        //Form {

        if !groupsRuns {

            ForEach(formCard.fields) { field in
                fieldSection(field)
            }

        } else {
            
            // Runs of fields as Android's buildLayout groups them
            // (AMSUI.kt:96-167): a horizontal field set's fields share one
            // row; anything else is a field to a section, a vertical set's
            // stacked just as fields with no set are. The set's title is
            // never shown.
            ForEach(formCard.fieldRuns()) { run in

                if run.isHorizontal {

                    horizontalRun(run)

                } else {

                    ForEach(run.fields) { field in
                        fieldSection(field)
                    }

                }

            }

        }
            
            /*
            ForEach(formCard.commands) { cmd in
                if cmd.getVisibility() {
                    Section{
                        Button {
                            print("Button tapped!")
                        } label: {
                            HStack {
                                Spacer()
                                Text(cmd.label)
                                Spacer()
                            }
                        }
                    }
                }
            }*/
               
       // }
        //.scrollDismissesKeyboard(.immediately)

    }
    
    /// Field-set runs, or every field on its own.
    private var groupsRuns: Bool { context.groupsFieldSets(groupsFieldSets) }

    /// Whether the field shows here (`ZinEntryContext.isShown`).
    private func isShown(_ field: AMSField) -> Bool {
        context.isShown(field, groupsFieldSets: groupsRuns)
    }

    /// What the field's container lets it take: the message's editability,
    /// and inside a read-only embedded card none (`listEntriesReadOnly`).
    /// An entry inherits its message's.
    private func containerEditable(_ field: AMSField) -> Bool {
        (field.rootTemp?.messageEditable ?? true) && !entriesReadOnly
    }

    /// Read-only when the container isn't editable — a received or sent
    /// message, an embedded card that doesn't edit — unless the field's
    /// editableDataId says otherwise (AMSUI.kt:191-196). Only the input
    /// controls go read-only: a button still fires, display text keeps its
    /// links, and an embedded card's entries still show.
    private func isEditable(_ field: AMSField) -> Bool {
        field.isEditable(in: field.rootTemp, container: containerEditable(field))
    }

    @ViewBuilder
    private func fieldSection(_ field: AMSField) -> some View {

        if isShown(field) {

            if let embedded = field as? AMSEmbeddedListCardField, ZinEmbeddedView.drawsOwnRows(embedded) {

                // An embedded card that isn't a table is its entries' fields,
                // each laid out as this card's own are (AMSUIEmbeddedListCard
                // .kt:96-112): no section of its own around them, and no
                // header, disclosure or add. A concertina is rows of this
                // form too: its title, and each entry's header and fields.
                ZinEmbeddedView(embedField: embedded)

            } else {

                Section{

                    ZinFieldView(field: field,
                                 editable: isEditable(field),
                                 showsCharacterCount: context.showsCharacterCount,
                                 switchLabel: switchRowLabel(field))
                        .modifier(ZinEntryPart())
                        // For Next to scroll to (`ZinFocusRow`).
                        .id(ZinFocusRow(field))

                }
                header: {
                    // A switch's label sits on its row instead.
                    if !labelsBesideSwitch(field) {
                        label(for: field)
                    }
                }
                .listRowBackground(
                    getSecColor(field: field)
                )
                .listSectionSpacing(.custom(field is AMSSeparatorField ? getSepaSpace() : getFieldSpacing()))
                // Separators keep the stock insets — their rule spans the
                // container and they carry their own top/bottom padding.
                .listRowInsets(field is AMSSeparatorField ? nil : getRowInsets())

            }

        }

    }

    /// A horizontal field set's run: one row, its showing fields side by
    /// side in equal columns, each under its label — Android's FlexboxLayout
    /// ROW with no wrapping, whose views share the width (AMSUI.kt:113-121).
    /// The labels head their columns from the section header, where a lone
    /// field's label sits, so they look the same; the header and the row
    /// share their insets, so each lines up with its field. A set, or every
    /// field in it, hidden leaves no row.
    @ViewBuilder
    private func horizontalRun(_ run: AMSFieldRun) -> some View {

        let shown = run.fields.filter(isShown)

        if !shown.isEmpty {

            Section {

                HStack(alignment: .top, spacing: SystemEnums.UI.FieldSetColumnSpacing) {
                    ForEach(shown) { field in
                        ZinFieldView(field: field,
                                     editable: isEditable(field),
                                     showsCharacterCount: context.showsCharacterCount,
                                     switchLabel: switchRowLabel(field))
                            .modifier(RunFieldOutline(outlined: rowBackground(of: field) == .outline))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.fieldSharesRow, true)
                    }
                }
                // A Form row with more than one plain button fires all of
                // them on any tap in it. The fields share this row, so a
                // button field, a list's Clear or a phone field's dial button
                // each answer only in their own frame; buttons that set their
                // own style keep it.
                .buttonStyle(.borderless)
                .modifier(ZinEntryPart())
                .id(run.fields.first.map(ZinFocusRow.init))

            }
            header: {
                if shown.contains(where: { hasLabel($0) && !labelsBesideSwitch($0) }) {
                    HStack(alignment: .bottom, spacing: SystemEnums.UI.FieldSetColumnSpacing) {
                        ForEach(shown) { field in
                            // An unlabelled field still keeps its column, and
                            // so does a switch labelled on its own row.
                            ZStack(alignment: .leading) {
                                Color.clear.frame(height: 0)
                                if !labelsBesideSwitch(field) {
                                    label(for: field)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .listRowBackground(shown.allSatisfy { rowBackground(of: $0) == .clear } ? Color.clear : ZinColors.formRow)
            .listSectionSpacing(.custom(getFieldSpacing()))
            .listRowInsets(getRowInsets())

        }

    }

    /// A field's label with its required marker, or nothing. A blank label
    /// with required set would render the marker on its own with nothing to
    /// attach to, so there is no label at all. Concatenated Text rather than
    /// an HStack keeps the marker flowing after the label instead of being
    /// stacked below it when width is tight. A separator draws its own.
    @ViewBuilder
    private func label(for field: AMSField) -> some View {
        if hasLabel(field) {
            labelText(for: field)
        }
    }

    private func labelText(for field: AMSField) -> Text {
        Text(field.displayLabel(in: field.rootTemp))
            + Text(field.isRequired(in: field.rootTemp) ? " \(SystemEnums.DefaultStrings.RequiredString)" : "")
                .foregroundColor(.red)
    }

    /// `ZinEntryContext.showsLabel`, with the field's editability here.
    private func hasLabel(_ field: AMSField) -> Bool {
        context.showsLabel(field, editable: isEditable(field))
    }

    /// `ZinEntryContext.labelsBesideSwitch`, with the field's editability
    /// and its container's here.
    private func labelsBesideSwitch(_ field: AMSField) -> Bool {
        guard let group = field as? AMSChoiceGroupField else { return false }
        return context.labelsBesideSwitch(group, editable: isEditable(field), containerEditable: containerEditable(field))
    }

    /// The label a switch draws beside it on its row, or nil: none to show
    /// leaves the switch alone at the row's end, as Android's does.
    private func switchRowLabel(_ field: AMSField) -> Text? {
        labelsBesideSwitch(field) && hasLabel(field) ? labelText(for: field) : nil
    }

    /// Padding inside each field row. Only the vertical is trimmed — the stock
    /// horizontal inset is kept so content, and the row backgrounds drawn by
    /// getSecColor, stay aligned with the rest of the form.
    ///
    /// Don't take the vertical much below this: the row is the tap target for
    /// text fields and pickers, and it shrinks with the padding.
    private func getRowInsets() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20)
        } else {
            return EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20)
        }
    }

    /// Spacing between one field and the next. Every field is its own Section,
    /// so the stock `.default` gap applied between all of them is what made the
    /// form feel so airy — this is the single biggest knob on overall density.
    private func getFieldSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }

    /// Spacing between a separator's section and whatever follows it. Still
    /// negative — the default Form gap after a separator is far too large — but
    /// relaxed so the separator has some breathing room beneath it.
    private func getSepaSpace() -> CGFloat {
        if #available(iOS 26.0, *) {
            return -20
        } else {
            return -10
        }
    }
    
    private func getSecColor(field: AMSField) -> AnyView{

        switch rowBackground(of: field) {
        case .clear:
            return AnyView(Color.clear)
        case .outline:
            return AnyView(RoundedRectangle(cornerRadius: 30).fill(ZinColors.formRow).strokeBorder(ZinColors.blue, lineWidth: 1))
        case .plain:
            return AnyView(ZinColors.formRow)
        }

    }

    /// What sits behind a field's row: nothing for text shown as text and a
    /// separator, an outline for an outlined input, the row colour otherwise
    /// (`ZinColors.formRow`, white in light mode).
    enum RowBackground { case clear, outline, plain }

    private func rowBackground(of field: AMSField) -> RowBackground {
        Self.rowBackground(of: field, editable: isEditable(field))
    }

    /// `editable` is whether the field takes input here. A text field that
    /// doesn't — non-editable, or an input on a message or in entries that
    /// take no edits — is Android's plain TextView (AMSUITextField.kt:
    /// 110-171), with no box or outline behind it; only an input is a
    /// TextInputLayout (:172-184).
    static func rowBackground(of field: AMSField, editable: Bool) -> RowBackground {
        if let tField = field as? AMSTextField {
            if tField.isNonEditable || !editable {
                return .clear
            } else if tField.outlineMode {
                return .outline
            }
        }
        if field is AMSSeparatorField {
            return .clear
        }
        return .plain
    }

}

/// What a scan puts in a field: the code's raw value, as ML Kit's
/// `rawValue` is on Android (BarcodeScanActivity.kt:83).
enum ZinBarcode {

    /// AVFoundation reads a UPC-A as the EAN-13 it is a subset of, with a
    /// leading 0; ML Kit reads it as FORMAT_UPC_A, its 12 digits
    /// (FORMAT_ALL_FORMATS includes UPC-A, BarcodeScanActivity.kt:46-47).
    /// An EAN-13 starting with 0 is by definition a UPC-A, so it goes in
    /// without the 0, as Android sends it.
    static func value(_ string: String, type: AVMetadataObject.ObjectType) -> String {
        guard type == .ean13, string.count == 13, string.hasPrefix("0"),
              string.allSatisfy({ $0.isASCII && $0.isNumber }) else { return string }
        return String(string.dropFirst())
    }
}

/// A separator's rule across its container, or across its cell only.
private struct SeparatorWidth: ViewModifier {
    let spansContainer: Bool

    func body(content: Content) -> some View {
        if spansContainer {
            content.containerRelativeFrame(.horizontal)
        } else {
            content.frame(maxWidth: .infinity)
        }
    }
}

/// An outlined input in a horizontal field set, which can't outline the row
/// it shares: the outline goes round the field itself.
private struct RunFieldOutline: ViewModifier {
    let outlined: Bool

    func body(content: Content) -> some View {
        if outlined {
            content
                .padding(SystemEnums.UI.FieldSetOutlinePadding)
                .background(RoundedRectangle(cornerRadius: 30).fill(ZinColors.formRow).strokeBorder(ZinColors.blue, lineWidth: 1))
        } else {
            content
        }
    }
}

/// How much of an inline list-card entry is on screen, so it is bound as a
/// RecyclerView row is: once as any of it comes into view, and not again
/// until all of it has gone (ListCardRecyclerFragment.kt:241-258). Its
/// fields are rows of their own here, each reporting as it shows or goes
/// (`ZinEntryPart`).
///
/// A RecyclerView binds a row again only for a pick in that entry ("selected
/// list item", :189-195) or for an add from the list, whose "List Card
/// Change" binds every row (:196-199): the rows under a screen pushed on top
/// keep their views, so coming back binds nothing else. A row that isn't
/// back in view once that screen has gone is laid out afresh when it next
/// scrolls in, and bound then.
@MainActor
final class ZinEntryPresence {
    /// The entry, and what binds it: set by its view each time it is drawn.
    weak var entry: AMSTemplate?
    var bind: (() -> Void)?
    private(set) var shownParts = 0
    /// How deep the navigation stack is with the entry's screen on top —
    /// the screen's own depth (`formScreenDepth`), else how deep it was
    /// when the entry first showed — and its list selections and its
    /// card's rebinds when a screen pushed over it hid it.
    private var screenDepth: Int?
    private var selectionsWhenCovered: [AMSListField.ValueToken]?
    private var rebindsWhenCovered: Int?
    private var lastRebinds: Int?

    var isShown: Bool { shownParts > 0 }

    /// Whether the entry holds what it held as a screen covered it.
    var isHeldCovered: Bool { selectionsWhenCovered != nil }

    /// Every row of the entry's card bound again (`AMSListCard.rowRebinds`).
    var rowRebinds: Int {
        entry?.parentListCard?.rowRebinds ?? 0
    }

    /// What a list pick in the entry changes.
    private var listSelections: [AMSListField.ValueToken] {
        entry?.getAllFields().compactMap { $0 as? AMSListField }.map(\.valueToken) ?? []
    }

    /// A row of the entry came into view; the first binds the entry, unless
    /// it is back from under a screen that changed nothing in it — as the
    /// screen goes, or as a swipe back begins to show it.
    func partAppeared(depth: Int, screenDepth: Int? = nil) {
        if let screenDepth { self.screenDepth = screenDepth } else if self.screenDepth == nil { self.screenDepth = depth }
        shownParts += 1
        guard shownParts == 1 else { return }
        let covered = selectionsWhenCovered
        let coveredRebinds = rebindsWhenCovered
        selectionsWhenCovered = nil
        rebindsWhenCovered = nil
        lastRebinds = rowRebinds
        if let covered, covered == listSelections, coveredRebinds == rowRebinds { return }
        bind?()
    }

    /// A row of the entry went; the last one going under a pushed screen
    /// notes what the entry held, until that screen has gone.
    func partDisappeared(depth: Int, zinData: ZinData? = nil) {
        guard shownParts > 0 else { return }
        shownParts -= 1
        guard shownParts == 0 else { return }
        if depth > (screenDepth ?? depth) {
            selectionsWhenCovered = listSelections
            rebindsWhenCovered = rowRebinds
            if let zinData { watchForReturn(zinData) }
        }
    }

    /// Wait for the screen over the entry to go. The rows that come back
    /// into view report as it goes, so once its transition is over an entry
    /// that hasn't come back forgets what it held, and is bound when it
    /// next scrolls in, as a RecyclerView binds a row it lays out afresh.
    private func watchForReturn(_ zinData: ZinData) {
        withObservationTracking {
            _ = zinData.path.count
        } onChange: { [weak self, weak zinData] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let zinData else { return }
                    self.pathChanged(zinData)
                }
            }
        }
    }

    private func pathChanged(_ zinData: ZinData) {
        guard isHeldCovered else { return }
        guard zinData.path.count <= (screenDepth ?? 0) else {
            // Still covered: a screen over the one over it came or went.
            watchForReturn(zinData)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + SystemEnums.UI.CoveredEntryReturnSettle) { [weak self, weak zinData] in
            MainActor.assumeIsolated {
                guard let self, let zinData, self.isHeldCovered, !self.isShown else { return }
                // Covered again before it settled: the row still has its
                // view under that screen too, and is held until it goes.
                guard zinData.path.count <= (self.screenDepth ?? 0) else {
                    self.watchForReturn(zinData)
                    return
                }
                self.selectionsWhenCovered = nil
                self.rebindsWhenCovered = nil
            }
        }
    }

    /// Every row of the card bound again, while this entry is showing — an
    /// add from the list landing with it already back on screen, as an
    /// interactive swipe back shows it first. Each showing row reports the
    /// change; the entry is bound once.
    func rebindsChanged(to rebinds: Int) {
        guard rebinds != lastRebinds else { return }
        lastRebinds = rebinds
        if isShown { bind?() }
    }
}

/// A row of an inline list-card entry, reporting to the entry's presence as
/// it shows and goes. Nothing outside such an entry.
struct ZinEntryPart: ViewModifier {
    @Environment(\.zinEntryPresence) private var presence
    @Environment(\.formScreenDepth) private var screenDepth
    @Environment(\.screenFocus) private var screenFocus
    @Environment(ZinData.self) private var zinData

    func body(content: Content) -> some View {
        if let presence {
            content
                .onAppear {
                    presence.partAppeared(depth: zinData.path.count, screenDepth: screenDepth)
                    noteShown(presence)
                }
                .onDisappear {
                    presence.partDisappeared(depth: zinData.path.count, zinData: zinData)
                    noteShown(presence)
                }
                .onChange(of: presence.rowRebinds) { _, rebinds in
                    presence.rebindsChanged(to: rebinds)
                }
        } else {
            content
        }
    }

    /// Whether the entry is laid out, for Next's way round (`ZinFocusScroll`).
    private func noteShown(_ presence: ZinEntryPresence) {
        guard let entry = presence.entry else { return }
        screenFocus?.scroll?.entry(entry, isShown: presence.isShown)
    }
}

struct ZinFieldView: View {

    let field: AMSField
    /// Whether the field takes input here. Android hands it to every field
    /// view but a button, which always fires, and an embedded card, which
    /// takes the message's own (AMSUI.kt:239-251), so a button stays live on
    /// a received or sent message; its JS writes go nowhere, since such a
    /// message is never saved.
    var editable: Bool = true
    var showsCharacterCount: Bool = false
    /// A switch group's label, on the switch's own row, where the caller
    /// draws none over the field (`ZinEntryContext.labelsBesideSwitch`).
    var switchLabel: Text? = nil

    @Environment(ZinData.self) private var zinData
    /// The form this field's screen shows, which an entry's field raises its
    /// changes up to and no further (`AMSTemplate.jsEventHandler`).
    @Environment(\.displayedForm) private var displayedForm
    /// Where the field is drawn, which decides its accessories.
    @Environment(\.zinEntryContext) private var context
    /// A column of a horizontal field set's row.
    @Environment(\.fieldSharesRow) private var sharesRow
    @State private var isShowingScanner = false
    @State private var scanError: String?
    /// Resolved against the body text style, so the icon keeps its proportion
    /// to the field text at every Dynamic Type setting instead of sitting at a
    /// fixed point size.
    @ScaledMetric(relativeTo: .body) private var leadingIconSize = ZinMetrics.leadingIconBase

    var body: some View {
        if let txtField = field as? AMSTextField{
                        
            HStack(spacing: ZinMetrics.leadingIconGap) {

                if context.showsTextAccessories, let ligature = txtField.leadingIconLigature {
                    // Drawn from the variable font rather than the asset
                    // catalogue, so weight/fill are axes that can be moved at
                    // runtime instead of being baked into an export. Only an
                    // alias Android knows has one, drawn as the glyph Android
                    // draws for it; any other name leaves no room for an icon.
                    // The square frame keeps fields aligned whatever the glyph's
                    // natural width.
                    Text(ligature)
                        .font(ZinSymbols.font(size: leadingIconSize))
                        .foregroundStyle(ZinColors.leadingIcon)
                        .frame(width: leadingIconSize, height: leadingIconSize)
                }

                ZinTextFieldView(textField: txtField, editable: editable,
                                 showsCharacterCount: showsCharacterCount)
                // Every edit or scan, as Android raises one per text change,
                // and every code write, which its programmatic mark answers.
                // Raised on the field's own dataId even when its value lives
                // at valueDataId (AMSUITextField.kt:408-409, 471-473). Every
                // field's change below is raised on its own template, an
                // entry's included, and run by the entry rule.
                // A write to another field sharing its slot, copied here, is
                // that field's change, not this one's (`mirroredReport`).
                .onChange(of: txtField.valueChange) { old, new in
                    if new.edits != old.edits {
                        field.mirroredReport = nil
                        field.rootTemp?.onJSuserEdit(dataId: field.valueChangeDataId, zinData: zinData, displayed: displayedForm)
                    } else if !field.consumeMirroredReport() {
                        field.rootTemp?.onJSvalue(dataId: field.valueChangeDataId, zinData: zinData, displayed: displayedForm)
                    }
                }
                .safeAreaInset(edge: .trailing) {
                    
                    // Android adds the scan icon only to an input
                    // (AMSUITextField.kt:256-262), and never in a list
                    // card's inline editor.
                    if context.showsTextAccessories && txtField.isScannable && !txtField.isNonEditable && editable {
                        Button(action: {
                            // BarcodeScanActivity, over which EditMessage
                            // saves the message (EditMessage.java:471-476).
                            zinData.persistOpenMessage()
                            isShowingScanner = true
                        }) {
                            Image(systemName: "barcode")
                        }.buttonStyle(.plain)
                            .sheet(isPresented: $isShowingScanner) {
                                        // Every format ML Kit's FORMAT_ALL_FORMATS reads
                                        // (BarcodeScanActivity.kt:46-49).
                                        CodeScannerView(codeTypes: [.qr, .code128, .code39, .code39Mod43, .code93, .codabar, .ean8, .ean13, .upce, .pdf417, .aztec, .dataMatrix, .interleaved2of5, .itf14]) { result in
                                            switch result {
                                            case .success(let result):
                                                // Trimmed, a blank read ignored, then
                                                // overwritten or appended; its value
                                                // change runs JS like an edit.
                                                txtField.applyScan(ZinBarcode.value(result.string, type: result.type))
                                                isShowingScanner = false
                                            case .failure(let error):
                                                isShowingScanner = false
                                                scanError = error.localizedDescription
                                            }
                                        }
                                    }
                    }
                     
                }
                // A phone-constrained field gets a dial button the same way a
                // scannable one gets the barcode button. ZinCallButton draws
                // nothing until the value is actually dialable, so a blank or
                // half-typed number shows no accessory.
                .safeAreaInset(edge: .trailing) {
                    if context.showsTextAccessories && txtField.constraint == .phone {
                        ZinCallButton(number: txtField.stringValue) {
                            Image(systemName: "phone.fill")
                        }
                    }
                }
                .alert("Scan failed", isPresented: Binding(get: { scanError != nil }, set: { if !$0 { scanError = nil } })) {
                    Button("OK", role: .cancel) { scanError = nil }
                } message: {
                    Text(scanError ?? "")
                }
            }

        }else if let dateField = field as? AMSDateField{
            
            ZinDateFieldView(dateField: dateField)
                .disabled(!editable)
                .onChange(of: dateField.value) { _, newValue in
                    guard !field.consumeMirroredReport() else { return }
                    field.rootTemp?.onJSvalue(dataId: field.dataId, zinData: zinData, displayed: displayedForm)
                }
            
        }else if field is AMSSeparatorField{
            
            VStack{
                if field.showLabel && context.labelsSeparator {
                    Text(field.label).foregroundStyle(Color.primary).padding(.bottom, -3)
                }
                // In a horizontal field set its column is its container, as
                // a Flexbox child's share of the row is on Android: the
                // Form, which containerRelativeFrame measures, is the row's.
                Rectangle()
                           .fill(Color.gray)
                           .frame(height: 1)
                           .modifier(SeparatorWidth(spansContainer: context.separatorSpansContainer && !sharesRow))
            
            }
            .padding(.top, getTopPad())
            .padding(.bottom, getBottomPad())
                                     
        }else if let rangeField = field as? AMSRangeField{
            
            ZinRangeFieldView(rangeField: rangeField, editable: editable)
                .onChange(of: rangeField.setValue) { _, newValue in
                    guard !field.consumeMirroredReport() else { return }
                    field.rootTemp?.onJSvalue(dataId: field.dataId, zinData: zinData, displayed: displayedForm)
                }
            
        }else if let choiceField = field as? AMSChoiceGroupField{
            
            // Raised where the value lives: a dynamic group's valueDataId
            // (AMSUIChoiceGroup.kt:284-347). Read-only is the view's to lay
            // out — the selection as text — so no `.disabled`.
            if choiceField.type == .multiple{
                ZinChoiceGroupFieldView(choiceGroup: choiceField, editable: editable, switchLabel: switchLabel)
                    .onChange(of: choiceField.boolArrayVal) { _, newValue in
                        guard !field.consumeMirroredReport() else { return }
                        field.rootTemp?.onJSvalue(dataId: field.valueChangeDataId, zinData: zinData, displayed: displayedForm)
                    }
            }else{
                ZinChoiceGroupFieldView(choiceGroup: choiceField, editable: editable, switchLabel: switchLabel)
                    .onChange(of: choiceField.singleValue) { _, newValue in
                        guard !field.consumeMirroredReport() else { return }
                        field.rootTemp?.onJSvalue(dataId: field.valueChangeDataId, zinData: zinData, displayed: displayedForm)
                    }
            }
            
        }else if let listField = field as? AMSListField{
            
            // On the value, not just the row: an id with no row changes it
            // too, and so does clearing one (AMSUIListField.kt:106-109).
            ZinListFieldView(listField: listField)
                .disabled(!editable)
                // The chooser is pushed from this screen; a pick there
                // raises its change for this form.
                .onAppear { listField.chooserForm = displayedForm }
                .onChange(of: listField.valueToken) { _, newValue in
                    guard !field.consumeMirroredReport() else { return }
                    field.rootTemp?.onJSvalue(dataId: field.dataId, zinData: zinData, displayed: displayedForm)
                }
            
        }else if let mediaField = field as? AMSMediaField{
            
            // Read-only is the view's to lay out — only the value, and a
            // photo still opens full screen — so no `.disabled`. Any change
            // of value raises one, a Clear's included (AMSUIMediaField.kt:
            // 100-103; EditMessage.java:636, 650, 670).
            ZinMediaFieldView(mediaField: mediaField, editable: editable)
                .onChange(of: mediaField.valueToken) { _, newValue in
                    guard !field.consumeMirroredReport() else { return }
                    field.rootTemp?.onJSvalue(dataId: field.dataId, zinData: zinData, displayed: displayedForm)
                }
                
        }else if let buttField = field as? AMSButtonField{
            
            ZinButtonFieldView(buttField: buttField)
                                        
        }else if let emBedField = field as? AMSEmbeddedListCardField{

            // Never disabled: Android gives the card its container's
            // editability, not the field's (AMSUI.kt:245-249), and its
            // entries stay readable on a received message or inside a card
            // that doesn't edit. The card makes only its entries' inputs
            // read-only (`listEntriesReadOnly`); a disabled card would stop
            // them being opened.
            if !ZinEmbeddedView.drawsOwnRows(emBedField) {
                ZinEmbeddedView(embedField: emBedField)
            } else {
                // Here the card shares a row — a horizontal field set's, a
                // table's cell, a list record's — so its entries' fields,
                // or its concertina's sections, stack in one column, as
                // Android's sit in the field's own vertical container
                // (AMSUI.kt:186-207, 246-259), rather than each taking a
                // column of the row.
                VStack(alignment: .leading, spacing: getEmbeddedFieldGap()) {
                    ZinEmbeddedView(embedField: emBedField)
                }
            }

        }else{

            Text("UNKNOWN FIELD!!").foregroundStyle(.red)
            
        }
    }
    
    private func getTopPad() -> CGFloat{
        if #available(iOS 26.0, *) {
            return 0
        } else {
            return 10
        }
    }
    
    /// Gap between the fields of an embedded card that shares a row.
    private func getEmbeddedFieldGap() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }

    /// Padding under the separator's rule, before the next field.
    private func getBottomPad() -> CGFloat{
        if #available(iOS 26.0, *) {
            return 6
        } else {
            return 2
        }
    }
}
