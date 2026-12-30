//
//  ZinListDetailView.swift
//  Transsend iOS
//
//  Created on 9/07/24.
//

import SwiftUI

struct ZinListDetailView: View {

    @Environment(ZinData.self) private var zinData
    /// The list's numeric id, never the ZinList: a list sync deletes every
    /// ZinList, and reading a deleted model traps. Looked up on each render
    /// in the renderer's copy (`ZinData.listFormat`), taken once per sync.
    let listId: Int64
    let listItem: ListItem
    let showDetail: Bool
    /// The selecting field's Display Template, when there is one. Browsing a
    /// list outside a field has no such template, so this stays nil.
    var displayItems: [AMSSummaryTemplateItem]? = nil
    /// A screen of its own, Android's ViewListItem, rather than the record
    /// under a list field's selection.
    var isScreen: Bool = false
    /// The status the record's status rules see: the message a list field
    /// is on, or SENT for a record browsed on its own (ViewListItem.java:79).
    var status: AMSTemplate.AndroidMessageStatus = .sent
    /// The row's record, and the row, list sync and status it was decoded
    /// for. Held here, since each field reaches its template through a weak
    /// reference.
    @State private var record: AMSTemplate?
    @State private var recordKey: RecordKey?

    var body: some View {

        // Read so a sync that replaces the lists re-renders this with the
        // new row, not the deleted one.
        let key = RecordKey(version: zinData.listsVersion, row: listItem.id, status: status)
        Group {
            if let list = zinData.listFormat(numericId: listId) {
                content(list: list, key: key)
            } else {
                // Android ViewListItemsActivity.java:155.
                Text(SystemEnums.DefaultStrings.ListNotFound).foregroundStyle(.red)
            }
        }
        // Decoded as the record first shows and again only for another row,
        // a list sync or another status — never while the body is built.
        .onChange(of: key, initial: true) { _, key in
            decodeRecord(for: key)
        }

    }

    private func decodeRecord(for key: RecordKey) {
        guard showDetail, key != recordKey else { return }
        recordKey = key
        // Its own instance, filled with the row: never the renderer's.
        record = zinData.listFormat(numericId: listId).flatMap {
            ZinListChooser.record(of: listItem, template: $0.templateData, status: status, zinData: zinData)
        }
    }

    @ViewBuilder
    private func content(list: ZinData.ListFormat, key: RecordKey) -> some View {

        if showDetail {

            // The list template's root card, its fields filled from the row
            // and shown read-only as a form shows them: visibility rules,
            // dates, choice labels and list fields resolved
            // (AMSUIListField.kt:63-91). Only the record of the row shown:
            // until the new one is decoded, none.
            let current = recordKey == key ? record : nil
            let root = current?.rootCard() as? AMSFormCard

            if isScreen {

                // Titled with the template's name (ViewListItem.java:63).
                Form {
                    if let root {
                        ZinFormCardView(formCard: root, groupsFieldSets: false)
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .navigationTitle(current?.name ?? "")

            } else {

                inlineRecord(root)

            }

        } else {

            Text(getWholeTitle(list: list))
                .listRowSeparator(.hidden)
                .frame(maxWidth: .infinity, alignment: .leading)

        }

    }

    /// The record inside the list field's row: each field that shows under
    /// its label, one after another. The stack stands even with no record
    /// yet, so the body always has a view to decode it from.
    private func inlineRecord(_ root: AMSFormCard?) -> some View {

        VStack(alignment: .leading, spacing: getFieldGap()) {

            ForEach(root?.fields.filter { $0.ownVisibility() } ?? []) { field in
                VStack(alignment: .leading, spacing: getLabelGap()) {
                    if field.getShowLabel(), field.displayLabel(in: field.rootTemp).isNotBlank(), !(field is AMSSeparatorField) {
                        Text(field.displayLabel(in: field.rootTemp)).font(Font.body.bold())
                            + Text(ZinText.getAstrix(required: field.isRequired(in: field.rootTemp))).foregroundStyle(.red)
                    }
                    // A phone column keeps its dial button: ZinFieldView
                    // gives a phone-constrained field one.
                    ZinFieldView(field: field, editable: field.isEditable(in: field.rootTemp))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        }
        // Every field shares the one row: a button answers only in its own
        // frame, rather than the row firing all of them.
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Laid out as form fields (AMSUIListField.kt:78-88), whatever the
        // list field itself sits in.
        .environment(\.zinEntryContext, .form)

    }

    /// Gap between one field and the next.
    private func getFieldGap() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 14
        } else {
            return 14
        }
    }

    /// Gap between a field's label and its value — tight, so the two read as
    /// one item rather than as two rows.
    private func getLabelGap() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 2
        } else {
            return 2
        }
    }

    /// The Android client's `listItemDetailText` (AMSUIListField.kt:29-45):
    /// the field's Display Template when it has one, else the list's summary
    /// template when it has one, else the list template's own — picked by
    /// presence and rendered once with the list's template, so a template
    /// that renders blank shows blank.
    private func getWholeTitle(list: ZinData.ListFormat) -> String {
        Self.selectionText(list: list, row: listItem.items, displayItems: displayItems, zinData: zinData)
    }

    @MainActor
    static func selectionText(list: ZinList, row: [MessageItem], displayItems: [AMSSummaryTemplateItem]?,
                              zinData: ZinData?) -> String {
        let format = zinData?.listFormat(numericId: list.externalNumericId) ?? ZinData.ListFormat(list)
        return selectionText(list: format, row: row, displayItems: displayItems, zinData: zinData)
    }

    @MainActor
    static func selectionText(list: ZinData.ListFormat, row: [MessageItem], displayItems: [AMSSummaryTemplateItem]?,
                              zinData: ZinData?) -> String {
        let parts = displayItems.map { ZinSummaryPart.parts($0) }
            ?? ZinSummaryPart.parts(list.usesSummaryTemplate ? list.summaryParts : list.tempSummaryParts)
        return ZinSummary.render(parts, template: list.template, data: ZinSummaryData(items: row), zinData: zinData)
    }

    private struct RecordKey: Equatable {
        let version: Int
        let row: UUID
        let status: AMSTemplate.AndroidMessageStatus
    }

}
