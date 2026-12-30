//
//  ZinListCardConcertinaView.swift
//  Transsend iOS
//
//  Created on 29/09/26.
//

import SwiftUI
import SwiftData

/// A list card with displayAsTable drawn as Android's concertina
/// (`buildConcertinaView`, AMSUIConcertina.kt:49-155) when Settings → List
/// Table Layout says so: one collapsible section per entry in place of the
/// table's rows, on the card's own screen (ListCardTableFragment.kt:46-58)
/// and embedded in a form card (AMSUIEmbeddedListCard.kt:36-51). The
/// template only asks for a table; the setting decides how it is drawn.
///
/// Its parts are rows of the form or list holding it, as the form's own
/// fields are: the title, then for each entry a header — chevron, name, X —
/// and, while the section is open, the entry's child form, every form card
/// laid out as a form's (`ZinEntryChildForm`).
/// The rows are built — their defaults put, their value changes run — at the
/// table's moments (`AMSListCard.renderRows`), a closed section's included:
/// opening or closing one runs nothing, and only its fields' views come and
/// go. Which sections are open is the card's (`AMSListCard.ConcertinaState`).
struct ZinListCardConcertinaView: View {

    let listCard: AMSListCard
    /// The field embedding the card in a form card; nil on the card's own
    /// screen.
    var embeddedField: AMSEmbeddedListCardField? = nil
    /// Whether the fields take input: the message's on the card's own
    /// screen, and the container's and allowEdit embedded, as the table's
    /// cells do.
    let editable: Bool

    /// The device's copy of the child template, looked up as the table's
    /// header is (AMSUIConcertina.kt:60-70).
    @Query private var children: [ZinTemplate]

    init(listCard: AMSListCard, embeddedField: AMSEmbeddedListCardField? = nil, editable: Bool) {
        self.listCard = listCard
        self.embeddedField = embeddedField
        self.editable = editable
        let childId = listCard.childTemplateId
        _children = Query(filter: #Predicate<ZinTemplate> { $0.externalNumericId == childId })
    }

    var body: some View {

        if children.isEmpty {

            // Android's text in place of the whole concertina, title and
            // all, when the device hasn't the child template (:63-69).
            Section {
                Text(SystemEnums.DefaultStrings.ListCardTemplateNotFound)
                    .padding(getMissingPadding())
                    .modifier(ZinEntryPart())
            }

        } else {

            if ZinListCardConcertina.showsTitle(listCard, embeddedField: embeddedField) {
                Section {
                    ZinConcertinaTitle(listCard: listCard, embeddedField: embeddedField, editable: editable)
                }
                .listRowInsets(getTitleInsets())
                .listSectionSpacing(.custom(getSectionSpacing()))
            }

            ForEach(Array(listCard.templates.enumerated()), id: \.element.id) { position, entry in
                ZinConcertinaSection(listCard: listCard, entry: entry, position: position,
                                     embedded: embeddedField != nil, editable: editable)
            }

        }

    }

    /// Padding round the missing-child text: the table's, Android's
    /// 10,5,10,5 pixels.
    private func getMissingPadding() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4)
        } else {
            return EdgeInsets(top: 4, leading: 5, bottom: 4, trailing: 5)
        }
    }

    /// Padding inside the title's row.
    private func getTitleInsets() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        } else {
            return EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        }
    }

    /// Gap between the title's row and the first section.
    private func getSectionSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }
}

/// The concertina's title and its "+" (`getTitleLabel`, `setAddBtn`,
/// AMSUIConcertina.kt:77-84, 127-129): embedded, the embedding field's label,
/// which heads the group while each section is named after the card.
private struct ZinConcertinaTitle: View {

    let listCard: AMSListCard
    let embeddedField: AMSEmbeddedListCardField?
    let editable: Bool

    @Environment(ZinData.self) private var zinData
    @Environment(\.displayedForm) private var displayedForm
    /// What an add from the "+" couldn't do.
    @State private var addAlert: String?

    var body: some View {
        ZinListCardTitle(text: ZinListCardTable.titleText(listCard, embeddedField: embeddedField),
                         offersAdd: ZinListCardTable.offersAdd(listCard), add: add)
            .modifier(ZinEntryPart())
            .onAppear { listCard.concertinaShown(embedded: embeddedField != nil) }
            .alert(SystemEnums.DefaultStrings.ErrorTitle,
                   isPresented: Binding(get: { addAlert != nil }, set: { if !$0 { addAlert = nil } })) {
            } message: {
                Text(addAlert ?? "")
            }
    }

    /// The table's add (`ZinListCardTable.add`), with its alerts. A new
    /// entry that stays on screen opens alone, one at a time
    /// (`ConcertinaState.rebuilt`).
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
}

/// One entry's section (`entrySection`, AMSUIConcertina.kt:160-248 on
/// GRADLE_9_CHILDLISTS): its header, the whole of which opens or closes it,
/// with the X when the card allows deleting — as the table's X, not only on
/// an editable message — then, open, its child form.
private struct ZinConcertinaSection: View {

    let listCard: AMSListCard
    let entry: AMSTemplate
    /// Where the entry is in the card, for its number.
    let position: Int
    let embedded: Bool
    let editable: Bool

    @Environment(ZinData.self) private var zinData
    @Environment(\.displayedForm) private var displayedForm
    /// The X asking "Are you sure".
    @State private var confirmingDelete = false

    var body: some View {

        let open = listCard.isConcertinaSectionOpen(entry, embedded: embedded)

        Section {
            header(open: open)
        }
        .listRowInsets(getHeaderInsets())
        .listSectionSpacing(.custom(getHeaderSpacing()))

        // The entry's child form (`childFormViews`, AMSUIConcertina.kt:
        // 218-222 on GRADLE_9_CHILDLISTS 86e7dd0d): every form card, each
        // laid out as a form card is — fields, field sets, its command
        // buttons, which act on the entry — by its card's rule. A child with
        // no form card has its header alone.
        if open {
            ZinEntryChildForm(entry: entry, editable: editable)
        }

    }

    /// Chevron, bold name and X in one row (:186-216). Each button answers
    /// only in its own frame.
    private func header(open: Bool) -> some View {
        HStack(spacing: getHeaderSpacing()) {
            Button {
                listCard.toggleConcertinaSection(entry, embedded: embedded)
            } label: {
                HStack(spacing: getHeaderSpacing()) {
                    // expand_less open, expand_more closed (:180-183).
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .foregroundStyle(Color.primary)
                    Text(ZinListCardConcertina.entryTitle(entry, position: position, in: listCard, zinData: zinData))
                        .fontWeight(SystemEnums.UI.ListCardHeadingWeight.fontWeight)
                        .foregroundStyle(ZinColors.listCardHeading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if listCard.allowDelete {
                Button {
                    confirmingDelete = true
                } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(Color.primary)
                        .padding(getDeletePadding())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, getHeaderPadding())
        .modifier(ZinEntryPart())
        .onAppear { listCard.concertinaShown(embedded: embedded) }
        // "Confirm" / "Are you sure you want to delete this entry?", Yes or
        // No, as the table's X asks (AMSUIEmbeddedListCard.kt:77-100;
        // ListCardFragment.kt:363-402).
        .alert(SystemEnums.DefaultStrings.DeleteEntryTitle, isPresented: $confirmingDelete) {
            Button(SystemEnums.DefaultStrings.DeleteEntryYes, role: .destructive) {
                ZinListCardTable.delete(entry, from: listCard, editable: editable, displayed: displayedForm,
                                        zinData: zinData, embedded: embedded)
            }
            Button(SystemEnums.DefaultStrings.DeleteEntryNo, role: .cancel) {}
        } message: {
            Text(SystemEnums.DefaultStrings.DeleteEntryMessage)
        }
    }

    /// Padding inside the header's row: Android's 8dp all round (:193),
    /// the sides narrower than a field row's, so the fields under it sit
    /// in from it as Android's 16dp body does (:176).
    private func getHeaderInsets() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 8)
        } else {
            return EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 8)
        }
    }

    /// Room above and below the header's contents.
    private func getHeaderPadding() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 6
        } else {
            return 8
        }
    }

    /// Gap between the chevron, the name and the X, and between the header
    /// and the section's first field.
    private func getHeaderSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 8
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

/// A concertina's rules apart from the screen, so they can be checked on
/// their own (AMSUIConcertina.kt, AMSUIEmbeddedListCard.kt,
/// ListCardTableFragment.kt).
@MainActor
enum ZinListCardConcertina {

    /// Whether the concertina has its title, and so its "+". Embedded, when
    /// the embedding field shows its label, the card embeddable or not
    /// (`addTitle` = `f.showLabel`, AMSUIEmbeddedListCard.kt:42-45;
    /// AMSUIConcertina.kt:82-84). On the card's own screen Android draws
    /// none, the FAB adding (ListCardTableFragment.kt:53-55) — but there is
    /// no FAB for an embeddable card (`enableFABForListCard`), which would
    /// leave it no way to add at all. So there it has the title exactly
    /// when the table does: an embeddable card's.
    static func showsTitle(_ card: AMSListCard, embeddedField: AMSEmbeddedListCardField?) -> Bool {
        if let embeddedField { return embeddedField.showLabel }
        return card.embedable
    }

    /// A section's title (`entryTitle`, AMSUIConcertina.kt:235-250): the
    /// child's summary template rendered against the entry's data; blank,
    /// the card's name and the entry's number, or the number alone when the
    /// card has no name either. The card's titleTemplate isn't read: AMSIO
    /// never reads it for a list card.
    static func entryTitle(_ entry: AMSTemplate, position: Int, in card: AMSListCard, zinData: ZinData?) -> String {
        let summary = ZinListCardRows.summary(of: entry, data: ZinListCardRows.data(of: entry, zinData: zinData),
                                              zinData: zinData)
        guard summary.isBlank() else { return summary }
        return card.name.isBlank()
            ? SystemEnums.DefaultStrings.ConcertinaEntryLabel(position + 1)
            : SystemEnums.DefaultStrings.ConcertinaEntryNumbered(card.name, position + 1)
    }
}
