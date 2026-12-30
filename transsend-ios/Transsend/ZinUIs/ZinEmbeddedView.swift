//
//  ZinEmbeddedView.swift
//  Transsend
//
//  Created on 03/03/2026.
//

import SwiftUI
import SwiftData

struct ZinEmbeddedView: View {

    let embedField: AMSEmbeddedListCardField
    /// Whether the entries holding this card take no edits.
    @Environment(\.listEntriesReadOnly) private var containerReadOnly

    /// Android `isCurrentMessageEditable`: the entries of an embedded card on
    /// a received or sent message take no input.
    private var messageEditable: Bool {
        embedField.rootTemp?.messageEditable ?? true
    }

    /// Android `listIsEditable = isEditable && lc.allowEdit()`
    /// (AMSUIEmbeddedListCard.kt:33), where `isEditable` is what the card's
    /// container was given: the message's, or, inside another card's
    /// entries, that card's (AMSUI.kt:246-249).
    private func entriesEditable(_ listCard: AMSListCard) -> Bool {
        Self.entriesEditable(messageEditable: messageEditable, containerReadOnly: containerReadOnly,
                             allowEdit: listCard.allowEdit)
    }

    static func entriesEditable(messageEditable: Bool, containerReadOnly: Bool, allowEdit: Bool) -> Bool {
        messageEditable && !containerReadOnly && allowEdit
    }

    /// Whether the card lays its entries out as rows of the form holding
    /// it, as the form's own fields are: flat entries, and a concertina's
    /// sections. Only a table is drawn inside the field's one row.
    static func drawsOwnRows(_ field: AMSEmbeddedListCardField) -> Bool {
        guard let card = field.listCard else { return true }
        return !card.displayAsTable || ZinSettings.listsAsConcertina
    }

    var body: some View {

        // No card by that id shows nothing (AMSUIEmbeddedListCard.kt:30-31,
        // 114). Nor, but for a table, does a card with no data or a child
        // template that isn't here to build the entries with (:96-112): its
        // rows stay held, unbuilt. A table shows its header with no data,
        // and says so when the child is missing (AMSUITable.kt:42-46), as a
        // concertina does (AMSUIConcertina.kt:63-69).
        // Whether the card is marked embeddable isn't asked, bar a table's
        // title (`ZinListCardTable.showsTitle`).
        if let listCard = embedField.listCard {

            if listCard.displayAsTable && ZinSettings.listsAsConcertina {

                // The template asks for a table and Settings → List Table
                // Layout draws it as a concertina (AMSUIEmbeddedListCard.kt:
                // 36-45), built just as the table would be.
                ZinListCardConcertinaView(listCard: listCard, embeddedField: embedField,
                                          editable: entriesEditable(listCard))

            } else if listCard.displayAsTable {

                // Android's table, before anything else
                // (AMSUIEmbeddedListCard.kt:35-51), its cells taking the
                // card's editability. The form card embedding it builds its
                // rows (AMSTemplate.onCardRendered), and the table again
                // after its own add or delete.
                ZinListCardTableView(listCard: listCard, embeddedField: embedField,
                                     editable: entriesEditable(listCard))

            } else {

                // Every entry as its full child form, one after another —
                // no heading for an entry, no add and no delete
                // (`childFormViews`, AMSUIEmbeddedListCard.kt:121-131 on
                // GRADLE_9_CHILDLISTS 86e7dd0d). The entries were made when
                // the message loaded (AMSTemplate.hydrateListCardEntries) and
                // are built with the card that embeds them
                // (AMSTemplate.onCardRendered). Next runs through each
                // entry's text fields on into the next's (`ZinFocusOrder`).
                ForEach(listCard.templates) { entry in
                    ZinEntryChildForm(entry: entry, editable: entriesEditable(listCard))
                }

            }

        }

    }

}
