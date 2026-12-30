//
//  ZinChoiceGroupFieldView.swift
//  Transsend iOS
//
//  Created on 1/07/24.
//

import SwiftUI

/// A choice group, as Android's `choiceGroupFieldView` draws it
/// (AMSUIChoiceGroup.kt:159-204): read-only, the selection as text; else a
/// popup, checkboxes for a multiple group, a switch for an exclusive group
/// shown as one, and radio buttons for any other exclusive group. A
/// horizontal group's radio buttons and checkboxes run in a wrapping row.
struct ZinChoiceGroupFieldView: View {

    @Bindable var choiceGroup: AMSChoiceGroupField
    /// Whether it takes input here (`_isEditable`, AMSUI.kt:191-196).
    var editable: Bool = true
    /// The label on the switch's own row, beside it — in the inline editor
    /// before whatever the group draws — where the caller puts it there
    /// rather than over the field (`ZinEntryContext.labelsBesideSwitch`);
    /// nil draws the group alone.
    var switchLabel: Text? = nil
    /// Where the group is drawn: a table cell centres it, with no label.
    @Environment(\.zinEntryContext) private var context

    var body: some View {

        // Android `getChoices(data)`: a dynamic group's come from the value
        // at its choicesDataId, so they're read on every render.
        let choices = choiceGroup.currentChoices(in: choiceGroup.rootTemp)

        Group {
            if context.switchFollowsLabel, let switchLabel {

                // The inline editor's row for a group shown as a switch: its
                // label, then whatever the group draws, each only as wide as
                // it needs (ListCardRecyclerFragment.kt:417-444, 1550-1566).
                // A switch is centred on the label; anything else lines up
                // with the label's text.
                HStack(alignment: editable && choiceGroup.drawsSwitch(choiceCount: choices.count)
                                      ? .center : .firstTextBaseline,
                       spacing: getSwitchLabelSpacing()) {
                    switchLabel
                    control(choices)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

            } else {

                control(choices)

            }
        }
        // A table cell centres the group (AMSUIChoiceGroup.kt:165-167); its
        // column's heading is the only label.
        .modifier(TableCellChoice(active: context.centresValue))
        .onAppear { fitSelections(to: choices.count) }
        // A dynamic group's choices change with the value they come from.
        .onChange(of: choices.count) { _, count in fitSelections(to: count) }

    }

    /// What the group draws for `choices`.
    @ViewBuilder
    private func control(_ choices: [String]) -> some View {
        if choices.isEmpty {

            // Android shows this in place of the control, editable or
            // not (AMSUIChoiceGroup.kt:169-201).
            Text(SystemEnums.DefaultStrings.NoChoicesAvailable)

        } else if !editable {

            // The selection as text, not a disabled control
            // (AMSUIChoiceGroup.kt:192-196).
            Text(choiceGroup.selectionText(in: choiceGroup.rootTemp))
                .frame(maxWidth: .infinity, alignment: context.centresValue ? .center : .leading)

        } else if choiceGroup.type == ChoiceGroupType.popup {

            ZinPopupChoices(choices: choices, selection: $choiceGroup.singleValue,
                            label: choiceGroup.displayLabel(in: choiceGroup.rootTemp),
                            horizontal: choiceGroup.isHorizontal, centred: context.centresValue)

        } else if choiceGroup.type == ChoiceGroupType.multiple {

            // Driven by the choices, not by boolArrayVal: the two can
            // differ in length, and indexing one with the other's indices
            // traps (Android iterates the choices, AMSUIChoiceGroup.kt:80-89).
            ZinCheckboxChoices(choices: choices, horizontal: choiceGroup.displayHorizontal,
                               isSelected: { isSelected($0, of: choices.count) })

        } else if choiceGroup.drawsSwitch(choiceCount: choices.count) {

            switchView

        } else {

            ZinRadioChoices(choices: choices, selection: $choiceGroup.singleValue,
                            horizontal: choiceGroup.isHorizontal)

        }
    }

    /// Android's Switch (AMSUIChoiceGroup.kt:96-118): with its label on its
    /// row where the caller put it there, the label taking the room and the
    /// switch at the row's end (AMSUI.kt:197-229); alone at the end
    /// otherwise, under a label drawn over it if there is one. A table cell
    /// doesn't centre it: the Switch is MATCH_PARENT and returned outside the
    /// centring row (AMSUIChoiceGroup.kt:99-102, 187-188). The inline editor's
    /// row only wraps its content, so there the switch follows its label,
    /// which `body` draws (`ZinEntryContext.switchFollowsLabel`).
    @ViewBuilder
    private var switchView: some View {
        let isOn = Self.switchBinding($choiceGroup.singleValue)
        let bare = Toggle(choiceGroup.displayLabel(in: choiceGroup.rootTemp), isOn: isOn).labelsHidden()
        if context.switchFollowsLabel {
            bare.frame(maxWidth: .infinity, alignment: .leading)
        } else if let switchLabel {
            Toggle(isOn: isOn) { switchLabel }
        } else {
            bare.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// Gap between the inline editor's label on a switch-flagged group's row
    /// and what the group draws after it.
    private func getSwitchLabelSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }

    /// Android's Switch: on is the first choice, off the second
    /// (AMSUIChoiceGroup.kt:103-105). Unlike Android, whose switch starts
    /// off whatever is stored, it shows the stored choice.
    static func switchBinding(_ selection: Binding<Int>) -> Binding<Bool> {
        Binding(get: { selection.wrappedValue == 0 },
                set: { on in
                    let index = on ? 0 : 1
                    if selection.wrappedValue != index { selection.wrappedValue = index }
                })
    }

    /// The row a popup shows: the choice it holds, or the blank row (-1)
    /// while that is no choice — nothing yet, cleared, or past the end of
    /// dynamic choices that shrank.
    static func popupRow(for selection: Int, choiceCount: Int) -> Int {
        (0..<choiceCount).contains(selection) ? selection : -1
    }

    /// What picking `row` writes: a choice other than the one held, never
    /// the blank row, which Android's spinner doesn't have
    /// (AMSUIChoiceGroup.kt:56-58).
    static func popupWrite(row: Int, over selection: Int) -> Int? {
        row >= 0 && row != selection ? row : nil
    }

    /// Whether a popup spans its row: with Full-width Popups on, where
    /// Android's spinner is MATCH_PARENT — a group that isn't horizontal —
    /// and not in a table cell, which keeps its own layout
    /// (AMSUIChoiceGroup.kt:48-52, 165-167).
    static func spansRow(fullWidthPopups: Bool, horizontal: Bool, inTableCell: Bool) -> Bool {
        fullWidthPopups && !horizontal && !inTableCell
    }

    /// One slot per choice. Only the slot count changes, so it is marked as
    /// code's write: no value-change JS runs for it, as none does on Android,
    /// whose selections simply keep their indices.
    private func fitSelections(to count: Int) {
        guard choiceGroup.fitSelections(toChoiceCount: count), let temp = choiceGroup.rootTemp else { return }
        temp.willWriteProgrammatically(choiceGroup, newValue: ZinSetUp.stringValue(of: choiceGroup, temp: temp) ?? "")
    }

    /// One choice's selection. Reads past the end of boolArrayVal as "not
    /// selected"; a write first sizes it to the choices, in a single
    /// assignment so the field's onChange sees one change, not two.
    private func isSelected(_ index: Int, of count: Int) -> Binding<Bool> {
        Binding(
            get: { index < choiceGroup.boolArrayVal.count && choiceGroup.boolArrayVal[index] },
            set: { isOn in
                var values = choiceGroup.boolArrayVal
                if values.count != count {
                    values = Array(values.prefix(count)) + Array(repeating: false, count: max(0, count - values.count))
                }
                guard index < values.count else { return }
                values[index] = isOn
                choiceGroup.boolArrayVal = values
            }
        )
    }

}

/// A choice group in a table cell: centred, and a picker without its label.
private struct TableCellChoice: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            content
        }
    }
}

/// Android's spinner (AMSUIChoiceGroup.kt:45-66): only the choices, so once
/// one is chosen nothing can be; the blank row is there only while nothing
/// is (a popup not yet shown, or cleared), so the picker has a row for what
/// it holds. A dynamic group whose choices shrank below what it holds shows
/// that blank too. Unlabelled: the label over the field is its only one.
/// Full width, or only as wide as it needs in a horizontal group; centred in
/// a table cell.
///
/// Drawn two ways, chosen in Settings (Full-width Popups): the compact iOS
/// menu, or across its row as Android's MATCH_PARENT spinner is — the
/// choice at the start, the popup's mark at the end (AMSUIChoiceGroup.kt:
/// 48-52). Only a group that isn't horizontal spans its row there, and a
/// table cell keeps the cell's own layout, so both stay compact. The same
/// rows and the same write either way.
private struct ZinPopupChoices: View {
    let choices: [String]
    @Binding var selection: Int
    let label: String
    let horizontal: Bool
    let centred: Bool

    var body: some View {
        let shown = Binding<Int>(
            get: { ZinChoiceGroupFieldView.popupRow(for: selection, choiceCount: choices.count) },
            set: { row in
                if let index = ZinChoiceGroupFieldView.popupWrite(row: row, over: selection) { selection = index }
            }
        )
        if ZinChoiceGroupFieldView.spansRow(fullWidthPopups: ZinSettings.fullWidthPopups,
                                            horizontal: horizontal, inTableCell: centred) {
            Menu {
                picker(shown)
                    .pickerStyle(.inline)
            } label: {
                // In the menu's tint, as the compact one draws its choice,
                // and the compact one's mark at its size.
                HStack(spacing: getMarkSpacing()) {
                    Text(shown.wrappedValue >= 0 ? choices[shown.wrappedValue] : "")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                }
                .contentShape(Rectangle())
            }
            // Named by the field's label with the choice as its value, as
            // the compact picker reads out; the label alone would hide
            // which choice is held.
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(shown.wrappedValue >= 0 ? choices[shown.wrappedValue] : ""))
            .frame(maxWidth: .infinity)
        } else {
            picker(shown)
                .pickerStyle(.menu)
                .fixedSize(horizontal: horizontal, vertical: false)
                .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
        }
    }

    /// The rows, whichever way the popup is drawn.
    private func picker(_ shown: Binding<Int>) -> some View {
        Picker(selection: shown) {
            if shown.wrappedValue < 0 {
                Text("").tag(-1)
            }
            ForEach(choices.indices, id: \.self) { index in
                Text(choices[index]).tag(index)
            }
        } label: {
            Text(label)
        }
        .labelsHidden()
    }

    /// Least gap between the full-width popup's choice and its mark.
    private func getMarkSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 8
        }
    }
}

/// Radio buttons, one per choice (FlexboxRadioGroup, AMSUIChoiceGroup.kt:
/// 120-157): each on its own full-width row, or in a row that wraps when the
/// group is horizontal. A tap selects its choice; tapping the one selected
/// changes nothing.
private struct ZinRadioChoices: View {
    let choices: [String]
    @Binding var selection: Int
    let horizontal: Bool

    var body: some View {
        ZinChoiceItems(horizontal: horizontal, count: choices.count) { index in
            ZinChoiceItem(label: choices[index],
                          symbol: selection == index ? "largecircle.fill.circle" : "circle",
                          fillsRow: !horizontal) {
                if selection != index { selection = index }
            }
        }
    }
}

/// Checkboxes, one per choice (AMSUIChoiceGroup.kt:68-94): each on its own
/// full-width row, or in a row that wraps for `displayHorizontal`. A tap
/// ticks or unticks its choice.
private struct ZinCheckboxChoices: View {
    let choices: [String]
    let horizontal: Bool
    let isSelected: (Int) -> Binding<Bool>

    var body: some View {
        ZinChoiceItems(horizontal: horizontal, count: choices.count) { index in
            let selected = isSelected(index)
            ZinChoiceItem(label: choices[index],
                          symbol: selected.wrappedValue ? "checkmark.square.fill" : "square",
                          fillsRow: !horizontal) {
                selected.wrappedValue.toggle()
            }
        }
    }
}

/// A group's items stacked, or in a wrapping row (FlexboxLayout with
/// FlexWrap.WRAP).
private struct ZinChoiceItems<Item: View>: View {
    let horizontal: Bool
    let count: Int
    @ViewBuilder let item: (Int) -> Item

    var body: some View {
        let layout = horizontal
            ? AnyLayout(ZinFlowLayout(spacing: getItemSpacing(), lineSpacing: getChoiceSpacing()))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: getChoiceSpacing()))
        layout {
            ForEach(0..<count, id: \.self) { index in
                item(index)
            }
        }
    }

    /// Gap between one row of choices and the next.
    private func getChoiceSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 10
        } else {
            return 12
        }
    }

    /// Gap between choices side by side in a horizontal group.
    private func getItemSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 16
        } else {
            return 18
        }
    }
}

/// One radio button or checkbox: its mark, then its label. Plain, so each
/// in a Form row takes only its own taps.
private struct ZinChoiceItem: View {
    let label: String
    let symbol: String
    let fillsRow: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Not a Label: a List gives a Label's icon a column of its own,
            // and in a wrapping row drops its title.
            HStack(spacing: getMarkSpacing()) {
                Image(systemName: symbol)
                    .foregroundStyle(.tint)
                Text(label)
            }
            .frame(maxWidth: fillsRow ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Gap between the mark and its label.
    private func getMarkSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 8
        }
    }
}

/// Views laid out left to right, onto a new line when the next doesn't fit:
/// Android's FlexboxLayout in ROW with WRAP. With no width to fit (a table
/// cell's), one line.
private struct ZinFlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = itemSize(subviews[index], limit: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    /// Items onto lines, each line as full as the width allows; an item
    /// wider than the width goes on a line of its own.
    private func arrange(_ subviews: Subviews, width: CGFloat?) -> [Row] {
        let limit = width ?? .infinity
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = itemSize(subviews[index], limit: limit)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty && needed > limit {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }

    /// An item at its natural size, or wrapped to the width when it is
    /// wider than that.
    private func itemSize(_ subview: LayoutSubview, limit: CGFloat) -> CGSize {
        let natural = subview.sizeThatFits(.unspecified)
        guard natural.width > limit else { return natural }
        return subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
    }
}
