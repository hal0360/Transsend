//
//  ZinListFieldView.swift
//  Transsend iOS
//
//  Created on 11/07/24.
//

import SwiftUI
import SwiftData

struct ZinListFieldView: View {

    let listField: AMSListField
    @Environment(ZinData.self) var zinData
    /// Where the field is drawn: a list card's inline editor shows no record,
    /// and a table cell has no Clear button.
    @Environment(\.zinEntryContext) private var context
    @Environment(\.isEnabled) private var isEnabled
    /// Whether the field shares its Form row with others (a horizontal
    /// field set's).
    @Environment(\.fieldSharesRow) private var sharesRow
    /// Android's "List contains no items" alert, raised instead of opening
    /// a list with no category (ListCardFragment.kt:526-528).
    @State private var showsNoItems = false

    var body: some View {

        // The list as the renderer keeps it, once per list sync: the field
        // draws on every pass, and a fetched ZinList decodes every row.
        if let list = zinData.listFormat(numericId: Int64(listField.listId)) {

            if let row = listField.listItm {

                // Its record takes the status rules of the message it's on
                // (AMSUIListField.kt:219-221).
                ZinListDetailView(listId: list.numericId, listItem: row,
                                  showDetail: context.showsListDetail(listField),
                                  displayItems: listField.displayItems,
                                  status: listField.rootTemp?.androidStatus ?? .new)
                    .modifier(ClearMenu(listField: listField, active: clearsFromMenu))

                if !context.clearsListFromMenu { clearButton }

            }else if listField.showsItemMissing {

                // An id the device's list has no row for, or a value that is
                // no id: Android says so and offers Clear, which is the way to
                // pick another (AMSUIListField.kt:46-48, 205-211). The value
                // is still sent.
                Text(SystemEnums.DefaultStrings.ListItemMissing)
                    .modifier(ClearMenu(listField: listField, active: clearsFromMenu))

                if !context.clearsListFromMenu { clearButton }

            }else if list.categoryNames.isEmpty {

                // No category to open: Android alerts rather than opening an
                // empty chooser (ListCardFragment.kt:526-528).
                // Drawn as the link it stands in for, less the chevron:
                // a Form tints a button's whole label.
                Button {
                    showsNoItems = true
                } label: {
                    promptLabel(list)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .alert(SystemEnums.DefaultStrings.ErrorTitle, isPresented: $showsNoItems) {} message: {
                    Text(SystemEnums.DefaultStrings.ListNoItems)
                }

            }else if sharesRow{

                // A horizontal field set's fields share one Form row, which
                // a NavigationLink would take whole, so a second list field
                // beside it would open this one's chooser. A button answers
                // only in its own column, as each Flexbox child is a view of
                // its own on Android (AMSUI.kt:113-121). Drawn as the link,
                // less the chevron.
                Button {
                    zinData.path.append(Route.listsIndex(listId: list.numericId, listField))
                } label: {
                    promptLabel(list)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

            }else{

                NavigationLink(value: Route.listsIndex(listId: list.numericId, listField)) {
                    promptLabel(list)
                }

            }

        }else if context.showsMissingList{

            // The inline editor's title text says so; a tap there opens
            // nothing (ListCardRecyclerFragment.kt:848-884, 1833-1835).
            // Android's own for a value it holds is a crash on
            // `list.isDynamic` (:869-876), so the same text shows then.
            Text(SystemEnums.DefaultStrings.ListMissing)

        }

        // Anywhere else a field whose list the device hasn't got shows
        // nothing and takes no tap: `listValueResult` is an EmptyResult,
        // which the field's observer only logs, so its text and its Clear
        // stay GONE (AMSUIListField.kt:92-99, 143-147, 240-265).

    }

    private func promptLabel(_ list: ZinData.ListFormat) -> some View {
        Label {
            Text(Self.prompt(noSelectionMessage: list.noSelectionMessage))
        } icon: {
            Image(systemName: "filemenu.and.cursorarrow.rtl")
                .foregroundStyle(.tint)
        }
    }

    /// A table cell's long-press clear, only while the field takes input:
    /// Android's is on whatever the message allows (AMSUIListField.kt:
    /// 205-213), which would let a read-only message's selection go (#241).
    private var clearsFromMenu: Bool {
        context.clearsListFromMenu && isEnabled
    }

    /// Full width, as Android's is (AMSUIListField.kt:101-104).
    private var clearButton: some View {
        Button {
            listField.clearByUser()
        } label: {
            Text(Self.clearTitle(for: listField))
                .frame(maxWidth: .infinity)
        }
    }

    /// An empty list field's prompt (AMSUIListField.kt:50-54): the list's
    /// own no-selection message when it isn't blank, else Android's.
    static func prompt(for list: ZinList) -> String {
        prompt(noSelectionMessage: list.noSelectionMessage)
    }

    static func prompt(noSelectionMessage own: String) -> String {
        AMSTextField.stripped(own).isEmpty ? SystemEnums.DefaultStrings.ListSelectItem : own
    }

    /// "Clear" and the field's label (AMSUIListField.kt:104).
    static func clearTitle(for listField: AMSListField) -> String {
        SystemEnums.DefaultStrings.ListClear + " " + listField.label
    }

}

/// A table cell's clear: the menu a long press brings up, standing for
/// Android's long-press on the field, which clears it outright.
private struct ClearMenu: ViewModifier {
    let listField: AMSListField
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.contextMenu {
                Button(SystemEnums.DefaultStrings.ListClear, systemImage: "xmark.circle", role: .destructive) {
                    listField.clearByUser()
                }
            }
        } else {
            content
        }
    }
}
