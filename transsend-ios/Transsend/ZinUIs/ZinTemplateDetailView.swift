//
//  ZinTemplateDetailView.swift
//  Transsend iOS
//
//  Created on 18/06/24.
//

import SwiftUI
//import JavaScriptCore
import SwiftData
import AWSCore
import AWSS3
import CoreLocation

/// The form whose screen a view is on: the template a `ZinTemplateDetailView`
/// shows — the message's own, an entry's pushed form, or a linked sub-form.
/// Android's `cm.currentForm()`, which its events resolve against. A JS event
/// raised inside a list-card entry walks up to this form and no further
/// (`AMSTemplate.jsEventHandler`).
private struct DisplayedFormKey: EnvironmentKey {
    static let defaultValue: AMSTemplate? = nil
}

/// How deep the navigation path is with the form's screen on top: its
/// own place on the stack, whatever is pushed over it.
private struct FormScreenDepthKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

extension EnvironmentValues {
    var displayedForm: AMSTemplate? {
        get { self[DisplayedFormKey.self] }
        set { self[DisplayedFormKey.self] = newValue }
    }
    var formScreenDepth: Int? {
        get { self[FormScreenDepthKey.self] }
        set { self[FormScreenDepthKey.self] = newValue }
    }
}

/// A sub-form a form's link opened, until it has gone: the path's length
/// with the form on top, so the form knows its sub-form has been left
/// once the path is back to it, however it was left.
struct ZinSubFormReturn {
    private(set) var depth: Int?

    /// The link pushed a sub-form over the form, `depth` deep.
    mutating func opened(atDepth depth: Int) {
        self.depth = depth
    }

    /// The path's new length. True once it is back to the form's own — the
    /// sub-form gone, the card showing to be built again. A path cut below
    /// the form (a reply closing every screen of the message) takes the
    /// form too, and there is nothing to build; one still over it (a
    /// chooser the sub-form opened, and its return) changes nothing.
    mutating func pathChanged(to count: Int) -> Bool {
        guard let depth, count <= depth else { return false }
        self.depth = nil
        return count == depth
    }
}

/// Pending remote-load chooser: which command asked, the records that came
/// back, and the attachments that arrived with them.
private struct RemoteLoadChoice: Identifiable {
    let id = UUID()
    let command: AMSRemoteLoadCommand
    let results: [TranssendDictionary]
    let attachments: [String: AMSAttachment]
}

struct ZinTemplateDetailView: View {
    
    let template: AMSTemplate
    let message: ZinMessage?
    @State private var cardIndex = -99
    /// The card the form put itself on — opening on its root card — so
    /// onChange tells that move from a tab change. The card, not a flag: a
    /// mark onChange never answered can't then swallow a later pick of
    /// another card.
    @State private var programmaticCardId: Int?
    /// The tabs the bar last listed with a card in them, titles and all,
    /// which it keeps up when a change hides every one
    /// (`ZinCardNavigation.tabs`).
    @State private var heldTabs: [ZinCardNavigation.Tab] = []
    /// Bumped when a link builds the card showing again, so a list card's
    /// screen is made afresh — its rows, and a table's built cells — as
    /// Android replaces the fragment (`renderCurrentCardFragment`).
    @State private var cardRebuilds = 0
    var locationManager = LocationManager.shared
    @State private var showingAlert = false
    @State private var alertTxt: String = ""
    @State private var alertStr: String = ""
    //@Environment(\.dismiss) private var dismiss
    // Which message the shared template currently holds. Keyed on instance
    // identity rather than a one-shot "first load" flag: if SwiftUI reuses this
    // view's state for a different message (the Route differs only by a
    // not-yet-persisted ZinMessage), a flag would stay false and the previous
    // message's data would be left sitting in the form.
    @State private var loadedMessage: ObjectIdentifier?
    // Remote-load state: the in-flight loading banner, and the chooser shown
    // when the server matches more than one record.
    @State private var remoteLoadingMessage: String?
    @State private var remoteLoadChoice: RemoteLoadChoice?
    /// The message's baseline, auto-save clock and background saves, for
    /// the message's own form (`isMessageRoot`). In state, so an entry
    /// pushed over the form doesn't end it.
    @State private var openMessage = ZinOpenMessage()
    /// Android's discard dialogs on leaving (EditMessage.java:277-310).
    @State private var discardTitle = ""
    @State private var showingDiscard = false
    /// Set when this screen hands its message straight on to a reply
    /// (autoReply): the original is never built, so no card of it renders
    /// and no card-change JS runs for it, as on Android.
    @State private var handedOff = false
    // Keeps auto-delete off this message while the screen is on the stack:
    // the toolbar and the send paths read it, and reading a deleted model
    // traps. Freed with this state when the screen is popped.
    @State private var displayClaim = DisplayedMessageClaim()
    /// A pushed form's cards since it opened, its root card first — a
    /// sub-form's or a list-card entry's part of Android's card stack, onto
    /// which every move pushes the card moved to (`moveToCardWithId`,
    /// CardManager.java:640-654). Back checks the form while the card below
    /// the current one is a list card (`ZinTemplateLinks.checksOnLeaving`).
    @State private var subFormCards: [Int] = []
    /// A sub-form this form's link opened, whose return builds the card
    /// showing again (`ZinSubFormReturn`).
    @State private var subFormReturn = ZinSubFormReturn()
    /// How deep the path is with this screen on top, for the inline entries
    /// on it (`ZinEntryPresence`). Taken as it first shows, when it is.
    @State private var screenDepth: Int?
    /// Android's validation dialog (ShowValidationErrorDialog), with Ignore
    /// on such a form where the list card below allows it
    /// (EditMessageUtils.kt:1076-1107).
    @State private var leaveReport = ""
    @State private var leaveCanIgnore = false
    @State private var showingLeaveReport = false
    @Environment(ZinData.self) var zinData
    // Needed to follow a link command that targets another template: the
    // stored proto for the target has to be decoded into its own instance.
    @Query private var zinTemps: [ZinTemplate]
    @Environment(\.openURL) private var openURL
    /// The text field being typed in, anywhere on the screen — the form's
    /// own, an entry's, a table row's — so Next can move on.
    @FocusState private var focusedField: ZinFocusKey?
    /// The field `focusedField` names, found as the focus moves, for the
    /// keyboard's Next bar.
    @State private var focusedTextField: AMSTextField?
    /// The screen's scroll view, for Next to bring the field it moves to
    /// into view.
    @State private var focusScroll = ZinFocusScroll()

    var body: some View {
        
        // The screen's scroll view, for Next to bring the field it moves to
        // into view (`ZinFocusScroll`).
        ScrollViewReader { proxy in
            VStack {
                       /*
                        Picker("cards", selection: $cardIndex){
                        
                            ForEach(template.cards, id: \.self){c in
                            
                                if getCardVisible(card: c) {
                                    Text(c.name).tag(c.cardId)
                                }
                            
                            }
                        
                        }
                        .pickerStyle(.menu)
                        .background(ZinColors.blue)
                        .tint(.white)
                        .cornerRadius(7)
                        .padding(.bottom, -4)
                        .onChange(of: cardIndex) { oldValue, newValue in
                            template.onJScard(cardId: oldValue)
                        }
                        */
                
                    let card = template.cardWithId(cardIndex)

                    // Android's tab bar, only for a template that shows its cards
                    // as tabs; without it the cards are reached by link commands
                    // alone (EditMessageUtils.kt:110-113).
                    if template.settings.showCardsAsTabs {
                        ZinCardTabs(template: template, cardIndex: $cardIndex, heldTabs: $heldTabs)
                            .padding(.bottom, -4)
                            .padding(.top, -2)
                    }

                        if let formCard = card as? AMSFormCard {
                        
                            Form {
                        
                                ZinFormCardView(formCard: formCard)
                            
                                ZinCommandButtons(formCard: formCard)

                            }
                            //.navigationTitle("Profile Settings")
                            .scrollDismissesKeyboard(.immediately)
                        
                        }else if let listCard = card as? AMSListCard{

                            // An embeddable card too, reached by a link in a
                            // template without tabs: Android renders whatever
                            // card is current as a list card (EditMessage.java:
                            // 859-883) — a table with its title and "+", any
                            // other with no Insert New, as its FAB is off for an
                            // embeddable card (EditMessageUtils.kt:1585-1590).
                            // In a template with tabs no link reaches one
                            // (`ZinCardNavigation.linkMove`). One view per card:
                            // going straight from one list card to another must
                            // not carry the first card's view state (its
                            // open-time checks) over, as Android builds a new
                            // fragment on every switch.
                            ZinListCardView(listCard: listCard)
                                .id(ObjectIdentifier(listCard))
                                .id(cardRebuilds)

                        }else{

                            Form {Text("Card was not found").foregroundStyle(.red)}

                        }

            }
            .onAppear { focusScroll.proxy = proxy }
        }
        // Every field, entry and sheet on this screen raises its events for
        // this form (`AMSTemplate.jsEventHandler`).
        .environment(\.displayedForm, template)
        // Every command button on the screen, an entry's too, runs here.
        .environment(\.commandAction, ZinCommandAction { cmd, record in arrangeCMD(cmd: cmd, from: record) })
        // One Next chain through every text field on the screen.
        .environment(\.screenFocus, screenFocus)
        .onChange(of: focusedField) { _, key in
            focusedTextField = key.flatMap(screenFocus.field(for:))
        }
        // The phone pad has no return key, so Next rides above it, for any
        // text field on the screen, an entry's too (the inline editor sets
        // IME_ACTION_NEXT on the phone pad as well, ListCardRecyclerFragment
        // .kt:689); the other keyboards carry it themselves. The condition
        // sits outside the group so no other keyboard gets an empty bar.
        .toolbar {
            if focusedField != nil, let field = focusedTextField, field.needsKeyboardNext {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(SystemEnums.DefaultStrings.KeyboardNext) {
                        screenFocus.moveOn(from: field)
                    }
                }
            }
        }
        // A card arrived at is built afresh, after the old card's observers
        // stop (EditMessageUtils.kt:357-368), and runs TAB_NAVIGATION only
        // for a tab change (`raisesTabNavigation`).
        .onChange(of: cardIndex) { _, newValue in
            let programmatic = programmaticCardId == newValue
            programmaticCardId = nil
            // A tab picked, or a link's move: Android pushes the card.
            if !programmatic, isPushedForm { subFormCards.append(newValue) }
            guard !handedOff else { return }
            let arriving = !template.isLive(cardId: newValue)
            if arriving { template.retireLiveCards() }
            if ZinCardNavigation.raisesTabNavigation(in: template, programmatic: programmatic) {
                template.onJScard(cardId: newValue, zinData: zinData, displayed: template)
            }
            if arriving { renderShownCard() }
            noteShownListCard()
        }
        .alert(alertTxt, isPresented: $showingAlert) {} message: {
            Text(alertStr)
        }
        .overlay {
            if let remoteLoadingMessage {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    ProgressView(remoteLoadingMessage)
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        // Android shows the results in place of the card, and builds the
        // card again when they close, picked from or not
        // (EditMessageUtils.kt:1263-1265, 1329-1336). Only a choice of
        // several took the card's place (processLoadedRemoteDataEvent).
        .sheet(item: $remoteLoadChoice, onDismiss: {
            if !template.isLive(cardId: cardIndex) { renderShownCard() }
        }) { choice in
            ZinRemoteLoadResultsView(template: template, command: choice.command, results: choice.results) { selected in
                applyRemoteData(selected, attachments: choice.attachments, cmd: choice.command)
            }
            // Its rows render list fields through the device's lists.
            .environment(zinData)
        }
        .alert(discardTitle, isPresented: $showingDiscard) {
            Button(SystemEnums.DefaultStrings.DiscardCancel, role: .cancel) {}
            Button(SystemEnums.DefaultStrings.DiscardOk) { pop() }
        }
        .alert(SystemEnums.DefaultStrings.ValidationErrorTitle, isPresented: $showingLeaveReport) {
            Button(SystemEnums.DefaultStrings.ValidationOk, role: .cancel) {}
            if leaveCanIgnore {
                Button(SystemEnums.DefaultStrings.ValidationIgnore) { pop() }
            }
        } message: {
            Text(leaveReport)
        }
        .navigationBarTitleDisplayMode(.inline)
        // The template's name over its tabs, otherwise the card's
        // (EditMessage.java:901-906).
        .navigationTitle(template.settings.showCardsAsTabs ? template.name : (template.cardWithId(cardIndex)?.name ?? template.name))
        // The message's own form leaves through `leave()`, which asks before
        // unsaved work goes, and a list-card entry's form or a sub-form with
        // a list card below it through `leaveCheckedForm()`, which checks it
        // first. Hiding the system back also stops swipe-back, which would
        // go around them.
        .navigationBarBackButtonHidden(isMessageRoot || checksFormOnLeaving)
        //.toolbarBackground(.visible, for: .navigationBar, .tabBar)
        //.toolbarBackground(ZinColors.blue, for: .navigationBar, .tabBar)
        //.toolbarColorScheme(.dark, for: .navigationBar, .tabBar)
        // Android's action bar (BaseKtFragment.kt:52-85): Send and Reply as
        // icons, Resend and Retry as text, and the rest — Save Draft, the
        // card's commands — in the overflow. Retry Skipping Attachments is
        // WITH_TEXT|IF_ROOM there, which on a phone's bar lands it in the
        // overflow beside Retry. The message's own actions are the root
        // form's only (`isRootTemplate`, CardManager.java:372-419), bar a
        // sub-form's Reply, Resend and Retry (`MessageActions`); an entry's
        // form and a sub-form still list their card's commands.
        .toolbar {
            if isMessageRoot || checksFormOnLeaving {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: { isMessageRoot ? leave() : leaveCheckedForm() }) {
                        Label(SystemEnums.DefaultStrings.MessageBack, systemImage: "chevron.backward")
                    }
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                let selCard = template.cardWithId(cardIndex)
                // The message is the root's on a sub-form too, whose Reply,
                // Resend and Retry act on it.
                let offered = ZinMessageSend.MessageActions(form: template, message: owningMessage, card: selCard)
                if offered.send {
                    Button(action: { send() }) {
                        Label(SystemEnums.DefaultStrings.SendMenu, systemImage: "paperplane")
                    }
                }
                if offered.reply {
                    Button(action: { startReply() }) {
                        Label(SystemEnums.DefaultStrings.ReplyMenu, systemImage: "arrowshape.turn.up.left")
                    }
                }
                if offered.resend {
                    Button(SystemEnums.DefaultStrings.ResendMenu) { startResend() }
                }
                if offered.retry {
                    Button(SystemEnums.DefaultStrings.RetryMenu) { retry(skippingAttachments: false) }
                }
                // Each hidden by its own visibility (AMSCardFragmentUtils.kt:33-45).
                let commands = selCard?.commands.filter { $0.getVisibility() } ?? []
                if offered.saveDraft || offered.retry || !commands.isEmpty {
                    Menu {
                        if offered.saveDraft {
                            Button(action: { saveDraft() }) {
                                Text(SystemEnums.DefaultStrings.SaveDraftMenu)
                                Image(systemName: "square.and.arrow.down.fill")
                            }
                        }
                        if offered.retry {
                            Button(SystemEnums.DefaultStrings.RetrySkippingAttachmentsMenu) { retry(skippingAttachments: true) }
                        }
                        ForEach(commands) { cmd in
                            Button(action: {
                                arrangeCMD(cmd: cmd)
                            }) {
                                Text(cmd.label)
                                Image(systemName: "command")
                            }
                        }
                    } label: {
                        Label(SystemEnums.DefaultStrings.MoreMenu, systemImage: "ellipsis.circle")
                    }
                }
            }
        }.onAppear(){

            displayClaim.hold(message, in: zinData)
            // Where an entry form pushed above finds the message it saves and
            // sends (AMSTemplate.owningMessage).
            if let message { template.owningMessage = message }
            // Where the message's screens start, for a sub-form's Reply or
            // Resend to close them all.
            if isMessageRoot { template.formPathDepth = zinData.path.count }

            // Reload whenever this view is showing a different message than the
            // template was last loaded for. Coming back from a sub-screen (the
            // list chooser, the camera) is the same message, so in-progress
            // edits are never wiped and nothing is built again, as Android's
            // card outlives those screens. A nil message is a list-card entry,
            // whose template instance is per-entry and already populated —
            // leave it, and build its card the first time it shows.
            let messageKey = message.map { ObjectIdentifier($0) }
            if screenDepth == nil { screenDepth = zinData.path.count }
            if messageKey != nil, messageKey != loadedMessage {
                loadedMessage = messageKey
                handedOff = false
                let outcome = template.load(message!, zinData: zinData)
                // Open on the root card. Which card you were last looking at
                // belongs to the previous message, not this one.
                if let rootCard = template.rootCard() ?? template.cards.first {
                    showCard(rootCard.cardId)
                }
                // The bar is configured afresh for this message: what the
                // last one's data left showing is not this one's.
                heldTabs = ZinCardNavigation.tabs(in: template, held: [], zinData: zinData)
                if outcome == .autoReply, startReply() {
                    handedOff = true
                    return
                }
                requestLocationIfUsed()
                // Loaded, not yet rendered: the baseline Android's
                // viewMessage takes (CardManager.java:166-173).
                if isMessageRoot {
                    openMessage.begin(template: template, message: message!, zinData: zinData)
                }
                renderShownCard()
            } else if messageKey != nil {
                // Back from an entry, a sub-form, or a message opened over
                // this one.
                openMessage.resume(message: message, zinData: zinData)
            } else if message == nil, cardIndex < 0, !template.cards.isEmpty {
                let openingCard = (template.rootCard() ?? template.cards[0]).cardId
                showCard(openingCard)
                // Where a sub-form's or an entry's own stack starts
                // (`viewSiblingTemplate`, `viewSubFormEntry` and
                // `addSubFormEntry` push its root card, CardManager.java:
                // 268-290, 317-320).
                subFormCards = [openingCard]
                requestLocationIfUsed()
                renderShownCard()
            }
            noteShownListCard()

        }
        // Back from a sub-form this form's link opened, however it was left
        // — Back, a swipe, its check's Ignore — and only once it has gone:
        // Android's moveBack is followed by reloadScreen, which builds the
        // card showing again (EditMessage.java:323-326, EditMessageUtils.kt:
        // 1098-1101, 1337-1338). Read from the path rather than onAppear,
        // which a swipe back begun and then cancelled also runs.
        .onChange(of: zinData.path.count) { _, count in
            if subFormReturn.pathChanged(to: count) { rebuildShownCard() }
        }
        .environment(\.formScreenDepth, screenDepth)

    }
    
    /// The screen's focus, and Next's order through the card showing, read
    /// when Next is pressed.
    private var screenFocus: ZinScreenFocus {
        let template = template
        let cardId = cardIndex
        return ZinScreenFocus(focus: $focusedField, order: {
            switch template.cardWithId(cardId) {
            case let form as AMSFormCard: return ZinFocusOrder.formStops(form)
            case let list as AMSListCard: return ZinFocusOrder.listCardScreenStops(list)
            default: return []
            }
        }, scroll: focusScroll)
    }

    /// A fix in hand by the time this form stamps or sends one, for a form
    /// that reads the position at all; any other never asks. Android's
    /// stamp and send read the providers' last known fix at once, which on
    /// iOS exists only once this app has listened.
    private func requestLocationIfUsed() {
        if template.usesLocation { locationManager.requestFix() }
    }

    /// Build the card on show: Android's card fragment being created, with
    /// the defaults its views put and the value changes they raise.
    private func renderShownCard() {
        guard let card = template.cardWithId(cardIndex) else { return }
        template.onCardRendered(card, editable: template.messageEditable, zinData: zinData, displayed: template)
    }

    /// The list card this screen shows, if it shows one, as the one on top:
    /// its search and sort outlive a stop (`dropListCardStatesOnStop`).
    /// Every screen of the message says so as it shows and as its card
    /// changes, so the last to speak is the one on top.
    private func noteShownListCard() {
        template.messageRoot.shownListCardState = (template.cardWithId(cardIndex) as? AMSListCard)?.stateKey
    }

    /// Put the form on a card as it opens, which is no tab change.
    private func showCard(_ cardId: Int) {
        guard cardIndex != cardId else { return }
        programmaticCardId = cardId
        cardIndex = cardId
    }
    
    // MARK: - Message actions (CardManager.java:372-419)

    /// The message this form belongs to: its own, or for an entry's form the
    /// root's, which Android's one `currentMessage` always is.
    private var owningMessage: ZinMessage? {
        message ?? template.messageRoot.owningMessage
    }

    /// The message's own form: a message on its own template, not an entry
    /// or a sub-form, which are pushed without one. Only it asks before
    /// leaving and auto-saves (`isRootTemplate`, EditMessage.java:273-275).
    private var isMessageRoot: Bool {
        message != nil && template.parentTemplate == nil
    }

    /// Android's back on the message's own form, as `ZinOpenMessage.exit`
    /// decides it (EditMessage.java:257-331).
    private func leave() {
        switch openMessage.exit() {
        case .confirm(let title):
            discardTitle = title
            showingDiscard = true
        case .saveAndClose:
            // SaveDraftEvent(false) → DidSaveDraft → the message list.
            saveDraft()
        case .close:
            pop()
        }
    }

    /// Close the form, saving nothing.
    private func pop() {
        openMessage.end()
        if !zinData.path.isEmpty { zinData.path.removeLast() }
    }

    /// A form pushed over another with no message of its own: a list-card
    /// entry's or a linked sub-form's, which keep their part of the card
    /// stack (`subFormCards`).
    private var isPushedForm: Bool {
        message == nil
    }

    /// A form whose Back checks it first (`ZinTemplateLinks.checksOnLeaving`).
    private var checksFormOnLeaving: Bool {
        ZinTemplateLinks.checksOnLeaving(template, cards: subFormCards) != nil
    }

    /// Android's MoveBackEvent from a list-card entry's root card, or a
    /// sub-form on a card with a list card below it (EditMessage.java:
    /// 315-321, EditMessageUtils.kt:1019-1107): leave once the form passes,
    /// else say why, with Ignore where that card allows leaving anyway. Any
    /// other such form's Back is the system's plain pop, `moveBack` with no
    /// check — which keeps an entry as it is, and a sub-form for the next
    /// open.
    private func leaveCheckedForm() {
        guard ZinTemplateLinks.checksOnLeaving(template, cards: subFormCards) != nil,
              let report = ZinTemplateLinks.leavingReport(template, zinData: zinData) else {
            pop()
            return
        }
        validationFailed(report)
    }

    /// Android's ValidationFailedEvent, whatever raised it — leaving the
    /// form, a set-value, a link's or a remote load's check: "Validation
    /// Error" with OK, and Ignore, which leaves the form as it is, on a
    /// form whose card below is a list card that allows it, while the
    /// message is editable (`processValidationFailedEvent`,
    /// EditMessageUtils.kt:1076-1107).
    private func validationFailed(_ report: String) {
        leaveReport = report
        leaveCanIgnore = ZinTemplateLinks.offersIgnore(template, cards: subFormCards)
        showingLeaveReport = true
    }

    /// Close every screen of the message — its own form and whatever is
    /// pushed over it, a sub-form's included — as Android's reply and resend
    /// reset the whole form stack (CardManager.java:92-195).
    private func closeMessageForms() {
        if isMessageRoot {
            openMessage.end()
        } else if let open = zinData.openMessage, let owning = owningMessage, open.message === owning {
            open.end()
        }
        let depth = template.messageRoot.formPathDepth ?? zinData.path.count
        let count = min(zinData.path.count, max(1, zinData.path.count - depth + 1))
        if count > 0 { zinData.path.removeLast(count) }
    }

    /// Android `processSaveDraftEvent` → DidSaveDraft → back to the list.
    private func saveDraft() {
        guard let message else { return }
        message.saveDraftItems(template: template, zinData: zinData)
        zinData.safeDraft(message: message)
        zinData.backToRoot()
    }

    /// Android `processSendMessageEvent`: validate, then send — an editable
    /// message saved and queued, one already in the outbox sent as it is.
    private func send() {
        guard let message else { return }
        if let report = ZinMessageSend.sendValidation(form: template, zinData: zinData) {
            validationFailed(report)
            return
        }
        handle(ZinMessageSend.sendFull(root: template, message: message,
                                       location: locationManager.currentFix, zinData: zinData))
    }

    /// Retry, or Retry Skipping Attachments, then back to the list, as
    /// Android's DidSendMessage does (EditMessageUtils.kt:913-925, 1311-1314).
    private func retry(skippingAttachments: Bool) {
        guard let message = owningMessage else { return }
        zinData.retrySend(message, skipAttachments: skippingAttachments)
        zinData.backToRoot()
    }

    /// What the screen does after a send path has run.
    private func handle(_ outcome: ZinMessageSend.Outcome) {
        switch outcome {
        case .invalid(let report):
            validationFailed(report)
        case .unsendable:
            displayAlert(title: "ERROR!", bodyTxt: "Request cannot be made")
        case .sent:
            // Queued, and the form closes with nothing more saved (#273).
            zinData.backToRoot()
        case .stayed:
            break
        }
    }

    /// Run a command: the card's menu's, a button on the form, or a button
    /// drawn in a list-card entry on it (`record`, the template the command
    /// belongs to). An entry's call, location, set-value and trigger-event
    /// commands act on the entry; its link and remote-load commands would
    /// move the screen, so they do nothing there but log
    /// (`doCommandAction`, EditMessageUtils.kt:1536-1580 on
    /// GRADLE_9_CHILDLISTS 86e7dd0d).
    private func arrangeCMD(cmd: AMSCommand, from record: AMSTemplate? = nil) {
        let entry = record.flatMap { $0 === template ? nil : $0 }
        if let entry {
            arrangeEntryCMD(cmd: cmd, entry: entry)
            return
        }

        if let setValCmd = cmd as? AMSSetValueCommand {
            // In an entry's form too: the value goes into the entry, and the
            // root message is what is saved and sent (EditMessageUtils.kt:
            // 1454-1481, CardManager.java:478-481).
            handle(ZinMessageSend.setValue(setValCmd, form: template, message: owningMessage,
                                           location: locationManager.currentFix, zinData: zinData))
        } else if let remoteCmd = cmd as? AMSRemoteLoadCommand {
            performRemoteLoad(cmd: remoteCmd)
        } else if let linkCmd = cmd as? AMSLinkCommand {
            followLink(cmd: linkCmd)
        } else if let callCmd = cmd as? AMSCallCommand {
            placeCall(cmd: callCmd)
        } else if let locationCmd = cmd as? AMSLocationCommand {
            captureLocation(cmd: locationCmd)
        } else if let actionCmd = cmd as? AMSActionCommand {
            runActions(cmd: actionCmd)
        }

    }

    /// A command button drawn in a list-card entry's form, acting on the
    /// entry.
    private func arrangeEntryCMD(cmd: AMSCommand, entry: AMSTemplate) {
        if let setValCmd = cmd as? AMSSetValueCommand {
            handle(ZinMessageSend.setValue(setValCmd, form: template, target: entry, message: owningMessage,
                                           location: locationManager.currentFix, zinData: zinData))
        } else if cmd is AMSRemoteLoadCommand {
            ZinUrl.logglyLog(level: "warning", message: "[doCommandAction] remote load command ignored in list card entry")
        } else if cmd is AMSLinkCommand {
            ZinUrl.logglyLog(level: "warning", message: "[doCommandAction] link command ignored in list card entry")
        } else if let callCmd = cmd as? AMSCallCommand {
            placeCall(cmd: callCmd, in: entry)
        } else if let locationCmd = cmd as? AMSLocationCommand {
            captureLocation(cmd: locationCmd, in: entry)
        } else if let actionCmd = cmd as? AMSActionCommand {
            runActions(cmd: actionCmd, on: entry)
        }
    }

    /// Stamp the current position into the slot the command names.
    ///
    /// Android `CaptureLocationEvent` (EditMessageUtils.kt:439-450,
    /// 1173-1213): its progress, then "lat, lon" — or "unavailable" — put
    /// at the target, whatever holds it, and the progress hidden. Nothing
    /// waits for a fix and no value change is raised. Shared with the
    /// GEO_STAMP action through `ZinGeoStamp`.
    /// `record` is the entry whose button it is, when it is one's.
    private func captureLocation(cmd: AMSLocationCommand, in record: AMSTemplate? = nil) {
        remoteLoadingMessage = SystemEnums.DefaultStrings.GettingLocation
        let target = record ?? template
        // Written from its own pass, as Android's is from its location
        // thread once the progress is up.
        Task { @MainActor in
            ZinGeoStamp.stamp(into: cmd.targetMetaDataId, template: target, zinData: zinData)
            remoteLoadingMessage = nil
        }
    }

    /// Run an action command's actions in order.
    ///
    /// Android implements `TRIGGER_EVENT` and logs a warning for the others
    /// (`EditMessageUtils.doCommandAction`); this matches that deliberately, so
    /// a template can't behave one way on Android and another here. If the
    /// remaining actions are wanted they should land on both clients together.
    ///
    /// `record` is the entry whose button it is, when it is one's: its event
    /// is raised there, and climbs to the form showing and below it when the
    /// entry doesn't handle it (`jsEventHandler`).
    private func runActions(cmd: AMSActionCommand, on record: AMSTemplate? = nil) {
        let target = record ?? template
        for action in cmd.actions {
            switch action {
            case .triggerEvent:
                guard let eventName = cmd.eventName, eventName.isNotBlank() else {
                    ZinUrl.logglyLog(level: "warning", message: "Action command '\(cmd.label)' triggers an event with no name")
                    continue
                }
                // The card's commands, a list card's menu ones included,
                // are this form's: run on its data (#20). An entry's
                // button's run on the entry's.
                target.onJSnamed(eventName: eventName, zinData: zinData, displayed: template)
            case .setValue, .sendMsg, .sendPartialMsg, .phoneCall, .validateAll, .validateCurrentCard:
                ZinUrl.logglyLog(level: "warning", message: "Unhandled action type \(action) on command '\(cmd.label)'")
            }
        }
    }

    /// Follow a link command: move to another card, or open the linked
    /// template's sub-form.
    ///
    /// Mirrors `processLinkCommand` in the Android client — validate first when
    /// the command asks for it, resolve the target (a conditional link takes
    /// the first branch whose condition holds), navigate, then fire any JS
    /// listening for the link.
    private func followLink(cmd: AMSLinkCommand) {

        let card = template.cardWithId(cardIndex)
        if cmd.validateCurrentCard,
           let report = ZinMessageSend.linkValidation(from: card, form: template, zinData: zinData) {
            validationFailed(report)
            return
        }

        var rebuilds = false
        switch ZinTemplateLinks.target(of: cmd, form: template, currentCard: card) {
        case .none:
            // No branch holding is not an error: Android navigates nowhere
            // and still fires the link event, which is the server's
            // configuration showing through.
            break
        case .card(let targetCardId):
            rebuilds = moveToCard(targetCardId)
        case .template(let templateId, let key):
            rebuilds = !openLinkedForm(templateId: templateId, at: key, from: card)
        }

        // Fired whether or not the target resolved, on this form — Android
        // posts NavigateFromCardLinkEvent outside the branch that navigates,
        // and runs it before the navigation and the render, which wait for
        // the main thread (EditMessageUtils.kt:1441; the select observer's
        // observeOn, :250-251). A move and a push land after it here too.
        template.onJSlink(dataId: cmd.dataId, zinData: zinData, displayed: template)
        if rebuilds { rebuildShownCard() }

    }

    /// Android's NavigateToTemplateEvent (EditMessageUtils.kt:389-394):
    /// `viewSiblingTemplate`, then the card showing is rendered — the
    /// sub-form's root card when it opened, otherwise this form's again,
    /// its result being ignored. The sub-form is a form of its own on the
    /// stack, with no message of its own (see `AMSTemplate.linkedForm`).
    /// Returns whether it opened.
    private func openLinkedForm(templateId: Int64, at key: Int, from card: AMSCard?) -> Bool {
        guard let sibling = template.linkedForm(templateId: templateId, at: key, zinData: zinData) else { return false }
        sibling.linkSourceListCard = card as? AMSListCard
        subFormReturn.opened(atDepth: zinData.path.count)
        zinData.path.append(Route.templatesDetail(sibling, nil))
        return true
    }

    /// A link's card move, as `ZinCardNavigation.linkMove` decides it. A
    /// move goes through onChange, which builds the card and, with tabs,
    /// runs TAB_NAVIGATION. Returns whether the card showing is to be built
    /// again instead, which the caller does.
    private func moveToCard(_ targetCardId: Int) -> Bool {
        let tabs = ZinCardNavigation.tabIds(in: template, held: heldTabs.map(\.cardId))
        switch ZinCardNavigation.linkMove(to: targetCardId, showing: cardIndex, in: template, tabs: tabs) {
        case .stay:
            return false
        case .move(let cardId):
            cardIndex = cardId
            return false
        case .rebuild:
            // `moveToCardWithId` pushes a card the form has, even the one
            // showing.
            if isPushedForm, template.cardWithId(targetCardId) != nil { subFormCards.append(targetCardId) }
            return true
        }
    }

    /// Build the card showing again, as `renderCurrentCardFragment` does
    /// when the stacks didn't move.
    private func rebuildShownCard() {
        template.retireLiveCards()
        renderShownCard()
        cardRebuilds += 1
    }

    /// Dial the number held where the call command points: Android's
    /// `placeCall` (EditMessageUtils.kt:1109-1124), "Call Failed" / "No
    /// number defined" only when there is none or it is blank; anything
    /// else is dialled (`ZinPhone.callURL`). A device that can't place
    /// calls does nothing at all, with no alert, as Android's command does
    /// without FEATURE_TELEPHONY (:1538-1542) — asked first, so not even
    /// the no-number alert shows there. iOS confirms the call itself (see
    /// ZinPhone), so no permission is needed.
    /// `record` is the entry whose button it is, when it is one's: the
    /// number is the entry's.
    private func placeCall(cmd: AMSCallCommand, in record: AMSTemplate? = nil) {
        guard Self.deviceCanCall else { return }
        guard let url = ZinPhone.callURL(from: Self.callNumber(at: cmd.dataId, in: record ?? template, zinData: zinData)) else {
            displayAlert(title: SystemEnums.DefaultStrings.CallFailedTitle, bodyTxt: SystemEnums.DefaultStrings.CallNoNumber)
            return
        }
        openURL(url) { accepted in
            // The dialer is an activity of its own on Android, and
            // EditMessage saves as it goes behind it. A number the phone
            // app won't take starts nothing and saves nothing, and says
            // nothing: Android's startActivity failure is only logged
            // (:1119-1122).
            if accepted { zinData.persistOpenMessage() }
        }
    }

    /// Whether this device places calls: something takes a `tel:` URL
    /// (declared in LSApplicationQueriesSchemes, as canOpenURL needs).
    /// Android's `hasFeature(FEATURE_TELEPHONY)`.
    static var deviceCanCall: Bool {
        guard let tel = URL(string: "tel:") else { return false }
        return UIApplication.shared.canOpenURL(tel)
    }

    /// The number held where a call command points: only a STRING, as
    /// Android reads the slot `as? AMSStringDataValue` (EditMessageUtils.kt:
    /// 1538-1543). A text field's value, a list field's id when its list has
    /// STRING ids, STRING metadata, or a STRING held or kept at an id nothing
    /// owns. A date's digits, a range's number, an INT id or a dynamic
    /// list's row — a MAP, whose columns run together would dial a number
    /// nobody entered — are no number.
    static func callNumber(at dataId: Int, in template: AMSTemplate, zinData: ZinData?) -> String? {
        if let list = template.fieldWithValueId(dataId) as? AMSListField, list.passthroughItem == nil {
            // Typed by its list, as the save types it.
            guard let id = list.wireIdentity(zinData: zinData), id.intValue == nil, !id.value.isEmpty else { return nil }
            return id.value
        }
        return template.storedString(atDataId: dataId)
    }

    /// Fetch data from the server for a remote-load command and fold it back
    /// into the form. One match merges silently; several offer a chooser.
    /// The button stays tappable and validates on tap, as on Android.
    private func performRemoteLoad(cmd: AMSRemoteLoadCommand) {

        if let report = ZinRemoteLoad.validationReport(for: cmd, form: template, zinData: zinData) {
            validationFailed(report)
            return
        }

        remoteLoadingMessage = ZinRemoteLoad.loadingText(for: cmd)

        Task {
            let outcome = await zinData.remoteLoad(template: template, command: cmd)
            remoteLoadingMessage = nil

            switch outcome {
            case .failure(let message):
                displayAlert(title: SystemEnums.DefaultStrings.ErrorTitle, bodyTxt: message)
            case .results(let response):
                if response.results.count == 1 {
                    applyRemoteData(response.results[0], attachments: response.attachments, cmd: cmd)
                } else {
                    // The card's views, and their observers, make way for
                    // the results there — for a choice of several; none at
                    // all shows nothing there (EditMessageUtils.kt:1128-1134).
                    if response.results.count > 1 { template.retireLiveCards() }
                    remoteLoadChoice = RemoteLoadChoice(command: cmd, results: response.results,
                                                        attachments: response.attachments)
                }
            }
        }
    }

    private func applyRemoteData(_ data: TranssendDictionary, attachments: [String: AMSAttachment], cmd: AMSRemoteLoadCommand) {
        ZinRemoteLoad.apply(data, attachments: attachments, command: cmd, form: template, zinData: zinData)
    }
    
    private func testWeird(){
        
        
        let zinJson = ZinJSON(template: template, zinData: zinData)
        zinJson.validate()
    
        
    }
    
    private func displayAlert(title: String, bodyTxt: String){
        alertTxt = title
        alertStr = bodyTxt
        showingAlert = true
    }
    
    /// Android `CardManager.replyToCurrentMessage`: a new message on the same
    /// template, seeded with defaults then the original's data, carrying the
    /// original's id as `replyToId` and its token. Opened in place of the
    /// read-only original; the load puts the defaults under the original's
    /// items and raises REPLY_TO_MSG. From a sub-form it is the message's
    /// reply, on the message's template.
    @discardableResult
    private func startReply() -> Bool {
        guard let original = owningMessage, let fresh = zinData.templateFor(numericId: original.numericTemplateId) else { return false }
        fresh.creation = .reply
        let reply = ZinMessage(externalId: UUID().uuidString.lowercased(),
                               numericTemplateId: original.numericTemplateId,
                               token: original.token,
                               status: .newMessage)
        reply.items = original.items
        // The bytes behind the items it copies, its own copy of them: a
        // received signature shows and goes back with the reply.
        reply.copyAttachments(forReplyTo: original)
        reply.replyToId = original.externalId
        reply.messageDate = Date()
        // In the original's place: its baseline and clock end with it.
        closeMessageForms()
        zinData.path.append(Route.templatesDetail(fresh, reply))
        return true
    }

    /// Android `CardManager.resendCurrentMessage`: an editable duplicate with
    /// the resend flag, `resendOfId` and the same token (and reply link). Its
    /// data is the original's as it is, and it raises CREATE_MSG, not
    /// REPLY_TO_MSG, reply link or not (EditMessageUtils.kt:1321-1325).
    private func startResend() {
        guard let original = owningMessage, let fresh = zinData.templateFor(numericId: original.numericTemplateId) else { return }
        fresh.creation = .resend
        let duplicate = ZinMessage(externalId: UUID().uuidString.lowercased(),
                                   numericTemplateId: original.numericTemplateId,
                                   token: original.token,
                                   status: .newMessage)
        duplicate.items = original.items
        // The attachments too, uploaded again under the duplicate's own id,
        // as Android's resend marks them PENDING (CardManager.java:141-146).
        duplicate.copyAttachments(forResendOf: original)
        duplicate.replyToId = original.replyToId
        duplicate.wasResent = true
        duplicate.resendOfId = original.externalId
        duplicate.messageDate = Date()
        closeMessageForms()
        zinData.path.append(Route.templatesDetail(fresh, duplicate))
    }

}


/// A form's moves between its cards, apart from the screen so they can be
/// checked on their own.
@MainActor
enum ZinCardNavigation {

    /// What a link to a card does.
    enum LinkMove: Equatable {
        /// Nothing: no tab to select, or the tab showing.
        case stay
        case move(Int)
        /// The card showing is built again.
        case rebuild
    }

    /// Android's NavigateToCardEvent (EditMessageUtils.kt:371-388). With
    /// tabs it selects the target's tab, so only a card with one — visible,
    /// and not an embeddable list card — can be reached, and selecting the
    /// tab already selected changes nothing. Without tabs any card of the
    /// form, an embeddable one too, is moved to and built; a link to the
    /// card showing builds it again, and so does one to a card the form
    /// doesn't have, `moveToCardWithId` failing and the render reading the
    /// current card.
    /// `tabs` is the bar's cards (`tabIds`), those showing now when not
    /// given.
    static func linkMove(to target: Int, showing current: Int, in template: AMSTemplate,
                         tabs: [Int]? = nil) -> LinkMove {
        if template.settings.showCardsAsTabs {
            let tabs = tabs ?? template.tabCards().map(\.cardId)
            guard tabs.contains(target), target != current else { return .stay }
            return .move(target)
        }
        guard template.cardWithId(target) != nil, target != current else { return .rebuild }
        return .move(target)
    }

    /// The cards the tab bar lists: the displayable ones showing now — or,
    /// when a change has left none showing, the ones it listed last. Android
    /// rebuilds its tabs on a change only when some card is left showing
    /// (EditMessageUtils.kt:173-176), so the old tabs stay up, and a link
    /// selects among them. `held` is the last list that had any.
    static func tabIds(in template: AMSTemplate, held: [Int]) -> [Int] {
        let showing = template.tabCards().map(\.cardId)
        return showing.isEmpty ? held : showing
    }

    /// A tab as the bar lists it.
    struct Tab: Equatable {
        let cardId: Int
        let title: String
    }

    /// The tabs `tabIds` lists, titled: the cards showing now by their
    /// titles as they stand, or the held tabs with the titles they had.
    /// Android's held TabLayout keeps its tabs' text as `setupTabs` last
    /// set it (EditMessageUtils.kt:76-104, 173-176), whatever the data its
    /// title templates read has become since.
    static func tabs(in template: AMSTemplate, held: [Tab], zinData: ZinData?) -> [Tab] {
        let showing = template.tabCards()
        guard !showing.isEmpty else { return held }
        return zip(showing, template.tabTitles(of: showing, zinData: zinData)).map { Tab(cardId: $0.cardId, title: $1) }
    }

    /// Whether arriving at a card runs TAB_NAVIGATION for it: only a tab
    /// change — a pick, or a link selecting a tab — in a template showing
    /// tabs, as only a non-initial TabSelectedEvent raises
    /// DidNavigateToCardEvent (EditMessageUtils.kt:357-368). The card a form
    /// opens on, its root card again for another message, and any move in a
    /// template without tabs raise none (:181-183, 380-387).
    static func raisesTabNavigation(in template: AMSTemplate, programmatic: Bool) -> Bool {
        template.settings.showCardsAsTabs && !programmatic
    }
}

/// A link command's steps apart from the screen, so they can be driven on
/// their own: `processLinkCommand`'s target (EditMessageUtils.kt:1406-1452)
/// and a linked sub-form's Back (EditMessage.java:273-321).
@MainActor
enum ZinTemplateLinks {

    /// Where every direct template link keeps its sub-form's data: Android's
    /// never-set `targetCardId` (see `target(of:form:currentCard:)`).
    nonisolated static let directLinkKey = 0

    /// Where a link goes.
    enum Target: Equatable {
        /// Nowhere: no conditional branch holds.
        case none
        case card(Int)
        /// The linked template's sub-form, whose data sits at `key` in the
        /// form the link is on.
        case template(id: Int64, key: Int)
    }

    /// A card link's card; a template link's template, its data at key 0;
    /// a conditional link's first branch that holds on the card showing, a
    /// template branch's data at the branch's dataId. The link's own dataId
    /// is only the LINK_NAVIGATION event's (EditMessageUtils.kt:1441).
    ///
    /// Key 0 is Android's: its direct link passes `targetCardId`, which the
    /// TEMPLATE constructor never sets (AMSLinkCommand.java:40-45,
    /// EditMessageUtils.kt:1425, 389-390), so every direct link in a form
    /// shares the one MAP at 0, whatever template it opens — and a message
    /// from an Android device carries its sub-form there.
    static func target(of cmd: AMSLinkCommand, form: AMSTemplate, currentCard: AMSCard?) -> Target {
        switch cmd.type {
        case .card:
            return cmd.targetCardId.map { .card($0) } ?? .none
        case .template:
            // Matches Android (key 0). The gateway maps the sub-form's MAP
            // by the link's own id (`LinkCommandDataElement(lc.getDataId)`,
            // AMS DataElements.scala:85), not 0: to be investigated with the
            // server team, and changed on both clients together if they
            // settle it.
            return cmd.targetTemplateId.map { .template(id: Int64($0), key: directLinkKey) } ?? .none
        case .conditional:
            guard let branch = cmd.conditionals?.first(where: {
                ZinSetUp.linkConditionMet($0, temp: form, currentCard: currentCard)
            }) else { return .none }
            switch branch.type {
            case .card:
                return branch.targetCardId.map { .card($0) } ?? .none
            case .template:
                guard let id = branch.targetTemplateId, let key = branch.targetDataId else { return .none }
                return .template(id: Int64(id), key: key)
            case .conditional:
                return .none
            }
        }
    }

    /// The list card below a pushed form's current card, when there is one,
    /// so its Back checks the form first: Android's `isCardRootForListEntry`
    /// / `previousListCard` (CardManager.java:333-352). The form is a linked
    /// sub-form or a list-card entry's. `cards` is its part of the card
    /// stack, its root card first, and below that sits the card it was
    /// opened from (`linkSourceListCard`): the list card a sub-form's link
    /// was on, or the one whose screen opened an entry — a list card, so an
    /// entry left from its root card is checked. Android finds the current
    /// card by its first place in the stack (`indexOf`, :341), so back on
    /// the root card — however it got there again — the card below is that
    /// one, or none. On any other card, a tab picked or a link followed, it
    /// is the form's card first pushed before it, which may be one of the
    /// form's own list cards. Nil for any other form.
    static func checksOnLeaving(_ form: AMSTemplate, cards: [Int]) -> AMSListCard? {
        guard form.isSibling || form.parentListCard != nil else { return nil }
        guard let current = cards.last, let first = cards.firstIndex(of: current), first > 0 else {
            return form.linkSourceListCard
        }
        return form.cardWithId(cards[first - 1]) as? AMSListCard
    }

    /// Whether a validation dialog on this form offers Ignore, which leaves
    /// it: `isCardRootForListEntry && isEditable && previousListCard()
    /// .allowValidationIgnore` (EditMessageUtils.kt:1076-1085), for any
    /// ValidationFailedEvent — leaving, a set-value, a link's or a remote
    /// load's check.
    static func offersIgnore(_ form: AMSTemplate, cards: [Int]) -> Bool {
        form.messageEditable && checksOnLeaving(form, cards: cards)?.allowValidationIgnore == true
    }

    /// Android `processMoveBackEvent` (EditMessageUtils.kt:1019-1074) for a
    /// sub-form or a list-card entry's form: on an editable message, the
    /// form's own performDone — its changes raised as one value change, by
    /// the entry rule on the form showing — then its own JS
    /// performValidation and its standard check, the JS message first and
    /// the standard report after a blank line. Nil when it may be left,
    /// which a message that isn't editable always may; otherwise the
    /// report, empty when JS failed it with nothing to say.
    static func leavingReport(_ form: AMSTemplate, zinData: ZinData?) -> String? {
        guard form.messageEditable else { return nil }
        let changed = ZinJSON(template: form, zinData: zinData).done()
        form.dispatchValueChanges(changed, zinData: zinData, displayed: form)
        var valid = true
        var report = ""
        let (jsPass, jsMessage) = ZinJSON(template: form, zinData: zinData).validate()
        if !jsPass {
            valid = false
            if jsMessage.isNotBlank() { report = jsMessage }
        }
        if !form.isDataValid(zinData: zinData) {
            valid = false
            if !report.isEmpty { report += "\n\n" }
            report += form.validationErrors(zinData: zinData)
        }
        return valid ? nil : report
    }
}

/// Android's tab bar (`configureTabs`, EditMessageUtils.kt:73-187): a tab for
/// each displayable card showing now, titled by its title template. A view
/// of its own, so the data its titles and visibility read re-render the bar
/// alone as it changes, as Android rebuilds its tabs on a change to any id
/// they read.
private struct ZinCardTabs: View {

    let template: AMSTemplate
    @Binding var cardIndex: Int
    @Binding var heldTabs: [ZinCardNavigation.Tab]
    @Environment(ZinData.self) private var zinData

    var body: some View {
        let showing = ZinCardNavigation.tabs(in: template, held: [], zinData: zinData)
        let tabs = showing.isEmpty ? heldTabs : showing
        // The card showing keeps its title though its tab has gone.
        let currentTitle = template.cardWithId(cardIndex).map { card in
            tabs.first { $0.cardId == card.cardId }?.title
                ?? template.tabTitles(of: [card], zinData: zinData)[0]
        }

        Menu {
            Picker("Selection", selection: $cardIndex) {
                ForEach(tabs, id: \.cardId) { tab in
                    Text(tab.title).tag(tab.cardId)
                }
            }
        } label: {
            HStack {
                Text(currentTitle ?? "Unknown Card Name").padding(.leading, 15)
                Spacer()
                Image(systemName: "chevron.down.circle").padding(.trailing, 15).padding(.vertical, 5)
            }
            .frame(maxWidth: .infinity)
            .background(ZinColors.blue)
                    .foregroundColor(.white)
                    .cornerRadius(7)
                    .padding(.horizontal)
        }
        // What the bar last listed with a card in it, as it was titled.
        .onChange(of: showing, initial: true) { _, tabs in
            if !tabs.isEmpty { heldTabs = tabs }
        }
    }
}

/// A message form's send paths, apart from the screen so they can be driven
/// on their own: Android's `processSetValueAndSendCommand`,
/// `processSendMessageEvent` and `processPartialSendMessageEvent`
/// (EditMessageUtils.kt:928-1000, 1454-1481). `form` is the form on top —
/// the message's own template, an entry's or a linked sub-form's — and the
/// message is the root's whichever it is, as `cm.currentMessage()` is.
@MainActor
enum ZinMessageSend {

    /// What the screen does next.
    enum Outcome: Equatable {
        /// Android's ValidationFailedEvent: the report, under "Validation
        /// Error"; the form stays, and nothing more is sent.
        case invalid(String)
        /// No request could be built, so nothing was queued.
        case unsendable
        /// Queued: the form closes (DidSendMessage → returnToMessageList).
        case sent
        /// The form stays: a partial send's copy went, or there is no
        /// message behind the form to save or send.
        case stayed
    }

    /// Which of the message's own actions a form offers: Android's
    /// `CardManager.show*Command` (CardManager.java:372-419). Only on the
    /// message's own form (`isRootTemplate` / `currentForm().isRoot()`): an
    /// entry's form is pushed with no message, and offers its card's
    /// commands alone.
    ///
    /// A linked sub-form never offers Send or Save Draft — `isRootTemplate`
    /// needs the form stack to hold one form (:623-626) — and offers Reply,
    /// Resend and Retry, for the message it is part of, only when the linked
    /// template is itself a root template, as those test `currentForm()
    /// .isRoot()` and its settings with the message's status (:372-389).
    struct MessageActions: Equatable {
        /// `showSendCommand`: an editable message, or one waiting in the
        /// outbox (`isOutbox`, queued online or not), always labelled Send
        /// (strings.xml:458).
        var send = false
        /// `showSaveToDraftsCommand`: an editable message.
        var saveDraft = false
        /// `showReplyCommand`: a received message whose template allows it.
        var reply = false
        /// `showResendCommand`: SENT, SENT_FAILED or SENDING (:377-384).
        var resend = false
        /// `showRetrySendCommand`: Retry and Retry Skipping Attachments, on
        /// a message the queue gave up on (:386-389).
        var retry = false

        init(form: AMSTemplate, message: ZinMessage?, card: AMSCard?) {
            guard let message else { return }
            // Each asks that the form on top be a root template first: Send
            // and Save Draft through `isRootTemplate` (CardManager.java:
            // 623-626), Reply, Resend and Retry directly (:372-389). A
            // message on a template that isn't one — a sub-form's, or its
            // own — offers none.
            guard form.root else { return }
            if form.isSibling {
                offerMessageRecovery(form: form, message: message)
                return
            }
            guard form.parentTemplate == nil else { return }
            let isOutbox = message.sendState == .queued || message.sendState == .offlineQueued
            // Send and Save Draft are per card only where the template allows
            // advanced options; otherwise the root card carries them. Reading
            // the card's flags unconditionally hid Send on every template
            // that never configured them (CardManager.java:393-419).
            let advanced = form.settings.advancedOptionsAllowed
            if let card {
                send = (form.messageEditable || isOutbox) && (advanced ? card.showSendCommand : card.root)
                saveDraft = form.messageEditable && (advanced ? card.showSaveDraftCommand : card.root)
            }
            offerMessageRecovery(form: form, message: message)
        }

        /// Reply, Resend and Retry: the form's own settings, the message's
        /// status (a sub-form holds its message's, `inheritMessageState`).
        private mutating func offerMessageRecovery(form: AMSTemplate, message: ZinMessage) {
            reply = form.androidStatus == .in && form.settings.replyAllowed
            resend = form.settings.resendAllowed
                && (form.androidStatus == .sent || message.sendState == .failed || message.sendState == .sending)
            retry = message.sendState == .failed
        }
    }

    /// Android `processSetValueAndSendCommand`, in its order: the standard
    /// check of the form on top when the command asks, and nothing written
    /// if it fails (:1456-1458, 1471-1479); the STRING put; `saveMessage()`;
    /// the "set value cmd" value change, run now so what its JS writes is in
    /// what goes (:1466, processEvent 711-819); then a full send, validated
    /// again as any Send is, or a partial one, not validated at all.
    ///
    /// `target` is the record whose form drew the button: the form showing,
    /// or a list-card entry drawn in it, whose button writes into the entry
    /// while the checks and the send stay the form's (`target`,
    /// EditMessageUtils.kt:1456-1469 on GRADLE_9_CHILDLISTS 86e7dd0d).
    static func setValue(_ cmd: AMSSetValueCommand, form: AMSTemplate, target: AMSTemplate? = nil,
                         message: ZinMessage?, location: CLLocation?, zinData: ZinData) -> Outcome {
        if cmd.validateOnSend, !form.isDataValid(zinData: zinData) {
            return .invalid(form.validationErrors(zinData: zinData))
        }
        let written = target ?? form
        written.putString(cmd.value, atDataId: cmd.dataId, zinData: zinData)
        let root = form.messageRoot
        if let message {
            saveDraft(root: root, message: message, zinData: zinData)
        }
        // Raised on the record written, by the entry rule from the form
        // showing: an entry's form runs its own actions, in its scope.
        // Marked as it runs, so the view reporting the write stays silent.
        written.valueWrittenByCode(dataId: cmd.dataId, zinData: zinData, displayed: form)
        guard let message else { return .stayed }
        if cmd.sendFullMessage {
            if let report = sendValidation(form: form, zinData: zinData) { return .invalid(report) }
            return sendFull(root: root, message: message, location: location, zinData: zinData)
        }
        return sendPartialCopy(root: root, message: message, location: location, zinData: zinData)
    }

    /// Android `saveMessage()` (CardManager.java:433-446, 461-463): a DRAFT
    /// save, of an editable message only — a received, queued or sent one is
    /// left as it is. The form's status rules see the draft it now is.
    static func saveDraft(root: AMSTemplate, message: ZinMessage, zinData: ZinData) {
        guard root.messageEditable else { return }
        message.saveDraftItems(template: root, zinData: zinData)
        zinData.safeDraft(message: message)
        root.adoptStatus(of: message)
        // Android's save ends in `update()`, which resets the checksum
        // (AMSMessage.java:350-357): a set-value command's save leaves
        // nothing to ask about on the way out, though the form stays open.
        zinData.openMessage?.didSave(message)
    }

    /// `processSendMessageEvent`'s checks (EditMessageUtils.kt:928-984): the
    /// root's performDone, whose changes raise their value change, and its
    /// JS performValidation — on the root's data whichever form is on top —
    /// then the standard check of the form on top (`isDataValidForForm` and
    /// `invalidErrorMsg` read currentForm and currentData, CardManager.java
    /// :478-481). Nil when the message may go; otherwise the report, the JS
    /// message first and the standard one after a blank line — the standard
    /// one whenever either check failed, as Android builds it (:971-979).
    static func sendValidation(form: AMSTemplate, zinData: ZinData?) -> String? {
        let root = form.messageRoot
        let changed = ZinJSON(template: root, zinData: zinData).done()
        // The root's changes on the root's data, whichever form is on top:
        // the root is where they happened.
        root.dispatchValueChanges(changed, zinData: zinData, displayed: root)
        var report = ""
        let (jsPass, jsMessage) = ZinJSON(template: root, zinData: zinData).validate()
        if !jsPass, jsMessage.isNotBlank() {
            report = jsMessage
        }
        // `valid && isDataValidForForm`: a JS failure skips the standard check.
        guard !jsPass || !form.isDataValid(zinData: zinData) else { return nil }
        if !report.isEmpty { report += "\n\n" }
        return report + form.validationErrors(zinData: zinData)
    }

    /// Android `processLinkCommand`'s `validateCurrentCard` (EditMessageUtils.kt
    /// :1406-1419, 1443-1450): a form card's own fields, hidden
    /// VALIDATION_ALWAYS ones included, and every list card; the report is
    /// that card's section and the list-card lines. Any other card — a list
    /// card the link sits on — passes. Nil when the link may go.
    static func linkValidation(from card: AMSCard?, form: AMSTemplate, zinData: ZinData?) -> String? {
        guard let formCard = card as? AMSFormCard,
              !form.isDataValid(onlyCard: formCard, zinData: zinData) else { return nil }
        return form.validationErrors(onlyCard: formCard, checkOnlyIfVisible: false, zinData: zinData)
    }

    /// Send the root message whole, validation already passed.
    ///
    /// One already in the outbox goes as it is, now: Android's OUTBOX
    /// persist is a no-op for a message that isn't editable, and its job
    /// sends what is stored (CardManager.java:433-446, 465-466). So does one
    /// being sent this moment (SENDING, which Android's job also takes,
    /// MessageSenderExtensions.kt:237-238): saving into it and queueing it
    /// again would swap its request mid-flight, and the send already under
    /// way would then settle the message as sent and drop the new request.
    /// An editable one is saved and queued under a new id; a message this
    /// device already sent in full is being sent again, so it records which
    /// message it replaces *before* the new id is minted, or the link back
    /// to the original — and to the attachments stored under its id — is
    /// lost (Android `resendCurrentMessage`). No CREATE_MSG here: a send
    /// raises none (processSendMessageEvent).
    ///
    /// A received, sent or failed message reaches here only through a
    /// set-value command, and nothing is saved or sent, yet the form closes
    /// as though it had gone, as Android's does (Mike, 2026-09-29: "as per
    /// Android"). Its OUTBOX persist is a no-op for a message that isn't
    /// editable (CardManager.java:433-446, 465-466), and the job it then
    /// schedules sends only an OUTBOX or SENDING message
    /// (MessageSenderExtensions.kt:237-238), so the value the command wrote
    /// stays in the form alone, which DidSendMessage closes
    /// (EditMessageUtils.kt:1311-1314). The id, status and stored data are
    /// the message's as they were.
    static func sendFull(root: AMSTemplate, message: ZinMessage,
                         location: CLLocation?, zinData: ZinData) -> Outcome {
        if !root.messageEditable {
            if [.queued, .offlineQueued, .sending].contains(message.sendState) {
                zinData.sendNow(message)
            }
            return .sent
        }
        let attachments = message.saveItems(template: root, zinData: zinData)
        let previous = (id: message.externalId, resendOfId: message.resendOfId, wasResent: message.wasResent)
        if message.fullySent {
            message.resendOfId = message.externalId
            message.wasResent = true
        }
        message.externalId = UUID().uuidString.lowercased()
        guard let postData = TranssendSwiftProtoIO.postMessageRequest(forMessage: message, withAttachments: attachments,
                                                                      withLocation: messageLocation(root: root, fix: location),
                                                                      inS3Region: "us-east-1", inS3Bucket: "ioamsattachments") else {
            message.externalId = previous.id
            message.resendOfId = previous.resendOfId
            message.wasResent = previous.wasResent
            return .unsendable
        }
        // The request posts the labels; the message holds the indices until
        // the post, as Android's OUTBOX and SENDING saves do.
        message.holdUnpostedItems(of: root, zinData: zinData)
        // Persist a self-contained copy of the attachments so the queued send
        // survives offline / relaunch. A server's signature isn't among
        // them: it went into the request itself, and the message keeps it.
        let queued = message.queueForSend(attachments)
        // Queued and back at once — the message sends in the background and
        // retries on reconnect.
        zinData.enqueueMessage(message, requestData: postData, attachments: queued, fullSend: true)
        // The form reads as the outbox message it now is, so nothing on the
        // way out — this form's exit, or the root's below an entry — saves
        // the queued message again (Android sends once, then returns to the
        // list with no further save).
        root.adoptStatus(of: message)
        return .sent
    }

    /// The position a message goes with: the device's fix, only for a
    /// template that asks for it (`captureLocation`), as Android's sender
    /// stamps one only then (MessageSenderExtensions.kt:407-434). The
    /// message's template is the root's, whichever form sends it.
    static func messageLocation(root: AMSTemplate, fix: CLLocation?) -> CLLocation? {
        root.settings.captureLocation ? fix : nil
    }

    /// Android `createPartialMessage` (CardManager.java:448-458,
    /// AMSMessage.java:120-137): a new message with its own id, the root's
    /// data as it is now, the same token and reply link, and nothing else —
    /// no resend flags — queued as a partial send. The message itself is
    /// untouched, its id, status and send state included, and the form stays
    /// open on it.
    static func sendPartialCopy(root: AMSTemplate, message: ZinMessage,
                                location: CLLocation?, zinData: ZinData) -> Outcome {
        let copy = ZinMessage(externalId: UUID().uuidString.lowercased(),
                              numericTemplateId: message.numericTemplateId,
                              token: message.token,
                              status: .newMessage)
        copy.isPartialCopy = true
        copy.replyToId = message.replyToId
        copy.messageDate = Date()
        let attachments = copy.saveItems(template: root, zinData: zinData)
        guard let postData = TranssendSwiftProtoIO.postMessageRequest(forMessage: copy, withAttachments: attachments,
                                                                      withLocation: messageLocation(root: root, fix: location),
                                                                      inS3Region: "us-east-1", inS3Bucket: "ioamsattachments") else {
            return .unsendable
        }
        // As a full send's (`holdUnpostedItems`).
        copy.holdUnpostedItems(of: root, zinData: zinData)
        // Keyed to the copy's id in S3, as its own send uploads them.
        let queued = copy.queueForSend(attachments)
        zinData.enqueueMessage(copy, requestData: postData, attachments: queued, fullSend: false)
        return .stayed
    }
}

/// A root message form's open message, and the saves Android's EditMessage
/// makes of it apart from Send and Save Draft: the change baseline
/// (`AMSMessage.resetChecksum` / `hasChanges`, AMSMessage.java:531-548), the
/// two-minute auto-save clock (GroundhogClock, EditMessage.java:1028-1043)
/// and the draft save whenever the form is covered or backgrounded
/// (onSaveInstanceState, :471-476), when its list cards' search and sort go
/// too (onStop, :420-428).
///
/// Held in the form's state, so it lasts as long as the form is on the stack
/// — through list-card entries pushed over it, which Android shows inside
/// the same activity — and registered on ZinData for the saves that start
/// elsewhere. Not main-actor isolated as a whole, so its deinit can stop the
/// clock when SwiftUI lets the state go.
final class ZinOpenMessage {

    private(set) var template: AMSTemplate?
    private(set) var message: ZinMessage?
    private weak var zinData: ZinData?
    /// The message's data as the form loaded it, or as it last saved it:
    /// Android's `originalChecksum`. Nil when it couldn't be taken, which
    /// counts as changed, as a failed checksum does there.
    private var baseline: Data?
    private var clock: Task<Void, Never>?

    /// Take up a message the form has just loaded. The baseline is the data
    /// as loaded, before the card renders and puts its defaults — Android
    /// resets its checksum in viewMessage, before any view is built
    /// (CardManager.java:166-173) — so those defaults read as changes, as
    /// they do there. The clock starts only when auto-save is on as the
    /// message opens (`startAlarmClockIfAllowed`).
    @MainActor
    func begin(template: AMSTemplate, message: ZinMessage, zinData: ZinData) {
        end()
        self.template = template
        self.message = message
        self.zinData = zinData
        resetBaseline()
        zinData.register(self)
        if ZinSettings.autoSave { startClock() }
    }

    /// The form showing again, back from an entry or from a message opened
    /// over it. The clock isn't started again: Android's starts only when
    /// the activity is created.
    @MainActor
    func resume(message: ZinMessage?, zinData: ZinData) {
        guard let current = self.message, current === message else { return }
        zinData.register(self)
    }

    /// The form is leaving: exit, Send, Save Draft, or anything that clears
    /// the stack. Nothing is saved.
    @MainActor
    func end() {
        stopClock()
        zinData?.unregister(self)
        template = nil
        message = nil
        baseline = nil
    }

    /// What Back on the message's own form does.
    enum Exit: Equatable {
        /// Ask first, under this title; Ok leaves with nothing saved.
        case confirm(String)
        /// Save the draft and go back to the message list.
        case saveAndClose
        /// Close, saving nothing.
        case close
    }

    /// Android's back on the message's own form (EditMessage.java:257-331):
    /// a message never saved asks "Discard Unsaved Message?" — auto-save or
    /// not — and Ok leaves it unsaved; an editable one with changes is saved
    /// and closed when auto-save is on, and otherwise asks "Discard Unsaved
    /// Changes?"; anything else just closes. Whichever card is showing:
    /// Android's back from a non-root card of the root form pops the whole
    /// form stack and then reads the card it emptied, which fails
    /// (CardManager.java:656-685, EditMessage.java:323-327).
    @MainActor
    func exit() -> Exit {
        guard let template, let message else { return .close }
        if message.modelContext == nil {
            return .confirm(SystemEnums.DefaultStrings.DiscardMessageTitle)
        }
        guard template.messageEditable, hasChanges() else { return .close }
        return ZinSettings.autoSave ? .saveAndClose : .confirm(SystemEnums.DefaultStrings.DiscardChangesTitle)
    }

    /// Android `hasChanges`: the data differs from the baseline. A NEW
    /// message always has, its checksum starting at 0 (AMSMessage.java:79).
    @MainActor
    func hasChanges() -> Bool {
        guard let template else { return false }
        if template.androidStatus == .new { return true }
        guard let baseline, let now = snapshot() else { return true }
        return now != baseline
    }

    /// Android `cm().saveMessage()` from onSaveInstanceState: the clock
    /// stops for good, and an editable message is saved as a DRAFT with its
    /// status and baseline following (`persistUnsentMessageWithStatus`,
    /// CardManager.java:434-446, 461-463). A NEW one is inserted, and is a
    /// draft from then on.
    @MainActor
    func persist() {
        stopClock()
        // onStop, whatever the message's state (EditMessage.java:420-428).
        template?.messageRoot.dropListCardStatesOnStop()
        guard let template, let message, let zinData,
              !message.isDeleted, !zinData.isAwaitingDeletion(message) else { return }
        guard template.messageEditable else { return }
        ZinMessageSend.saveDraft(root: template, message: message, zinData: zinData)
        resetBaseline()
    }

    /// One tick of the clock (`saveChangeIfAllowed`, EditMessage.java:
    /// 1039-1043): with auto-save still on and something changed, the
    /// draft is saved and the form goes back to the message list
    /// (SaveDraftEvent(true) → DidSaveDraft → returnToMessageList,
    /// EditMessageUtils.kt:1002-1005, 1315-1317, 1400-1404).
    @MainActor
    func tick() {
        guard let template, let message, let zinData,
              !message.isDeleted, !zinData.isAwaitingDeletion(message) else { return }
        guard ZinSettings.autoSave, template.messageEditable, hasChanges() else { return }
        ZinMessageSend.saveDraft(root: template, message: message, zinData: zinData)
        resetBaseline()
        zinData.backToRoot()
    }

    /// A save of this message made outside the form's own exits — a
    /// set-value command's `saveMessage()` — which moves the baseline as
    /// any Android save does. A save of any other message leaves it.
    @MainActor
    func didSave(_ saved: ZinMessage) {
        guard let message, message === saved else { return }
        resetBaseline()
    }

    /// Whether the clock is running.
    var isClockRunning: Bool { clock != nil }

    @MainActor
    private func resetBaseline() {
        baseline = snapshot()
    }

    /// The message's data as a save would write it, attachments by uuid
    /// and not their bytes, in a form two can be compared in.
    @MainActor
    private func snapshot() -> Data? {
        guard let template else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "+inf",
                                                                      negativeInfinity: "-inf", nan: "nan")
        return try? encoder.encode(ZinMessage.record(of: template, zinData: zinData))
    }

    @MainActor
    private func startClock() {
        stopClock()
        let interval = SystemEnums.Settings.autoSaveInterval
        clock = Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
    }

    private func stopClock() {
        clock?.cancel()
        clock = nil
    }

    deinit {
        clock?.cancel()
    }
}

/// A remote-load command's steps apart from the screen, so they can be
/// driven on their own: Android's `PerformRemoteLoadEvent`, `DoRemoteLoad`
/// and `mergeRemoteLoadResult` (EditMessageUtils.kt:1146-1156, 1250-1262,
/// 1365-1384). `form` is the form on top, whose data is posted and merged
/// into, as `cm.currentForm()` / `cm.currentData()` are.
@MainActor
enum ZinRemoteLoad {

    /// The check before anything is posted, or nil to go ahead. Only a
    /// command that lists required ids is checked, and then as Android's
    /// `isDataValidForForm(allFields, requiredDataIds)` does
    /// (CardManager.java:483-544): the listed fields must hold a valid
    /// value, every other field's own extra validation still applies,
    /// hidden or not, list cards are checked, and metadata never is. The
    /// report is `invalidErrorMsg(…, checkOnlyIfVisible: true,
    /// requiredDataIds)` (AMSUI.kt:639-720), for the "Validation Error"
    /// dialog.
    static func validationReport(for cmd: AMSRemoteLoadCommand, form: AMSTemplate, zinData: ZinData?) -> String? {
        guard let required = cmd.requiredDataIds, !required.isEmpty else { return nil }
        let ids = required.sorted()
        guard !form.isDataValid(requiredDataIds: ids, zinData: zinData) else { return nil }
        return form.validationErrors(checkOnlyIfVisible: true, requiredDataIds: ids, zinData: zinData)
    }

    /// The progress text: the command's, else "Loading" for none or a
    /// blank one (:1374-1378).
    static func loadingText(for cmd: AMSRemoteLoadCommand) -> String {
        cmd.loadingMessage.flatMap { $0.isNotBlank() ? $0 : nil } ?? SystemEnums.DefaultStrings.RemoteLoadLoading
    }

    /// A record chosen, or the only one: `putAll` into the form's data,
    /// then one value change for every key it carried — each key's
    /// actions, however many listen, in one scope — and the visibility
    /// pass, then REMOTE_LOAD for the command's dataId
    /// (MergedRemoteLoadResultEvent). The views only show the new values;
    /// the merge marked its writes so their onChange runs nothing again.
    static func apply(_ record: TranssendDictionary, attachments: [String: AMSAttachment],
                      command: AMSRemoteLoadCommand, form: AMSTemplate, zinData: ZinData?) {
        form.mergeRemoteData(record, attachments: attachments, zinData: zinData, displayed: form)
        form.dispatchValueChanges(record.dict.keys.sorted(), zinData: zinData, displayed: form)
        form.onJSremoteLoad(dataId: command.dataId, zinData: zinData, displayed: form)
    }
}
