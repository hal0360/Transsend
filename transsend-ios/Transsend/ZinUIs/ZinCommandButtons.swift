//
//  ZinCommandButtons.swift
//  Transsend iOS
//
//  Created on 03/10/26.
//

import SwiftUI

/// What a command button does when tapped: the dispatch of the form whose
/// screen it is on (`ZinTemplateDetailView.arrangeCMD`), told which record
/// drew it — that form, or a list-card entry drawn in it. Android's
/// `CommandBtnClickedEvent(cmd, partitionId)` (AMSUI.kt:512 on
/// GRADLE_9_CHILDLISTS 86e7dd0d).
struct ZinCommandAction {
    let run: @MainActor (AMSCommand, AMSTemplate) -> Void

    @MainActor
    func callAsFunction(_ cmd: AMSCommand, from record: AMSTemplate) {
        run(cmd, record)
    }
}

private struct ZinCommandActionKey: EnvironmentKey {
    static let defaultValue: ZinCommandAction? = nil
}

extension EnvironmentValues {
    var commandAction: ZinCommandAction? {
        get { self[ZinCommandActionKey.self] }
        set { self[ZinCommandActionKey.self] = newValue }
    }
}

/// The commands a form card shows as buttons, each hidden by its own
/// visibility rule (`commandBtns`, AMSUI.kt:503-522), and run for the
/// record the card belongs to.
@MainActor
enum ZinCommandButtonList {
    static func shown(on card: AMSFormCard) -> [AMSCommand] {
        card.commands.filter { $0.showAsButton && $0.getVisibility() }
    }

    /// Whether any of the card's commands is a button, shown now or not:
    /// what gives a table its buttons column (AMSUITable.kt:62-64).
    static func hasButtons(_ card: AMSFormCard) -> Bool {
        card.commands.contains { $0.showAsButton }
    }

    /// The tap, for the template the command belongs to.
    static func tap(_ cmd: AMSCommand, action: ZinCommandAction?) {
        guard let record = cmd.rootTemp else { return }
        action?(cmd, from: record)
    }
}

/// A form card's command buttons as rows of the Form holding them, each in a
/// Section of its own: under the form's card, and under each card of a
/// list-card entry's child form (`buildLayout`, AMSUI.kt:178).
struct ZinCommandButtons: View {

    let formCard: AMSFormCard
    @Environment(\.commandAction) private var commandAction

    var body: some View {
        ForEach(ZinCommandButtonList.shown(on: formCard)) { cmd in
            Section {
                Button {
                    ZinCommandButtonList.tap(cmd, action: commandAction)
                } label: {
                    HStack {
                        Spacer()
                        Text(cmd.label)
                        Spacer()
                    }
                }
                .modifier(ZinEntryPart())
            }
            .listSectionSpacing(.custom(getCmdSpacing()))
        }
    }

    /// Spacing between stacked command buttons. Each button is its own Section,
    /// so without this they'd sit a full section gap apart. iOS 26 lays Forms
    /// out more generously, hence the tighter value there.
    private func getCmdSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 10
        } else {
            return 12
        }
    }
}

/// A list-card entry drawn in place as its child form (`childFormViews`,
/// AMSUI.kt:184-211 on GRADLE_9_CHILDLISTS 86e7dd0d): every one of its
/// `childFormCards`, in card order, laid out as a form card is — fields,
/// field sets, command buttons — each shown by its card's visibility rule,
/// and headed by the card's name when there is more than one. A concertina
/// section's body and a flat embedded entry.
struct ZinEntryChildForm: View {

    let entry: AMSTemplate
    /// Whether the entry's inputs take edits (`listEntriesReadOnly`).
    let editable: Bool

    var body: some View {
        let formCards = entry.childFormCards
        ForEach(formCards, id: \.cardId) { formCard in
            if ZinSetUp.getVisibility(vConfig: formCard.visibilityConfig, temp: entry) {
                if formCards.count > 1, formCard.name.isNotBlank() {
                    Section {
                        Text(formCard.name)
                            .fontWeight(.bold)
                            .modifier(ZinEntryPart())
                    }
                    .listSectionSpacing(.custom(getHeadingSpacing()))
                }
                ZinFormCardView(formCard: formCard)
                ZinCommandButtons(formCard: formCard)
            }
        }
        .environment(\.zinEntryContext, .form)
        .environment(\.listEntriesReadOnly, !editable)
    }

    /// Gap under a card's name, before its first field.
    private func getHeadingSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }
}
