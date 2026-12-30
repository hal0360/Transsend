import Foundation
import SwiftUI
import SwiftData

protocol AMSDataElement {
    var dataId: Int { get }
    var key: String { get }
}

protocol AMSSummaryTemplateItem {}

struct AMSStringSummaryTemplateItem: AMSSummaryTemplateItem {
    let part: String
}

struct AMSDataSummaryTemplateItem: AMSSummaryTemplateItem {
    let dataId: Int
}

struct AMSDataArraySummaryTemplateItem: AMSSummaryTemplateItem {
    let dataIds: [Int]
}

struct AMSTemplateSettings {
    let advancedOptionsAllowed: Bool
    let replyAllowed: Bool
    let autoDeleteReply: Bool
    let resendAllowed: Bool
    let captureLocation: Bool
    let showCardsAsTabs: Bool
    let autoReply: Bool
}

@Observable
class AMSMetaData: AMSDataElement {
    let key: String
    let dataId: Int
    /// Canonical text form; what visibility rules compare against. Any write
    /// is an edit, so the loaded item stops standing in for the value, and
    /// puts a value in the data map, "" included (`clear` removes it).
    var stringValue: String = "" {
        didSet {
            rawItem = nil
            hasValue = true
        }
    }
    /// Wire type the value arrived with. Android keeps metadata typed in its
    /// data map, so a numeric metadata value reaches JS as a number and goes
    /// back to the server as INT/LONG, not as text; what JS writes is always
    /// a STRING (`set(fromJS:)`).
    var valueType: MessageItemType = .STRING { didSet { rawItem = nil } }

    /// The item this value was loaded from, until anything writes the value.
    ///
    /// Android's data map holds whatever the message carried, so metadata
    /// that arrived as an INT_ARRAY, STRING_ARRAY, MAP or MAP_ARRAY goes back
    /// out exactly so. The text form above can't hold those (they read as
    /// ""), and rebuilding from it sent them as an empty STRING or not at all.
    @ObservationIgnored private(set) var rawItem: MessageItem?

    /// Whether Android's data map holds a value here at all
    /// (`data.containsKey`). Loaded, defaulted, merged, set by a command or
    /// by JS, it does, blank or not; never set, missing from the message or
    /// deleted by JS, it doesn't. Only a value that is there reaches JS
    /// (`toJS` iterates the map, AMSJsAPI.java:386-396) and is sent.
    private(set) var hasValue = false

    init(key: String, dataId: Int) {
        self.key = key
        self.dataId = dataId
    }

    /// Take a downloaded/saved item, keeping its type.
    func set(from item: MessageItem) {
        valueType = item.type
        switch item.type {
        case .INT, .BYTES:            stringValue = String(item.intValue)
        case .LONG, .DATE, .TIMESTAMP: stringValue = String(item.longValue)
        case .DOUBLE:                 stringValue = String(item.doubleValue)
        case .FLOAT:                  stringValue = String(item.floatValue)
        case .BOOLEAN:                stringValue = item.intValue != 0 ? "true" : "false"
        default:                      stringValue = item.stringValue
        }
        // After the writes above, each of which clears it.
        rawItem = item
    }

    /// Take a wire-shaped value from the template's default data, keeping its
    /// type as Android's `data.put` does (CardManager.java:782-802): an Int
    /// stays INT, a Date is a DATE, an array stays an array. A value no item
    /// can hold leaves an empty STRING, as it always has.
    func set(fromValue value: Any) {
        if let item = MessageItem.fromValue(value, id: Int32(dataId), key: key) {
            set(from: item)
        } else {
            stringValue = ""
            valueType = .STRING
        }
    }

    /// The value as Android's `toJS` would present it for this type, or nil
    /// for one it leaves out (AMSJsAPI.java:419-488): a STRING_LIST, a MAP or
    /// a MAP_LIST still as the message delivered it.
    var jsValue: Any? {
        switch valueType {
        case .STRINGARRAY, .MAP, .MAPARRAY:
            return rawItem == nil ? stringValue : nil
        case .INTARRAY:
            // Android hands a non-choice INT_LIST over as an int array
            // (AMSJsAPI.java:432-446).
            if let rawItem { return rawItem.intArrayValue.map { Int($0) } }
            return stringValue
        case .INT, .BYTES:            return Int(stringValue) ?? stringValue
        case .LONG:                   return Double(stringValue) ?? stringValue
        case .DATE, .TIMESTAMP:
            if let ms = Double(stringValue) { return Date(timeIntervalSince1970: ms / 1000.0) }
            return stringValue
        case .DOUBLE, .FLOAT:         return Double(stringValue) ?? stringValue
        case .BOOLEAN:                return stringValue == "true"
        default:                      return stringValue
        }
    }

    /// Store a JS result. `toJava` types every metadata entry STRING
    /// (AMSMetaData.java:26-28) and stores only a string there
    /// (AMSJsAPI.java:283-290): a number, a boolean or a Date leaves the
    /// value as it was. Returns whether anything was stored.
    @discardableResult
    func set(fromJS val: Any) -> Bool {
        guard let s = val as? String else { return false }
        valueType = .STRING
        stringValue = s
        return true
    }

    /// Android `data.remove(dataId)`: no value at all, not an empty one.
    func clear() {
        stringValue = ""
        valueType = .STRING
        hasValue = false
    }

    /// The wire item for this value, typed: the loaded item itself while the
    /// value is untouched.
    func messageItem() -> MessageItem {
        if let rawItem { return rawItem }
        var itm = MessageItem(id: Int32(dataId), key: key, type: valueType, stringValue: "", stringArrayValue: [],
                              intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        switch valueType {
        case .INT, .BYTES:
            if let i = Int32(stringValue) { itm.intValue = i } else { itm.type = .STRING; itm.stringValue = stringValue }
        case .LONG, .DATE, .TIMESTAMP:
            if let l = Int64(stringValue) { itm.longValue = l } else { itm.type = .STRING; itm.stringValue = stringValue }
        case .DOUBLE:
            if let d = Double(stringValue) { itm.doubleValue = d } else { itm.type = .STRING; itm.stringValue = stringValue }
        case .FLOAT:
            if let f = Float(stringValue) { itm.floatValue = f } else { itm.type = .STRING; itm.stringValue = stringValue }
        case .BOOLEAN:
            itm.intValue = stringValue == "true" ? 1 : 0
        default:
            itm.type = .STRING
            itm.stringValue = stringValue
        }
        return itm
    }
}

struct AMSUIStyle {
    let color: String
    let uiColor: Color
}

struct AMSUIStyleSet {
    let labelFont: AMSUIStyle?
    let fieldTextFont: AMSUIStyle?
    let fieldErrorTextFont: AMSUIStyle?
    let fieldNonEditableTextFont: AMSUIStyle?
}

class AMSPartialTemplate {
    let name: String
    let longName: String?
    let externalNumericId: Int
    let version: Int
    let root: Bool
    let data: Data
    
    init(name: String, longName: String?, externalNumericId: Int, version: Int, root: Bool, data: Data) {
        self.name = name
        self.longName = longName
        self.externalNumericId = externalNumericId
        self.version = version
        self.root = root
        self.data = data
    }
}

@Observable
class AMSTemplate: Hashable, Equatable, Identifiable {
    /// Re-entrancy guard for `reconcileVisibility`; not view state.
    @ObservationIgnored var isReconcilingVisibility = false

    /// For a list-card entry, the template of the message it belongs to.
    /// Android builds every JS scope from the *root* template's combined
    /// script (root + all child templates), so an entry's functions can call
    /// the root's and vice versa. Set wherever an entry is made: hydration
    /// (`hydrateListCardEntries`), Insert New and JS results.
    @ObservationIgnored weak var parentTemplate: AMSTemplate?

    /// For a list-card entry, the card whose `templates` holds it. Android
    /// always knows an entry's card from the event that carries it; here the
    /// entry itself has to, for code that starts from the entry (a pushed
    /// entry form, a row added from elsewhere). Weak: the card owns it.
    @ObservationIgnored weak var parentListCard: AMSListCard?

    /// On a message's own template, the message it was decoded for, set by
    /// the form that shows it. An entry form is pushed with no message of its
    /// own, yet its set-value command saves and sends the root one, as
    /// Android's `cm.currentMessage()` is the root's whichever form is on top
    /// (EditMessageUtils.kt:928-1000). Read through `messageRoot`. Weak: the
    /// route holds the message. The instance is this message's alone, so it
    /// never names another one.
    @ObservationIgnored weak var owningMessage: ZinMessage?

    // MARK: Linked sub-forms (CardManager.viewSiblingTemplate)

    /// The linked templates a template link opened from this form, by the
    /// key their data sits at in this form's data — 0 for every direct link,
    /// a conditional branch's dataId (`ZinTemplateLinks.target`): Android's
    /// sibling template, whose data is one MAP inside the form it was opened
    /// from, made once and reused on every later open (CardManager.java:
    /// 292-327), and sent with the message (AMSMessage.java:488). Each is
    /// decoded for this message alone. Reset by `repopulate`, like
    /// `extraItems`: a MAP the message carried stays there, as it came until
    /// a link opens it and then as the place the sub-form's MAP is saved in.
    @ObservationIgnored private(set) var linkedForms: [Int: AMSTemplate] = [:]

    /// A linked sub-form: pushed as a form of its own, with no message of
    /// its own, parented by the form it was opened from.
    @ObservationIgnored private(set) var isSibling = false

    /// The list card a sub-form was last opened from, when its link sat on
    /// one — or, for a list-card entry, the card whose own screen last
    /// opened its form (`ZinListCardView`): the card below the form's first
    /// card on Android's card stack, its `previousListCard`, which makes its
    /// Back check the form first (CardManager.java:268-290, 332-358;
    /// EditMessage.java:315-321). An entry opened from anywhere else has a
    /// form card below it, and no check. Weak: the form below owns the card.
    @ObservationIgnored weak var linkSourceListCard: AMSListCard?

    /// On a message's own template, each standalone list card's search and
    /// sort as the user left them: Android's `EditMessage.listCardStates`
    /// (EditMessage.java:180, 415; ListCardFragment.kt:68-79, 149-159),
    /// which outlive the card's screen for the message's session. Keyed by
    /// the card's template and id, as Android keys them by the card object
    /// its TemplateManager holds once per template — so a nested card keeps
    /// one state across the entries of the template that has it. Read and
    /// written through `AMSListCard.viewState`; observed, so the card's
    /// screen redraws as they change.
    var listCardViewStates: [AMSListCard.StateKey: AMSListCard.ViewState] = [:]

    /// On a message's own template, the list card whose screen is on top,
    /// if one is: Android's live ListCardFragment, whose own fields carry
    /// its search and sort through a stop (ListCardFragment.kt:41-79,
    /// 149-159). Each of the message's form screens sets it as it shows and
    /// as its card changes.
    @ObservationIgnored var shownListCardState: AMSListCard.StateKey?

    /// Android's EditMessage stopping — the app going to the background, or
    /// a screen it runs as an activity of its own opening over it (the
    /// list chooser, the camera, the photo picker or viewer, the signature
    /// pad, the scanner, the dialler): onStop clears `listCardStates` and
    /// onStart starts an empty one (EditMessage.java:403-427). Every card's
    /// search and sort goes, but the one on screen's: its fragment isn't
    /// destroyed by the stop and keeps its own, saving it again when it is.
    func dropListCardStatesOnStop() {
        listCardViewStates = listCardViewStates.filter { $0.key == shownListCardState }
    }

    /// The item key a sub-form's MAP goes out under: the one the message
    /// delivered it with, else none, as Android's toProtoData sets no key
    /// at all (AMSIO.java:1543-1560).
    @ObservationIgnored var linkItemKey = ""

    /// On a message's own template, how deep the navigation path was with
    /// its form on top, so a sub-form's Reply or Resend can close every
    /// screen of the message, as Android's reply resets the whole form stack
    /// (CardManager.java:92-119, 185-195).
    @ObservationIgnored var formPathDepth: Int?

    /// Whether this form is a linked sub-form or sits inside one, as an
    /// entry of one of its list cards does.
    var isInSubForm: Bool {
        var form: AMSTemplate? = self
        var seen: Set<ObjectIdentifier> = []
        while let current = form, seen.insert(ObjectIdentifier(current)).inserted {
            if current.isSibling { return true }
            form = current.parentTemplate
        }
        return false
    }

    /// Bounds restore-default → value-change → restore-default chains.
    @ObservationIgnored var actionDepth = 0

    /// Android's `AMSMessage` status for the message being shown, as far as
    /// visibility rules care (`StatusVisibilityRule`): NEW is a message never
    /// saved, DRAFT one saved locally, IN one that came from the server, OUTBOX
    /// one queued or failing to send, SENT one this device sent in full.
    enum AndroidMessageStatus { case new, draft, `in`, outbox, sent }
    var androidStatus: AndroidMessageStatus = .new

    /// Android `CardManager.isCurrentMessageEditable`: NEW / DRAFT only. A
    /// received message is read-only until Reply makes a new one; a sent one
    /// until Resend does.
    var messageEditable: Bool = true

    /// How the message this instance was decoded for is being made, if it is
    /// being made now: Android's `newMessage`, `replyToCurrentMessage` and
    /// `resendCurrentMessage` (CardManager.java:57-164). Set by whoever makes
    /// the message, before its route is pushed, and read by `load(_:)`. The
    /// instance is the message's own, so this never reaches another one.
    enum MessageCreation { case compose, reply, resend }
    @ObservationIgnored var creation: MessageCreation?

    /// What the form does once `load(_:)` has run.
    enum LoadOutcome { case show, autoReply }

    /// Derive both from a message. Called when the form loads it.
    func adoptStatus(of message: ZinMessage?) {
        // Entries and sub-forms already made follow; ones made later
        // inherit as they are made.
        defer { passMessageStateOn() }
        guard let message else {
            androidStatus = .new
            messageEditable = true
            return
        }
        if message.fullySent && message.sendState == .sent {
            androidStatus = .sent
        } else if message.sendState != .none {
            androidStatus = .outbox
        } else if message.incoming && !message.fullySent {
            // IN or IN_UNOPENED on Android. Not the wire status: the gateway
            // clears it, so every download reads NEW (see ZinMessage.incoming).
            androidStatus = .in
        } else if message.modelContext != nil {
            androidStatus = .draft
        } else {
            androidStatus = .new
        }
        messageEditable = androidStatus == .new || androidStatus == .draft
    }

    /// The bytes behind the media values of the message being shown, and
    /// what a value with none behind it is.
    struct MessageAttachments {
        /// By uuid: the message's stored attachments, and a queued send's.
        var byId: [String: AMSAttachment]
        /// Whether a uuid with no bytes names an attachment that already left
        /// a device: the message came from the server, has been sent from
        /// here, or copies one that did (a reply's or resend's items are the
        /// original's). In a draft that never left, such a uuid was never
        /// uploaded — an older build saved drafts without their photos — and
        /// sending it would name an S3 object that doesn't exist.
        let uuidsLeftDevice: Bool
        /// Whether a uuid with no bytes is, in Android's data map, the plain
        /// STRING the server sent rather than an attachment — which decides
        /// what a visibility rule sees there. A received message's are
        /// (DownloadMessagesAction.java:268-291 gives only signatures their
        /// bytes), and so are a reply's copies of them until it is sent
        /// (replyToCurrentMessage copies the data map as it is,
        /// CardManager.java:92-119), and a remote load's rows (read with no
        /// attachments, AMSIO.java:1390-1398). A sent message's, or a
        /// resend's, are photos taken here, which Android holds as
        /// attachments; a sent reply's could be either, and are read so too
        /// unless the message says, uuid by uuid (`serverStringIds`).
        let uuidsAreStrings: Bool
        /// The uuids the message says are the server's STRINGs, whatever it
        /// is (`ZinMessage.serverAttachmentIds`): held as such, and never
        /// dropped as never uploaded.
        var serverStringIds: Set<String> = []
        /// The uuids a field held as a value it didn't show
        /// (`ZinMessage.heldMediaStringIds`): held so again.
        var heldStringIds: Set<String> = []

        /// These, with more bytes and uuids besides — a form's that isn't
        /// saved yet — winning where both have one.
        func adding(_ attachments: [AMSAttachment], serverIds: [String], heldIds: [String]) -> MessageAttachments {
            var more = self
            more.byId.merge(attachments.map { ($0.externalId, $0) }) { _, new in new }
            more.serverStringIds.formUnion(serverIds)
            more.heldStringIds.formUnion(heldIds)
            return more
        }
    }

    /// Set on the message's own template by `load(_:)`, before the values go
    /// in; entries read their root's. Nil where nothing set it, which reads
    /// every uuid as already sent, as before there was a store to check.
    @ObservationIgnored var messageAttachments: MessageAttachments?

    /// The message's attachments as `populateFields` reads them.
    func adoptAttachments(of message: ZinMessage) {
        // A stored row an older build left its bytes in moves them to files
        // now, once, so the message list stops loading them. A reply's
        // or resend's copy holds its bytes until its first save files them.
        if message.modelContext != nil { message.moveInlineAttachmentsToFiles() }
        var byId: [String: AMSAttachment] = [:]
        // What a queued send carries shows while it waits (the form is
        // read-only then); what the message stores wins where both have it.
        for queued in message.pendingAttachmentsWithBytes {
            byId[queued.externalId] = queued.attachment
        }
        for stored in message.storedAttachmentsWithBytes {
            byId[stored.externalId] = stored.attachment
        }
        let leftDevice = message.incoming || message.fullySent || message.sendState != .none
            || !message.replyToId.isEmpty || !message.resendOfId.isEmpty
        let areStrings = message.incoming
            || (!message.replyToId.isEmpty && message.resendOfId.isEmpty && message.sendState != .sent)
        messageAttachments = MessageAttachments(byId: byId, uuidsLeftDevice: leftDevice, uuidsAreStrings: areStrings,
                                                serverStringIds: Set(message.serverAttachmentIds),
                                                heldStringIds: Set(message.heldMediaStringIds))
    }

    /// The template of the message itself, above any entry chain.
    var messageRoot: AMSTemplate { jsScopeRoot() }

    /// Take the message's editability and status from the template that
    /// holds this entry, and pass them on to this entry's own entries.
    ///
    /// Android has one `isCurrentMessageEditable` and one message status for
    /// the whole form stack: an entry of a received or sent message is as
    /// read-only as its root (ListCardRecyclerFragment.kt:103, 355;
    /// EditMessageUtils.kt:1585-1592) and its status rules see the real
    /// status. Left at the defaults, every entry was an editable NEW message.
    ///
    /// A linked sub-form takes them the same way: its visibility rules read
    /// the root message's status and its editability is the root message's
    /// (CardManagerExtensions.kt:78-88, CardManager.java:421-423), so a
    /// received or sent message's sub-form still opens, read-only.
    func inheritMessageState(from root: AMSTemplate) {
        messageEditable = root.messageEditable
        androidStatus = root.androidStatus
        mssStat = root.mssStat
        passMessageStateOn()
    }

    /// This form's state into its entries and sub-forms, and theirs.
    private func passMessageStateOn() {
        for card in getAllListCards() {
            for entry in card.templates { entry.inheritMessageState(from: self) }
        }
        for sibling in linkedForms.values { sibling.inheritMessageState(from: self) }
    }

    /// Values written by code (JS results, clear-on-hide) whose value-change JS
    /// has already been handled, keyed by dataId with the value as written.
    /// The field's SwiftUI `.onChange` will still fire for that write; when it
    /// does, `fireValueActions` sees the same value here and skips the JS run —
    /// Android's "js result change" events are likewise never fed back into JS
    /// (EditMessageUtils.kt:766). Keyed on the value, not just the id, so a
    /// later genuine edit to the same field is never swallowed.
    @ObservationIgnored var programmaticWrites: [Int: String] = [:]

    /// The message's items at dataIds no field, metadata entry or list card
    /// owns, sent back after everything the form rebuilds (`saveItems`).
    ///
    /// Android's message is one data map, and anything in it that no view
    /// rewrites simply stays and goes back out; here the items are rebuilt
    /// from the form, so these are the ones that would otherwise vanish on
    /// the first save, reply or resend. Reset by `repopulate`, so they belong
    /// to the message being shown and never reach the next one.
    ///
    /// Observed: rules, dynamic labels and editable/required ids read these
    /// (`ZinSetUp.ruleValue`), and a JS write to a dynamic field's own dataId
    /// lands here, so a view showing what they decide must redraw with them.
    private(set) var extraItems: [MessageItem] = []

    /// Put a value at a dataId nothing on the form owns, replacing any item
    /// already there — Android's `data.put` for such an id. A sub-form's
    /// MAP at the id is replaced too, as the put replaces it there.
    func setExtraItem(_ item: MessageItem) {
        linkedForms.removeValue(forKey: Int(item.id))
        if let index = extraItems.firstIndex(where: { $0.id == item.id }) {
            extraItems[index] = item
        } else {
            extraItems.append(item)
        }
    }

    /// Android's `data.remove` for an id nothing on the form owns, a
    /// sub-form's MAP included.
    func removeExtraItem(id: Int32) {
        linkedForms.removeValue(forKey: Int(id))
        extraItems.removeAll { $0.id == id }
    }

    /// The dataIds `saveItems` writes from the form itself: every field that
    /// carries a value, every metadata entry, every list card. Separators,
    /// buttons and embedded-card placeholders write nothing, so an item at
    /// their dataId is still the message's own. A field owns the slot its
    /// value lives at: a dynamic field's own dataId is a slot nothing on the
    /// form shows, where only JS writes (AMSJsAPI.java:222-289).
    private func ownedDataIds() -> Set<Int> {
        var ids = Set<Int>()
        for field in getAllFields() {
            switch field {
            case is AMSTextField, is AMSDateField, is AMSRangeField, is AMSChoiceGroupField,
                 is AMSListField, is AMSMediaField:
                ids.insert(field.realDataId)
            default:
                break
            }
        }
        for meta in metaData ?? [] { ids.insert(meta.dataId) }
        for listCard in getAllListCards() { ids.insert(listCard.dataId) }
        return ids
    }

    /// Note that `field` is about to be written by code. Call *before* the
    /// write so the snapshot is of the outgoing value. Keyed on the id the
    /// field's view reports the change on.
    func willWriteProgrammatically(_ field: AMSField, newValue: String) {
        programmaticWrites[field.valueChangeDataId] = newValue
    }

    /// True (and consumes the mark) if the change now being reported for
    /// `dataId` is the one code just made rather than a user edit.
    private func consumeProgrammaticWrite(dataId: Int) -> Bool {
        guard let written = programmaticWrites[dataId] else { return false }
        programmaticWrites.removeValue(forKey: dataId)
        // Any field reporting there: two choice groups sharing a slot both
        // report on it, each showing the value in its own choices.
        let fields = fieldsReportingValueChange(on: dataId)
        guard !fields.isEmpty else { return true }
        return fields.contains { (ZinSetUp.stringValue(of: $0, temp: self) ?? "") == written }
    }
    let name: String
    let longName: String?
    let templateId: Int64
    let externalId: String
    let root: Bool
    let settings: AMSTemplateSettings

    let titleItems: [AMSSummaryTemplateItem]?
    var titleParts: [TitlePart] = []
    let summaryItems: [AMSSummaryTemplateItem]
    var summaryParts: [SummaryPart] = []
    var sourceTitleTemplate: String = ""

    let searchItems: [AMSSummaryTemplateItem]?

    /// Android `Template.notification` (AMSTemplate.java:225-258): what the
    /// local notification for a downloaded message is rendered from. Nil when
    /// the template has no notification or leaves that part out, which falls
    /// back to the template name and the message summary. Heads-up, priority
    /// and visibility are parsed there too but never read, so aren't kept.
    var notificationTitleItems: [AMSSummaryTemplateItem]? = nil
    var notificationContentItems: [AMSSummaryTemplateItem]? = nil

    /// The title and body Android posts for a downloaded message on this
    /// template (DownloadMessagesAction.java:185-197), rendered as
    /// ParserUtils renders them, list rows from `zinData` included.
    @MainActor
    func notificationText(for items: [MessageItem], zinData: ZinData? = nil) -> (title: String, body: String) {
        let data = ZinSummaryData(items: items)
        let title = notificationTitleItems.map { ZinSummary.render($0, template: self, data: data, zinData: zinData) } ?? name
        let body = ZinSummary.render(notificationContentItems ?? summaryItems, template: self, data: data, zinData: zinData)
        return (title, body)
    }

    let metaData: [AMSMetaData]?

    let cards: [AMSCard]
    
    let styleSet: AMSUIStyleSet?
    
    let defaultData: TranssendDictionary?
    
    let jsFunctions: String?
    
    let jsValidationFunction: String?
    
    let jsDoneFunction: String?
    
    let actions: [AMSAction]?

    let completedDataId: Int?

    var errorMessage = ""
     var mssStat: MessageSentStatus = .newMessage
    /*
    lazy var allFields: [AMSField] = {
        var fields: [AMSField] = []
        for card in cards {
            if let formCard = card as? AMSFormCard {
                fields.append(contentsOf: formCard.fields)
            }
        }
        return fields
    }()
    
    lazy var nonEditableValues: [Int:Any] = {
        var values = [Int:Any]()
        allFields.forEach { f in
            if let tf = f as? AMSTextField,
                tf.type == .nonEditable && !tf.isDisplayOnly,
                let defaultText = tf.defaultText,
                defaultText.isNotBlank() {
                values[f.dataId] = defaultText
            }
        }
        return values
    }()
     */
    
    init(name: String,
         longName: String?,
         externalId: String,
         numericExternalId: Int64,
         root: Bool,
         settings: AMSTemplateSettings,
         summaryItems: [AMSSummaryTemplateItem],
         titleItems: [AMSSummaryTemplateItem]?,
         searchItems: [AMSSummaryTemplateItem]?,
         metaData: [AMSMetaData]?,
         cards: [AMSCard],
         defaultData: TranssendDictionary?,
         jsFunctions: String?,
         jsValidationFunction: String?,
         jsDoneFunction: String?,
         actions: [AMSAction]?,
         styleSet: AMSUIStyleSet?,
         completedDataId: Int?
    )
    {
        self.name = name
        self.longName = longName
        self.externalId = externalId
        self.templateId = numericExternalId
        self.root = root
        self.settings = settings
        self.summaryItems = summaryItems
        self.titleItems = titleItems
        self.searchItems = searchItems
        self.metaData = metaData
        self.cards = cards
        self.defaultData = defaultData
        self.jsFunctions = jsFunctions
        self.jsValidationFunction = jsValidationFunction
        self.jsDoneFunction = jsDoneFunction
        self.actions = actions
        self.styleSet = styleSet
        self.completedDataId = completedDataId
        
        for cardo in self.cards {
            cardo.rootTemp = self
            for comcom in cardo.commands{
                comcom.rootTemp = self
            }
            if let formCardo = cardo as? AMSFormCard {
                for fildd in formCardo.fields{
                    fildd.rootTemp = self
                    fildd.rootCard = formCardo
                }
            }
        }
        
    }
    
    func rootCard() -> AMSCard? {
        return cards.first{ $0.root }
    }

    /// What a list-card entry drawn in place shows as its child form — a
    /// concertina section, a flat embedded entry: every form card of the
    /// displayable ones, in card order (`displayableCards
    /// .filterIsInstance<FormCard>()`, `childFormViews`, AMSUI.kt:184-211 on
    /// GRADLE_9_CHILDLISTS 86e7dd0d). Empty for a template with none.
    var childFormCards: [AMSFormCard] {
        displayableCards.compactMap { $0 as? AMSFormCard }
    }

    /// Android `hasListItemField` (AMSTemplate.java:455-470): the root card
    /// is a form card with a list field on it. Only then does a list card
    /// with showListSelection add its entries by picking list rows.
    var hasListItemField: Bool {
        guard let root = rootCard() as? AMSFormCard else { return false }
        return root.fields.contains { $0 is AMSListField }
    }

    /// Android `listItemField()` (AMSTemplate.java:473-491): the first list
    /// field of any form card, in card and field order — not necessarily the
    /// one `hasListItemField` found on the root card.
    var listItemField: AMSListField? {
        getAllFields().lazy.compactMap { $0 as? AMSListField }.first
    }

    func metaWithId(_ id: Int) -> AMSMetaData? {
        return metaData?.first{ $0.dataId == id }
    }
    
    func cardWithId(_ id: Int) -> AMSCard? {
       return cards.first{ $0.cardId == id }
    }

    // MARK: - Cards as tabs (EditMessageUtils.configureTabs)

    /// Android `getDisplayableCards` (AMSTemplate.java:499-516): every card
    /// but an embeddable list card, which shows inside the form card that
    /// embeds it.
    var displayableCards: [AMSCard] {
        cards.filter { !(($0 as? AMSListCard)?.embedable ?? false) }
    }

    /// The tab bar's cards, in card order: displayable and visible now, the
    /// cards `configureTabs` lists (EditMessageUtils.kt:119-121). A link in a
    /// tab template can reach only these (see `ZinCardNavigation.tabIds`).
    @MainActor
    func tabCards() -> [AMSCard] {
        displayableCards.filter { ZinSetUp.getVisibility(vConfig: $0.visibilityConfig, temp: self) }
    }

    /// Each card's tab text (EditMessageUtils.kt:84-93): its title template
    /// rendered by ParserUtils against this form's data as it stands, or its
    /// name when it has no template or the render is blank. Only a form card
    /// has one there: Android reads `titleTemplate` for form cards alone
    /// (AMSIO.java:134-136), so a list card's tab is always its name.
    @MainActor
    func tabTitles(of cards: [AMSCard], zinData: ZinData?) -> [String] {
        var data: ZinSummaryData?
        return cards.map { card in
            guard card is AMSFormCard, let items = card.titleItems, !items.isEmpty else { return card.name }
            // The form's whole data map, `cm.currentData()`, read once.
            let current = data ?? ZinSummaryData(items: ZinMessage.remoteLoadItems(of: self, zinData: zinData))
            data = current
            let title = ZinSummary.render(items, template: self, data: current, zinData: zinData)
            return title.isBlank() ? card.name : title
        }
    }

    func getAllListCards() -> [AMSListCard]{
        var cars: [AMSListCard] = []
        for card in cards {
            if let listCard = card as? AMSListCard {
                cars.append(listCard)
            }
        }
        return cars
    }
    
    /// One value change for several dataIds that changed together — a
    /// remote-load merge, or what `performDone` wrote and deleted — the way
    /// Android's multi-id `ValueChangeEvent` runs (EditMessageUtils.kt:
    /// 762-770, 671-709): one scope for the batch, and for each id in order
    /// every action registered for it, so a function listening on two of
    /// them runs twice, and an id listed twice runs its actions twice. Then
    /// the visibility pass. The writes' programmatic marks stay, so the
    /// views reporting them later stay silent, as a "js result change" does.
    ///
    /// Each id finds the template that runs it by the entry rule
    /// (`jsEventHandler`); a run of ids going to the same template shares
    /// its one scope, in order.
    @MainActor
    func dispatchValueChanges(_ dataIds: [Int], zinData: ZinData? = nil, displayed: AMSTemplate? = nil) {
        guard !dataIds.isEmpty else { return }
        var handlers: [AMSTemplate] = []
        var pending: (handler: AMSTemplate, batches: [[AMSAction]])?
        func flush() {
            guard let (handler, batches) = pending else { return }
            handler.run(batches, displayed: displayed, zinData: zinData)
            pending = nil
        }
        for dataId in dataIds {
            let event = JSEvent.valueChange(dataId: dataId)
            guard let handler = jsEventHandler(for: event, displayed: displayed) else { continue }
            if pending?.handler !== handler { flush() }
            if !handlers.contains(where: { $0 === handler }) { handlers.append(handler) }
            pending = (handler, (pending?.batches ?? []) + [handler.actions(for: event)])
        }
        flush()
        settle(after: handlers, displayed: displayed, zinData: zinData)
    }

    // MARK: - Which template runs an event (Mike's rule, 2026-09-28)

    /// A JS event, keyed as Android's event map keys it (`AMSEvent` equality,
    /// AMSTemplate.java:302-345): its type, and the dataId, cardId or name it
    /// was raised for. CREATE_MSG and REPLY_TO_MSG are the message's own
    /// (`onJSevent`) and never come from an entry.
    enum JSEvent: Equatable {
        case valueChange(dataId: Int)
        case named(String)
        case remoteLoad(dataId: Int)
        case linkNavigation(dataId: Int)
        case tabNavigation(cardId: Int)

        /// Whether the event looks for a handler below the screen showing
        /// too. Only a named event: the others name data and card ids that
        /// mean something on their own template alone (EditMessageUtils.kt:
        /// 786-791).
        var climbsScreens: Bool {
            if case .named = self { return true }
            return false
        }
    }

    /// This template's actions for `event`, as `run` takes them.
    private func actions(for event: JSEvent) -> [AMSAction] {
        switch event {
        case .valueChange(let dataId):
            return actions(for: .value, listing: dataId, in: \.sourceDataIds)
        case .named(let name):
            return actions(for: .named) { $0.sourceEventName == name }
        case .remoteLoad(let dataId):
            return actions(for: .remoteLoad, listing: dataId, in: \.sourceDataIds)
        case .linkNavigation(let dataId):
            return actions(for: .linkNavigation, listing: dataId, in: \.sourceDataIds)
        case .tabNavigation(let cardId):
            return actions(for: .tabNavigation, listing: cardId, in: \.sourceCardIds)
        }
    }

    /// The template whose actions run for an event raised on this one — the
    /// template owning the field or command that raised it. Mike's rule for
    /// list-card entries (2026-09-28): "try to run local; if not local then
    /// try parent for the event; else do nothing. That way it works both
    /// ways."
    ///
    /// 1. This template, when it registers an action for the event: the
    ///    entry's own actions on the entry's data, as iOS always ran them.
    /// 2. Otherwise the templates holding it, nearest first — the entry's
    ///    parent, then that one's — up to and including `displayed`, the
    ///    form whose screen is showing. The first that registers one runs
    ///    it, with its own actions on its own data: what Android does when
    ///    its `processEvent` resolves an entry's event to the form on screen
    ///    (EditMessageUtils.kt:711-760; eventsForTemplate :671-709). Matched
    ///    on the event's own key — the raised dataId, not a field of that
    ///    template found by it, which may be another field sharing the
    ///    number.
    /// 3. Nil when none does: nothing runs.
    ///
    /// Android resolves every entry event to its entry at any depth since
    /// GRADLE_9_CHILDLISTS 86e7dd0d (`partitionContext`), and falls back to
    /// the parent for a named event alone; a value change the entry doesn't
    /// handle runs nothing there. Here it still falls back, by Mike's rule,
    /// so templates written for either client work. An event raised on the form itself — a list
    /// card's menu command runs on the root's data (#20) — is local to it.
    /// Whichever template runs, the script it runs in is still the message
    /// root's (`combinedJS`): the rule picks only whose actions and whose
    /// data.
    ///
    /// With no `displayed` (or one not above this template), the walk ends
    /// at the top of the entry chain: the message's own form, or a linked
    /// sub-form, which is a form of its own and never shown with the form
    /// that linked to it.
    ///
    /// A named event — a button field's, a trigger-event command's — goes
    /// on past both, through the forms below on the screen stack: a pushed
    /// entry's owner, a sub-form's linking form, on up to the message's own
    /// (`PartitionContext.parent` and `recordStack`, EditMessageUtils.kt:
    /// 304-317, 786-796 on GRADLE_9_CHILDLISTS 86e7dd0d).
    func jsEventHandler(for event: JSEvent, displayed: AMSTemplate?) -> AMSTemplate? {
        var form: AMSTemplate? = self
        var seen: Set<ObjectIdentifier> = []
        while let current = form, seen.insert(ObjectIdentifier(current)).inserted {
            if !current.actions(for: event).isEmpty { return current }
            if !event.climbsScreens, current === displayed || current.isSibling { return nil }
            form = current.parentTemplate
        }
        return nil
    }

    /// Raise `event` on this template through `jsEventHandler` and run the
    /// actions of whichever template takes it, on its data. Returns that
    /// template, nil when none takes it. The visibility pass is the caller's
    /// (`settle`).
    @MainActor
    @discardableResult
    func raiseJS(_ event: JSEvent, displayed: AMSTemplate?, zinData: ZinData?) -> AMSTemplate? {
        guard let handler = jsEventHandler(for: event, displayed: displayed) else { return nil }
        handler.run([handler.actions(for: event)], displayed: displayed, zinData: zinData)
        return handler
    }

    /// The visibility pass after an event: this template's, whose value
    /// changed, then each other template that ran for it, whose data its
    /// JS wrote.
    @MainActor
    private func settle(after handlers: [AMSTemplate?], displayed: AMSTemplate?, zinData: ZinData?) {
        reconcileVisibility(zinData: zinData, displayed: displayed)
        var settled: [AMSTemplate] = [self]
        for case let handler? in handlers where !settled.contains(where: { $0 === handler }) {
            settled.append(handler)
            handler.reconcileVisibility(zinData: zinData, displayed: displayed)
        }
    }

    // MARK: - Event dispatch (Android AMSTemplate.events / EditMessageUtils.eventsForTemplate)

    /// Actions registered for an event type whose event also satisfies `matches`.
    /// Android keys its map on (type, dataId | cardId | name); filtering on the
    /// type first is what stops a remote-load listener firing on a plain edit.
    private func actions(for type: EventType, where matches: (AMSEvent) -> Bool = { _ in true }) -> [AMSAction] {
        return (actions ?? []).filter { $0.type != .none && $0.event.type == type && matches($0.event) }
    }

    /// The actions registered for an event keyed by an id — a dataId, or a
    /// cardId — each once for every time its event lists that id:
    /// `readActionEvent` adds the action to the id's list once per listing
    /// (AMSTemplate.java:302-345), so an event naming a dataId twice runs its
    /// action twice.
    private func actions(for type: EventType, listing id: Int, in ids: KeyPath<AMSEvent, [Int]?>) -> [AMSAction] {
        actions(for: type).flatMap { action in
            Array(repeating: action, count: action.event[keyPath: ids]?.filter { $0 == id }.count ?? 0)
        }
    }

    /// Run one dispatch — Android's `processEvent` for one event object — as
    /// `eventsForTemplate` does (EditMessageUtils.kt:671-709, 756-803): the
    /// actions of each of its events in turn, each in the order registered,
    /// with no deduplication. Every JS function runs in the one scope,
    /// evaluated once, on this template's data. GEO_STAMP captures into its
    /// target; RESTORE_DEFAULT puts the template default back and then raises
    /// a value change for the target so JS and rules see it
    /// (`ResetDefaultDataResult`).
    ///
    /// Nothing runs at all, GEO_STAMP and RESTORE_DEFAULT included, when the
    /// scope's script is blank: Android makes no `AMSJsAPI` then and returns
    /// before any action (:758-760, 801-803). A script that fails to evaluate
    /// still runs them.
    ///
    /// `displayed` is the form showing, for the value changes this dispatch
    /// raises in turn: a restored default's, and a table's rebuilt rows'.
    @MainActor
    private func run(_ batches: [[AMSAction]], displayed: AMSTemplate? = nil, zinData: ZinData?) {
        guard batches.contains(where: { !$0.isEmpty }), combinedJS(zinData: zinData).isNotBlank() else { return }
        var scope: ZinJSON?
        var restored: [Int] = []
        for act in batches.joined() {
            switch act.type {
            case .js:
                guard let fn = act.jsFunctionName, fn.isNotBlank() else { continue }
                if scope == nil {
                    let js = ZinJSON(template: self, zinData: zinData)
                    js.displayed = displayed
                    js.loadScope()
                    scope = js
                }
                scope?.call(funcName: fn)
            case .geostamp:
                // After the batch, as Android's put lands from its location
                // thread once `processEvent` has moved on (EditMessageUtils.kt:
                // 688-691, 1173-1213): this dispatch's JS doesn't see it.
                if let target = act.targetDataId {
                    Task { @MainActor in
                        ZinGeoStamp.stamp(into: target, template: self, zinData: zinData)
                    }
                }
            case .restoreDefault:
                // `data.put(targetDataId, default)` (EditMessageUtils.kt:692-699):
                // whichever field's value lives there, a list field's id
                // included. Only a value that was actually put raises the
                // change; one the field can't hold changes nothing.
                if let target = act.targetDataId, let dv = restorableDefault(at: target, zinData: zinData) {
                    if let field = fieldWithValueId(target) {
                        if AMSTemplate.applyDefault(value: dv, to: field, zinData: zinData) {
                            willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: self) ?? "")
                            restored.append(target)
                        }
                    } else if let meta = metaWithId(target) {
                        meta.set(fromValue: dv)
                        restored.append(target)
                    } else if !ownedDataIds().contains(target), let item = MessageItem.fromValue(dv, id: Int32(target)) {
                        // An id nothing on the form owns takes it too.
                        setExtraItem(item)
                        restored.append(target)
                    }
                }
            case .none:
                break
            }
        }
        if !restored.isEmpty, actionDepth < 5 {
            actionDepth += 1
            defer { actionDepth -= 1 }
            for dataId in restored {
                // A change to this template's data, raised on it: its own
                // actions, else a holder's; one above this template has its
                // rules settled here, as nothing else does.
                if let handler = fireValueActions(dataId: dataId, displayed: displayed, zinData: zinData), handler !== self {
                    handler.reconcileVisibility(zinData: zinData, displayed: displayed)
                }
            }
        }
    }

    /// A value was written by code that has *not* yet raised its value
    /// change (a set-value command): mark it so the view's onChange
    /// doesn't run JS a second time, then run JS and rules once, now.
    @MainActor
    func valueWrittenByCode(dataId: Int, zinData: ZinData? = nil, displayed: AMSTemplate? = nil) {
        if let field = fieldWithValueId(dataId) {
            willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: self) ?? "")
        }
        let handler = fireValueActions(dataId: dataId, displayed: displayed, zinData: zinData)
        settle(after: [handler], displayed: displayed, zinData: zinData)
    }

    /// Write a string at a dataId whichever kind of slot it is. Android puts
    /// values straight into the data map by id; here a visible field and a
    /// metadata entry are different objects. A dynamic field's value slot is
    /// its `valueDataId`, so that is where it is found. A list field takes
    /// the string as an id, which `zinData` finds the row for.
    @MainActor
    func write(_ value: String, toDataId dataId: Int, zinData: ZinData? = nil) -> Bool {
        if let field = fieldWithValueId(dataId) {
            AMSTemplate.applyValue(value, to: field, attachments: [:], zinData: zinData)
            return true
        }
        if let meta = metaWithId(dataId) {
            meta.stringValue = value
            meta.valueType = .STRING
            return true
        }
        return false
    }

    /// A set-value command's write, Android's `cd.put(cmd.dataId,
    /// AMSStringDataValue(value))` (EditMessageUtils.kt:1461-1464): a STRING
    /// at the id whatever holds it, sent as one (toProtoData sends the map by
    /// key). A text field and a metadata entry take it as their value — the
    /// metadata as a STRING, whatever type the message delivered it as; a
    /// list field takes it as an id, and a media field holds it with no
    /// attachment to show (`applyValue`). A date, a range and a choice group
    /// have no STRING of their own: each holds it as it is and shows no value
    /// (`as? AMSDateDataValue`, `is AMSIntDataValue`, `as? AMSIntListDataValue`
    /// — AMSModel.kt:22-26, 78-80), and a dynamic group waits to resolve it
    /// against its choices, as on its first read (:67-77). An id nothing on
    /// the form owns keeps it too; a list card's entries are left alone.
    @MainActor
    func putString(_ value: String, atDataId dataId: Int, zinData: ZinData? = nil) {
        func item(key: String) -> MessageItem {
            MessageItem(id: Int32(clamping: dataId), key: key, type: .STRING, stringValue: value, stringArrayValue: [],
                        intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        }
        if let field = fieldWithValueId(dataId) {
            let held = item(key: field.externalLabel ?? field.key)
            switch field {
            case let text as AMSTextField:
                text.stringValue = value
                return
            case is AMSListField, is AMSMediaField:
                AMSTemplate.applyValue(value, to: field, attachments: [:], zinData: zinData)
                return
            case let date as AMSDateField:
                // Any write to the date clears a held value, so the clear
                // goes first.
                date.clearStoredValue()
                date.passthroughItem = held
                return
            case let range as AMSRangeField:
                range.clearStoredValue()
                range.passthroughItem = held
                return
            case let choice as AMSChoiceGroupField:
                choice.holdString(held)
                return
            default:
                break
            }
        }
        if let meta = metaWithId(dataId) {
            meta.stringValue = value
            meta.valueType = .STRING
            return
        }
        guard !ownedDataIds().contains(dataId) else { return }
        setExtraItem(item(key: fieldWithDataId(dataId)?.key ?? ""))
    }

    /// Android `MergedRemoteLoadResultEvent` → `REMOTE_LOAD(cmd.dataId)`.
    @MainActor
    func onJSremoteLoad(dataId: Int, zinData: ZinData? = nil, displayed: AMSTemplate? = nil){
        let handler = raiseJS(.remoteLoad(dataId: dataId), displayed: displayed, zinData: zinData)
        settle(after: [handler], displayed: displayed, zinData: zinData)
    }

    /// Message-level events with no source: CREATE_MSG when a new message is
    /// opened (and after a resend), REPLY_TO_MSG when a reply is made from an
    /// incoming one, SAVE_MSG (registered on Android, never dispatched).
    @MainActor
    func onJSevent(_ type: EventType, zinData: ZinData? = nil){
        guard type == .create || type == .reply || type == .save else { return }
        run([actions(for: type)], zinData: zinData)
        reconcileVisibility(zinData: zinData)
    }

    /// The script every JS scope for this template evaluates: Android's
    /// `getJS()` of the message's root template (AMSTemplate.java:735-777),
    /// which `processEvent` always builds its scope from (`formStack[0]`,
    /// EditMessageUtils.kt:715, 758-760) — whichever form the event is on.
    /// So an entry, however deep, sees the root's functions and every other
    /// template's in the tree, not just its own.
    ///
    /// That matters because a child template commonly registers an action for
    /// a function only the parent defines — "Timesheet Hour Entry" listens for
    /// `calculateHours` and carries no JS at all.
    ///
    /// A linked sub-form, and every entry of its list cards, runs in the
    /// message root's script alone: the linked template's own functions are
    /// no part of the root's `getJS()`, so they never run (EditMessageUtils
    /// .kt:715, 757-760).
    @MainActor
    func combinedJS(zinData: ZinData?) -> String {
        let root = jsScopeRoot()
        let script = zinData?.scopeScript(for: root) ?? root.buildScopeScript(zinData: nil)
        // An entry not yet on its card (Insert New primes it first), with no
        // stored template to reach it by, still needs its own functions.
        guard !isInSubForm, !script.templateIds.contains(templateId), let own = jsFunctions, own.isNotBlank() else { return script.source }
        return script.source.isEmpty ? own : script.source + "\n\n" + own
    }

    /// The top of the entry chain: the message's own template.
    private func jsScopeRoot() -> AMSTemplate {
        var root = self
        var seen: Set<ObjectIdentifier> = [ObjectIdentifier(self)]
        while let parent = root.parentTemplate, seen.insert(ObjectIdentifier(parent)).inserted {
            root = parent
        }
        return root
    }

    /// A root's combined script, and the templates it took in.
    struct ScopeScript {
        /// The root's own functions it was built from, which a cached copy
        /// must still match.
        let rootJS: String?
        let source: String
        let templateIds: Set<Int64>
    }

    /// Android `getJS()`: this template's functions, then for each list card
    /// its child template's `getJS()`, recursively, depth-first. A child comes
    /// from the stored templates (Android's TemplateManager), else from an
    /// entry of the card. Each template is taken once, which also ends a
    /// template that is, through its cards, its own descendant — where
    /// Android recurses until its stack overflows.
    @MainActor
    func buildScopeScript(zinData: ZinData?) -> ScopeScript {
        var parts: [String] = []
        var visited: Set<Int64> = []
        func collect(_ template: AMSTemplate) {
            guard visited.insert(template.templateId).inserted else { return }
            if let js = template.jsFunctions, js.isNotBlank() {
                parts.append(js)
            }
            for card in template.getAllListCards() {
                if let child = zinData?.templateFor(numericId: card.childTemplateId) ?? card.templates.first {
                    collect(child)
                }
            }
        }
        collect(self)
        return ScopeScript(rootJS: jsFunctions, source: parts.joined(separator: "\n\n"), templateIds: visited)
    }

    /// The list card whose entries a JS `msgData.<label>` array stands for.
    func listCard(withExternalLabel label: String) -> AMSListCard? {
        return getAllListCards().first { $0.externalLabel == label }
    }

    /// A field on this template reported a change of `dataId`: its
    /// value-change actions, by the entry rule (`jsEventHandler`), unless
    /// the change is one code made and already raised — that mark is this
    /// template's, where the field is, and answers the whole event. Then the
    /// visibility pass. `displayed` is the form whose screen the field is
    /// on.
    @MainActor
    func onJSvalue(dataId: Int, zinData: ZinData? = nil, displayed: AMSTemplate? = nil){
        var handler: AMSTemplate?
        if !consumeProgrammaticWrite(dataId: dataId) {
            handler = fireValueActions(dataId: dataId, displayed: displayed, zinData: zinData)
        }
        settle(after: [handler], displayed: displayed, zinData: zinData)
    }

    /// A change the user made — typing, a scan — which Android always runs
    /// value-change JS for (AMSUITextField.kt:471-476). A mark an earlier
    /// code write left unanswered (it wrote the value already there, so no
    /// view reported it) is superseded, not taken for this change.
    @MainActor
    func onJSuserEdit(dataId: Int, zinData: ZinData? = nil, displayed: AMSTemplate? = nil){
        programmaticWrites.removeValue(forKey: dataId)
        let handler = fireValueActions(dataId: dataId, displayed: displayed, zinData: zinData)
        settle(after: [handler], displayed: displayed, zinData: zinData)
    }

    /// Run the JS registered against a value change of `dataId` raised on
    /// this template — its own, else the nearest holder's (`raiseJS`) — and
    /// nothing else. `onJSvalue` is this plus the visibility reconcile; the
    /// reconcile itself calls this form so a clear-on-hide can cascade
    /// without recursing into another reconcile. Returns the template that
    /// ran it.
    @MainActor
    @discardableResult
    private func fireValueActions(dataId: Int, displayed: AMSTemplate?, zinData: ZinData?) -> AMSTemplate? {
        raiseJS(.valueChange(dataId: dataId), displayed: displayed, zinData: zinData)
    }

    // MARK: - Card render (Android building a card's views)

    /// The cards whose views exist, as far as visibility transitions go.
    /// Android builds only `cm.currentCard()` (FormCardFragment.kt:17-36), and
    /// the visibility observers that clear, reset or default a field on a
    /// transition live and die with that card's views (BaseKtFragment
    /// `stopCondition`). So a field on a card that isn't showing is never
    /// cleared when it hides, and gets no default when it shows. Empty until
    /// a card renders.
    @ObservationIgnored private(set) var liveCardIds: Set<Int> = []

    func isLive(cardId: Int) -> Bool { liveCardIds.contains(cardId) }

    /// The shown card's views are going: Android's CardChangedEvent stops
    /// their observers before the next card is built (BaseKtFragment.kt:27-32).
    func retireLiveCards() { liveCardIds = [] }

    /// Record every field's visibility without acting on it, as if every card
    /// had been built at once, which makes them all live. The form primes one
    /// card at a time instead, as it renders it (`onCardRendered`). A value
    /// sitting in a field that is already hidden is kept, as on Android: only
    /// a transition to hidden clears.
    @MainActor
    func primeVisibilityState() {
        // Every value is loaded, so a dynamic group's choices can be read.
        resolveDynamicChoiceSelections()
        liveCardIds = Set(cards.compactMap { ($0 as? AMSFormCard)?.cardId })
        for field in getAllFields() {
            field.lastKnownVisible = field.ownVisibility()
        }
    }

    /// A value change a build raised, on the template whose field raised it:
    /// this one, or an embedded entry or a table row, each of which is built
    /// as a form of its own (AMSUIEmbeddedListCard.kt:96-109, AMSUITable.kt:
    /// 80-84), and whose change goes by the entry rule (`jsEventHandler`).
    private struct RaisedChange {
        let template: AMSTemplate
        let dataId: Int
    }

    /// Android building a card: `FormCardFragment` on open, on every tab
    /// switch and link move, and on `reloadScreen` after a reply or resend
    /// (EditMessage.java:841-885). Only that card's fields, hidden ones
    /// included, since `viewForField` builds every view and sets visibility
    /// afterwards (AMSUI.kt:183-277). The card becomes the live one, primed
    /// as it is built.
    ///
    /// Each build puts what the view writes — a date default
    /// (AMSUIDateField.kt:44-50), a switch's "off" side (AMSUIChoiceGroup.kt:
    /// 110-114), a range's initial value (AMSUIRangeField.kt:38-46) — and a
    /// field showing by its own rule then takes its display default
    /// (AMSUI.kt:269-274). An embedded card's entries are built where the
    /// field sits, with the rest. Only once every view is built do the value
    /// changes they raised run, one per field and in field order: an editable
    /// popup, multiple or switch group (AMSUIChoiceGroup.kt:63, 91, 115; a
    /// radio group's is commented out at 154, a list field's at
    /// AMSUIListField.kt:138), every capture media field whatever its state
    /// (AMSUIMediaField.kt:179, 334-335), a range that took its default, and
    /// a display default again — a visible popup with nothing selected is
    /// raised twice, as there. None of it runs when the message's script is
    /// blank (EditMessageUtils.kt:756-760).
    ///
    /// A list card has no fields of its own to build; it only takes over as
    /// the live card.
    ///
    /// `displayed` is the form whose screen the card is on — this template
    /// when it is the form showing, the form holding it when it is an
    /// embedded entry just added — for the entry rule its embedded entries'
    /// changes are raised by (`jsEventHandler`).
    @MainActor
    func onCardRendered(_ card: AMSCard, editable: Bool, zinData: ZinData?, displayed: AMSTemplate? = nil) {
        liveCardIds = [card.cardId]
        guard let formCard = card as? AMSFormCard else { return }
        var raised: [RaisedChange] = []
        var built: [AMSTemplate] = [self]
        build(formCard.fields, editable: editable, raised: &raised, built: &built)
        AMSTemplate.runRaised(raised, reconciling: built, displayed: displayed, zinData: zinData)
    }

    /// Android building a table's rows (`buildTableView`, AMSUITable.kt:
    /// 66-95): every row's cells first — each field of the entry, whatever
    /// card it sits on (`childTemplate.allFields()`, :59, 191-193) — then the
    /// value changes they raised, row by row. A table builds all its rows
    /// each time: shown, back on screen, after an add or a delete
    /// (ListCardFragment.kt:377-385, 419-425; AMSUIEmbeddedListCard.kt:41-80).
    ///
    /// Drawn as a concertina (`concertina`), each entry is built as its
    /// section is, at the same moments (`buildAsConcertinaSection`).
    @MainActor
    static func renderTableRows(_ entries: [AMSTemplate], editable: Bool, zinData: ZinData?,
                                displayed: AMSTemplate? = nil, concertina: Bool = false) {
        var raised: [RaisedChange] = []
        var built: [AMSTemplate] = []
        for entry in entries {
            if concertina {
                entry.buildAsChildForm(editable: editable, raised: &raised, built: &built)
            } else {
                entry.buildAsTableRow(editable: editable, raised: &raised, built: &built)
            }
        }
        runRaised(raised, reconciling: built, displayed: displayed, zinData: zinData)
    }

    /// A JS result replaced a list card's entries. An embedded table on the
    /// card being shown rebuilds its rows on any value change at the card's
    /// dataId (AMSUIEmbeddedListCard.kt:41-64), which the result's "js result
    /// change" is (EditMessageUtils.kt:885-889). Any other presentation keeps
    /// what it built: a table screen and an inline editor watch no such
    /// change, and an embedded card's flat rows are built once with the card.
    @MainActor
    func listCardEntriesReplaced(_ listCard: AMSListCard, zinData: ZinData?, displayed: AMSTemplate? = nil) {
        guard listCard.displayAsTable else { return }
        let embeddedOnLiveCard = cards.contains { card in
            guard let formCard = card as? AMSFormCard, liveCardIds.contains(formCard.cardId) else { return false }
            return formCard.fields.contains { ($0 as? AMSEmbeddedListCardField)?.listCardId == listCard.cardId }
        }
        guard embeddedOnLiveCard else { return }
        listCard.renderRows(editable: messageEditable && listCard.allowEdit, zinData: zinData, displayed: displayed,
                            embedded: true)
    }

    /// Build this entry as a table row: all its form cards' fields, every
    /// one of them live.
    @MainActor
    private func buildAsTableRow(editable: Bool, raised: inout [RaisedChange], built: inout [AMSTemplate]) {
        let formCards = cards.compactMap { $0 as? AMSFormCard }
        liveCardIds = Set(formCards.map(\.cardId))
        built.append(self)
        build(formCards.flatMap(\.fields), editable: editable, raised: &raised, built: &built)
    }

    /// Build this entry as its child form, as a concertina section and a
    /// flat embedded entry draw it (`childFormViews`, AMSUI.kt:184-211 on
    /// GRADLE_9_CHILDLISTS 86e7dd0d): each of its `childFormCards` as
    /// `buildLayout` builds a form card, hidden cards included, every one of
    /// them live. A child with no form card builds nothing.
    @MainActor
    private func buildAsChildForm(editable: Bool, raised: inout [RaisedChange], built: inout [AMSTemplate]) {
        let formCards = childFormCards
        liveCardIds = Set(formCards.map(\.cardId))
        built.append(self)
        build(formCards.flatMap(\.fields), editable: editable, raised: &raised, built: &built)
    }

    /// Build `fields` as `viewForField` does, one after another: put what
    /// each view puts, prime its visibility, and note what it raises.
    @MainActor
    private func build(_ fields: [AMSField], editable: Bool, raised: inout [RaisedChange], built: inout [AMSTemplate]) {
        func raise(_ dataId: Int) { raised.append(RaisedChange(template: self, dataId: dataId)) }
        for field in fields {
            switch field {
            case let text as AMSTextField:
                // Shown as text when it never takes input or the container
                // or its dynamic editability says no (AMSUITextField.kt:110),
                // styled by the data as it stands at this point in the build.
                text.buildStyle(asText: text.isNonEditable || !text.isEditable(in: self, container: editable), in: self)
            case let date as AMSDateField:
                seedDateDefault(date)
            case let choice as AMSChoiceGroupField:
                // `_isEditable`: the dynamic value when present, else the
                // container's (AMSUI.kt:191-196); no choices, no control
                // (AMSUIChoiceGroup.kt:169-201).
                let offered = choice.currentChoices(in: self).count
                guard choice.isEditable(in: self, container: editable), offered > 0 else { break }
                // Each control reads the group's selections as it is built —
                // a radio group and a switch there and then, a popup and a
                // multiple group on their first change event — which puts
                // an empty entry in the data map (AMSUIChoiceGroup.kt:110,
                // 140, 223), shown or not.
                choice.markDataEntry()
                switch choice.type {
                case .popup, .multiple:
                    raise(choice.realDataId)
                case .exclusive where choice.showAsSwitch:
                    // The switch reads choices[0] and [1]; with one dynamic
                    // choice Android crashes there, so nothing to copy.
                    if !choice.hasSelection, offered >= 2 {
                        choice.singleValue = 1
                        willWriteProgrammatically(choice, newValue: ZinSetUp.stringValue(of: choice, temp: self) ?? "")
                    }
                    raise(choice.realDataId)
                case .exclusive:
                    break
                }
            case let range as AMSRangeField:
                if seedRangeDefault(range) {
                    raise(range.realDataId)
                }
            case let media as AMSMediaField where media.isCapture:
                raise(media.realDataId)
            case let embedded as AMSEmbeddedListCardField:
                // Only while the data holds the card's list and its child
                // template is here to build the entries with. The entries
                // take the container's editability, not the field's dynamic
                // one (AMSUI.kt:246-249, AMSUIEmbeddedListCard.kt:33).
                let listCard = cardWithId(embedded.listCardId) as? AMSListCard
                // A table's view is made afresh here, a concertina's with a
                // state of its own (AMSUIEmbeddedListCard.kt:36-51).
                if let listCard, listCard.displayAsTable { listCard.concertinaBuiltAfresh() }
                if let listCard, listCard.isHydrated, listCard.entryListInData {
                    let entriesEditable = editable && listCard.allowEdit
                    for entry in listCard.templates {
                        if listCard.displayAsTable && !listCard.drawsAsConcertina {
                            entry.buildAsTableRow(editable: entriesEditable, raised: &raised, built: &built)
                        } else {
                            entry.buildAsChildForm(editable: entriesEditable, raised: &raised, built: &built)
                        }
                    }
                }
                if let listCard, listCard.displayAsTable { listCard.concertinaRebuilt(embedded: true) }
            default:
                break
            }
            let visible = field.ownVisibility()
            field.lastKnownVisible = visible
            if visible, let choice = field as? AMSChoiceGroupField {
                // `setDefaultValueOnVisible` reads the selections too,
                // editable or not (AMSUI.kt:270-274).
                choice.markDataEntry()
                if applyDefaultOnVisible(field) {
                    willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: self) ?? "")
                    raise(field.realDataId)
                }
            }
        }
    }

    /// Run what a build raised, in order, each raised on the template whose
    /// field raised it and run by the entry rule (`jsEventHandler`), then
    /// settle every template built and every other one that ran.
    @MainActor
    private static func runRaised(_ raised: [RaisedChange], reconciling built: [AMSTemplate],
                                  displayed: AMSTemplate?, zinData: ZinData?) {
        var scripted: [ObjectIdentifier: Bool] = [:]
        var settling = built
        for change in raised {
            let key = ObjectIdentifier(change.template)
            let runs = scripted[key] ?? change.template.combinedJS(zinData: zinData).isNotBlank()
            scripted[key] = runs
            if runs, let handler = change.template.fireValueActions(dataId: change.dataId, displayed: displayed, zinData: zinData),
               !settling.contains(where: { $0 === handler }) {
                settling.append(handler)
            }
        }
        for template in settling {
            template.reconcileVisibility(zinData: zinData, displayed: displayed)
        }
    }

    /// Android binding an inline list-card entry (`ListEditItemAdapter
    /// .onBind`, ListCardRecyclerFragment.kt:241-258): on first display, on
    /// scrolling back, and after a list pick in it. This entry's root card
    /// becomes live, and its fields get what the inline editor's own builders
    /// do, which isn't what a form card's do.
    ///
    /// First every field's init function: a date default whatever the
    /// message (:917-926), and on an editable message a popup's first choice
    /// with its value change (:1344-1351), a switch's "off" side (:1373-1379)
    /// and a range's initial value (:818-822), both silent — whether or not
    /// the field is showing. Then each field's change functions: every
    /// capture media field raises its value change (:1283-1286), and a field
    /// showing by its own rule takes its display default (:585-592).
    ///
    /// `displayed` is the form whose list card shows the entry, for the entry
    /// rule its changes are raised by (`jsEventHandler`).
    @MainActor
    func onInlineEntryBound(editable: Bool, zinData: ZinData?, displayed: AMSTemplate? = nil) {
        guard let card = rootCard() as? AMSFormCard else { return }
        liveCardIds = [card.cardId]
        var raised: [Int] = []
        // Read-only text, by the same test the inline editor builds its
        // TextView on (ListCardRecyclerFragment.kt:610).
        func asText(_ text: AMSTextField) -> Bool { text.isNonEditable || !text.isEditable(in: self, container: editable) }
        for field in card.fields {
            if let text = field as? AMSTextField {
                text.bindStyleInline(asText: asText(text), initPass: true, in: self)
            }
            if let date = field as? AMSDateField {
                seedDateDefault(date)
            }
            guard editable else { continue }
            // The inline editor reads the template's choices (`getChoices(null)`).
            if let choice = field as? AMSChoiceGroupField, !choice.choices.isEmpty, !choice.hasSelection {
                if choice.type == .popup {
                    choice.singleValue = 0
                    willWriteProgrammatically(choice, newValue: ZinSetUp.stringValue(of: choice, temp: self) ?? "")
                    raised.append(choice.realDataId)
                } else if choice.type == .exclusive, choice.showAsSwitch {
                    choice.singleValue = 1
                    willWriteProgrammatically(choice, newValue: ZinSetUp.stringValue(of: choice, temp: self) ?? "")
                }
            } else if let range = field as? AMSRangeField, range.passthroughItem == nil {
                // `data.containsKey`: a held value of another type stays.
                seedRangeDefault(range)
            }
        }
        for field in card.fields {
            if let text = field as? AMSTextField {
                text.bindStyleInline(asText: asText(text), initPass: false, in: self)
            }
            if let media = field as? AMSMediaField, media.isCapture {
                raised.append(media.realDataId)
            }
            let visible = field.ownVisibility()
            field.lastKnownVisible = visible
            if visible, let choice = field as? AMSChoiceGroupField {
                // The display default reads the selections (:585-592).
                choice.markDataEntry()
                if applyDefaultOnVisible(field) {
                    willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: self) ?? "")
                    raised.append(field.realDataId)
                }
            }
        }
        var handlers: [AMSTemplate?] = []
        if combinedJS(zinData: zinData).isNotBlank() {
            for dataId in raised {
                handlers.append(fireValueActions(dataId: dataId, displayed: displayed, zinData: zinData))
            }
        }
        settle(after: handlers, displayed: displayed, zinData: zinData)
    }

    /// Android `dateFieldView`: no value there, so the default goes in with
    /// no value change (AMSUIDateField.kt:44-50). A held value of another
    /// type is still a value (`data.get(id) == null` is the test). A field
    /// with no default stays empty until the user sets it. Returns whether
    /// anything was written.
    @discardableResult
    func seedDateDefault(_ date: AMSDateField, now: Date = Date()) -> Bool {
        guard !date.hasValue, date.passthroughItem == nil, let value = date.defaultValue(now: now) else { return false }
        date.longValue = Int64(value.timeIntervalSince1970) * 1000
        // Silent: the view's onChange must not run JS for it either.
        willWriteProgrammatically(date, newValue: ZinSetUp.stringValue(of: date, temp: self) ?? "")
        return true
    }

    /// A range with nothing in the data map takes its initial value
    /// (AMSUIRangeField.kt:38-46). A held value of another type is replaced,
    /// as the view's `dv is AMSIntDataValue` test fails for it too. Returns
    /// whether anything was written.
    @discardableResult
    func seedRangeDefault(_ range: AMSRangeField) -> Bool {
        guard !range.hasValue else { return false }
        // Already at that number, the view sees no change to report.
        let moves = range.setValue != range.initialInt32
        range.setValue = range.initialInt32
        if moves {
            willWriteProgrammatically(range, newValue: ZinSetUp.stringValue(of: range, temp: self) ?? "")
        }
        return true
    }

    /// Fill each empty date field on `card` with its default — what building
    /// that card does, done on the model so no JS runs for it.
    func applyDateDefaults(in card: AMSFormCard, now: Date = Date()) {
        for case let date as AMSDateField in card.fields {
            seedDateDefault(date, now: now)
        }
    }

    /// `applyDateDefaults(in:)` for every form card, as if each were built.
    func applyDateDefaults(now: Date = Date()) {
        for case let card as AMSFormCard in cards {
            applyDateDefaults(in: card, now: now)
        }
    }

    /// Android's `setDefaultValueOnVisible`: a choice group with nothing
    /// selected takes the first choice if it's a popup, or the second (the
    /// "off" side) if it's an exclusive group shown as a switch
    /// (AMSUIChoiceGroup.kt:30-43); a range with no value takes its initial
    /// value (AMSUIRangeField.kt:24-30). Returns whether anything was written.
    @discardableResult
    func applyDefaultOnVisible(_ field: AMSField) -> Bool {
        if let choice = field as? AMSChoiceGroupField {
            guard !choice.hasSelection else { return false }
            // A popup takes its first choice whatever it offers now
            // (AMSUIChoiceGroup.kt:33-36): a dynamic one whose choices arrive
            // later — JS filling them on create — then shows the first of
            // them, as a spinner does.
            if choice.type == .popup {
                choice.singleValue = 0
                return true
            }
            // With a single dynamic choice Android's switch indexes
            // choices[1] and crashes (AMSUIChoiceGroup.kt:105-106), so there
            // is no default to copy.
            if choice.type == .exclusive, choice.showAsSwitch, choice.currentChoices(in: self).count != 1 {
                choice.singleValue = 1
                return true
            }
            return false
        }
        if let range = field as? AMSRangeField {
            // `data.containsKey`: a held value of another type counts.
            guard !range.hasValue, range.passthroughItem == nil else { return false }
            range.setValue = range.initialInt32
            return true
        }
        return false
    }

    // MARK: - Clear / reset on hide

    /// Android's `handleVisibilityChange` (AMSUI.kt:322-352), for the fields
    /// of the live card only: when a field flips from hidden to shown it takes
    /// its display default (popup → first choice, switch → off, range →
    /// initial value when it has none); when it flips from shown to hidden,
    /// `clearValueOnHide` drops its value, and either flag raises a value
    /// change for its slot so JS listening on it, and rules reading it, see
    /// the new state. `resetValueOnHide` restores nothing: every caller there
    /// passes a null default (AMSUI.kt:150, 266, 488; ListCardRecyclerFragment
    /// .kt:566). Only the field's own rule counts; a field set hiding clears
    /// nothing (AMSUI.kt:415-423). Runs after every value change (`onJS*`)
    /// because the view layer only re-renders — it never learns that a field
    /// it stopped drawing still held a value that `saveItems` would send.
    ///
    /// Iterates until stable so a clear that hides a second field clears that
    /// one too; capped so a template whose rules oscillate cannot spin.
    ///
    /// A cleared or defaulted field's change is raised on this template by
    /// the entry rule (`jsEventHandler`), `displayed` being the form
    /// showing; a holder that ran for it is settled afterwards.
    @MainActor
    func reconcileVisibility(zinData: ZinData? = nil, displayed: AMSTemplate? = nil) {
        guard !isReconcilingVisibility else { return }
        isReconcilingVisibility = true
        defer { isReconcilingVisibility = false }

        var holders: [AMSTemplate] = []
        var pass = 0
        repeat {
            var changed: [Int] = []
            for field in getAllFields() where liveCardIds.contains(field.rootCard?.cardId ?? Int.min) {
                let visible = field.ownVisibility()
                let was = field.lastKnownVisible
                field.lastKnownVisible = visible
                guard let was, was != visible else { continue }
                if visible {
                    // Came back: re-seed display defaults (AMSUI.kt:328-333),
                    // which for a choice group reads — and so makes — its
                    // entry again.
                    (field as? AMSChoiceGroupField)?.markDataEntry()
                    if applyDefaultOnVisible(field) {
                        willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: self) ?? "")
                        changed.append(field.realDataId)
                    }
                    continue
                }
                guard let cfg = field.visibilityConfig else { continue }
                // Android clears the value's own slot and raises the change
                // there, text included (AMSUI.kt:337-351).
                if cfg.clearValueOnHide {
                    clearValue(of: field)
                }
                if cfg.clearValueOnHide || cfg.resetValueOnHide {
                    // JS for this change is fired below; the view's onChange
                    // must not fire it a second time.
                    willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: self) ?? "")
                    changed.append(field.realDataId)
                }
            }
            if changed.isEmpty { break }
            for dataId in changed {
                if let handler = fireValueActions(dataId: dataId, displayed: displayed, zinData: zinData),
                   handler !== self, !holders.contains(where: { $0 === handler }) {
                    holders.append(handler)
                }
            }
            pass += 1
        } while pass < 5

        // The read-only text views' own observers, which like the
        // visibility ones exist only for the card showing.
        for case let text as AMSTextField in getAllFields() where liveCardIds.contains(text.rootCard?.cardId ?? Int.min) {
            text.restyle(in: self)
        }

        // What a holder's JS wrote is its data, whose rules are its own.
        for holder in holders {
            holder.reconcileVisibility(zinData: zinData, displayed: displayed)
        }
    }

    /// Remove a field's value the way Android's `data.remove(dataId)` does —
    /// no value at all, not the default text.
    func clearValue(of field: AMSField) {
        switch field {
        case let f as AMSTextField:
            f.clearStoredValue()
        case let f as AMSDateField:
            f.clearStoredValue()
        case let f as AMSRangeField:
            f.clearStoredValue()
        case let f as AMSChoiceGroupField:
            f.removeValue(choiceCount: f.currentChoices(in: self).count)
        case let f as AMSMediaField:
            f.clearMedia()
        case let f as AMSListField:
            f.clearSelection()
        default:
            break
        }
    }

    /// Fire the JS registered against a link-navigation event, the way the
    /// Android client posts `linkNavigationEvent(dataId)` after following a
    /// link command. Registered per sourceDataId, as `readActionEvent` does.
    @MainActor
    func onJSlink(dataId: Int, zinData: ZinData? = nil, displayed: AMSTemplate? = nil){
        let handler = raiseJS(.linkNavigation(dataId: dataId), displayed: displayed, zinData: zinData)
        settle(after: [handler], displayed: displayed, zinData: zinData)
    }

    /// Fire the JS registered against a named event, the way Android's
    /// `TRIGGER_EVENT` action posts `TriggerNamedEvent(eventName)`.
    ///
    /// Matches on the event name the template registered the action under. A
    /// command naming an event nothing listens for is a no-op, not an error —
    /// the server is free to send one ahead of the script that handles it.
    ///
    /// Raised on the template holding the button field or the command: an
    /// entry's, by the entry rule (`jsEventHandler`). A list card's menu
    /// command is the form's own, on the form's data (#20).
    @MainActor
    func onJSnamed(eventName: String, zinData: ZinData? = nil, displayed: AMSTemplate? = nil){
        let handler = raiseJS(.named(eventName), displayed: displayed, zinData: zinData)
        settle(after: [handler], displayed: displayed, zinData: zinData)
    }

    @MainActor
    func onJScard(cardId: Int, zinData: ZinData? = nil, displayed: AMSTemplate? = nil){
        // Android `DidNavigateToCardEvent` → TAB_NAVIGATION(newCardId): the
        // card arrived at, registered by sourceCardId.
        let handler = raiseJS(.tabNavigation(cardId: cardId), displayed: displayed, zinData: zinData)
        settle(after: [handler], displayed: displayed, zinData: zinData)
    }
    
    func getAllFields() -> [AMSField]{
        var fields: [AMSField] = []
        for card in cards {
            if let formCard = card as? AMSFormCard {
                fields.append(contentsOf: formCard.fields)
            }
        }
        return fields
    }
    
    func fieldWithExLabel(exLabel: String) -> AMSField?{
        let allFields = self.getAllFields()
        return allFields.first(where: {$0.externalLabel == exLabel})
    }
    
    func metaWithExLable(exLabel: String) -> AMSMetaData?{
        return self.metaData?.first(where: {$0.key == exLabel})
    }
    
    @MainActor
    func repopulate(mssItems: [MessageItem], zinData: ZinData? = nil) {
        // Upserted, so a repeated id keeps its last value, as a map put does.
        // Only what Android's map could hold: an older build stored DOUBLEs
        // and emptied MAP shells that nothing used to send. A sub-form's MAP
        // is one of these until a link opens it (`linkedForm`).
        extraItems = []
        linkedForms = [:]
        let owned = ownedDataIds()
        for item in mssItems where !owned.contains(Int(item.id)) && item.isAndroidDataValue {
            setExtraItem(item)
        }
        // Every field sharing a slot is loaded with its item here, so none
        // copies another's as the load goes; the first holds the slot until
        // something writes it.
        slotWriters = [:]
        slotSyncPaused += 1
        defer { slotSyncPaused -= 1 }
        for card in self.cards {
            if card is AMSFormCard{
                let formCard = card as! AMSFormCard
                formCard.clearFields()
                formCard.populateFields(mssItems: mssItems, zinData: zinData)
            }else if let listCard = card as? AMSListCard{
                // The last item at the id wins, as a map put does. One that
                // is no list is kept in the card's slot as it came.
                let item = mssItems.last(where: { $0.id == listCard.dataId && $0.isAndroidDataValue })
                if let item, item.type != .MAPARRAY {
                    listCard.holdForeign(item)
                } else {
                    listCard.load(rows: item?.mapArrayValue ?? [])
                }
            }
        }
        // Entries exist from load, as on Android; nested cards hydrate
        // inside each entry's own repopulate.
        if let zinData {
            hydrateListCardEntries(zinData: zinData)
        }
    }

    /// Turn every list card's stored rows into entries.
    ///
    /// Android holds a card's entries as a MAP_LIST in the message data from
    /// the moment the message loads (AMSIO.java:1390-1398), and JS, validation,
    /// the max-entries gate and every save read that one list whether or not
    /// the card was ever shown (AMSIO.java:1593-1601). Doing it here rather
    /// than when a view first draws the card is what keeps the entries of a
    /// card nobody opened in a saved, sent, replied or auto-saved message.
    ///
    /// Each entry is decoded fresh from the stored child template, so no two
    /// entries — and no two messages — share a template instance. A card
    /// whose child template isn't on the device keeps its rows as they came
    /// (`isHydrated` stays false) and sends them back unchanged.
    @MainActor
    func hydrateListCardEntries(zinData: ZinData) {
        for listCard in getAllListCards() where !listCard.isHydrated {
            var entries: [AMSTemplate] = []
            for row in listCard.mapArrayValue {
                guard let entry = zinData.templateFor(numericId: listCard.childTemplateId) else { break }
                entry.parentTemplate = self
                entry.parentListCard = listCard
                // Before the values: nested entries inherit as they hydrate,
                // and status rules read it.
                entry.inheritMessageState(from: self)
                entry.repopulate(mssItems: row.items, zinData: zinData)
                entry.popolateMeta(mssItems: row.items)
                // Stored data as it is: date and display defaults are put
                // when the entry is shown, as Android's are on bind.
                entry.resolveDynamicChoiceSelections()
                entries.append(entry)
            }
            guard entries.count == listCard.mapArrayValue.count else { continue }
            listCard.replaceEntries(with: entries)
        }
    }

    /// Load this message's metadata, clearing anything it doesn't carry.
    ///
    /// A single AMSTemplate instance is shared by every message that uses the
    /// template, so metadata left behind by the previously opened message must
    /// be wiped — otherwise it drives visibility on the new message and
    /// `saveItems` writes it back out as if the user had entered it.
    func popolateMeta(mssItems: [MessageItem]) {
        guard let allMeta = self.metaData else { return }
        for meta in allMeta {
            if let owner = dynamicOwner(ofMetaDataId: meta.dataId) {
                // The dynamic field that shares this slot loaded it already
                // (`populateFields`).
                syncSharedMetadata(from: owner)
            } else if let item = mssItems.last(where: { $0.id == meta.dataId && $0.isAndroidDataValue }) {
                // The last item at the id, as a map put leaves it; one
                // `fromProtoData` never reads (a DOUBLE, a BOOLEAN, an empty
                // array — AMSIO.java:1357-1406) is no value at all, so it
                // neither reaches JS nor goes back out.
                meta.set(from: item)
            } else {
                meta.clear()
            }
        }
    }

    /// Start this template as a new list-card entry, the way Android's
    /// `CardManager.addSubFormEntry` does (CardManager.java:251-276): the
    /// child's default text, then its default data. Parented first, so its JS
    /// runs in the root's scope and it is as editable as the message it joins.
    /// Date, popup and switch defaults are the entry's render's to put, when
    /// and if it is shown (`onInlineEntryBound`, `onCardRendered`).
    @MainActor
    func prepareAsNewEntry(of parent: AMSTemplate?, in listCard: AMSListCard? = nil, zinData: ZinData?) {
        parentTemplate = parent
        parentListCard = listCard
        if let parent { inheritMessageState(from: parent) }
        // The child's defaults go in as they are (CardManager.java:224-228,
        // 259-265): no list-field typing, which only `newMessage` does.
        applyCreationDefaults(zinData: zinData)
    }

    /// Open the linked template a template link names, as Android's
    /// `viewSiblingTemplate` does (CardManager.java:292-327): the sub-form
    /// already made at `key` again, as it was left; else one decoded for
    /// this message alone, filled from the MAP the data holds there with
    /// nothing added, or — with none — seeded with the linked template's
    /// default text and default data (`setDefaultFieldValues`,
    /// `setDefaultData`, :74-90, 782-802): no list-field typing, which only a
    /// new message gets, and no CREATE_MSG. It is parented here and takes the
    /// message's status and editability before any value goes in, and is
    /// kept at `key` before its root card is looked at, so a linked template
    /// with none still puts its MAP in the data.
    ///
    /// Nil when there is nothing to show — the template isn't on the device,
    /// it has no root card, the value at `key` isn't a MAP (where Android's
    /// cast fails) or the slot is one of this form's own — and nothing is
    /// said: Android ignores `viewSiblingTemplate`'s false
    /// (EditMessageUtils.kt:389-394).
    @MainActor
    func linkedForm(templateId: Int64, at key: Int, zinData: ZinData) -> AMSTemplate? {
        if let open = linkedForms[key], open.templateId == templateId {
            return open.rootCard() != nil ? open : nil
        }
        guard !ownedDataIds().contains(key) else { return nil }
        let payload: (items: [MessageItem], key: String)?
        // The bytes behind the other sub-form's photos, which it hasn't
        // saved yet (see below).
        var unsaved: (attachments: [AMSAttachment], serverIds: [String], heldIds: [String])?
        if let other = linkedForms[key] {
            // Another link's template at the same id: the data is the
            // slot's, and the template the link names shows it.
            payload = (ZinMessage.record(of: other, zinData: zinData), other.linkItemKey)
            unsaved = ZinMessage.heldAttachments(of: other, zinData: zinData)
        } else if let item = extraItems.last(where: { $0.id == Int32(clamping: key) }) {
            guard item.type == .MAP, let map = item.mapArrayValue.first else { return nil }
            payload = (map.items, item.key)
        } else {
            payload = nil
        }
        guard let sibling = zinData.templateFor(numericId: templateId) else { return nil }
        sibling.parentTemplate = self
        sibling.isSibling = true
        sibling.linkItemKey = payload?.key ?? ""
        sibling.inheritMessageState(from: self)
        if let payload {
            // Android's sub-forms share the MAP, attachment objects and all
            // (CardManager.java:292-327), so a photo taken in the other one
            // shows here. Its record names only the uuid, and the message's
            // stored bytes don't have it until the next save — in a draft
            // that never left, the load would drop it as never uploaded. So
            // for this load the root also holds what the other one holds.
            let root = messageRoot
            let held = root.messageAttachments
            if let unsaved {
                let base = held ?? MessageAttachments(byId: [:], uuidsLeftDevice: true, uuidsAreStrings: androidStatus == .in)
                root.messageAttachments = base.adding(unsaved.attachments, serverIds: unsaved.serverIds, heldIds: unsaved.heldIds)
            }
            sibling.repopulate(mssItems: payload.items, zinData: zinData)
            sibling.popolateMeta(mssItems: payload.items)
            root.messageAttachments = held
        } else {
            sibling.applyCreationDefaults(zinData: zinData)
        }
        sibling.resolveDynamicChoiceSelections()
        // The sub-form holds the slot now, and the save writes its MAP from
        // it — in the stored MAP's place, which stays in `extraItems` so the
        // message's items keep their order: opening a sub-form and changing
        // nothing is no change (`ZinOpenMessage.hasChanges`), as Android's
        // MAP stays where it is in the data.
        linkedForms[key] = sibling
        return sibling.rootCard() != nil ? sibling : nil
    }

    /// The form's load of a message, in Android's order: the stored data as it
    /// is (`viewMessage`, CardManager.java:166-174, and `resendCurrentMessage`,
    /// :141-164), or — for a message being made now — the defaults a new
    /// message or reply starts with (`newMessage` :57-70,
    /// `replyToCurrentMessage` :92-119). Then CREATE_MSG, or REPLY_TO_MSG for
    /// a reply, raised before any card is built (EditMessage.java:364-369,
    /// EditMessageUtils.kt:1165-1167, 1317-1325): a resend raises CREATE_MSG
    /// even though it keeps the reply link. Date, popup and switch defaults
    /// come after, when the card renders (`onCardRendered`).
    ///
    /// An incoming message on an autoReply template goes straight to a reply
    /// (EditMessageUtils.kt:1158-1171); `replyAllowed` only governs the Reply
    /// menu item.
    @MainActor
    func load(_ message: ZinMessage, zinData: ZinData?) -> LoadOutcome {
        let items = message.items
        mssStat = message.status
        adoptStatus(of: message)
        // Before the values, which look their bytes up in it.
        adoptAttachments(of: message)
        // Also makes every list card's entries, nested ones included, each
        // inheriting the status just adopted.
        repopulate(mssItems: items, zinData: zinData)
        popolateMeta(mssItems: items)
        // Stored is made already: an auto-saved draft reopened is a draft.
        let creation = message.modelContext == nil ? self.creation : nil
        if creation == .compose || creation == .reply {
            // A reply's items are the original's, which Android puts over
            // the defaults (`msgData.putAll`, :104-106). Only a new message
            // has its list-field defaults typed first (:65-66).
            applyCreationDefaults(missingFrom: items, zinData: zinData, newMessage: creation == .compose)
        }
        // Every value is loaded, so a dynamic group's choices can be read.
        resolveDynamicChoiceSelections()
        if let creation {
            onJSevent(creation == .reply ? .reply : .create, zinData: zinData)
        }
        if androidStatus == .in, settings.autoReply {
            return .autoReply
        }
        return .show
    }

    /// What a message, reply or entry starts with: Android's
    /// `setDefaultFieldValues` then `setDefaultData` (CardManager.java:74-90,
    /// 782-802). A non-empty default text goes into the data only for a STRING
    /// field that isn't display-only; an input or a display-only field only
    /// ever shows it (`displayText`). The template's default data follows and
    /// wins where both name a dataId. A dataId in `mssItems` — a reply's
    /// original — gets neither, since those items went in over them.
    @MainActor
    func applyCreationDefaults(missingFrom mssItems: [MessageItem] = [], zinData: ZinData? = nil, newMessage: Bool = false) {
        let supplied = Set(mssItems.map { Int($0.id) })
        for case let text as AMSTextField in getAllFields() where text.type == .nonEditable && !text.isDisplayOnly {
            guard let defaultText = text.defaultText, !defaultText.isEmpty, !supplied.contains(text.dataId) else { continue }
            if !text.valueLivesElsewhere {
                text.stringValue = defaultText
            } else if var item = ZinJSON.ownSlotItem(for: text, from: defaultText) {
                // Put at the field's own dataId (`f.getDataId()`), which for
                // a dynamic field isn't where its value is: a metadata
                // entry's slot, or one nothing on the form owns.
                if let meta = metaWithId(text.dataId) {
                    item.key = meta.key
                    meta.set(from: item)
                } else {
                    setExtraItem(item)
                }
            }
        }
        applyDefaultData(missingFrom: mssItems, zinData: zinData, newMessage: newMessage)
    }

    /// Populate fields from the template's messageDefaultData. The gateway bakes
    /// STANDARD defaults plus the mobile account's userInfo (mapped onto the
    /// template's defaultable elements) into messageDefaultData at sync time;
    /// this applies those values to a new, blank message.
    @MainActor
    func applyDefaultData(zinData: ZinData? = nil) {
        applyDefaultData(missingFrom: [], zinData: zinData)
    }

    /// Apply the template's default data for every dataId the message doesn't
    /// carry an item for, leaving values the message did supply untouched.
    ///
    /// Only a message being made gets it (`applyCreationDefaults`): Android
    /// opens a stored draft, a received or sent message and a resend copy on
    /// its data as it is (CardManager.java:141-174). A reply passes the
    /// original's items, which Android puts over the defaults.
    ///
    /// `setDefaultData` puts every key, typed (CardManager.java:782-802): a
    /// list field takes its id and shows the row, or shows it missing; a
    /// metadata entry keeps the value's type; a key nothing on the form owns
    /// is kept and sent. `newMessage` first types list-field defaults as
    /// `newMessage` does (`normaliseListFieldDefaults`).
    @MainActor
    func applyDefaultData(missingFrom mssItems: [MessageItem], zinData: ZinData? = nil, newMessage: Bool = false) {
        guard let defaults = self.defaultData else { return }
        let suppliedIds = Set(mssItems.map { Int($0.id) })
        var values = defaults.dict.filter { !suppliedIds.contains($0.key) }
        if newMessage {
            normaliseListFieldDefaults(&values, zinData: zinData)
        }
        forEachValueSlot(in: values) { value, field, meta in
            if let field {
                AMSTemplate.applyDefault(value: value, to: field, zinData: zinData)
            } else if let meta {
                meta.set(fromValue: value)
            }
        }
        let owned = ownedDataIds()
        for (dataId, value) in values.sorted(by: { $0.key < $1.key }) where !owned.contains(dataId) {
            // Keyed by the field whose own dataId it is, if any: a dynamic
            // field's, as its default text is (`applyCreationDefaults`).
            if let item = MessageItem.fromValue(value, id: Int32(dataId), key: fieldWithDataId(dataId)?.key ?? "") {
                setExtraItem(item)
            }
        }
    }

    /// The default RESTORE_DEFAULT puts back at `dataId`. On a message being
    /// composed it is the one `newMessage` typed: Android's
    /// `applyListFieldDefaults` rewrites the template's own default data
    /// (CardManagerExtensions.kt:130-134), which EditMessageUtils.kt:692-699
    /// then reads, so a list-field default it dropped restores nothing and
    /// raises nothing. Any other message restores the default as it is.
    @MainActor
    private func restorableDefault(at dataId: Int, zinData: ZinData?) -> Any? {
        guard let value = defaultData?.dict[dataId] else { return nil }
        guard creation == .compose else { return value }
        var one = [dataId: value]
        normaliseListFieldDefaults(&one, zinData: zinData)
        return one[dataId]
    }

    /// Android `applyListFieldDefaults` (CardManagerExtensions.kt:113-139),
    /// which only `newMessage` runs (CardManager.java:65-66): a STRING default
    /// for a list field whose list has INT ids becomes that int, or is
    /// dropped when it isn't one. A list with STRING ids, or one the device
    /// doesn't have, keeps its default as it is.
    @MainActor
    private func normaliseListFieldDefaults(_ values: inout [Int: Any], zinData: ZinData?) {
        for case let field as AMSListField in getAllFields() {
            guard let raw = values[field.dataId] as? String,
                  let list = zinData?.getListByNumeric(numericId: field.listId), list.identityClassType == .INT else { continue }
            // Kotlin's `toIntOrNull`: an optional sign, digits, 32 bits.
            if let id = Int32(raw) {
                values[field.dataId] = Int(id)
            } else {
                values.removeValue(forKey: field.dataId)
            }
        }
    }

    /// Visit each value of a batch with the field whose value lives at its
    /// dataId, else the metadata there. Dynamic choice groups come last:
    /// their labels resolve against choices that the same batch may be
    /// supplying, and a dictionary has no order.
    @MainActor
    private func forEachValueSlot(in values: [Int: Any], _ body: (Any, AMSField?, AMSMetaData?) -> Void) {
        var deferred: [(Any, AMSField)] = []
        for (dataId, value) in values {
            if let field = fieldWithValueId(dataId) {
                if field is AMSChoiceGroupField, field.isDynamicField {
                    deferred.append((value, field))
                } else {
                    body(value, field, nil)
                }
            } else if let meta = metaWithId(dataId) {
                body(value, nil, meta)
            }
        }
        for (value, field) in deferred { body(value, field, nil) }
    }

    @MainActor
    @discardableResult
    private static func applyDefault(value: Any, to field: AMSField, zinData: ZinData?) -> Bool {
        applyValue(value, to: field, attachments: [:], zinData: zinData)
    }

    /// Write a wire-shaped value (String / Int / Int64 / Date / [Int] /
    /// [String] / a map) onto whichever field type it lands on. Shared by
    /// default data, restore default, set-value and remote-load merges, so
    /// all of them interpret the server's values the same way.
    ///
    /// Each is Android's `data.put(realDataId, value)` with the value's own
    /// type (CardManager.java:687-691, 782-802), which each view then reads
    /// as far as its type allows (AMSModel.kt:16-95): a value of another
    /// type is held as it came (`passthroughItem`), shows as the field's
    /// view shows it, and is sent back unchanged. Returns whether anything
    /// was written: false for a value no data map holds (`fromValue` has no
    /// item for it), and for a list field given no id.
    @MainActor
    @discardableResult
    static func applyValue(_ value: Any, to field: AMSField, attachments: [String: AMSAttachment], zinData: ZinData? = nil) -> Bool {
        // The value as the data map holds it, keyed as a loaded one is.
        func held() -> MessageItem? {
            MessageItem.fromValue(value, id: Int32(clamping: field.realDataId), key: field.externalLabel ?? field.key)
        }
        if let txt = field as? AMSTextField {
            // A STRING is the text, "" included. Anything else — an INT, a
            // LONG, a date, an array — is held: display text shows its Java
            // text, an input nothing (`as? AMSStringDataValue`, AMSModel.kt:
            // 34-53), JS gets it typed and the wire has it back as it came.
            if let s = value as? String {
                txt.stringValue = s
            } else if let item = held() {
                txt.hold(item)
            } else {
                return false
            }
            return true
        } else if let dateField = field as? AMSDateField {
            // Only a DATE is the date (`as? AMSDateDataValue`, AMSModel.kt:
            // 22-26), to the millisecond. A STRING — an ISO date included —
            // an INT or a LONG is held: the field shows no value, gets no
            // default (AMSUIDateField.kt:45-50) and sends it back so.
            guard let item = held() else { return false }
            if item.type == .DATE {
                dateField.longValue = item.longValue
            } else {
                dateField.clearStoredValue()
                dateField.passthroughItem = item
            }
            return true
        } else if let range = field as? AMSRangeField {
            // Only an INT is a range value (`dv is AMSIntDataValue`,
            // AMSUIRangeField.kt:38-46). Anything else — a LONG, a STRING —
            // is held, with no value, until a render puts the initial value
            // over it.
            guard let item = held() else { return false }
            if item.type == .INT {
                range.setValue = item.intValue
            } else {
                range.clearStoredValue()
                range.passthroughItem = item
            }
            return true
        } else if let media = field as? AMSMediaField {
            // The data item carries the attachment's uuid; the bytes arrive
            // separately in the same response. Android's fromProtoData puts
            // the attachment at the dataId under the server's uuid, and it is
            // sent back so, inline (LoadRemoteData.java:72-98, AMSIO.java:
            // 1366-1367) — not re-encoded under a new uuid and uploaded.
            if let uuid = value as? String, let attachment = attachments[uuid] {
                return media.restore(attachment)
            }
            // Anything else goes in as it is, replacing what the field held
            // (`data.put`): no attachment to show, sent back as it came.
            guard let item = held() else { return false }
            media.clearMedia()
            media.passthroughItem = item
            return true
        } else if let list = field as? AMSListField {
            // Android puts the value at the dataId as it is, and the field
            // resolves it on every render (CardManager.java:687-691, 782-802;
            // AMSUIListField.kt:143-166): the row when the list has it, else
            // 'Item Missing From List.' with the id still sent — "" included.
            if let record = value as? TranssendDictionary {
                // A MAP: a dynamic list's whole row, as the remote record or
                // default data carried it (AMSUIListField.kt:154-155).
                list.assignRow(MessageItem.items(fromValues: record), zinData: zinData)
                return true
            }
            if value is Int64, let item = held() {
                // A LONG, taken as a loaded message's is (`load`).
                list.load(item, zinData: zinData)
                return true
            }
            guard let id = ListIdentity(wireValue: value) else { return false }
            list.assign(id, zinData: zinData)
            return true
        } else if let choice = field as? AMSChoiceGroupField, choice.isDynamic {
            // Android's conversion on the next read (AMSModel.kt:55-83):
            // indices stand as they are, labels are looked up in the dynamic
            // choices, in order. Anything else — an INT or LONG among them —
            // is no INT_LIST and isn't converted: it stays as it came until
            // the group's read replaces it with an empty one (`hold`).
            let current = choice.currentChoices(in: choice.rootTemp)
            if let ints = value as? [Int] {
                choice.setSelections(ints.map { Int32(clamping: $0) }, choiceCount: current.count)
            } else if let strs = value as? [String] {
                choice.setSelections(strs.compactMap { current.firstIndex(of: $0).map { Int32($0) } }, choiceCount: current.count)
            } else if let s = value as? String {
                choice.setSelections(s.isNotBlank() ? current.firstIndex(of: s).map { [Int32($0)] } ?? [] : [],
                                     choiceCount: current.count)
            } else if let item = held() {
                choice.hold(item)
            } else {
                choice.setSelections([], choiceCount: current.count)
            }
            return true
        } else if let choice = field as? AMSChoiceGroupField {
            // Indices stand as they are, in their order, repeats and all.
            // Anything else stays as Android puts it there — it never
            // matches labels, let alone data values, nor takes a lone INT as
            // an index — until the group, not being dynamic, is read and
            // takes an empty selection in its place (`dv as?
            // AMSIntListDataValue`, AMSModel.kt:78-80, 85-95; `hold`).
            if let ints = value as? [Int] {
                choice.setSelections(ints.map { Int32(clamping: $0) }, choiceCount: choice.choices.count)
            } else if let item = held() {
                choice.hold(item)
            } else {
                choice.setSelections([], choiceCount: choice.choices.count)
            }
            return true
        }
        return false
    }

    /// Fold a remote-load record into the form: Android's
    /// `CardManager.mergeRemoteData`, `currentData().putAll(remoteData)`
    /// (CardManager.java:687-691), so every key the server returned lands.
    ///
    /// A field takes the value at the slot it lives at, a list field its id
    /// or row and a media field the attachment beside it (`applyValue`);
    /// metadata keeps the value's type; a list card's rows replace its
    /// entries, each holding the row's values and nothing else — no child
    /// defaults, as the entries of a loaded message; and a key nothing on
    /// the form owns is kept and sent. Each field written is marked as
    /// code's, so its view's onChange runs no JS: the merge raises its value
    /// changes itself, once, afterwards (`ZinRemoteLoad.apply`), and the
    /// views Android has only refresh (EditMessageUtils.kt:1146-1156).
    /// `displayed` is the form showing, for an embedded table rebuilt with
    /// new rows.
    @MainActor
    func mergeRemoteData(_ remoteData: TranssendDictionary, attachments: [String: AMSAttachment] = [:], zinData: ZinData? = nil,
                         displayed: AMSTemplate? = nil) {
        let owned = ownedDataIds()
        let listCards = getAllListCards()
        let cardIds = Set(listCards.map(\.dataId))
        // Put at an id nothing on the form owns, as the data map keeps it.
        func keep(_ value: Any, at dataId: Int) {
            guard !owned.contains(dataId),
                  let item = MessageItem.fromValue(value, id: Int32(clamping: dataId), key: fieldWithDataId(dataId)?.key ?? "") else { return }
            setExtraItem(item)
        }
        var unslotted = remoteData.dict.filter { !cardIds.contains($0.key) }
        forEachValueSlot(in: unslotted) { value, field, meta in
            if let field {
                unslotted.removeValue(forKey: field.realDataId)
                if putRemoteValue(value, in: field, attachments: attachments, zinData: zinData) {
                    willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: self) ?? "")
                } else {
                    // A separator, button or embedded card's placeholder
                    // holds no value: the id is still the data map's.
                    keep(value, at: field.realDataId)
                }
            } else if let meta {
                unslotted.removeValue(forKey: meta.dataId)
                meta.set(fromValue: value)
            }
        }
        for (dataId, value) in unslotted.sorted(by: { $0.key < $1.key }) {
            keep(value, at: dataId)
        }
        for listCard in listCards {
            // A MAP_LIST replaces the card's entries (AMSIO.java:1390-1398).
            // Anything else replaces them too, as `putAll` does, and is kept
            // in the card's slot as it came: no entries show, and it is sent.
            guard let value = remoteData[listCard.dataId] else { continue }
            guard let rows = value as? [TranssendDictionary] else {
                if let item = MessageItem.fromValue(value, id: Int32(clamping: listCard.dataId),
                                                    key: listCard.externalLabel ?? listCard.name) {
                    listCard.holdForeign(item)
                    listCardEntriesReplaced(listCard, zinData: zinData, displayed: displayed)
                }
                continue
            }
            listCard.load(rows: rows.map { MapArray(items: MessageItem.items(fromValues: $0)) })
            // Made as a loaded message's are; a card whose child template
            // isn't on the device keeps the rows as they came.
            if let zinData {
                // A uuid in these rows names the server's attachment, which
                // Android keeps as the STRING it came as (fromProtoData reads
                // rows with no attachments, AMSIO.java:1390-1398). The load's
                // rule for a draft that never left — such a uuid was never
                // uploaded, so it is dropped — isn't about these.
                let root = messageRoot
                let held = root.messageAttachments
                root.messageAttachments = MessageAttachments(byId: held?.byId ?? [:], uuidsLeftDevice: true, uuidsAreStrings: true,
                                                             serverStringIds: held?.serverStringIds ?? [],
                                                             heldStringIds: held?.heldStringIds ?? [])
                hydrateListCardEntries(zinData: zinData)
                root.messageAttachments = held
            }
            listCardEntriesReplaced(listCard, zinData: zinData, displayed: displayed)
        }
    }

    /// One merged value into the field whose value lives at its id, as
    /// `applyValue` puts it — held, where it isn't the field's own type, as
    /// the data map holds it after `putAll`: a "" or other non-date at a
    /// date, a LONG at a range, an INT or a date at a text field. What
    /// `applyValue` won't take — a date or array at a list field, a photo
    /// whose bytes aren't an image — is held as a loaded message's is
    /// (`AMSFormCard.populate`). Either way the field shows none of it and
    /// sends it back as it came, rather than keeping the value the server
    /// just replaced. False only for a field that holds no value at all.
    @MainActor
    private func putRemoteValue(_ value: Any, in field: AMSField, attachments: [String: AMSAttachment], zinData: ZinData?) -> Bool {
        if AMSTemplate.applyValue(value, to: field, attachments: attachments, zinData: zinData) { return true }
        guard let card = field.rootCard,
              let item = MessageItem.fromValue(value, id: Int32(clamping: field.realDataId), key: field.externalLabel ?? field.key),
              card.populate(field, from: item, zinData: zinData) else { return false }
        // Read now, as Android's group converts it on the next read
        // (AMSModel.kt:55-83); nothing else resolves it after the load.
        (field as? AMSChoiceGroupField)?.resolvePending(in: self)
        return true
    }

    /// Whether this form reads the device's position at all: the message's
    /// own stamp (`settings.captureLocation`, MessageSenderExtensions.kt:
    /// 407-434), a location command, or a GEO_STAMP action. Only such a form
    /// asks for a fix when it opens.
    var usesLocation: Bool {
        settings.captureLocation
            || cards.contains { card in card.commands.contains { $0 is AMSLocationCommand } }
            || (actions ?? []).contains { $0.type == .geostamp }
    }
    
    func fieldWithDataId(_ dataId: Int) -> AMSField? {
        return self.getAllFields().first{ $0.dataId == dataId }
    }

    /// The field whose value lives at `dataId` (`realDataId`): what a write to,
    /// or a read of, that slot of Android's data map reaches. A dynamic field
    /// is found by its `valueDataId`, not its own `dataId`, which stays the
    /// lookup for events, labels and validation lists (`fieldWithDataId`).
    /// Where several fields share the slot, the one holding it
    /// (`slotHolder`).
    func fieldWithValueId(_ dataId: Int) -> AMSField? {
        if let holder = slotHolder(at: dataId) { return holder }
        // A field that holds a value comes before one that holds none at the
        // same id — a separator or button (always at 0), an embedded card's
        // placeholder — as the data map's entry there is that field's.
        let fields = self.getAllFields()
        return fields.first { $0.realDataId == dataId && AMSTemplate.holdsValue($0) }
            ?? fields.first { $0.realDataId == dataId }
    }

    /// The fields whose value changes are raised on `dataId`.
    private func fieldsReportingValueChange(on dataId: Int) -> [AMSField] {
        return self.getAllFields().filter{ $0.valueChangeDataId == dataId }
    }

    /// The dynamic field that keeps its value at this metadata entry's dataId.
    /// On Android they are one slot of one data map; here the field owns it —
    /// loads it, saves it, sends it — and the metadata mirrors it, so JS still
    /// finds the value under the metadata's key, as `toJS` does there.
    func dynamicOwner(ofMetaDataId dataId: Int) -> AMSField? {
        return self.getAllFields().first{ $0.isDynamicField && $0.realDataId == dataId }
    }

    // MARK: - Fields sharing one value slot (Android's one data map)

    /// The fields that hold a value in the data map, which is what can
    /// share a slot: separators, buttons and embedded cards' placeholders
    /// hold none (`ownedDataIds`).
    private static func holdsValue(_ field: AMSField) -> Bool {
        switch field {
        case is AMSTextField, is AMSDateField, is AMSRangeField, is AMSChoiceGroupField, is AMSListField, is AMSMediaField:
            return true
        default:
            return false
        }
    }

    /// Every slot two or more fields keep their value at, with those fields
    /// in form order: dynamic fields with the same valueDataId, dynamic
    /// fields with none (all at -1, Field.java:47), or any fields otherwise
    /// sharing a realDataId. On Android each is one entry of the one data
    /// map every one of them reads and writes (AMSModel.kt:16-95). The
    /// template's cards and fields never change, so neither does this.
    @ObservationIgnored private var sharedSlotCache: [Int: [AMSField]]?
    private var sharedSlots: [Int: [AMSField]] {
        if let sharedSlotCache { return sharedSlotCache }
        let grouped = Dictionary(grouping: getAllFields().filter(AMSTemplate.holdsValue), by: \.realDataId)
            .filter { $0.value.count > 1 }
        sharedSlotCache = grouped
        return grouped
    }

    /// The fields sharing `field`'s slot, itself included; empty for a
    /// field that has its slot to itself.
    func slotSharers(of field: AMSField) -> [AMSField] {
        sharedSlots[field.realDataId] ?? []
    }

    /// The field that last wrote each shared slot. Reset by `repopulate`,
    /// after which the first field there holds it.
    @ObservationIgnored private var slotWriters: [Int: AMSField] = [:]

    /// While positive, a write is not copied to the fields sharing its slot:
    /// a load, which fills each of them itself, or a copy in progress.
    @ObservationIgnored private var slotSyncPaused = 0

    /// The field whose value is the shared slot's: the last to write it,
    /// else the first there. Nil for a slot only one field has. What reads
    /// the slot — rules, choices, JS's label for it — and what sends it.
    func slotHolder(at dataId: Int) -> AMSField? {
        guard let sharers = sharedSlots[dataId] else { return nil }
        if let writer = slotWriters[dataId], sharers.contains(where: { $0 === writer }) { return writer }
        return sharers.first
    }

    /// Whether the save sends `field`'s value: each slot goes out once,
    /// from the field holding it (toProtoData writes the data map by key,
    /// AMSIO.java:1543-1556) — duplicate ids were sent before.
    func sendsSlot(of field: AMSField) -> Bool {
        guard let holder = slotHolder(at: field.realDataId) else { return true }
        return holder === field
    }

    /// The dynamic choice group Android's sender converts the slot's value
    /// for (`template.dynmaicChoiceGroups`, the last such group at the slot,
    /// AMSTemplate.java:796-807; MessageSenderExtensions.kt:185-222), when
    /// `field` isn't one itself.
    func dynamicGroup(sharingSlotOf field: AMSField) -> AMSChoiceGroupField? {
        guard !(field is AMSChoiceGroupField && field.isDynamicField) else { return nil }
        return slotSharers(of: field).last { $0 is AMSChoiceGroupField && $0.isDynamicField } as? AMSChoiceGroupField
    }

    /// Copy a write into every other field sharing its slot, as each of them
    /// then reads it from Android's data map: the same value, shown as each
    /// field's type can show it (`AMSFormCard.populate`), or none. Only a
    /// write: a load fills every field itself, and a choice group's read
    /// isn't copied (`isReading`). The writer then holds the slot, and its
    /// shared metadata follows it last. The others' views refresh but raise
    /// no change of their own (`mirroredReport`).
    func syncSharedSlot(from field: AMSField) {
        guard slotSyncPaused == 0, !field.isReadingSlot else { return }
        let sharers = slotSharers(of: field)
        guard sharers.contains(where: { $0 === field }) else { return }
        slotWriters[field.realDataId] = field
        // Its own write: a copy an earlier write left here, which its view
        // never reported, is no longer what the view is about to report.
        field.mirroredReport = nil
        slotSyncPaused += 1
        defer { slotSyncPaused -= 1 }
        let item = slotItem(of: field)
        for sharer in sharers where sharer !== field {
            let before = sharer.reportToken
            copySlot(item, from: field, into: sharer)
            let after = sharer.reportToken
            if after != before { sharer.mirroredReport = after }
        }
        syncSharedMetadata(from: field)
    }

    /// What Android's data map holds at a field's slot, as an item the other
    /// fields there can take; nil when it holds nothing.
    func slotItem(of field: AMSField) -> MessageItem? {
        var item = MessageItem(id: Int32(clamping: field.realDataId), key: field.externalLabel ?? field.key, type: .UNKNOWN,
                               stringValue: "", stringArrayValue: [], intValue: 0, intArrayValue: [], floatValue: 0,
                               doubleValue: 0, longValue: 0, mapArrayValue: [])
        if let held = field.passthroughItem { return held }
        switch field {
        case let text as AMSTextField:
            guard let value = text.storedValue else { return nil }
            item.type = .STRING
            item.stringValue = value
        case let date as AMSDateField:
            guard date.hasValue else { return nil }
            item.type = .DATE
            item.longValue = date.longValue
        case let range as AMSRangeField:
            guard range.hasValue else { return nil }
            item.type = .INT
            item.intValue = range.setValue
        case let choice as AMSChoiceGroupField:
            if let pending = choice.pendingItem { return pending }
            guard choice.hasDataEntry else { return nil }
            item.type = .INTARRAY
            item.intArrayValue = choice.selections
        case let list as AMSListField:
            if let row = list.rowValue {
                item.type = .MAP
                item.mapArrayValue = [MapArray(items: row.items)]
            } else if let id = list.identity {
                if let asInt = id.intValue {
                    item.type = .INT
                    item.intValue = asInt
                } else {
                    item.type = .STRING
                    item.stringValue = id.value
                }
                if let row = list.listItm { item.mapArrayValue = [MapArray(items: row.items)] }
            } else {
                return nil
            }
        case let media as AMSMediaField:
            guard media.hasMediaValue, let uuid = media.attachmentId ?? media.uploadedAttachmentId else { return nil }
            item.type = .STRING
            item.stringValue = uuid
        default:
            return nil
        }
        return item
    }

    /// Put the slot's value in one of the fields sharing it: a list or media
    /// field takes another of its kind's value whole, row or attachment
    /// included; any other takes the item as a load would, after a clear.
    private func copySlot(_ item: MessageItem?, from source: AMSField, into target: AMSField) {
        if let list = target as? AMSListField, let other = source as? AMSListField, list.listId == other.listId {
            list.copyValue(of: other)
            return
        }
        if let media = target as? AMSMediaField, let other = source as? AMSMediaField {
            media.copyValue(of: other)
            return
        }
        clearValue(of: target)
        // The model is only ever written on the main thread; the load's own
        // list lookups are what make `populate` main-actor.
        guard let item, let card = target.rootCard, Thread.isMainThread else { return }
        MainActor.assumeIsolated {
            _ = card.populate(target, from: item)
        }
        (target as? AMSChoiceGroupField)?.resolvePending(in: self)
    }

    /// Bring a dynamic field's shared metadata up to its value. Called by the
    /// field on every write to it: whichever dynamic field living at the
    /// metadata's slot wrote last, the slot being one.
    func syncSharedMetadata(from field: AMSField) {
        guard field.isDynamicField, let meta = metaWithId(field.realDataId) else { return }
        // Where several dynamic fields share the slot, the metadata is the
        // holder's value (`slotHolder`), which the save sends and rules read:
        // another's own change — a group reading a STRING the holder keeps
        // as a selection, a copy being put in it — isn't the slot's.
        if let holder = slotHolder(at: field.realDataId), holder !== field, holder.isDynamicField { return }
        let id = Int32(meta.dataId)
        func item(_ type: MessageItemType) -> MessageItem {
            MessageItem(id: id, key: meta.key, type: type, stringValue: "", stringArrayValue: [], intValue: 0,
                        intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        }
        var mirrored: MessageItem?
        if let held = field.passthroughItem {
            mirrored = held
        } else if let text = field as? AMSTextField, let value = text.storedValue {
            mirrored = item(.STRING)
            mirrored?.stringValue = value
        } else if let choice = field as? AMSChoiceGroupField {
            if let pending = choice.pendingItem {
                mirrored = pending
            } else {
                // An INT_LIST under a metadata key reaches JS as an int
                // array (AMSJsAPI.java:432-446), which is what it holds —
                // an empty one once the group has an entry with nothing
                // selected (`selections()`, AMSModel.kt:85-95).
                let selected = ZinSetUp.selectedIndices(of: choice)
                if !selected.isEmpty || choice.hasDataEntry {
                    mirrored = item(.INTARRAY)
                    mirrored?.intArrayValue = selected
                }
            }
        }
        if let mirrored {
            meta.set(from: mirrored)
        } else {
            meta.clear()
        }
    }

    /// The STRING Android's data map holds at `dataId`, or nil when it holds
    /// nothing there or a value of another type — what a dynamic group reads
    /// its choices from (`dv instanceof AMSStringDataValue`), and a call
    /// command its number (`as? AMSStringDataValue`, EditMessageUtils.kt:
    /// 1538-1543). A list field's id is one when it is a STRING id; a
    /// dynamic list's row is a MAP.
    func storedString(atDataId dataId: Int) -> String? {
        if let field = fieldWithValueId(dataId), AMSTemplate.holdsValue(field) {
            if let held = field.passthroughItem { return held.type == .STRING ? held.stringValue : nil }
            if let list = field as? AMSListField {
                // A STRING id, "" included: it is a STRING all the same.
                guard let id = list.identity, id.intValue == nil else { return nil }
                return id.value
            }
            return (field as? AMSTextField)?.storedValue
        }
        if let meta = metaWithId(dataId) {
            if let raw = meta.rawItem { return raw.type == .STRING ? raw.stringValue : nil }
            return meta.valueType == .STRING ? meta.stringValue : nil
        }
        if let listCard = getAllListCards().first(where: { $0.dataId == dataId }) {
            // A STRING a remote load or the message put in the card's slot.
            guard let held = listCard.passthroughItem, held.type == .STRING else { return nil }
            return held.stringValue
        }
        if let extra = extraItems.first(where: { $0.id == Int32(dataId) }) {
            return extra.type == .STRING ? extra.stringValue : nil
        }
        return nil
    }

    /// Turn every dynamic group's loaded value into indices of its choices,
    /// once the message is in place. Android does it on the value's first
    /// read, which is the form's first render.
    func resolveDynamicChoiceSelections() {
        for case let choice as AMSChoiceGroupField in getAllFields() where choice.pendingItem != nil {
            choice.resolvePending(in: self)
        }
    }

    static func == (lhs: AMSTemplate, rhs: AMSTemplate) -> Bool {
        return lhs.externalId == rhs.externalId
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(externalId)
    }
    
    @MainActor
    func validateFields(){
        self.errorMessage = validationErrors()
    }

    // MARK: - Validation (Android CardManager.isDataValidForForm + invalidErrorMsg)

    /// How one field stands against the check: Android's `ErrorFieldType`
    /// (AMSUI.kt:524-525), with nothing wrong as the third case.
    private enum FieldStanding {
        case valid, required, invalid
    }

    /// One field as both the check and the report judge it
    /// (CardManager.java:494-529, AMSUI.kt:537-552): only a field that
    /// `shouldValidate`, or one a remote load names; then a required field
    /// needs a valid value and any field with extra validation must pass it.
    ///
    /// - `requiredDataIds`: a remote-load command's list, which replaces the
    ///   fields' own required flags (Android `requiredFields`).
    private func standing(of field: AMSField, cardVisible: Bool, checkOnlyIfVisible: Bool,
                          requiredDataIds: [Int]?) -> FieldStanding {
        let isRequiredIdField = requiredDataIds?.contains(field.dataId) ?? false
        let visible = cardVisible && field.getVisibility()
        guard isRequiredIdField || field.shouldValidate(visible: visible, checkOnlyIfVisible: checkOnlyIfVisible, temp: self) else { return .valid }
        let isRequiredField = isRequiredIdField || (requiredDataIds == nil && field.isRequired(in: self))
        if isRequiredField && !field.hasValidValue() { return .required }
        if field.hasExtraValidation && !field.extraIsValid() { return .invalid }
        return .valid
    }

    /// Whether the form may go: Android `isDataValidForForm(t, data, fields,
    /// requiredFields)` (CardManager.java:483-544), decided on its own and
    /// never from the report's text, which carries lines — the max-entries
    /// block's blank line — even for a form that passes.
    ///
    /// Always as though `checkOnlyIfVisible` were false (Field.java:172-191
    /// called with `false`, :503): a hidden VALIDATION_ALWAYS field counts.
    /// Then every list card, whichever form card is checked (:540-543).
    ///
    /// - `onlyCard`: a link's `validateCurrentCard`, which checks that card's
    ///   fields alone (EditMessageUtils.kt:1406-1419).
    @MainActor
    func isDataValid(onlyCard: AMSFormCard? = nil, requiredDataIds: [Int]? = nil, zinData: ZinData? = nil) -> Bool {
        for card in cards {
            guard let formCard = card as? AMSFormCard else { continue }
            if let onlyCard, onlyCard.cardId != formCard.cardId { continue }
            let cardVisible = ZinSetUp.getVisibility(vConfig: formCard.visibilityConfig, temp: self)
            for field in formCard.fields
            where standing(of: field, cardVisible: cardVisible, checkOnlyIfVisible: false, requiredDataIds: requiredDataIds) != .valid {
                return false
            }
        }
        return firstInvalidListCard(zinData: zinData) == nil
    }

    /// The validation report Android shows in its dialog: `invalidErrorMsg`
    /// (AMSUI.kt:639-720). Built only for a form `isDataValid` rejected.
    ///
    /// Per form card: fields that `shouldValidate` and are either required
    /// without a valid value ("Please enter a value for X." / "values for X, Y
    /// and Z.") or fail their extra validation (the field's error message, or
    /// just the line's end when it has none). Then list cards: "Invalid values
    /// exists in …" naming the first invalid one, each min-entries rule's own
    /// message, and — whenever any card has a maximum — a blank line and a
    /// line for each card over its maximum.
    @MainActor
    func validationErrors(onlyCard: AMSFormCard? = nil, checkOnlyIfVisible: Bool = false,
                          requiredDataIds: [Int]? = nil, zinData: ZinData? = nil) -> String {
        var report = ""
        for card in cards {
            guard let formCard = card as? AMSFormCard else { continue }
            if let onlyCard, onlyCard.cardId != formCard.cardId { continue }
            let cardVisible = ZinSetUp.getVisibility(vConfig: formCard.visibilityConfig, temp: self)
            var required: [String] = []
            var invalid: [String] = []
            for field in formCard.fields {
                switch standing(of: field, cardVisible: cardVisible, checkOnlyIfVisible: checkOnlyIfVisible, requiredDataIds: requiredDataIds) {
                case .required: required.append(field.displayLabel(in: self))
                // A null error message appends nothing but the line's end
                // (errorMessageForFields, AMSUI.kt:626-634).
                case .invalid:  invalid.append((field as? AMSTextField)?.invalidMessage ?? "")
                case .valid:    break
                }
            }
            if required.isEmpty && invalid.isEmpty { continue }
            report += formCard.name + ":\n\n"
            if !required.isEmpty {
                report += "Please enter"
                if required.count > 1 {
                    report += " values for " + required.dropLast().joined(separator: ", ") + " and " + required.last!
                } else {
                    report += " a value for " + required[0]
                }
                report += ".\n\n"
            }
            if !invalid.isEmpty {
                for message in invalid { report += message + "\n" }
                report += "\n"
            }
        }

        // Only the first invalid card, in the template's card order
        // (containsInvalidListCard, CardManager.java:605-617).
        if let invalidCard = firstInvalidListCard(zinData: zinData) {
            report += "Invalid values exists in " + invalidCard.name + ".\n"
        }
        let listCards = getAllListCards()
        for listCard in listCards {
            for rule in listCard.validationRules ?? [] where rule.type == .minEntries {
                let min = rule.minEntries ?? 0
                if listCard.entryCount < min {
                    report += "\n"
                    if let message = rule.errorMessage, message.isNotBlank() {
                        report += message
                    } else {
                        report += "\(listCard.name) requires at least \(min) \(min > 1 ? "entries" : "entry").\n"
                    }
                }
            }
        }
        // The blank line goes in whenever any card has a maximum, over it or
        // not (AMSUI.kt:665, 700-716).
        let cardsWithMax = listCards.filter { ($0.maxEntries ?? 0) > 0 }
        if !cardsWithMax.isEmpty {
            report += "\n"
            for listCard in cardsWithMax {
                let max = listCard.maxEntries ?? 0
                if listCard.entryCount > max {
                    report += "\(listCard.name) allows at most \(max) \(max > 1 ? "entries" : "entry").\n"
                }
            }
        }
        return report
    }

    /// Android `containsInvalidListCard` (CardManager.java:605-617): the
    /// first list card, in card order, holding invalid data.
    @MainActor
    private func firstInvalidListCard(zinData: ZinData?) -> AMSListCard? {
        getAllListCards().first { listCardContainsInvalidData($0, zinData: zinData) }
    }

    /// Android `listCardContainsInvalidData`: only a standalone card or an
    /// embedded *table* is checked; too few or too many entries, or any entry
    /// whose own form is invalid, marks the card.
    ///
    /// The entries validated are the card's own, the ones the user sees and
    /// the save sends. Rows whose child template is missing can't be judged
    /// and pass, as Android's `isDataValidForForm` does for a null template
    /// (CardManager.java:483-484, 543); their count still counts.
    ///
    /// An embedded card that isn't a table is judged on its count alone.
    /// Android reports any such card with a minimum as invalid whatever it
    /// holds (:597-598), which would make the message unsendable; this
    /// checks the count instead.
    @MainActor
    func listCardContainsInvalidData(_ listCard: AMSListCard, zinData: ZinData?) -> Bool {
        let minEntries = listCard.validationRules?.first { $0.type == .minEntries }?.minEntries
        let maxEntries = (listCard.maxEntries ?? 0) > 0 ? listCard.maxEntries : nil
        let checkable = !listCard.embedable || listCard.displayAsTable
        // A value there that is no list isn't checked at all, a minimum
        // included (`MAP_LIST == dv.type()`, CardManager.java:566-600).
        if checkable, listCard.passthroughItem != nil { return false }
        let count = listCard.entryCount
        guard checkable, count > 0 else {
            return (minEntries ?? 0) > 0 && count < (minEntries ?? 0)
        }
        if let minEntries, minEntries > count { return true }
        if let maxEntries, maxEntries < count { return true }
        return listCard.templates.contains { !$0.isDataValid(zinData: zinData) }
    }

}

@Observable
class DeepStat{
    var mssStat: MessageSentStatus
    var showSave: Bool = false
    var showSend: Bool = false
    init(mssStat: MessageSentStatus) {
        self.mssStat = mssStat
    }
}

class AMSCard: Hashable, Equatable {
    let name: String
    let cardId: Int
    let root: Bool
    let order: Int
    let showSendCommand: Bool
    let showSaveDraftCommand: Bool
    let titleItems: [AMSSummaryTemplateItem]?
    let visibilityConfig: VisibilityConfig?
    var commands: [AMSCommand]
    /// The template this card belongs to. Weak, as Android's
    /// `AbstractCard.template` is a WeakReference (AbstractCard.java:25,42):
    /// the template owns its cards, so a strong back-reference kept every
    /// decoded template graph alive for good.
    weak var rootTemp: AMSTemplate?

    init(name: String, cardId: Int, root: Bool, order: Int,
         visibilityConfig: VisibilityConfig?,
         commands: [AMSCommand],
         showSendCommand: Bool,
         showSaveDraftCommand: Bool,
         titleItems: [AMSSummaryTemplateItem]?
    )
    {
        self.name = name
        self.cardId = cardId
        self.root = root
        self.order = order
        self.showSendCommand = showSendCommand
        self.showSaveDraftCommand = showSaveDraftCommand
        self.titleItems = titleItems
        self.visibilityConfig = visibilityConfig
        self.commands = commands
    }
    
    static func == (lhs: AMSCard, rhs: AMSCard) -> Bool {
        return lhs.cardId == rhs.cardId
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(cardId)
    }
}


class AMSFormCard: AMSCard {
    
    let fields: [AMSField]
    let fieldSets: [AMSFieldSet]?
    
    init(name: String, cardId: Int, root: Bool, order: Int,
                  visibilityConfig: VisibilityConfig?, commands: [AMSCommand],
                  showSendCommand: Bool, showSaveDraftCommand: Bool,
                  titleItems: [AMSSummaryTemplateItem]?,
                  fields: [AMSField], fieldSets: [AMSFieldSet]?)
    {
        self.fields = fields
        self.fieldSets = fieldSets
        super.init(name: name, cardId: cardId, root: root, order: order,
                   visibilityConfig: visibilityConfig, commands: commands,
                   showSendCommand: showSendCommand, showSaveDraftCommand: showSaveDraftCommand,
                   titleItems: titleItems)
    }
    
    func fieldWithId(id: Int) -> AMSField? {
        return self.fields.first(where: {$0.fieldId == id})
    }

    func clearFields(){
        for field in self.fields{
            // Held for the previous message; this one sets its own.
            field.passthroughItem = nil
            field.mirroredReport = nil
            if field is AMSTextField{
                // No value, not the default text: that goes in only when a
                // message is made (`applyCreationDefaults`), and a view that
                // won't take input shows it meanwhile (`displayText`).
                let txtField = field as! AMSTextField
                txtField.clearStoredValue()
            }else if field is AMSDateField{
                let dateField = field as! AMSDateField
                dateField.clearStoredValue()
            }else if field is AMSRangeField{
                let rangeField = field as! AMSRangeField
                rangeField.clearStoredValue()
            }else if let choiceField = field as? AMSChoiceGroupField{
                // One slot per choice, never []: the view and the wire both
                // index it by choice. No entry until this message has one.
                choiceField.removeValue(choiceCount: choiceField.currentChoices(in: choiceField.rootTemp).count)
            }else if let medField = field as? AMSMediaField{
                medField.clearMedia()
            }else if field is AMSListField{
                let listField = field as! AMSListField
                listField.clearSelection()
            }
        }
    }
    
    @MainActor
    func populateFields(mssItems: [MessageItem], zinData: ZinData? = nil) {
        // An item an older build stored that Android's map can't hold (a
        // DOUBLE, an emptied MAP shell) was never there as far as Android is
        // concerned: the field is left as if the message didn't carry it,
        // rather than holding it to send back.
        for item in mssItems where item.isAndroidDataValue {
            // Each field reads the slot its value lives at, a dynamic one its
            // valueDataId (AMSModel.kt:34-38, 55-57) — every field living
            // there, since the slot is one entry of Android's data map.
            for field in self.fields where field.realDataId == item.id {
                populate(field, from: item, zinData: zinData)
            }
        }
    }

    /// Put one item into `field` as the data map holds it. Returns whether
    /// the field holds anything of it: a separator, button or embedded card's
    /// placeholder has no value to hold.
    @MainActor
    @discardableResult
    func populate(_ field: AMSField, from item: MessageItem, zinData: ZinData? = nil) -> Bool {
        // Android keeps whatever type sits at a key and each view shows what
        // it can of it; a value of the wrong type for the field is held as-is
        // (`passthroughItem`) and resent unchanged until something writes the
        // field.
        if field is AMSTextField{
            let txtField = field as! AMSTextField
            if item.type == .STRING {
                txtField.stringValue = item.stringValue
            } else {
                // textForDataValue shows `value.toString()` for any other
                // type (AMSModel.kt:40-53): an INT list id as its digits. An
                // input shows it as nothing.
                txtField.hold(item)
            }
        }else if field is AMSDateField{
            let dateField = field as! AMSDateField
            if item.type == .DATE {
                // The epoch included: Android shows 01/01/1970, offers Clear
                // and resends it.
                dateField.longValue = item.longValue
            } else {
                // `as? AMSDateDataValue` (AMSModel.kt:22-26): shown as no
                // value, and — the key being present — given no default
                // either (AMSUIDateField.kt:45-50).
                dateField.clearStoredValue()
                dateField.passthroughItem = item
            }
        }else if field is AMSRangeField{
            let rangeField = field as! AMSRangeField
            // Only an INT is a range value. Anything else is held and sent
            // back as it came, until a render writes the initial value over
            // it (AMSUIRangeField.kt:38-45).
            if item.type == .INT {
                rangeField.setValue = item.intValue
            } else {
                rangeField.passthroughItem = item
            }
        }else if let choiceField = field as? AMSChoiceGroupField, choiceField.isDynamic {
            // Its choices may come from a slot loaded after this one: held
            // until the message is in place.
            choiceField.holdPending(item)
        }else if let choiceField = field as? AMSChoiceGroupField{
            // An INT_LIST is the selection, kept as it came — order, repeats
            // and indices past the choices included. Anything else stays as
            // it came too, with nothing selected: only a dynamic group turns
            // strings into indices, and any other group replaces what isn't
            // an INT_LIST with an empty list only once a view reads it (`dv
            // as? AMSIntListDataValue`, AMSModel.kt:78-80, 85-95) — until
            // then JS gets it by its type and it is sent back unchanged.
            if item.type == .INTARRAY {
                choiceField.setSelections(item.intArrayValue, choiceCount: choiceField.choices.count)
            } else {
                choiceField.hold(item)
            }
        }else if let medField = field as? AMSMediaField{
            // The stored value is the attachment's uuid. Android's data map
            // holds the attachment itself, uri or signature bytes included
            // (CardManager.java:433-446), so a draft reopens showing its
            // photo, with Clear, and uploads it at send; here the bytes are
            // the message's stored ones. Without them the uuid names an
            // attachment already sent — kept, so a resend still carries the
            // photo (see AMSMediaField.uploadedAttachmentId) — or, in a draft
            // that never left, one that was never uploaded, dropped.
            let held = rootTemp?.messageRoot.messageAttachments
            if item.type == .STRING, item.stringValue.isNotBlank() {
                let uuid = item.stringValue
                let hasBytes = held?.byId[uuid] != nil
                if let bytes = held?.byId[uuid], medField.restore(bytes) {
                    // Shown and resent as it was.
                } else if !hasBytes, held?.heldStringIds.contains(uuid) == true {
                    // A value the field held as it came, and didn't show: a
                    // remote load's uuid with no attachment. Still so.
                    medField.passthroughItem = item
                } else if !hasBytes, held?.serverStringIds.contains(uuid) == true {
                    // The server's STRING, as this value was when saved — a
                    // remote-loaded row's, a received photo's copy — whatever
                    // the rest of the message is: Android's data map keeps
                    // each value's own type (AMSIO.java:1366-1370), so it is
                    // neither dropped nor read as a photo taken here.
                    medField.holdUploaded(uuid, asString: true)
                } else if held?.uuidsLeftDevice ?? true {
                    // Bytes that came under the uuid make it the attachment
                    // they are, even where they weren't an image.
                    let asString = held.map { $0.uuidsAreStrings && !hasBytes }
                        ?? (rootTemp?.messageRoot.androidStatus == .in)
                    medField.holdUploaded(uuid, asString: asString)
                }
            } else {
                // No attachment (`dv as? AMSAttachmentDataValue` is null,
                // AMSModel.kt:16-20): nothing shows, and it is sent back as
                // it came.
                medField.passthroughItem = item
            }
        }else if let listField = field as? AMSListField {
            // Found again in the device's copy of the list, or held as an id
            // with no row — which is shown as missing and sent back, not
            // dropped.
            listField.load(item, zinData: zinData)
        }else{
            return false
        }
        return true
    }

}

extension AMSTemplate {
    
    static func actionsForTemplate(_ template: AMSTemplate, withEventType eventType: EventType, sourceIds: [Int]?) -> [AMSAction] {
        if let actions = template.actions {
            let eventActions = actions.filter{ eventType == $0.event.type }
            if let srcIds = sourceIds {
                return eventActions.filter{ $0.event.sourceDataIds != nil && ( $0.event.sourceDataIds?.contains(srcIds) ?? false) }
            } else {
                return eventActions
            }
        } else {
            return []
        }
    }
    
}

@Observable
class AMSListCard: AMSCard {
    let childTemplateId: Int64
    let dataId: Int
    let allowAdd: Bool
    let allowDelete: Bool
    let showListSelection: Bool
    let allowEdit: Bool
    let externalLabel: String?
    
    let allowValidationIgnore: Bool
    let embedable: Bool
    let displayAsTable: Bool
    /// Whether the card is drawn as a concertina: it asks for a table and
    /// Settings → List Table Layout says concertina (AMSUIEmbeddedListCard
    /// .kt:36-45, ListCardTableFragment.kt:46-58).
    var drawsAsConcertina: Bool { displayAsTable && ZinSettings.listsAsConcertina }
    let sortOptions: [AMSSortOption]?
    let maxEntries: Int?
    let validationRules: [AMSValidationRule]?

    /// The card's entries, each a template instance of its own. Once
    /// `isHydrated` this is the only place they live: JS, validation, the
    /// room check and the save all read it, so an entry deleted here is gone
    /// everywhere — Android's one MAP_LIST per card.
    var templates: [AMSTemplate] = []

    /// The message's stored rows for this card, held only while they are not
    /// entries: a card whose child template isn't on the device, or loaded
    /// without a ZinData to decode it. Sent back as they came.
    var mapArrayValue: [MapArray] = []

    /// False while `mapArrayValue` holds rows that `templates` doesn't.
    var isHydrated = true

    /// Whether Android's data map would hold this card's MAP_LIST, even an
    /// empty one: it does once the message brought rows, an entry was added,
    /// JS set the entries or the card was shown (`entriesForListCard` puts an
    /// empty list, CardManager.java:238-249), and keeps it after the last
    /// entry is deleted. JS then gets `[]` rather than nothing
    /// (AMSJsAPI.java:461-477). An empty list is never sent.
    @ObservationIgnored var entryListInData = false

    /// A value at the card's dataId that is no list of entries — a STRING,
    /// an INT, a date — which a remote load or the message put there.
    /// Android's `putAll` or load leaves it in the card's slot as it is
    /// (CardManager.java:687-691, AMSIO.java:1357-1406): the card shows no
    /// entries (`ListCard.dataValue` is `as? AMSMapListDataValue`,
    /// AMSModel.kt:114-118), JS gets it by its type (AMSJsAPI.java:419-431),
    /// rules judge it so, and it is sent back as it came. Any list put there
    /// replaces it: an entry added, JS's entries, a remote MAP_LIST, a
    /// delete.
    private(set) var passthroughItem: MessageItem?

    /// Moves on each "List Card Change" an add from the list raises
    /// (EditMessage.java:624): the card's own screen then binds every inline
    /// row again (`notifyDataSetChanged`, ListCardRecyclerFragment.kt:
    /// 196-199). A table there builds its rows as its screen shows again
    /// (ListCardTableFragment.kt:52-55), not on this.
    private(set) var rowRebinds = 0

    init(name: String, cardId: Int, root: Bool, order: Int,
                  visibilityConfig: VisibilityConfig?, commands: [AMSCommand],
                  showSendCommand: Bool, showSaveDraftCommand: Bool,
                  titleItems: [AMSSummaryTemplateItem]?, childTemplateId: Int64, dataId: Int,
                  allowAdd: Bool, allowDelete: Bool, allowEdit: Bool, showListSelection: Bool,
                  externalLabel: String?, allowValidationIgnore: Bool, emedable: Bool, displayAsTable: Bool,
                  sortOptions: [AMSSortOption]?, maxEntries: Int?, validationRules: [AMSValidationRule]?
    )
    {
        self.childTemplateId = childTemplateId
        self.dataId = dataId
        self.allowAdd = allowAdd
        self.allowDelete = allowDelete
        self.allowEdit = allowEdit
        self.showListSelection = showListSelection
        self.externalLabel = externalLabel
        self.allowValidationIgnore = allowValidationIgnore
        self.embedable = emedable
        self.displayAsTable = displayAsTable
        self.sortOptions = sortOptions
        self.maxEntries = maxEntries
        self.validationRules = validationRules
        super.init(name: name, cardId: cardId, root: root, order: order,
                   visibilityConfig: visibilityConfig, commands: commands,
                   showSendCommand: showSendCommand, showSaveDraftCommand: showSaveDraftCommand,
                   titleItems: titleItems)
    }

    /// Whether the card will take another entry.
    ///
    /// A `maxEntries` that's absent or not positive means "no limit" — the same
    /// reading as Android's `listCardHasLessThanMaxEntries`, which only applies
    /// the cap when `maxEntries > 0`. Treating 0 as a hard zero would make a
    /// card nobody configured impossible to fill in.
    var hasRoomForAnotherEntry: Bool {
        guard let maxEntries, maxEntries > 0 else { return true }
        // The card's stored entries, as `listCardHasLessThanMaxEntries`
        // counts them (EditMessageUtils.kt:1570-1583) — rows that couldn't be
        // hydrated fill the card too.
        return entryCount < maxEntries
    }

    /// Entries present: the hydrated ones, or the raw rows while held.
    var entryCount: Int { isHydrated ? templates.count : mapArrayValue.count }

    /// A message's stored rows, as `repopulate` found them. They stay rows
    /// until `hydrateListCardEntries` turns them into entries.
    func load(rows: [MapArray]) {
        templates = []
        mapArrayValue = rows
        isHydrated = rows.isEmpty
        entryListInData = !rows.isEmpty
        passthroughItem = nil
    }

    /// A value that is no list at the card's slot, held as it came in place
    /// of the entries (`passthroughItem`).
    func holdForeign(_ item: MessageItem) {
        templates = []
        mapArrayValue = []
        isHydrated = true
        entryListInData = false
        passthroughItem = item
    }

    /// The card's entries replaced whole: hydration, or a JS result's MAP_LIST
    /// (Android `data.put` of a new AMSMapListDataValue).
    func replaceEntries(with entries: [AMSTemplate]) {
        templates = entries
        mapArrayValue = []
        isHydrated = true
        entryListInData = true
        passthroughItem = nil
    }

    /// Insert New: Android `entries.getValue().add(newData)`. Over a value
    /// that is no list, the entry starts a list of its own, where Android's
    /// `entriesForListCard` cast of that value throws (CardManager.java:
    /// 238-249).
    func append(_ entry: AMSTemplate) {
        templates.append(entry)
        entryListInData = true
        passthroughItem = nil
    }

    /// Showing the card puts its (possibly empty) list in the data
    /// (`entriesForListCard`, CardManager.java:238-249). A value that is no
    /// list stays: Android's cast of it throws there, and replacing it with
    /// an empty list would lose it.
    func showListInData() {
        guard passthroughItem == nil else { return }
        entryListInData = true
    }

    /// Remove one entry. Matched by identity, not ==: every entry is an
    /// instance of the same child template and AMSTemplate compares by
    /// externalId, so equality would wipe the lot.
    func remove(_ entry: AMSTemplate) {
        if let index = templates.firstIndex(where: { $0 === entry }) {
            templates.remove(at: index)
        }
    }

    /// Remove held rows (a card whose child template is missing), by position.
    func removeRows(atOffsets offsets: IndexSet) {
        mapArrayValue.remove(atOffsets: offsets)
    }

    /// Android `data.remove(dataId)` for the card, as a JS `delete` does: no
    /// entries and no list at all.
    func removeAllEntries() {
        templates = []
        mapArrayValue = []
        isHydrated = true
        entryListInData = false
        passthroughItem = nil
    }

    /// Whether the data map holds anything at the card's dataId: its list of
    /// entries, empty or not, rows not yet made entries, or a value that is
    /// no list.
    var hasDataInSlot: Bool { passthroughItem != nil || entryListInData || entryCount > 0 }

    // MARK: Insert New (ListCardUtils.addListCardEntry, CardManager.addSubFormEntry)

    /// What an add did.
    enum AddOutcome {
        /// The child template isn't on the device, or rows the card holds
        /// can't be made entries beside the new one: Android's "Child
        /// template missing" alert (ListCardFragment.kt:478-481).
        case childMissing
        /// The child has no root card: nothing is added
        /// (CardManager.java:254-256).
        case nothing
        /// Added. `opensForm` when the entry's form is to be pushed at once.
        case added(AMSTemplate, opensForm: Bool)
        /// Nothing added yet: the card adds by picking rows from this list
        /// for the child's list field at `fieldDataId`, one entry a row
        /// (`addListItems`).
        case picksFromList(listId: Int, fieldDataId: Int)
    }

    /// Android's add, shared by every way a card adds an entry: a fresh
    /// child decoded for this entry alone, parented and started with its
    /// default text and default data (`prepareAsNewEntry`), then appended —
    /// so it is in the data from now on, the form left or not. A card that
    /// doesn't edit inline then moves to the entry's root card, a table
    /// too (CardManager.java:251-276; processListAddEvent,
    /// ListCardFragment.kt:419-430). Call it from a button's action, never
    /// while a view draws.
    ///
    /// With showListSelection, and a list field on the child's root card,
    /// nothing is added here: the rows are picked from the list of the
    /// child's first list field (`addListCardEntry`, ListCardFragment.kt:
    /// 441-451; ListCardRecyclerFragment.kt:153-167).
    @MainActor
    func addEntry(zinData: ZinData) -> AddOutcome {
        guard let entry = zinData.templateFor(numericId: childTemplateId) else { return .childMissing }
        if showListSelection, entry.hasListItemField, let field = entry.listItemField {
            return .picksFromList(listId: field.listId, fieldDataId: field.dataId)
        }
        guard entry.rootCard() != nil else { return .nothing }
        // Beside held rows the new entry would never be saved: the save
        // sends the rows as they came while the card holds any.
        if !isHydrated { rootTemp?.hydrateListCardEntries(zinData: zinData) }
        guard isHydrated else { return .childMissing }
        entry.prepareAsNewEntry(of: rootTemp, in: self, zinData: zinData)
        append(entry)
        return .added(entry, opensForm: !allowEdit)
    }

    // MARK: Add from the list (showListSelection)

    /// A row picked from the list in ADD mode, and what the entry's list
    /// field takes from it, read as it was picked: its id, typed as the
    /// list types them, or for a dynamic list the row itself.
    struct ListPick {
        let row: ListItem
        let identity: ListIdentity?
        let isDynamic: Bool
    }

    /// Android's return from the list in ADD mode (EditMessage.java:
    /// 570-626). For each row picked, in the order picked, duplicates
    /// included: an entry made as `addListItem` makes it (CardManager.java:
    /// 216-236) — a fresh child with its default text and default data
    /// (`prepareAsNewEntry`) and the row at the list field, appended with no
    /// `maxEntries` check and no form opened — and then its "New List Item"
    /// value change for the list field, run on that entry before the next
    /// row is added (:596-609). Returns the entries added.
    ///
    /// A dynamic list's row goes in whole, as a pick of it does; Android's
    /// `addListItem` puts only its id there, which a dynamic list's field
    /// then shows as missing (see `AMSListField.pick`).
    ///
    /// Once any is added, "List Card Change" (:624): a value change of the
    /// card's own dataId raised on the template holding the card, which
    /// runs its actions as the form's own events do. Android runs it only
    /// for an embedded table, the form card being current; with the card
    /// itself current, its lookup of the event's partition among the
    /// entries finds nothing — the accident Mike chose not to copy (#20).
    /// The presentation then shows the new entries as Android's does on
    /// that change: an embedded table builds its rows again, once
    /// (AMSUIEmbeddedListCard.kt:41-64, where "List Card Change" and
    /// DidAddEntryToListCardEvent each rebuild it), the card's own screen
    /// binds its inline rows again (`rowRebinds`) and a table there builds
    /// as the screen shows. Flat embedded entries — an add Android hasn't
    /// got — are built as the embedded Insert New builds them, those still
    /// on the card: an entry's script may have replaced the card's entries.
    ///
    /// `displayed` is the form whose screen the add was started from.
    @MainActor
    @discardableResult
    func addListItems(_ picks: [ListPick], fieldDataId: Int, embedded: Bool, displayed: AMSTemplate?,
                      zinData: ZinData) -> [AMSTemplate] {
        guard !picks.isEmpty else { return [] }
        // Beside held rows the new entries would never be saved.
        if !isHydrated { rootTemp?.hydrateListCardEntries(zinData: zinData) }
        guard isHydrated else { return [] }
        var added: [AMSTemplate] = []
        for pick in picks {
            // `addListItem` looks the child up for every row, and adds
            // nothing for one it can't find.
            guard let entry = zinData.templateFor(numericId: childTemplateId) else { continue }
            entry.prepareAsNewEntry(of: rootTemp, in: self, zinData: zinData)
            // `newData.put(listFieldDataId, idValue)`, after the defaults.
            if let field = entry.getAllFields().lazy.compactMap({ $0 as? AMSListField })
                .first(where: { $0.dataId == fieldDataId }) {
                if pick.isDynamic {
                    field.selectRow(pick.row)
                } else {
                    field.select(pick.row, identity: pick.identity)
                }
            }
            append(entry)
            added.append(entry)
            // Marked, so a view that reports this write later stays silent.
            entry.valueWrittenByCode(dataId: fieldDataId, zinData: zinData, displayed: displayed)
        }
        guard !added.isEmpty else { return [] }
        rootTemp?.dispatchValueChanges([dataId], zinData: zinData, displayed: displayed)
        let editable = (rootTemp?.messageEditable ?? true) && allowEdit
        if !embedded {
            rowRebinds += 1
        } else if displayAsTable {
            renderRows(editable: editable, zinData: zinData, displayed: displayed, embedded: true)
        } else {
            for entry in added where templates.contains(where: { $0 === entry }) {
                if let root = entry.rootCard() {
                    entry.onCardRendered(root, editable: editable, zinData: zinData, displayed: displayed)
                }
            }
        }
        return added
    }

    // MARK: Search and sort (ListCardFragment, ListCardItemsAdaptor3)

    /// Which card a `ViewState` is for: its template and its id.
    struct StateKey: Hashable {
        let templateId: Int64
        let cardId: Int
    }

    /// Android's `ListCardViewState`: the search query and the sort option
    /// chosen, by label (ListCardFragment.kt:41).
    struct ViewState: Equatable {
        var searchQuery = ""
        var sortLabel: String?
    }

    /// This card's search and sort for the message's session, kept on the
    /// message's own template (`AMSTemplate.listCardViewStates`). A card
    /// with no template holding it keeps none.
    var viewState: ViewState {
        get {
            guard let holder = rootTemp, let key = stateKey else { return ViewState() }
            return holder.messageRoot.listCardViewStates[key] ?? ViewState()
        }
        set {
            guard let holder = rootTemp, let key = stateKey else { return }
            holder.messageRoot.listCardViewStates[key] = newValue
        }
    }

    /// Where the card's `viewState` is kept, or nil for a card with no
    /// template holding it.
    var stateKey: StateKey? {
        rootTemp.map { StateKey(templateId: $0.templateId, cardId: cardId) }
    }

    /// The sort option chosen, found again by its label, the first with it,
    /// as Android finds the menu item's (ListCardFragment.kt:122, 254).
    var chosenSortOption: AMSSortOption? {
        guard let label = viewState.sortLabel else { return nil }
        return sortOptions?.first { $0.label == label }
    }

    // MARK: Concertina (AMSUIConcertina.kt)

    /// Which of a concertina's sections are open, by entry: Android's
    /// `ConcertinaState` (AMSUIConcertina.kt:31-41). One at a time,
    /// `expanded` holds the open one; with Open All, `collapsed` holds the
    /// ones the user closed and every other is open. `lastCount` is the
    /// entry count at the last rebuild, -1 before the first, so the entry
    /// just added can be opened. View state, not message data: never saved
    /// or sent.
    struct ConcertinaState: Equatable {
        var expanded: Set<ObjectIdentifier> = []
        var collapsed: Set<ObjectIdentifier> = []
        var lastCount = -1

        /// `isOpen` (:98-99).
        func isOpen(_ entry: ObjectIdentifier, openAll: Bool) -> Bool {
            openAll ? !collapsed.contains(entry) : expanded.contains(entry)
        }

        /// A header tapped (`toggleSection`, :105-117): one at a time,
        /// opening a section closes the one that was open.
        mutating func toggle(_ entry: ObjectIdentifier, openAll: Bool) {
            let open = !isOpen(entry, openAll: openAll)
            if openAll {
                if open { collapsed.remove(entry) } else { collapsed.insert(entry) }
            } else if open {
                expanded = [entry]
            } else {
                expanded.remove(entry)
            }
        }

        /// The rows rebuilt (`refreshView`, :119-150): entries that have gone
        /// are forgotten and, one at a time, a count grown since the last
        /// rebuild opens the last entry alone — the one just added. Open All
        /// leaves it open, as it has never been closed. Nothing opens on the
        /// first rebuild.
        mutating func rebuilt(entries: [ObjectIdentifier], openAll: Bool) {
            let present = Set(entries)
            expanded.formIntersection(present)
            collapsed.formIntersection(present)
            if !openAll, (0..<entries.count).contains(lastCount) {
                expanded = entries.last.map { [$0] } ?? []
            }
            lastCount = entries.count
        }

        /// Every entry the state remembers, open or closed.
        var named: Set<ObjectIdentifier> { expanded.union(collapsed) }
    }

    /// The entries either state names, kept alive while it does. An entry
    /// can leave `templates` with no rebuild to forget it — a remote load or
    /// a JS result while the card's own screen isn't showing — and
    /// `load(rows:)` frees the old entries before it makes their
    /// replacements; a freed entry's ObjectIdentifier can then be a new
    /// entry's, which would inherit its open or closed section. Android's
    /// partitionId is never reused.
    @ObservationIgnored private var concertinaEntries: [ObjectIdentifier: AMSTemplate] = [:]

    /// The concertina on the card's own screen: Android keeps it for the
    /// whole message screen, as that screen's fragment is replaced on every
    /// add and delete, keyed by the record holding the card and its dataId
    /// (`ConcertinaStateViewModel`, ListCardTableFragment.kt:15-21, 48-51) —
    /// which is this card instance, that record's alone and decoded for this
    /// message alone.
    private(set) var screenConcertina = ConcertinaState()

    /// The concertina embedded in a form card: Android's lives with the
    /// embedded view (`buildConcertinaView`'s default `ConcertinaState()`,
    /// AMSUIEmbeddedListCard.kt:41-45), so it starts afresh each time the
    /// card holding the field is built (`AMSTemplate.build`) and lasts
    /// through the view's own refreshes.
    private(set) var embeddedConcertina = ConcertinaState()

    /// The state for the concertina embedded or on the card's own screen.
    func concertina(embedded: Bool) -> ConcertinaState {
        embedded ? embeddedConcertina : screenConcertina
    }

    /// Whether the entry's section shows its fields, as Settings → Open All
    /// Concertina Sections has it.
    func isConcertinaSectionOpen(_ entry: AMSTemplate, embedded: Bool) -> Bool {
        concertina(embedded: embedded).isOpen(ObjectIdentifier(entry), openAll: ZinSettings.concertinaOpenAll)
    }

    /// The entry's header tapped. The other sections close in place: no
    /// row is built again and nothing runs.
    func toggleConcertinaSection(_ entry: AMSTemplate, embedded: Bool) {
        updateConcertina(embedded: embedded, holding: [entry]) {
            $0.toggle(ObjectIdentifier(entry), openAll: ZinSettings.concertinaOpenAll)
        }
    }

    /// The card's rows were built again (`ConcertinaState.rebuilt`).
    func concertinaRebuilt(embedded: Bool) {
        let entries = templates.map(ObjectIdentifier.init)
        updateConcertina(embedded: embedded, holding: templates) {
            $0.rebuilt(entries: entries, openAll: ZinSettings.concertinaOpenAll)
        }
    }

    /// The form card holding the field was built: a new embedded view,
    /// with a state of its own.
    func concertinaBuiltAfresh() {
        updateConcertina(embedded: true) { $0 = ConcertinaState() }
    }

    /// A concertina shown before any rebuild — embedded in a list card's
    /// inline entry, which iOS draws and Android doesn't — takes the entries
    /// it shows as its first rebuild, so the next one added opens.
    func concertinaShown(embedded: Bool) {
        guard concertina(embedded: embedded).lastCount < 0 else { return }
        concertinaRebuilt(embedded: embedded)
    }

    /// A table's rows built again (`AMSTemplate.renderTableRows`), as the
    /// layout drawing them builds them — a table's every form card, a
    /// concertina's first — and the concertina's state rebuilt with them, as
    /// `refreshView` does both.
    @MainActor
    func renderRows(editable: Bool, zinData: ZinData?, displayed: AMSTemplate?, embedded: Bool) {
        AMSTemplate.renderTableRows(templates, editable: editable, zinData: zinData, displayed: displayed,
                                    concertina: drawsAsConcertina)
        concertinaRebuilt(embedded: embedded)
    }

    /// Only a real change is written, so a rebuild that changes nothing
    /// doesn't redraw every view watching the card. `entries`, the ones the
    /// change may name, are held from before it (`concertinaEntries`), and
    /// whatever neither state names any more is let go.
    private func updateConcertina(embedded: Bool, holding entries: [AMSTemplate] = [],
                                  _ change: (inout ConcertinaState) -> Void) {
        for entry in entries { concertinaEntries[ObjectIdentifier(entry)] = entry }
        var state = concertina(embedded: embedded)
        change(&state)
        if state != concertina(embedded: embedded) {
            if embedded { embeddedConcertina = state } else { screenConcertina = state }
        }
        let named = screenConcertina.named.union(embeddedConcertina.named)
        concertinaEntries = concertinaEntries.filter { named.contains($0.key) }
    }
}

enum SortOrderingType {
    case field, js
}

class AMSSortOption {
    let type: SortOrderingType
    let label: String
    let field: String?
    let js: String?
    
    init(type: SortOrderingType, label: String, field: String?, js: String?) {
        self.type = type
        self.label = label
        self.field = field
        self.js = js
    }
}

enum ValidationRuleType {
    case uniqueValue, minEntries
}

class AMSValidationRule {
    let type: ValidationRuleType
    let errorMessage: String?
    let uniqueDataId: Int?
    let minEntries: Int?
    
    init(type: ValidationRuleType, errorMessage: String?, uniqueDataId: Int?, minEntries: Int?) {
        self.type = type
        self.errorMessage = errorMessage
        self.uniqueDataId = uniqueDataId
        self.minEntries = minEntries
    }
    
//    - (BOOL)validateCard:(AMSCard *)theCard withData:(NSDictionary *)theData {
//        if (theCard.isList && self.type == VR_UNIQUE_VALUE && uniqueDataId) {
//            AMSListCard *lc = (AMSListCard *)theCard;
//            NSArray *items = theData[lc.dataId];
//            if (items) {
//                BOOL valid = YES;
//                NSMutableSet *existingValues = [[NSMutableSet alloc] init];
//                for (NSDictionary *i in items) {
//                    id o = i[uniqueDataId];
//                    if (o) {
//                        if ([existingValues containsObject:o]) {
//                            valid = NO;
//                            break;
//                        } else {
//                            [existingValues addObject:o];
//                        }
//                    }
//                }
//                return valid;
//            }
//        }
//
//        return NO;
//    }
}

enum ValidationType {
    case always, visible
}

class AMSField: AMSDataElement, Identifiable {
    let label: String
    let fieldId: Int
    let dataId: Int
    let required: Bool
    let order: Int
    let validationType: ValidationType
    let visibilityConfig: VisibilityConfig?
    let fieldSetId: Int?
    let externalLabel: String?
    let showLabel: Bool
    
    /// Back-references to the owning template and card, weak for the same
    /// reason as `AMSCard.rootTemp`. Whoever shows or reads a field keeps its
    /// template alive; a field whose template has gone reads as visible.
    weak var rootTemp: AMSTemplate?
    weak var rootCard: AMSFormCard?

    /// The message's item at this dataId when its type isn't one the field
    /// holds — an INT at a text field, a STRING at a date — kept so `saveItems`
    /// sends it back unchanged, as Android's untyped data map does. Only the
    /// text, date, range, list and media fields set it — and a non-dynamic
    /// choice group, for a set-value's STRING — and any write to their value
    /// clears it: what the user, JS, a remote load, a set-value or a clear
    /// puts there replaces it, as a `data.put` would. Holding one is a write
    /// to the slot, which every field sharing it follows (`syncSharedSlot`).
    var passthroughItem: MessageItem? {
        didSet { if passthroughItem != nil { rootTemp?.syncSharedSlot(from: self) } }
    }

    /// What this field's view watches to report a value change, as text:
    /// the token a mirrored write left, if it moved it (`mirroredReport`).
    var reportToken: String { "" }

    /// The report token a write to another field sharing this one's slot
    /// left here (`AMSTemplate.syncSharedSlot`). Android raises one change
    /// for a write, on the field written; the others' views only refresh
    /// (AMSUITextField.kt:411-449, AMSUIChoiceGroup.kt:215-274), so this
    /// view's report of the mirrored value is no change of its own.
    @ObservationIgnored var mirroredReport: String?

    /// Whether what the field is doing to its value now is a read of the
    /// slot, which the other fields sharing it don't follow — a choice
    /// group converting what it holds (`AMSChoiceGroupField.isReading`).
    var isReadingSlot: Bool { false }

    /// Whether the change this field's view is about to report is the
    /// mirrored one, which it then stays silent about. Used up either way.
    func consumeMirroredReport() -> Bool {
        guard let mark = mirroredReport else { return false }
        mirroredReport = nil
        return mark == reportToken
    }

    /// Android `Field.isDynamic` + `labelDataId` / `requiredDataId` /
    /// `editableDataId`: a value at those dataIds ("true"/"false", or the
    /// label text) overrides the static attribute. Set by the subclasses that
    /// carry them (text, choice group).
    var dynamicLabelDataId: Int?
    var dynamicRequiredDataId: Int?
    var dynamicEditableDataId: Int?

    /// Android `Field.getRealDataId()` (Field.java:114-116): the dataId the
    /// value lives at in the message data. A dynamic text field or choice
    /// group keeps it at `valueDataId` — -1 when the template names none,
    /// Android's default (Field.java:47) — and is saved, loaded, sent and
    /// compared there; `dataId` then still names the field to events,
    /// validation lists and JS.
    var realDataId: Int { dataId }

    /// The dataId a change to this field's value is raised on. Android raises
    /// a text field's on its assigned `dataId` (AMSUITextField.kt:408-409,
    /// 471-473) and a choice group's on `realDataId` (AMSUIChoiceGroup.kt:36,
    /// 63, 284-347); only the two differ for a dynamic field.
    var valueChangeDataId: Int { dataId }

    /// Android `Field.isDynamic`, which only text fields and choice groups
    /// parse (AMSIO.java:608-619, 976-999).
    var isDynamicField: Bool { false }

    /// Whether the value sits somewhere other than `dataId`. JS keys on the
    /// data item's own `dataId` (AMSJsAPI.java:222-228, 390-395), so such a
    /// field's label in `msgData` is not its value.
    var valueLivesElsewhere: Bool { realDataId != dataId }

    /// Android `Field.isRequired(data)` (Field.java:118-130): a STRING at the
    /// dynamic id wins, and is required only when it reads "true" in any
    /// case — "" too is a value, and not "true". A value of another type,
    /// or none, leaves the template's flag.
    func isRequired(in temp: AMSTemplate?) -> Bool {
        guard let temp, let id = dynamicRequiredDataId,
              case .string(let v) = ZinSetUp.ruleValue(at: id, temp: temp) else { return required }
        return v.caseInsensitiveCompare("true") == .orderedSame
    }

    /// Android `AMSUI.buildLayout` `_isEditable`: the dynamic value when
    /// present, else whether the message itself is editable.
    func isEditable(in temp: AMSTemplate?) -> Bool {
        guard let temp else { return true }
        return isEditable(in: temp, container: temp.messageEditable)
    }

    /// `_isEditable` inside a container with its own editability — an
    /// embedded card's entries take the message's and the card's allowEdit
    /// (AMSUIEmbeddedListCard.kt:33): the dynamic value still wins
    /// (AMSUI.kt:191-196). Any value there decides, and only a STRING
    /// reading "true" in any case makes the field editable: "" or a value of
    /// another type (`as? AMSStringDataValue` is null) locks it.
    func isEditable(in temp: AMSTemplate?, container: Bool) -> Bool {
        guard let temp, let id = dynamicEditableDataId else { return container }
        switch ZinSetUp.ruleValue(at: id, temp: temp) {
        case .missing:        return container
        case .string(let v):  return v.lowercased() == "true"
        case .list, .other:   return false
        }
    }

    /// Android `realLabel` (AMSUI.kt:582-590): a STRING at the dynamic id,
    /// "" included; otherwise the template's label.
    func displayLabel(in temp: AMSTemplate?) -> String {
        guard let temp, let id = dynamicLabelDataId,
              case .string(let v) = ZinSetUp.ruleValue(at: id, temp: temp) else { return label }
        return v
    }

    /// Android `hasValidValue`: a value that counts for "required".
    func hasValidValue() -> Bool {
        // A held value is judged by its own type, as Android's data value
        // is: a STRING must be something other than what `String.trim()`
        // strips (AMSStringDataValue.java:18-20), an array non-empty,
        // anything else merely present (AMSAbstractDataValue).
        if let held = passthroughItem {
            switch held.type {
            case .STRING:      return !AMSTextField.javaTrimmed(held.stringValue).isEmpty
            case .INTARRAY:    return !held.intArrayValue.isEmpty
            case .STRINGARRAY: return !held.stringArrayValue.isEmpty
            default:           return true
            }
        }
        switch self {
        case let f as AMSTextField:   return !AMSTextField.javaTrimmed(f.stringValue).isEmpty
        case let f as AMSDateField:   return f.hasValue
        case let f as AMSListField:
            // A row counts, as it always has. So does an id the list has no
            // row for, judged as Android's data value is: an INT is a value,
            // a STRING must be non-blank.
            if f.listItm != nil { return true }
            guard let id = f.rawIdentity else { return false }
            return id.intValue != nil || id.value.isNotBlank()
        case let f as AMSMediaField:  return f.hasMediaValue
        case let f as AMSChoiceGroupField:
            // AMSIntListDataValue: any index at all, one past the choices
            // included (AMSIntListDataValue.java:25-27).
            return !f.selections.isEmpty
        case let f as AMSRangeField:  return f.hasValue   // AMSIntDataValue: any value there is valid
        default:                      return true
        }
    }

    /// Android `Field.hasExtraValidation` — only text fields have any.
    var hasExtraValidation: Bool { false }

    /// Android `Field.extraIsValid`; nil error text means "use the field's own".
    func extraIsValid() -> Bool { true }

    /// Android `Field.validateField(data, visibleFieldIds, checkOnlyIfVisible)`.
    func shouldValidate(visible: Bool, checkOnlyIfVisible: Bool, temp: AMSTemplate?) -> Bool {
        if self is AMSEmbeddedListCardField { return false }
        if validationType == .always && !checkOnlyIfVisible {
            return isRequired(in: temp) || hasExtraValidation
        }
        if isRequired(in: temp) { return visible }
        return hasExtraValidation
    }

    /// Visibility as of the last reconcile pass; nil until primed. Lets
    /// `AMSTemplate.reconcileVisibility` tell "went hidden" from "was already
    /// hidden", which is the only moment clear/reset-on-hide should act.
    var lastKnownVisible: Bool?
    
    /// The field's own rule, without its field set's: what Android's
    /// visibility observer for the field evaluates, and so what decides its
    /// display default and clear-on-hide (AMSUI.kt:258-274, 322-352). Showing
    /// the field, and validating it, take the set into account too
    /// (`getVisibility`, CardManagerExtensions.kt:104-111).
    func ownVisibility() -> Bool {
        guard let rootTemp else { return true }
        return ZinSetUp.getVisibility(vConfig: visibilityConfig, temp: rootTemp)
    }

    func getVisibility() -> Bool{

        // No template left to evaluate rules against: visible, the same
        // answer as a field with no rules.
        guard let rootTemp else { return true }
        
        if let filset = rootCard?.fieldSets?.first(where: {$0.fieldSetId == self.fieldSetId}){
            
            return ZinSetUp.getVisibility(vConfig: filset.visibilityConfig, temp: rootTemp) && ZinSetUp.getVisibility(vConfig: self.visibilityConfig, temp: rootTemp)
            
        }else{
            return ZinSetUp.getVisibility(vConfig: self.visibilityConfig, temp: rootTemp)
        }
        
    }
    
    func needValidation() -> Bool{
        return shouldValidate(visible: getVisibility(), checkOnlyIfVisible: false, temp: rootTemp) && isRequired(in: rootTemp)
    }
    
    func getShowLabel() -> Bool{
        return self.showLabel
    }
    
    func getValidate() {

    }

    init(label: String, fieldId: Int, dataId: Int, required: Bool, order: Int,
         validationType: ValidationType, visibilityConfig: VisibilityConfig?,
         fieldSetId: Int?, externalLabel: String?, showLabel: Bool)
    {
        self.label = label
        self.fieldId = fieldId
        self.dataId = dataId
        self.required = required
        self.order = order
        self.validationType = validationType
        self.visibilityConfig = visibilityConfig
        self.fieldSetId = fieldSetId
        self.externalLabel = externalLabel
        self.showLabel = showLabel
    }
    
    var key: String {
        return self.externalLabel ?? "unknown_key"
    }
}

enum TextFieldType {
    case singleLine, multiLine, nonEditable, secure
}

enum TextFieldConstraint {
    case any, numeric, decimal, email, phone, url
}

enum TextFieldValidationMethod {
    case none, regex, range, js
}

enum TextFieldAlignment {
    case none, left, right, center
}

/// Android `AMSTextField.Capitalization`: NONE unless the template says
/// otherwise, and the proto's OFF reads as NONE (AMSIO.java:630-643).
enum TextFieldCapitalization {
    case none, words, sentences, characters
}

class AMSSeparatorField: AMSField{

}

class AMSButtonField: AMSField{
    var action: ButtonFieldAction? = nil
    var eventName: String? = nil

    /// Android `hasEventAction() && !TextUtils.isEmpty(eventName)`.
    var firesNamedEvent: String? {
        guard action == .event, let eventName, eventName.isNotBlank() else { return nil }
        return eventName
    }
}

@Observable
class AMSTextField: AMSField {
    let type: TextFieldType
    let constraint: TextFieldConstraint
    let maxSize: Int
    let minSize: Int?
    let defaultText: String?
    let leadingIcon: String?
    let isDynamic: Bool
    let isReadOnly: Bool
    let isDisplayOnly: Bool
    let isScannable: Bool
    let outlineMode: Bool
    let overwriteOnScan: Bool
    let labelDataId: Int?
    let valueDataId: Int?
    let requiredDataId: Int?
    let editableDataId: Int?
    let errorMessage: String?
    let minValue: Double?
    let maxValue: Double?
    /// Android `strict` (default true): a lone "." is not a valid decimal.
    let strict: Bool
    let regexValidation: String?
    let pattern: String?
    let jsFunction: String?
    let validationMethod: TextFieldValidationMethod
    /// Decimal fields only, as Android reads it (AMSIO.java:653-655).
    let maxDecimalPlaces: Int?
    let minDecimalPlaces: Int?
    let alignment: TextFieldAlignment
    /// Keyboard behaviour Android maps onto the input type
    /// (AMSUITextField.kt:68-85): all off unless the template asks.
    let capitalization: TextFieldCapitalization
    let autoCorrect: Bool
    let autoSuggest: Bool
    /// Android's `n/maxSize` counter under the box (AMSUITextField.kt:215-218).
    let showCharactersRemaining: Bool
    /// How the value looks when shown as text (AMSIO.java:657-668): the base
    /// style, used only when there are no conditional ones, and the
    /// conditional styles, the first whose condition holds winning
    /// (`selectUIStyle`, AMSUITextField.kt:346-352). See AMSTextStyle.swift.
    let uiStyle: AMSTextStyle?
    let conditionalUiStyles: [AMSTextStyle]
    /// What the read-only view has applied so far, nil while it has applied
    /// nothing: a style's attributes stay on Android's TextView until a later
    /// style sets them again (`TextStyleHelper.applyStyle`). Written only
    /// by the style passes in AMSTextStyle.swift.
    var shownStyle: AMSTextAppearance?
    /// Whether that view sits in the styled container — centred, with its
    /// vertical padding — which Android adds only when a style applied as
    /// the view was built (AMSUITextField.kt:150-160).
    var styleContained = false
    /// When the shown style is looked at again: nil for a field built as an
    /// input, whose view never styles (AMSUITextField.kt:241-245).
    @ObservationIgnored var styleWatch: AMSTextStyleWatch?

    /// Android `isNonEditable()` (AMSTextField.java:98-100): a STRING field,
    /// or any field the template marks read-only, is shown as text and never
    /// takes input, whatever the message's status.
    var isNonEditable: Bool { type == .nonEditable || isReadOnly }

    /// Whether the field's keyboard has no return key to carry Next — the
    /// phone pad — so it needs one above the keyboard.
    var needsKeyboardNext: Bool { constraint == .phone && type != .multiLine }

    /// The Material Symbols ligature drawn before the field: Android's
    /// alias for it, mapped (`SystemEnums.UI.LeadingIconLigatures`). A name
    /// Android doesn't know gives no icon (AMSUITextField.kt:342).
    var leadingIconLigature: String? {
        leadingIcon.flatMap { SystemEnums.UI.LeadingIconLigatures[$0] }
    }

    override var realDataId: Int { isDynamic ? (valueDataId ?? -1) : dataId }
    override var isDynamicField: Bool { isDynamic }

    // MARK: Value

    /// The value itself: what is saved and sent, validated, compared by
    /// visibility rules and handed to JS.
    ///
    /// Assigning it is Android's `data.put`: JS, a remote load, set-value,
    /// defaults and populate store their value verbatim, "" included, and the
    /// control is refreshed to show it. Typing goes through
    /// `controlTextChanged(from:to:)` instead, which stores it stripped. Any
    /// write replaces a held value of another type.
    var stringValue: String = "" {
        didSet {
            passthroughItem = nil
            guard !isStoringQuietly else { return }
            hasValue = true
            showInControl(stringValue)
            valueDidChange()
        }
    }

    /// Whether a value is stored at all, Android's `data.containsKey`.
    /// Typing leaves one only when something other than whitespace remains
    /// (`StringUtils.stripToNull`, AMSUITextField.kt:463-468); JS and remote
    /// writes always leave one, even "", and it is sent (toProtoData skips
    /// only nulls, AMSIO.java:1556).
    private(set) var hasValue: Bool = false

    /// The value as the data map holds it: nil when there is none.
    var storedValue: String? { hasValue ? stringValue : nil }

    /// Edits and scans so far. Android raises a value change on every change
    /// to the text (onTextChanged, AMSUITextField.kt:459-476) and on every
    /// scan (EditMessageUtils.kt:496-501), even one that leaves the stored
    /// value as it was — a space typed after a word — so each is counted.
    private(set) var userEdits = 0

    /// What a view watches to raise the value change: the stored value,
    /// presence included, and each edit or scan in its own right. A code
    /// write moves only the first, which the programmatic mark then matches.
    struct ValueChange: Equatable {
        let stored: String?
        let edits: Int
    }
    var valueChange: ValueChange { ValueChange(stored: storedValue, edits: userEdits) }

    /// What the editable control shows and the user edits. It differs from
    /// `stringValue` while the user types around whitespace, when a value
    /// longer than maxSize is shown cut, as Android's `setText` cuts it
    /// through the length filter while the data keeps it whole, and when the
    /// message holds a value of another type, which an input shows as nothing.
    var editText: String = ""

    /// The text this model last put in the control, until the user next
    /// changes it, so its own change isn't taken for typing. Not used up by
    /// the first report: every view showing the field reports the change.
    @ObservationIgnored private var modelShownText: String?
    @ObservationIgnored private var isStoringQuietly = false

    /// What a view that won't take input shows: Android `textForDataValue`
    /// (AMSModel.kt:40-53) — a password is always masked, otherwise the value,
    /// else the default text.
    var displayText: String {
        if type == .secure { return SystemEnums.DefaultStrings.PasswordMask }
        if hasValue || passthroughItem != nil { return stringValue }
        if let defaultText, defaultText.isNotBlank() { return defaultText }
        return ""
    }

    /// What a list card's inline editor shows for it as text: only a STRING
    /// the entry holds, set by the row's update function for a key the entry
    /// has (ListCardRecyclerFragment.kt:248-251, 612-619) — no default text,
    /// which a display-only field never stores, and nothing for a value of
    /// another type. A password stays masked here, as it does everywhere else
    /// on iOS.
    var inlineDisplayText: String {
        guard hasValue, passthroughItem == nil else { return "" }
        return type == .secure ? SystemEnums.DefaultStrings.PasswordMask : stringValue
    }

    /// Android's filters for this field: LengthFilter(maxSize), DecimalFilter
    /// for a decimal with maxDecimalPoints, then the key listener its input
    /// type installs (AMSUITextField.kt:46-101, 226-227).
    ///
    /// An absent maxSize is 0, and Android's LengthFilter(0) blocks every
    /// keystroke; here 0 or less means no limit instead.
    var inputFilter: AMSTextInputFilter {
        let characters: AMSTextInputFilter.Characters
        switch constraint {
        case .decimal: characters = .number(signed: true, decimal: true)
        case .numeric: characters = .number(signed: true, decimal: false)
        case .phone:   characters = .phone
        default:       characters = .any
        }
        return AMSTextInputFilter(maxLength: maxSize > 0 ? maxSize : nil,
                                  maxDecimalPlaces: isDecimal() ? maxDecimalPlaces : nil,
                                  characters: characters)
    }

    /// The control's text changed. A change this model made (a refresh after
    /// a code write, or the undo of a rejected edit) is ignored; anything else
    /// is the user typing, which passes through the input filters — a
    /// rejected edit puts the old text back — and is stored stripped, or
    /// removed when nothing but whitespace is left, and counted as an edit.
    func controlTextChanged(from old: String, to new: String) {
        if let shown = modelShownText, shown == new { return }
        modelShownText = nil
        let accepted = inputFilter.apply(old: old, new: new)
        if accepted != new {
            modelShownText = accepted
            editText = accepted
        }
        // An insertion the filters refuse whole leaves the text as it was,
        // and SpannableStringBuilder.replace then tells no watcher.
        guard accepted != old else { return }
        let stripped = AMSTextField.stripped(accepted)
        store(stripped, present: !stripped.isEmpty)
        userEdits += 1
    }

    /// A value of another type the message put here, held to be sent back
    /// as it came (`passthroughItem`). Display text shows its Java text
    /// (textForDataValue, AMSModel.kt:40-53) and rules and remote data read
    /// it as that; an input shows nothing, since its EditText only ever takes
    /// a String (`tf.dataValue` is `as? AMSStringDataValue`, AMSModel.kt:34-38,
    /// AMSUITextField.kt:236-239, 429-434), so typing starts from empty.
    func hold(_ item: MessageItem) {
        store(AMSTextField.javaText(for: item), present: true)
        passthroughItem = item
        showInControl("")
        valueDidChange()
    }

    /// Android `data.remove`: no value at all, and an empty control.
    func clearStoredValue() {
        store("", present: false)
        showInControl("")
    }

    /// A barcode read into this field (EditMessageUtils.kt:468-497): a blank
    /// read changes nothing; otherwise it is trimmed and replaces the value
    /// when overwriteOnScan is set or what's there isn't text, and is
    /// appended to it otherwise. Stored whole — the scan doesn't pass the
    /// input filters — and, like a user edit, left for the view to raise its
    /// value change. Returns whether anything was written.
    @discardableResult
    func applyScan(_ raw: String) -> Bool {
        // `isNullOrBlank` then `String.trim()`, which strips only U+0020
        // and below.
        guard !raw.allSatisfy(\.isWhitespace) else { return false }
        let scanned = AMSTextField.trimmed(raw) { $0.value <= 0x20 }
        let appending = !overwriteOnScan && passthroughItem == nil
        stringValue = appending ? stringValue + scanned : scanned
        userEdits += 1
        return true
    }

    private func store(_ value: String, present: Bool) {
        isStoringQuietly = true
        stringValue = value
        isStoringQuietly = false
        hasValue = present
        valueDidChange()
    }

    /// A dynamic field whose value slot is a metadata entry's shares it, as
    /// Android's one data map does: the metadata follows every write, and
    /// so does every other field whose value lives at the same slot.
    private func valueDidChange() {
        if isDynamic { rootTemp?.syncSharedMetadata(from: self) }
        rootTemp?.syncSharedSlot(from: self)
    }

    override var reportToken: String { storedValue.map { "s" + $0 } ?? "-" }

    /// Put `value` in the control the way Android's `setText` does, through
    /// the length filter only.
    private func showInControl(_ value: String) {
        let shown = inputFilter.lengthLimited(value)
        guard editText != shown else { return }
        modelShownText = shown
        editText = shown
    }

    /// `StringUtils.strip`: Java's `Character.isWhitespace`, which leaves
    /// non-breaking spaces in place and takes the ASCII separators U+001C-1F.
    private static let javaWhitespace: CharacterSet = {
        var set = CharacterSet.whitespacesAndNewlines
        set.remove(charactersIn: "\u{00A0}\u{2007}\u{202F}\u{0085}")
        set.insert(charactersIn: "\u{001C}\u{001D}\u{001E}\u{001F}")
        return set
    }()

    static func stripped(_ text: String) -> String {
        trimmed(text) { javaWhitespace.contains($0) }
    }

    private static func trimmed(_ text: String, dropping drop: (Unicode.Scalar) -> Bool) -> String {
        let scalars = text.unicodeScalars
        guard let first = scalars.firstIndex(where: { !drop($0) }),
              let last = scalars.lastIndex(where: { !drop($0) }) else { return "" }
        return String(String.UnicodeScalarView(scalars[first...last]))
    }

    /// What Android's `textForDataValue` shows for a value that isn't a STRING:
    /// its Java `toString()` (AMSModel.kt:40-53). INT and LONG are their
    /// digits, a Trove int list `{1, 2}`, a string list `[a, b]`, a date
    /// `java.util.Date`'s own format. A map is blank: Android prints the
    /// wrapper's object identity there, which is nothing anyone can read.
    static func javaText(for item: MessageItem) -> String {
        switch item.type {
        case .STRING:      return item.stringValue
        case .INT:         return String(item.intValue)
        case .LONG:        return String(item.longValue)
        case .INTARRAY:    return "{" + item.intArrayValue.map { String($0) }.joined(separator: ", ") + "}"
        case .STRINGARRAY: return "[" + item.stringArrayValue.joined(separator: ", ") + "]"
        case .DATE:        return ZinSummary.javaDateString(milliseconds: item.longValue)
        default:           return ""
        }
    }

    init(label: String, fieldId: Int, dataId: Int, required: Bool, order: Int,
                  validationType: ValidationType, visibilityConfig: VisibilityConfig?,
                  fieldSetId: Int?, externalLabel: String?, showLabel: Bool,
                  type: TextFieldType, constraint: TextFieldConstraint, maxSize: Int,
                  minSize: Int?, defaultText: String?, leadingIcon: String?, isDynamic: Bool, isReadOnly: Bool, isDisplayOnly: Bool,
                  isScannable: Bool, outlineMode: Bool, overwriteOnScan: Bool, labelDataId: Int?,
                  valueDataId: Int?, requiredDataId: Int?, editableDataId: Int?, errorMessage: String?, minValue: Double?, maxValue: Double?, regexValidation: String?,
                  pattern: String?, jsFunction: String?, validationMethod: TextFieldValidationMethod, maxDecimalPlaces: Int?, minDecimalPlaces: Int?,
                  alignment: TextFieldAlignment, capitalization: TextFieldCapitalization = .none, autoCorrect: Bool = false,
                  autoSuggest: Bool = false, strict: Bool = true, showCharactersRemaining: Bool = false,
                  uiStyle: AMSTextStyle? = nil, conditionalUiStyles: [AMSTextStyle] = [])
    {
        self.uiStyle = uiStyle
        self.conditionalUiStyles = conditionalUiStyles
        self.type = type
        self.constraint = constraint
        self.maxSize = maxSize
        self.minSize = minSize
        self.defaultText = defaultText
        self.leadingIcon = leadingIcon
        self.isDynamic = isDynamic
        self.isReadOnly = isReadOnly
        self.isDisplayOnly = isDisplayOnly
        self.isScannable = isScannable
        self.outlineMode = outlineMode
        self.overwriteOnScan = overwriteOnScan
        self.labelDataId = labelDataId
        self.valueDataId = valueDataId
        self.requiredDataId = requiredDataId
        self.editableDataId = editableDataId
        self.errorMessage = errorMessage
        self.minValue = minValue
        self.maxValue = maxValue
        self.regexValidation = regexValidation
        self.pattern = pattern
        self.jsFunction = jsFunction
        self.validationMethod = validationMethod
        self.maxDecimalPlaces = maxDecimalPlaces
        self.minDecimalPlaces = minDecimalPlaces
        self.alignment = alignment
        self.capitalization = capitalization
        self.autoCorrect = autoCorrect
        self.autoSuggest = autoSuggest
        self.strict = strict
        self.showCharactersRemaining = showCharactersRemaining
        super.init(label: label, fieldId: fieldId, dataId: dataId, required: required, order: order, validationType: validationType, visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel)
        if isDynamic {
            self.dynamicLabelDataId = labelDataId
            self.dynamicRequiredDataId = requiredDataId
            self.dynamicEditableDataId = editableDataId
        }
        // Starts with no value: the default text is a new message's to put
        // (`AMSTemplate.applyCreationDefaults`), not every open's.
    }
    
    func isDecimal() -> Bool {
        return self.constraint == .decimal
    }
    
    func isNumeric() -> Bool {
        return self.constraint == .numeric
    }

    /// Android `AMSTextField.hasExtraValidation`.
    override var hasExtraValidation: Bool {
        return validationMethod != .none || isDecimal() || isNumeric()
    }

    /// Android `AMSTextField.extraIsValid` (AMSTextField.java:152-194):
    /// RANGE applies to numeric/decimal only and parses as a double; REGEX is
    /// a whole-string match; JS is always invalid there (`else valid =
    /// false`) and so is here; a numeric or decimal field must parse as
    /// `NumberUtils.isParsable` has it, a numeric one may not contain ".",
    /// and a non-strict decimal accepts a lone ".". The parser keeps a
    /// method only with what it needs, so one here always has its inputs.
    override func extraIsValid() -> Bool {
        // Every check there is gated on a STRING value; any other is valid,
        // and so is no value at all — an optional field left empty, or
        // holding only the spaces typing strips. A "" that JS or a remote
        // load stored is a value, and is judged.
        if passthroughItem != nil || !hasValue { return true }
        let value = stringValue
        switch validationMethod {
        case .range:
            guard isDecimal() || isNumeric() else { return true }
            guard let d = AMSTextField.javaDouble(value), let lo = minValue, let hi = maxValue else { return false }
            return d >= lo && d <= hi
        case .regex:
            guard let pattern = regexValidation, let regex = try? Regex(pattern) else { return false }
            return value.wholeMatch(of: regex) != nil
        case .js:
            return false
        case .none:
            break
        }
        guard isDecimal() || isNumeric() else { return true }
        if value.isEmpty { return !required }
        let trimmed = AMSTextField.javaTrimmed(value)
        var valid = AMSTextField.isParsable(trimmed)
        if valid && isNumeric() {
            valid = !value.contains(".")
        } else if !valid && isDecimal() && !strict {
            valid = trimmed == "."
        }
        return valid
    }

    /// Android `getErrorMessage` (AMSTextField.java:134-141): the template's
    /// text, a blank one included, else for a numeric or decimal field a
    /// stock one naming its static label, else none.
    var invalidMessage: String? {
        if let errorMessage { return errorMessage }
        if isDecimal() || isNumeric() { return "Invalid value for \(label)." }
        return nil
    }

    /// Java's `String.trim()`: U+0020 and below, from both ends.
    static func javaTrimmed(_ text: String) -> String {
        trimmed(text) { $0.value <= 0x20 }
    }

    /// commons-lang3 `NumberUtils.isParsable`, unchanged from 3.13 to the
    /// 3.20.0 the app pins (build.gradle:85): not empty, no trailing ".", an
    /// optional leading "-" that isn't the whole string, then digits with at
    /// most one ".". No "+", exponent, hex, NaN or Infinity. A digit is
    /// `Character.isDigit` on each UTF-16 unit: any BMP decimal digit, not
    /// only ASCII.
    static func isParsable(_ text: String) -> Bool {
        let units = Array(text.utf16)
        guard let last = units.last, last != 0x2E else { return false }
        var rest = units[...]
        if units[0] == 0x2D {
            guard units.count > 1 else { return false }
            rest = units[1...]
        }
        var points = 0
        for unit in rest {
            if unit == 0x2E {
                points += 1
                if points > 1 { return false }
            } else if Unicode.Scalar(unit)?.properties.generalCategory != .decimalNumber {
                return false
            }
        }
        return true
    }

    /// Java's `Double.parseDouble`: trimmed as `String.trim()` does, then an
    /// optional sign and "NaN", "Infinity", a decimal with an optional
    /// exponent, or a hex float that has its "p" exponent — the two numbers
    /// with an optional f/F/d/D after. Swift's own parse differs at the
    /// edges: it takes "inf", "nan" and "0x10", and no suffix.
    static func javaDouble(_ text: String) -> Double? {
        guard let match = javaTrimmed(text).wholeMatch(of: javaDoubleFormat) else { return nil }
        let (_, sign, special, number) = match.output
        if let special {
            if special == "NaN" { return .nan }
            return sign == "-" ? -.infinity : .infinity
        }
        guard let number else { return nil }
        return Double(String(sign) + String(number))
    }

    /// Sign; then "NaN" / "Infinity", or a number and its optional suffix.
    private static let javaDoubleFormat =
        #/([+-]?)(?:(NaN|Infinity)|((?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?|0[xX](?:[0-9a-fA-F]+\.?|[0-9a-fA-F]*\.[0-9a-fA-F]+)[pP][+-]?[0-9]+)[fFdD]?)/#
    
    override func getValidate() {
        if needValidation() && self.stringValue == "" {
            self.rootTemp?.errorMessage += " enter value for: " + self.label
        }
    }
}

enum ChoiceGroupType {
    case popup, exclusive, multiple
}

enum ChoiceGroupStyle {
    case none, check
}

@Observable
class AMSChoiceGroupField: AMSField {
    let type: ChoiceGroupType
    let displayHorizontal: Bool
    let displayAsSwitch: Bool
    let choices: [String]

    let isDynamic: Bool
    let labelDataId: Int?
    let valueDataId: Int?
    let requiredDataId: Int?
    let editableDataId: Int?
    let choicesDataId: Int?
    
    let isClearable: Bool
    let style: ChoiceGroupStyle
    let showChoicesOverflowOnSeparateScreen: Bool

    /// Any write replaces a value still waiting to be resolved and an
    /// INT_LIST held as it came, puts an entry in the data map, and a
    /// dynamic group's shared metadata follows it. Sizing the slots to the
    /// choices is no write (`fitSelections`).
    var boolArrayVal: [Bool] = [] {
        didSet {
            if !isResizing {
                hasDataEntry = true
                passthroughItem = nil
                if !isApplyingList { rawSelections = nil }
            }
            valueDidChange()
        }
    }
    var singleValue: Int = -1 {
        didSet {
            hasDataEntry = true
            passthroughItem = nil
            if !isApplyingList { rawSelections = nil }
            valueDidChange()
        }
    }

    /// The INT_LIST the data map holds, as the message, a remote load,
    /// default data or JS put it, until anything else writes the group.
    /// Android keeps that AMSIntListDataValue itself (AMSModel.kt:78-95), so
    /// its order, its repeats, several indices on an exclusive group and
    /// indices past the choices all stand: rules compare it in order
    /// (Trove's `TIntArrayList.equals`, ValueVisibilityRule.java:72-80), it
    /// is sent unchanged (AMSIO.java:1716-1719) and JS is given its labels in
    /// that order (AMSJsAPI.java:432-446). The control shows what it can of
    /// it (`select`); a pick, a clear or a JS delete replaces it.
    private(set) var rawSelections: [Int32]?
    @ObservationIgnored private var isApplyingList = false

    /// The selections as the data map holds them: the list as it came while
    /// it stands, else what the control holds, in index order.
    var selections: [Int32] {
        if let rawSelections { return rawSelections }
        if type == .multiple {
            return boolArrayVal.indices.compactMap { boolArrayVal[$0] ? Int32($0) : nil }
        }
        return singleValue >= 0 ? [Int32(singleValue)] : []
    }

    /// Put an INT_LIST here as it is (`data.put`), the control showing what
    /// it can of it.
    func setSelections(_ list: [Int32], choiceCount: Int) {
        isApplyingList = true
        select(list.map { Int($0) }, choiceCount: choiceCount)
        isApplyingList = false
        rawSelections = list
        valueDidChange()
    }

    /// Reading the group — a view's `selections()`, a dynamic group's
    /// conversion — changes what it holds but writes nothing another field
    /// sharing the slot follows: Android's read replaces a text field's
    /// STRING there with an INT_LIST (AMSModel.kt:55-95), which would lose
    /// what was typed.
    @ObservationIgnored private var isReading = false
    override var isReadingSlot: Bool { isReading }

    /// Whether Android's data map holds an entry for the group, selections
    /// or none (`data.containsKey(realDataId)`). Every write makes one, and
    /// so does building the card the group is on, as the views read
    /// `selections()` (AMSModel.kt:85-95): an editable group's control, and
    /// the display default of a visible one, whatever its editability
    /// (AMSUI.kt:270-274, AMSUIChoiceGroup.kt:110, 140, 223). A clear, a
    /// clear-on-hide or a JS delete removes it. Only a group with one is
    /// passed to JS (`toJS` iterates the map) and sent: an empty INT_ARRAY
    /// when nothing is selected (AMSIO.java:1571-1581).
    @ObservationIgnored private(set) var hasDataEntry = false
    @ObservationIgnored private var isResizing = false

    /// A view read the group's selections: the entry is there from now on,
    /// and a dynamic group's shared metadata holds it too.
    func markDataEntry() {
        guard !hasDataEntry else { return }
        // Reading anything but an INT_LIST here — a STRING a set-value put,
        // or what the message held — gives an empty list, which replaces it
        // (`selections()`, AMSModel.kt:78-95).
        passthroughItem = nil
        hasDataEntry = true
        if isDynamic { rootTemp?.syncSharedMetadata(from: self) }
    }

    /// Android `data.remove(realDataId)`: nothing selected, and no entry —
    /// in a dynamic group's shared metadata either.
    func removeValue(choiceCount: Int) {
        boolArrayVal = Array(repeating: false, count: choiceCount)
        singleValue = -1
        rawSelections = nil
        hasDataEntry = false
        if isDynamic { rootTemp?.syncSharedMetadata(from: self) }
        if !isReading { rootTemp?.syncSharedSlot(from: self) }
    }

    /// A value the data map holds here that is no INT_LIST — a STRING or a
    /// STRING_LIST the message or a remote load carried, a set-value's
    /// STRING — with nothing selected meanwhile. Android keeps it as it came
    /// until a view reads the group (`dv as? AMSIntListDataValue`,
    /// AMSModel.kt:78-95): JS gets it by its type (AMSJsAPI.java:419-431),
    /// rules judge it so, and an unbuilt group sends it back unchanged.
    /// Building the card replaces it with an empty list (`markDataEntry`).
    func hold(_ item: MessageItem) {
        removeValue(choiceCount: currentChoices(in: rootTemp).count)
        passthroughItem = item
        if isDynamic { rootTemp?.syncSharedMetadata(from: self) }
    }

    override var realDataId: Int { isDynamic ? (valueDataId ?? -1) : dataId }
    override var valueChangeDataId: Int { realDataId }
    override var isDynamicField: Bool { isDynamic }

    /// Android `showAsSwitch()`: an exclusive group shown as a switch only
    /// with exactly two template choices (AMSChoiceGroup.java:94-96); with
    /// more it is a radio group.
    var showAsSwitch: Bool { displayAsSwitch && choices.count == 2 }

    /// Android `isHorizontal()` (AMSUIChoiceGroup.kt:27): a popup of such a
    /// group is only as wide as it needs, and its radio buttons run in a
    /// row. Its checkboxes run in a row only for `displayHorizontal`
    /// (:69-76).
    var isHorizontal: Bool { displayHorizontal || showAsSwitch }

    /// Whether the group is drawn as a switch, given how many choices it
    /// offers: an exclusive group shown as a switch, which needs two to set
    /// on and off (AMSUIChoiceGroup.kt:177-181). With fewer dynamic ones
    /// Android's reads choices[1] and crashes; this draws radio buttons.
    func drawsSwitch(choiceCount: Int) -> Bool {
        type == .exclusive && showAsSwitch && choiceCount >= 2
    }

    /// What a read-only group shows in place of its control (Android
    /// `selectionsText`, AMSUIChoiceGroup.kt:192-196): the selected choices'
    /// labels, in index order, joined with ", "; nothing when none is
    /// selected. Android shows only the first, because the Trove procedure
    /// in `stringSelections` returns false (AMSChoiceGroup.java:103-123),
    /// and takes it from the template's choices; this shows every one, from
    /// the choices the user picked from, as the send does.
    func selectionText(in temp: AMSTemplate?) -> String {
        currentLabels(for: Set(selections.map { Int($0) }).sorted(), in: temp).joined(separator: ", ")
    }

    /// Anything selected at all — Android's selections list being non-empty.
    var hasSelection: Bool { !selections.isEmpty }

    /// A dynamic group's value as the message carried it, until the choices
    /// it indexes into are in place. Android converts a STRING or STRING_LIST
    /// at `realDataId` into indices of the dynamic choices the first time
    /// anything reads it (AMSModel.kt:55-83), by which point the whole
    /// message is loaded; here the choices' own dataId may be a field on a
    /// later card or metadata not loaded yet, so it waits for
    /// `AMSTemplate.resolveDynamicChoiceSelections`.
    @ObservationIgnored private(set) var pendingItem: MessageItem?

    /// The STRING or STRING_LIST the message carried here, once resolved
    /// into indices, until anything writes the group: what Android's data
    /// map still holds at the slot, as only its sender converts to labels
    /// and only a write replaces them (MessageSenderExtensions.kt:185-222).
    /// A read-only message's entry rows show it so — a sent or received
    /// one's "[a, c]" — where a queued one's indices read "a, c"
    /// (`ZinMessage.record`).
    @ObservationIgnored private(set) var loadedLabels: MessageItem?

    /// Android `getChoices(data)` (AMSChoiceGroup.java:57-68): a dynamic
    /// group with a `choicesDataId` offers the comma-separated STRING held
    /// there — `StringUtils.split`, so empty tokens are dropped and nothing
    /// is trimmed — and none at all when there is no STRING there. Any other
    /// group offers its template choices.
    ///
    /// What the user picks from, what a selection indexes into and what a
    /// dynamic group sends. JS, link conditions and `stringSelections` keep
    /// the template choices, as Android's do (AMSJsAPI.java:320, 437,
    /// AMSLinkCommandConditional.java:70, AMSChoiceGroup.java:103-123).
    func currentChoices(in temp: AMSTemplate?) -> [String] {
        guard isDynamic, let choicesDataId, choicesDataId >= 0 else { return choices }
        guard let raw = temp?.storedString(atDataId: choicesDataId) else { return [] }
        return raw.split(separator: ",", omittingEmptySubsequences: true).map(String.init)
    }

    /// The labels of `selections` among the dynamic choices, in the order
    /// given, skipping any outside them.
    func currentLabels(for selections: [Int], in temp: AMSTemplate?) -> [String] {
        let current = currentChoices(in: temp)
        return selections.filter { $0 >= 0 && $0 < current.count }.map { current[$0] }
    }

    /// Hold a dynamic group's loaded value until its choices can be read.
    /// Every field sharing the slot holds it as it came, too.
    func holdPending(_ item: MessageItem) {
        pendingItem = item
        loadedLabels = nil
        rootTemp?.syncSharedSlot(from: self)
    }

    /// A STRING put at the group's slot (a set-value command), nothing
    /// selected meanwhile. A dynamic group waits to resolve it against its
    /// choices, as one loaded does, and its shared metadata holds it as it
    /// is; any other group holds it to send back unchanged until something
    /// writes the group or a view reads it (`hold`).
    func holdString(_ item: MessageItem) {
        guard isDynamic else {
            hold(item)
            return
        }
        removeValue(choiceCount: currentChoices(in: rootTemp).count)
        holdPending(item)
        rootTemp?.syncSharedMetadata(from: self)
    }

    /// Android's conversion (AMSModel.kt:55-83): an INT_LIST is already
    /// indices; each STRING_LIST label found in the dynamic choices becomes
    /// its index, in the list's order, repeats included; a non-blank STRING
    /// found there becomes the one selection, and one not found none. Any
    /// other type isn't converted: `dv as? AMSIntListDataValue` reads it as
    /// nothing, so it stays as it came until a view reads the group (`hold`).
    /// A read, which the other fields sharing the slot don't follow.
    func resolvePending(in temp: AMSTemplate?) {
        guard let item = pendingItem else { return }
        isReading = true
        defer { isReading = false }
        pendingItem = nil
        let current = currentChoices(in: temp)
        let indices: [Int32]
        switch item.type {
        case .INTARRAY:
            indices = item.intArrayValue
        case .STRINGARRAY:
            indices = item.stringArrayValue.compactMap { current.firstIndex(of: $0).map { Int32($0) } }
        case .STRING:
            indices = item.stringValue.isNotBlank() ? current.firstIndex(of: item.stringValue).map { [Int32($0)] } ?? [] : []
        default:
            hold(item)
            return
        }
        setSelections(indices, choiceCount: current.count)
        // Kept after the write above, which is a read and so clears nothing.
        loadedLabels = item.type == .INTARRAY ? nil : item
    }

    /// Replace the selection, one slot per choice for a multiple group; a
    /// popup or a switch shows the first (`setSelection(get(0))`,
    /// AMSUIChoiceGroup.kt:225-231, 253-262). A radio group checks each
    /// button whose index the list holds, in button order, so the last of
    /// those stays checked — none when the list holds no index it has
    /// (`radioView`, :149-157; :233-245).
    func select(_ indices: [Int], choiceCount: Int) {
        if type == .multiple {
            var selected = Array(repeating: false, count: choiceCount)
            for index in indices where index >= 0 && index < choiceCount { selected[index] = true }
            boolArrayVal = selected
        } else if type == .exclusive, !drawsSwitch(choiceCount: choiceCount), indices.count > 1 {
            singleValue = indices.filter { $0 >= 0 && $0 < choiceCount }.max() ?? -1
        } else {
            singleValue = indices.first ?? -1
        }
    }

    /// Size a multiple group's slots to its choices, which for a dynamic group
    /// change with the value they come from. Returns whether anything changed.
    @discardableResult
    func fitSelections(toChoiceCount count: Int) -> Bool {
        guard type == .multiple, boolArrayVal.count != count else { return false }
        isResizing = true
        if let rawSelections {
            // The list as it came is still the value: a choice added now
            // shows checked when it holds that index, as Android's boxes are
            // built from the data (AMSUIChoiceGroup.kt:215-274).
            var selected = Array(repeating: false, count: count)
            for index in rawSelections where index >= 0 && Int(index) < count { selected[Int(index)] = true }
            boolArrayVal = selected
        } else {
            boolArrayVal = Array(boolArrayVal.prefix(count)) + Array(repeating: false, count: max(0, count - boolArrayVal.count))
        }
        isResizing = false
        return true
    }

    /// What a dynamic group sends: Android turns its INT_LIST into a
    /// STRING_LIST on the way out (MessageSenderExtensions.kt:185-222, 342).
    /// Android takes the labels from the *template* choices and stops after
    /// the first index (the Trove procedure returns false), which sends the
    /// wrong label or none; this sends every label a multiple group has
    /// picked from the choices the user actually picked from, in the order
    /// the data holds them, so a STRING_LIST loaded and never touched goes
    /// back as it came — and, as Android does, the first alone for an
    /// exclusive or popup group, whatever its list holds. A value never
    /// resolved goes back the way Android sends one it never read: a STRING
    /// as a one-item list, a STRING_LIST as it came, and an INT_LIST as the
    /// labels it indexes, as it would once resolved.
    func dynamicWireLabels(in temp: AMSTemplate?) -> [String] {
        if let pendingItem {
            switch pendingItem.type {
            case .STRING:      return [pendingItem.stringValue]
            case .STRINGARRAY: return pendingItem.stringArrayValue
            case .INTARRAY:    return wireLabels(for: pendingItem.intArrayValue, in: temp)
            default:           return []
            }
        }
        return wireLabels(for: selections, in: temp)
    }

    /// The labels an INT_LIST at this group's slot goes out as.
    func wireLabels(for indices: [Int32], in temp: AMSTemplate?) -> [String] {
        let picked = indices.map { Int($0) }
        return currentLabels(for: type == .multiple ? picked : Array(picked.prefix(1)), in: temp)
    }

    /// Every write: a dynamic group's shared metadata follows it, and so
    /// does every other field sharing the slot — unless it is a read, or
    /// only the slots being sized to the choices.
    private func valueDidChange() {
        pendingItem = nil
        // A pick, a clear or JS replaces the labels; sizing the slots to the
        // choices, or resolving them, doesn't.
        if !isResizing, !isReading { loadedLabels = nil }
        if isDynamic { rootTemp?.syncSharedMetadata(from: self) }
        if !isResizing, !isApplyingList, !isReading { rootTemp?.syncSharedSlot(from: self) }
    }

    override var reportToken: String { type == .multiple ? "\(boolArrayVal)" : String(singleValue) }

    init(label: String, fieldId: Int, dataId: Int, required: Bool, order: Int, validationType: ValidationType,
         visibilityConfig: VisibilityConfig?, fieldSetId: Int?, externalLabel: String?, showLabel: Bool,
         type: ChoiceGroupType, choices: [String], displayHorizontal: Bool, displayAsSwitch: Bool,
         isDynamic: Bool, labelDataId: Int?, valueDataId: Int?, requiredDataId: Int?, editableDataId: Int?, choicesDataId: Int?,
         isClearable: Bool, style: ChoiceGroupStyle, showChoicesOverflowOnSeparateScreen: Bool
    ) {
        self.type = type
        self.choices = choices
        self.displayHorizontal = displayHorizontal
        self.displayAsSwitch = displayAsSwitch
        self.isDynamic = isDynamic
        self.labelDataId = labelDataId
        self.valueDataId = valueDataId
        self.requiredDataId = requiredDataId
        self.editableDataId = editableDataId
        self.choicesDataId = choicesDataId
        self.isClearable = isClearable
        self.style = style
        self.showChoicesOverflowOnSeparateScreen = showChoicesOverflowOnSeparateScreen
        // One slot per choice from the start, so nothing indexes past it.
        self.boolArrayVal = Array(repeating: false, count: choices.count)
        
        super.init(label: label, fieldId: fieldId, dataId: dataId, required: required, order: order, validationType: validationType, visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel)
        if isDynamic {
            self.dynamicLabelDataId = labelDataId
            self.dynamicRequiredDataId = requiredDataId
            self.dynamicEditableDataId = editableDataId
        }
    }
    
    func stringSelections(_ selections: [Int]) -> [String] {
        return selections.sorted()
                        .filter({ $0 >= 0 && $0 < self.choices.count })
                        .map({self.choices[$0]})
    }

    override func getValidate() {
        if !needValidation() {return}
        var errMss = ""
        if self.singleValue < 0 {
            errMss = " choose values for: " + self.label
            for bbool in self.boolArrayVal{
                if bbool{
                    errMss = ""
                }
            }
        }
        self.rootTemp?.errorMessage += errMss
    }
    
    func stringForSelections(_ selections: [Int]) -> String {
        return stringSelections(selections).joined(separator: ", ")
    }
    
    func intSelections(selections: [String]?) -> [Int]? {
        guard let sels = selections else {
            return nil
        }
        
        var intSelections = [Int]()
        
        sels.forEach { s in
            if let idx = self.choices.firstIndex(of: s) {
                intSelections.append(idx)
            }
        }
        
        return intSelections
    }

    // dynamic choice groups store strings, not ints, matching the choice
    func indexForSelection(selections: Any) -> Int? {
        if let intSels = selections as? [Int] {
            return intSels.first
        } else if let strSels = selections as? [String] , self.isDynamic, let s = strSels.first {
            return self.choices.firstIndex(of: s)
        } else {
            return nil
        }
    }
    
    func isShowSeparateScreen() -> Bool {
        return self.showChoicesOverflowOnSeparateScreen && self.choices.count > 20
    }

}

@Observable
class AMSRangeField: AMSField {
    let maxValue: Int
    let initialValue: Int
    let minValue: Int

    /// The value, an Int32 as Android's AMSIntDataValue is
    /// (AMSUIRangeField.kt:21, 38-46), so any INT the wire or JS brings is
    /// held exactly — a Float lost everything past 2^24. Any write is
    /// Android's `data.put` — a drag, JS, a remote load, default data,
    /// populate — and replaces a held value of another type; with no value,
    /// it rests at the initial value for the slider.
    var setValue: Int32 = 0 {
        didSet {
            passthroughItem = nil
            if !isStoringQuietly {
                hasValue = true
                rootTemp?.syncSharedSlot(from: self)
            }
        }
    }

    /// Whether the data map holds a value for the range at all. It holds none
    /// until something puts one there — the card rendering it puts the
    /// initial value (AMSUIRangeField.kt:38-46) — and none after a clear or a
    /// JS `delete` (AMSUI.kt:339). Without one the range is neither sent nor
    /// seen by JS or rules.
    private(set) var hasValue = false
    @ObservationIgnored private var isStoringQuietly = false

    /// Android `data.remove`: no value, the slider back at its start.
    func clearStoredValue() {
        isStoringQuietly = true
        setValue = initialInt32
        isStoringQuietly = false
        hasValue = false
        rootTemp?.syncSharedSlot(from: self)
    }

    override var reportToken: String { String(setValue) }

    /// The initial value as the range holds it. The template's is an int32
    /// on the wire.
    var initialInt32: Int32 { Int32(clamping: initialValue) }

    /// A Slider position as the value the drag puts: the nearest whole
    /// number, kept within the bounds (Android's SeekBar only reports
    /// `progress + min`, AMSUIRangeField.kt:52-61). The bounds as Floats can
    /// round past them, and Int32(Float) traps outside Int32.
    func value(fromSlider position: Float) -> Int32 {
        guard position.isFinite else { return setValue }
        let rounded = Double(position.rounded())
        return Int32(clamping: Int(min(max(rounded, Double(minValue)), Double(maxValue))))
    }
    
    init(label: String, fieldId: Int, dataId: Int, required: Bool, order: Int, validationType: ValidationType,
         visibilityConfig: VisibilityConfig?, fieldSetId: Int?, externalLabel: String?, showLabel: Bool,
         maxValue: Int, initialValue: Int, minValue: Int
    ) {
        self.maxValue = maxValue
        self.initialValue = initialValue
        self.minValue = minValue
        self.setValue = Int32(clamping: initialValue)
        super.init(label: label, fieldId: fieldId, dataId: dataId, required: required, order: order, validationType: validationType,
                   visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel)
    }
    
    /// Whether there is anything to slide: a Slider needs lower < upper.
    var hasSlidableRange: Bool { maxValue > minValue }

    /// The number beside the bar, as an integer (`value.toString()`,
    /// AMSUIRangeField.kt:48). Nothing once the value has gone — a clear or
    /// a JS delete — as Android's label goes blank (:95-105).
    var displayValue: String {
        hasValue ? String(setValue) : ""
    }

    /// Whether `setValue` lies inside the bounds. Only a range the user can
    /// slide is judged: min above max contains no value, and min == max (also
    /// what a template with no max and no min gets, both defaulting to 0)
    /// shows no Slider, so a value off that single point — an initial value
    /// of 3, say — could be neither fixed nor sent. Android never checks a
    /// range's bounds at all and sends whatever the data holds.
    var valueIsInBounds: Bool {
        guard hasSlidableRange else { return true }
        return Int(setValue) >= minValue && Int(setValue) <= maxValue
    }

    override func getValidate() {
        if needValidation() && !valueIsInBounds {
            self.rootTemp?.errorMessage += " set valid value for: " + self.label
        }
    }

}

enum DateType {
    case date, dateTime, time
}

enum DateDisplayStyle {
    case standard, wheel
}

@Observable
class AMSDateField: AMSField {
    let dateType: DateType
    let defaultToCurrentTime: Bool
    let minuteInterval: Int
    let defaultDate: String?
    /// Android `DisplayStyle`: WHEEL is its SPINNER.
    let displayStyle: DateDisplayStyle
    let display24Hrs: Bool
    let defaultDateFormat: String?
    let defaultTimeFormat: String?

    /// Epoch milliseconds, meaningful while `hasValue`. Any write is
    /// Android's `data.put` of a DATE — 0, 1970-01-01, included — and
    /// replaces a held value of another type; `clearStoredValue()` is how it
    /// goes.
    var longValue: Int64 = 0 {
        didSet {
            passthroughItem = nil
            if !isStoringQuietly {
                hasValue = true
                rootTemp?.syncSharedSlot(from: self)
            }
        }
    }

    /// Whether the data map holds a date here at all. An unset field holds
    /// none until the user picks one (Android keeps it out of the data map);
    /// a DATE of 0 is one, shown as 01/01/1970 with Clear and sent.
    private(set) var hasValue = false
    @ObservationIgnored private var isStoringQuietly = false

    /// Android `data.remove`: no date.
    func clearStoredValue() {
        isStoringQuietly = true
        longValue = 0
        isStoringQuietly = false
        hasValue = false
        rootTemp?.syncSharedSlot(from: self)
    }

    override var reportToken: String { value.map { String($0) } ?? "-" }

    /// The date as the data map holds it, nil when there is none — what a
    /// view watches, so a clear from the epoch, or the epoch picked on an
    /// empty field, is a change too.
    var value: Int64? { hasValue ? longValue : nil }

    /// The picker's Done. Android puts the value and raises "date field
    /// change" on every confirm, changed or not (EditMessageUtils.kt:
    /// 279-322) — Done on the default it opened with, say. A changed value is
    /// left to the form's onChange so its JS runs once; the same value gives
    /// onChange nothing to see, so its change is raised here. `displayed` is
    /// the form whose screen the field is on.
    @MainActor
    func confirm(_ ms: Int64, zinData: ZinData?, displayed: AMSTemplate? = nil) {
        if ms == value {
            rootTemp?.onJSuserEdit(dataId: dataId, zinData: zinData, displayed: displayed)
        } else {
            longValue = ms
        }
    }

    init(label: String, fieldId: Int, dataId: Int, required: Bool, order: Int, validationType: ValidationType,
         visibilityConfig: VisibilityConfig?, fieldSetId: Int?, externalLabel: String?, showLabel: Bool,
         dateType: DateType, defaultToCurrentTime: Bool, minuteInterval: Int, defaultDate: String?,
         displayStyle: DateDisplayStyle = .standard, display24Hrs: Bool = false,
         defaultDateFormat: String? = nil, defaultTimeFormat: String? = nil
    ) {
        self.dateType = dateType
        self.defaultToCurrentTime = defaultToCurrentTime
        self.minuteInterval = minuteInterval
        self.defaultDate = defaultDate
        self.displayStyle = displayStyle
        self.display24Hrs = display24Hrs
        self.defaultDateFormat = defaultDateFormat
        self.defaultTimeFormat = defaultTimeFormat
        super.init(label: label, fieldId: fieldId, dataId: dataId, required: required, order: order, validationType: validationType,
                   visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel)
    }

    var showsDate: Bool { dateType != .time }
    var showsTime: Bool { dateType != .date }

    // MARK: Pickers (Alerts.java:92-118)

    /// A time field's Set opens a picker with a Date page and a Time page,
    /// on Time, so its day can be changed too (WheelComboPickerFragment,
    /// DateTimeComboPickerFragment). A date and time field's parts each
    /// open their own.
    var picksDateWithTime: Bool { dateType == .time }

    /// Android's wheel pickers: the SPINNER style, or any time with an
    /// interval (Alerts.java:92-104).
    private var usesWheelPickers: Bool { displayStyle == .wheel || minuteInterval > 1 }

    /// Whether the date is picked on wheels rather than a calendar: WHEEL
    /// style (WheelDatePicker, Alerts.java:109-111), and a time field's
    /// Date page whenever its time is on wheels (WheelComboPickerFragment).
    var picksDateOnWheels: Bool { displayStyle == .wheel || (picksDateWithTime && usesWheelPickers) }

    /// Moving a time wheel of Android's wheel pickers sets the seconds and
    /// milliseconds to 0 (`setTime`, IntervalTimePickerDialog.java:189-212,
    /// WheelComboPickerFragment.java:314-337); the standard time picker
    /// keeps them, and so does picking a date.
    var timeWheelZeroesSeconds: Bool { usesWheelPickers }

    /// An interval that doesn't divide the hour, which UIDatePicker can't
    /// step by (it falls back to single minutes). Android's wheel steps by
    /// any interval: 0, n, 2n … under 60 (IntervalTimePickerDialog.java:
    /// 256-266).
    var needsIntervalWheel: Bool { minuteInterval > 1 && 60 % minuteInterval != 0 }

    /// Android `getDefaultValue()`: now (rounded to the interval) when
    /// defaultToCurrentTime, else `defaultDateTime` as "yyyy-MM-dd HH:mm",
    /// else no default — the field stays empty until the user sets it.
    func defaultValue(now: Date = Date()) -> Date? {
        if defaultToCurrentTime { return newValue(now: now) }
        guard let defaultDate else { return nil }
        if let date = AMSDateField.defaultDateParser.date(from: defaultDate) { return date }
        // SimpleDateFormat.parse(String) reads a matching prefix and ignores
        // what follows (AMSDateField.java:34, 78-90), so seconds or a zone
        // after the minutes still give a default there; DateFormatter needs
        // the whole string, lenient or not.
        guard let prefix = defaultDate.firstMatch(of: AMSDateField.defaultDatePrefix) else { return nil }
        return AMSDateField.defaultDateParser.date(from: String(prefix.output))
    }

    /// The leading "yyyy-MM-dd HH:mm" of a default, digits unpadded.
    private static let defaultDatePrefix = #/^\d{1,4}-\d{1,2}-\d{1,2} \d{1,2}:\d{1,2}/#

    /// Android `newDataValue()`: now, rounded to the nearest `minuteInterval`
    /// when that's more than a minute, so a 15-minute picker never starts on 07:08.
    func newValue(now: Date = Date()) -> Date {
        guard minuteInterval > 1 else { return now }
        let calendar = Calendar.current
        guard let hour = calendar.dateInterval(of: .hour, for: now)?.start else { return now }
        let minutes = (now.timeIntervalSince(hour) / 60 / Double(minuteInterval)).rounded() * Double(minuteInterval)
        return hour.addingTimeInterval(minutes * 60)
    }

    /// What the picker opens on — Android `dataValueWithDefault`: the value,
    /// else the default, else now.
    func pickerSeed(now: Date = Date()) -> Date {
        if hasValue { return Date(timeIntervalSince1970: TimeInterval(longValue) / 1000) }
        return defaultValue(now: now) ?? newValue(now: now)
    }

    /// Android `formattedDate` / `formattedTime`: the template's own pattern,
    /// else dd/MM/yy and hh:mm a (HH:mm when display24Hrs).
    func formattedDate(_ date: Date) -> String {
        AMSDateField.formatter(defaultDateFormat ?? "dd/MM/yy").string(from: date)
    }

    func formattedTime(_ date: Date) -> String {
        AMSDateField.formatter(defaultTimeFormat ?? (display24Hrs ? "HH:mm" : "hh:mm a")).string(from: date)
    }

    private static let defaultDateParser: DateFormatter = {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd HH:mm"
        return parser
    }()

    private static var formatters: [String: DateFormatter] = [:]
    private static func formatter(_ pattern: String) -> DateFormatter {
        if let cached = formatters[pattern] { return cached }
        let formatter = DateFormatter()
        formatter.dateFormat = pattern
        formatters[pattern] = formatter
        return formatter
    }

    override func getValidate() {
        if needValidation() && !hasValue {
            self.rootTemp?.errorMessage += " enter value for: " + self.label
        }
    }
}

enum MediaFieldType {
    case display, photo, video, signature, file, drawing
}

/// How the signature pad asks to be held (Android `AMSMediaField.Orientation`).
enum MediaOrientation {
    /// Whichever way the device is held (SCREEN_ORIENTATION_UNSPECIFIED).
    case none
    /// Landscape — also what a field that doesn't say gets
    /// (SignatureActivity.java:67, 118-120).
    case horizontal
    /// Portrait.
    case vertical
}

@Observable
class AMSMediaField: AMSField {
    let type: MediaFieldType
    /// Nil when the template sends none or a blank one: Android labels the
    /// button "Capture" and titles the pad "Capture Signature" either way
    /// (AMSUIMediaField.kt:130-134, EditMessageUtils.kt:345-348).
    let captureMessage: String?
    let showCaptureButton: Bool
    let showSelectButton: Bool
    /// The display image, and for a signature or drawing the guide drawn
    /// behind the pad — any type keeps it (AMSIO.java:844-846).
    let binaryContent: Data?
    let screenOrientation: MediaOrientation

    /// What the field shows. Written through `capture(image:)`,
    /// `restore(_:)` and `clearMedia()`, which keep the id and the bytes
    /// behind it in step.
    private(set) var capturedImage: UIImage?
    private(set) var videoURL: URL?

    /// The uuid this value goes out under, fixed when it is captured.
    ///
    /// Android makes the AMSAttachment once, at capture (EditMessage.java:
    /// 632, 647, 665), so every save, draft and send of the message names the
    /// same attachment. Minted afresh on each save, a draft reopened could
    /// never be matched to its bytes, and a partial submit and the final send
    /// named the same photo differently. A remote load's or a received
    /// message's value keeps the server's uuid.
    private(set) var attachmentId: String?

    /// The encoded bytes behind `capturedImage`: restored from a saved
    /// draft, received with the message, returned by a remote load, or
    /// encoded by the first save of a capture here (`keepEncoding`). Sent as
    /// they are — a photo isn't re-compressed on every save, and a server's
    /// attachment goes back as the server sent it, inline (see
    /// `AMSAttachment.sendsInline`; MessageSenderExtensions.kt:140-180).
    private(set) var sourceAttachment: AMSAttachment?

    /// The uuid of an attachment that has already left a device, restored
    /// when a sent or received message — or a reply to or resend of one — is
    /// reopened without the bytes.
    ///
    /// The bytes aren't on the device — a received photo's live in S3, as do
    /// those of a message sent by a build that dropped its copy once the send
    /// succeeded — but the reference has to survive, or a resend would emit
    /// no value for the field at all and the message would look as though it
    /// never had a photo. Android keeps the same reference by duplicating the
    /// message data on resend.
    var uploadedAttachmentId: String?

    /// Whether `uploadedAttachmentId` is, in Android's data map, the plain
    /// STRING the server sent rather than an attachment
    /// (`MessageAttachments.uuidsAreStrings`): what a visibility rule reads.
    private(set) var uploadedIdIsString = false

    /// The uuid of an attachment that left a device, as a message brings it
    /// back without its bytes.
    func holdUploaded(_ uuid: String, asString: Bool) {
        uploadedAttachmentId = uuid
        uploadedIdIsString = asString
        rootTemp?.syncSharedSlot(from: self)
    }

    /// The STRING Android's data map holds here, when that is what it holds:
    /// a uuid the server sent with no bytes behind it (`uploadedIdIsString`)
    /// and nothing captured since. Rules compare it and JS is handed it
    /// (AMSJsAPI.java:419-423); an attachment is neither (:478-484).
    var uploadedString: String? {
        guard uploadedIdIsString, capturedImage == nil, videoURL == nil,
              let uuid = uploadedAttachmentId, uuid.isNotBlank() else { return nil }
        return uuid
    }

    /*
    lazy var image: UIImage? = {
        guard let data = binaryContent else {
            return nil
        }
       return UIImage(data: data)
    }()
    
    lazy var captureMessageForDisplay: String = {
        if let captureMessage = self.captureMessage, captureMessage.isNotBlank() {
            return captureMessage
        } else {
            return self.type == .signature ? NSLocalizedString("DefaultSigCapture", comment: "Default Signature Capture Message") : NSLocalizedString("DefaultCapture", comment: "Default Photo Capture Message")
        }
    }()
     */
    
    init(label: String, fieldId: Int, dataId: Int, required: Bool, order: Int, validationType: ValidationType,
         visibilityConfig: VisibilityConfig?, fieldSetId: Int?, externalLabel: String?, showLabel: Bool,
         type: MediaFieldType, captureMessage: String?, showCaptureButton: Bool, showSelectButton: Bool,
         binaryContent: Data?, screenOrientation: MediaOrientation = .horizontal
    ) {
        self.type = type
        self.captureMessage = captureMessage
        self.showCaptureButton = showCaptureButton
        self.showSelectButton = showSelectButton
        self.binaryContent = binaryContent
        self.screenOrientation = screenOrientation
        super.init(label: label, fieldId: fieldId, dataId: dataId, required: required, order: order, validationType: validationType,
                   visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel)
    }

    /// Android `isCapture` (AMSMediaField.java:44-46): what the user captures — a
    /// photo, video, signature or drawing — as against a display image or a
    /// file.
    var isCapture: Bool { type == .photo || type == .video || type == .signature || type == .drawing }

    /// Android's `data.put(dataId, AMSAttachmentDataValue(new attachment))`
    /// on a capture, pick or signature Accept: a new value under a new uuid,
    /// replacing whatever the field held.
    func capture(image: UIImage) {
        clearMedia()
        capturedImage = image
        attachmentId = UUID().uuidString.lowercased()
        rootTemp?.syncSharedSlot(from: self)
    }

    /// The same for a video file.
    func capture(videoAt url: URL) {
        clearMedia()
        videoURL = url
        attachmentId = UUID().uuidString.lowercased()
        rootTemp?.syncSharedSlot(from: self)
    }

    /// Show bytes that are already an attachment — a saved draft's, a
    /// received message's, a remote load's — under their own uuid. False,
    /// and nothing changed, when they aren't an image.
    @discardableResult
    func restore(_ attachment: AMSAttachment) -> Bool {
        guard let image = UIImage(data: attachment.data) else { return false }
        clearMedia()
        capturedImage = image
        attachmentId = attachment.externalId
        sourceAttachment = attachment
        rootTemp?.syncSharedSlot(from: self)
        return true
    }

    /// The bytes a save just encoded this value's capture into, kept as its
    /// attachment, so a later save sends them as they are rather than
    /// compressing the photo again. Nothing shown changes, nor the uuid; a
    /// new capture or a Clear drops them with the value.
    func keepEncoding(_ attachment: AMSAttachment) {
        guard capturedImage != nil, attachment.externalId == attachmentId else { return }
        sourceAttachment = attachment
    }

    /// Android's `data.remove(dataId)`: no value of any kind.
    func clearMedia() {
        capturedImage = nil
        videoURL = nil
        attachmentId = nil
        sourceAttachment = nil
        uploadedAttachmentId = nil
        uploadedIdIsString = false
        passthroughItem = nil
        rootTemp?.syncSharedSlot(from: self)
    }

    /// Take another media field's value whole — the one attachment the
    /// slot they share holds.
    func copyValue(of other: AMSMediaField) {
        capturedImage = other.capturedImage
        videoURL = other.videoURL
        attachmentId = other.attachmentId
        sourceAttachment = other.sourceAttachment
        uploadedAttachmentId = other.uploadedAttachmentId
        uploadedIdIsString = other.uploadedIdIsString
        passthroughItem = other.passthroughItem
    }

    override var reportToken: String { valueToken }

    /// The uuid a save sends `capturedImage` or `videoURL` under, minted
    /// once for a value set without one.
    func ensureAttachmentId() -> String {
        if let attachmentId { return attachmentId }
        let minted = UUID().uuidString.lowercased()
        attachmentId = minted
        return minted
    }

    /// Android's `dv != null` (AMSUIMediaField.kt:90-91): the field holds an
    /// attachment — one here, or the reference to one already sent.
    var hasMediaValue: Bool {
        capturedImage != nil || videoURL != nil || (uploadedAttachmentId?.isNotBlank() ?? false)
    }

    /// Whether the field's view shows a value, with Clear: Android's view
    /// reads only an attachment (`mf.dataValue(data)` is `as?
    /// AMSAttachmentDataValue`, AMSModel.kt:16-20; AMSUIMediaField.kt:90-91).
    /// A uuid the server sent as a plain STRING (`uploadedString`) isn't
    /// one, so the field shows Capture and Select, or nothing read-only,
    /// while the uuid is still what the field holds and sends until a
    /// capture replaces it. A uuid of iOS's own that left without its bytes
    /// is an attachment, and shows as one.
    var showsMediaValue: Bool {
        hasMediaValue && uploadedString == nil
    }

    /// Changes whenever the value does — a capture, a restore, a clear — so
    /// the view can raise the value change Android raises for each.
    var valueToken: String {
        let image = capturedImage.map { "\(ObjectIdentifier($0).hashValue)" } ?? ""
        return [attachmentId ?? "", image, videoURL?.absoluteString ?? "", uploadedAttachmentId ?? ""].joined(separator: "|")
    }

    override func getShowLabel() -> Bool{
        if self.type == .display{
            return false
        }else{
            return self.showLabel
        }
    }
    
    override func getValidate() {
        if needValidation(){
            if self.type == .file || self.type == .video {
                if !hasMediaValue { self.rootTemp?.errorMessage += " missing file for: " + self.label }
            }else if self.type == .drawing || self.type == .signature || self.type == .photo{
                if !hasMediaValue { self.rootTemp?.errorMessage += " image required for: " + self.label }
            }
        }
    }
    
}

@Observable
class AMSListField: AMSField, Equatable, Hashable {
    let listId: Int
    let showDetailForSelection: Bool
    let displayItems: [AMSSummaryTemplateItem]?
    let initialFilterItems: [AMSSummaryTemplateItem]?
    let selectedCategoryItems: [AMSSummaryTemplateItem]?

    /// Android keeps only the selected row's id in the message data and finds
    /// the row again on every render (AMSUIListField.kt:143-166). Here the id
    /// is `selectedIdentity` and the row it resolved to is `listItm`; both
    /// are written together, by `select`, `holdUnresolved` and
    /// `clearSelection`, and `assign` does the resolving.
    ///
    /// A dynamic list keeps the row itself instead, a MAP of every column
    /// (CardManager.java:206-209): `listItm` with `holdsRow` set and no id,
    /// written by `selectRow`.
    private var resolvedRow: ListItem?
    private(set) var selectedIdentity: ListIdentity?

    /// Whether the value is the row itself, as a dynamic list keeps it —
    /// shown as it is, with no lookup (AMSUIListField.kt:154-155), and sent
    /// as a MAP (AMSIO.java:1588-1591) — rather than an id standing for it.
    private(set) var holdsRow = false

    /// Whether the message holds a value here that is no id at all — a DATE
    /// or an array — kept as `passthroughItem` and sent back as it came.
    /// Tracked here because the base class's `passthroughItem` isn't
    /// observed, and clearing one must still redraw the field and raise its
    /// change.
    private var holdsForeignValue = false

    /// The row shown and handed to JS; nil with an identity when the
    /// device's list has no such row. Setting a row on its own (code with no
    /// list to type it by) leaves its identity to be read from the row
    /// (`identity`).
    var listItm: ListItem? {
        get { resolvedRow }
        set {
            resolvedRow = newValue
            selectedIdentity = nil
            holdsRow = false
            dropForeignValue()
            rootTemp?.syncSharedSlot(from: self)
        }
    }

    /// The row a dynamic list's field holds as its value, sent whole.
    var rowValue: ListItem? { holdsRow ? resolvedRow : nil }

    /// The id the field holds, as Android's data map would: the one it was
    /// given, else a bare row's first column as a STRING, as this app has
    /// always read one. Nil when it holds nothing, and for a dynamic list's
    /// row, which is a MAP and no id.
    var identity: ListIdentity? {
        if let selectedIdentity { return selectedIdentity }
        if holdsRow { return nil }
        return resolvedRow?.items.first.map { ListIdentity(value: $0.stringValue, intValue: nil) }
    }

    /// The id as the data map sends it: `identity`, except that a row set
    /// on its own is typed by its list now, when the device has the list.
    /// None for a dynamic list's row, which is a MAP.
    @MainActor
    func wireIdentity(zinData: ZinData?) -> ListIdentity? {
        if holdsRow { return nil }
        if selectedIdentity == nil, let selected = listItm,
           let list = zinData?.getListByNumeric(numericId: listId) {
            return list.typedIdentity(items: selected.items)
        }
        return identity
    }

    /// An id with no row in the device's list: Android shows 'Item Missing
    /// From List.' and still posts it (AMSUIListField.kt:46-48); JS doesn't
    /// see it (AMSJsAPI.java:409-415).
    var rawIdentity: ListIdentity? { resolvedRow == nil ? selectedIdentity : nil }

    /// Whether the data map holds anything here (`data.containsKey`): a row,
    /// an id, or a value of a type no id has (`passthroughItem`).
    var hasListValue: Bool { resolvedRow != nil || selectedIdentity != nil || holdsForeignValue }

    /// Android's 'Item Missing From List.' state: the data map holds a value
    /// here that finds no row (AMSUIListField.kt:143-166) — an id the list
    /// hasn't got, or a value that is no id at all, which the typed lookup
    /// can't match (ListsManager.java:118-127).
    var showsItemMissing: Bool { resolvedRow == nil && (selectedIdentity != nil || holdsForeignValue) }

    /// Changes whenever the value does — a row picked, an id put with no
    /// row, a clear — for a view to raise the value change on.
    struct ValueToken: Equatable {
        let row: UUID?
        let identity: ListIdentity?
        let held: Bool
    }
    var valueToken: ValueToken { ValueToken(row: resolvedRow?.id, identity: selectedIdentity, held: holdsForeignValue) }

    /// A row, with the id it stands for. Every write replaces whatever the
    /// message held here, as a `data.put` does.
    func select(_ row: ListItem, identity: ListIdentity?) {
        resolvedRow = row
        selectedIdentity = identity
        holdsRow = false
        dropForeignValue()
        rootTemp?.syncSharedSlot(from: self)
    }

    /// The row itself as the value: Android's `AMSMapDataValue(row)`
    /// (CardManager.java:206-209).
    func selectRow(_ row: ListItem) {
        resolvedRow = row
        selectedIdentity = nil
        holdsRow = true
        dropForeignValue()
        rootTemp?.syncSharedSlot(from: self)
    }

    func holdUnresolved(_ identity: ListIdentity) {
        resolvedRow = nil
        selectedIdentity = identity
        holdsRow = false
        dropForeignValue()
        rootTemp?.syncSharedSlot(from: self)
    }

    /// Android's `data.remove(realDataId)`.
    func clearSelection() {
        resolvedRow = nil
        selectedIdentity = nil
        holdsRow = false
        dropForeignValue()
        rootTemp?.syncSharedSlot(from: self)
    }

    /// Take another list field's value whole, as the slot they share holds
    /// it: the same row, id or held value.
    func copyValue(of other: AMSListField) {
        resolvedRow = other.resolvedRow
        selectedIdentity = other.selectedIdentity
        holdsRow = other.holdsRow
        passthroughItem = other.passthroughItem
        holdsForeignValue = other.holdsForeignValue
    }

    override var reportToken: String { "\(valueToken)" }

    private func dropForeignValue() {
        passthroughItem = nil
        holdsForeignValue = false
    }

    /// A value that is no id of this list, kept to send back as it came and
    /// shown as missing.
    private func holdForeign(_ item: MessageItem) {
        clearSelection()
        passthroughItem = item
        holdsForeignValue = true
    }

    /// The row the chooser picked (ViewListItemsActivity.java:346-354,
    /// EditMessage.java:552-563): a dynamic list takes the row whole, any
    /// other its typed id (CardManager.java:199-213).
    func pick(_ row: ListItem, in list: ZinList?) {
        if list?.isDynamic == true {
            selectRow(row)
        } else {
            select(row, identity: list?.typedIdentity(items: row.items))
        }
    }

    /// A row tapped in the chooser: `pick`, and the "selected list item"
    /// value change Android raises for every pick, the same row again
    /// included (EditMessage.java:561-566). A pick that changes the value is
    /// left to the form's onChange so its JS runs once; the same row again
    /// gives onChange nothing to see, so its change is raised here, for the
    /// form the chooser was opened from (`chooserForm`).
    ///
    /// A mark a code write left unanswered — JS writing the field while it
    /// wasn't on screen, so no view reported it — is dropped first, as a
    /// user edit drops it (`onJSuserEdit`): this change is the user's, and a
    /// row whose text matches what JS wrote must still run its JS.
    @MainActor
    func confirmPick(_ row: ListItem, in list: ZinList?, zinData: ZinData?) {
        dropProgrammaticMark()
        let before = valueToken
        pick(row, in: list)
        if valueToken == before {
            rootTemp?.onJSuserEdit(dataId: dataId, zinData: zinData, displayed: chooserForm)
        }
    }

    /// The user's Clear, a table cell's long press included: the value
    /// goes, and its change runs JS as Android's raises one for every
    /// Clear (AMSUIListField.kt:94-99, 205-213), whatever mark a code write
    /// left unanswered.
    func clearByUser() {
        dropProgrammaticMark()
        clearSelection()
    }

    /// Forget a code write's mark on the slot this field reports on.
    private func dropProgrammaticMark() {
        rootTemp?.programmaticWrites.removeValue(forKey: valueChangeDataId)
    }

    /// The form whose screen last showed this field, set by its view. The
    /// chooser is a screen of its own, pushed from there, and a pick in it
    /// raises the field's change as that screen would (`jsEventHandler`).
    /// Weak, and only ever this message's own form: the field is its alone.
    @ObservationIgnored weak var chooserForm: AMSTemplate?

    /// Put a row, as a MAP, here — what a remote record, default data or JS
    /// gives a dynamic list's field. A dynamic list, or one the device hasn't
    /// got, shows it as it is. A list keyed by id reads it as one, finds no
    /// row (ListsManager.java:118-127) and shows it missing, and the data map
    /// sends it back as it came.
    @MainActor
    func assignRow(_ items: [MessageItem], zinData: ZinData?) {
        if let list = zinData?.getListByNumeric(numericId: listId), !list.isDynamic {
            holdForeign(MessageItem(id: Int32(realDataId), key: externalLabel ?? key, type: .MAP, stringValue: "", stringArrayValue: [],
                                    intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0,
                                    mapArrayValue: [MapArray(items: items)]))
        } else {
            var row = ListItem()
            row.items = items
            selectRow(row)
        }
    }

    /// Put an id here, as Android's `data.put` does, and find its row in the
    /// device's copy of the list. Typed as the list types its ids, which is
    /// what the server joins on (see `ZinList.typedIdentity`); with no list
    /// to go by, kept as it came. An empty id is an id too: Android stores
    /// the STRING "" a default, a remote value, a stored message, a
    /// set-value or JS puts here (AMSJsAPI.java:263-270, CardManager.java:
    /// 687-691, 782-802), finds no row for it and shows 'Item Missing From
    /// List.', and posts it.
    @MainActor
    func assign(_ id: ListIdentity, zinData: ZinData?) {
        guard let zinData, let list = zinData.getListByNumeric(numericId: listId) else {
            holdUnresolved(id)
            return
        }
        if list.isDynamic {
            // Only a MAP is a dynamic list's row; an id put here is kept and
            // sent, but shows as missing (AMSUIListField.kt:154-155).
            holdUnresolved(list.typedIdentity(forValue: id.value))
            return
        }
        if let row = zinData.listItem(inList: listId, matchingId: id.value) {
            select(row, identity: list.typedIdentity(items: row.items))
        } else {
            holdUnresolved(list.typedIdentity(forValue: id.value))
        }
    }

    /// Take the item a stored or downloaded message holds here.
    ///
    /// One from the server carries only the id — "3081" for a CreditorID —
    /// which is looked up. A draft this app saved carries the row as it was
    /// picked too; only its id is taken, and resolved against the list as it
    /// is now, as Android re-reads the row on every render
    /// (AMSUIListField.kt:143-164), so a row renamed by a list sync shows
    /// its new text and one since removed shows as missing. The saved row is
    /// shown only when the device has no list to look in.
    ///
    /// A value that is no id at all — a DATE, an array — finds no row in
    /// Android's typed lookup (ListsManager.java:118-127), so it shows as
    /// missing there and the data map sends it back as it came. It is held
    /// the same way here; reading its digits as an id would send one the
    /// message never had.
    ///
    /// A MAP is a dynamic list's row itself (CardManager.java:206-209), taken
    /// as it is with no lookup (`assignRow`).
    ///
    /// A LONG is an id by its digits where the device has the list, typed
    /// by it as any id is. With no list to type it by it is kept as the
    /// LONG it came as — an id here is a STRING or an INT, and either would
    /// send the server a type it never sent.
    @MainActor
    func load(_ item: MessageItem, zinData: ZinData?) {
        let list = zinData?.getListByNumeric(numericId: listId)
        switch item.type {
        case .STRING, .INT, .MAP:
            break
        case .LONG where list != nil:
            break
        default:
            holdForeign(item)
            return
        }
        if item.type == .MAP {
            // A MAP with no row is the empty shell older builds stored, not
            // a map: there is nothing of it to show or send.
            guard let saved = item.mapArrayValue.first else {
                clearSelection()
                return
            }
            if let list, !list.isDynamic {
                // Kept as it came, key and all.
                holdForeign(item)
            } else {
                var row = ListItem()
                row.items = saved.items
                selectRow(row)
            }
            return
        }
        let stored = ListIdentity(value: ZinJSON.idString(item), intValue: item.type == .INT ? item.intValue : nil)
        guard let saved = item.mapArrayValue.first else {
            assign(stored, zinData: zinData)
            return
        }
        var row = ListItem()
        row.items = saved.items
        if let list, list.isDynamic {
            // A draft saved before dynamic lists were: the id beside the row
            // it was picked with. The row is this list's value, and what
            // Android stores for that pick.
            selectRow(row)
        } else if let list {
            // The saved row's own id, read by the list's identity column:
            // what this build stores beside it, and right too for a draft an
            // older build saved with the row's first column as the value.
            // The stored value only when the row yields none.
            let fromRow = list.typedIdentity(items: saved.items)
            assign(fromRow.value.isEmpty ? stored : fromRow, zinData: zinData)
        } else {
            select(row, identity: stored.value.isEmpty ? nil : stored)
        }
    }

    init(label: String, fieldId: Int, dataId: Int, required: Bool, order: Int, validationType: ValidationType,
         visibilityConfig: VisibilityConfig?, fieldSetId: Int?, externalLabel: String?, showLabel: Bool,
         listId: Int, showDetailForSelection: Bool, displayItems: [AMSSummaryTemplateItem]?,
         initialFilterItems: [AMSSummaryTemplateItem]?, selectedCategoryItems: [AMSSummaryTemplateItem]?
    ) {
        self.listId = listId
        self.showDetailForSelection = showDetailForSelection
        self.displayItems = displayItems
        self.initialFilterItems = initialFilterItems
        self.selectedCategoryItems = selectedCategoryItems
        super.init(label: label, fieldId: fieldId, dataId: dataId, required: required, order: order, validationType: validationType,
                   visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel)
    }
    
    override func getValidate() {
        if needValidation() && !hasListValue  {
            self.rootTemp?.errorMessage += " choose value for: " + self.label
        }
    }
    
    static func == (lhs: AMSListField, rhs: AMSListField) -> Bool {
        return lhs.fieldId == rhs.fieldId
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(fieldId)
    }
    
}

class AMSEmbeddedListCardField: AMSField {
    let listCardId: Int

    // TODO: how to label validationType and required for Embedded
    init(label: String, fieldId: Int, dataId: Int, order: Int, visibilityConfig: VisibilityConfig?,
         fieldSetId: Int?, externalLabel: String?, showLabel: Bool, listCardId: Int) {
        self.listCardId = listCardId
        super.init(label: label, fieldId: fieldId, dataId: dataId, required: false, order: order, validationType: ValidationType.always,
                   visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel)
    }

    /// The list card it shows, on the template holding the field. Nil when
    /// that template has no list card with the id, which then shows nothing
    /// (AMSUIEmbeddedListCard.kt:30-31, 114).
    var listCard: AMSListCard? {
        rootTemp?.cardWithId(listCardId) as? AMSListCard
    }

    /// Never a label of its own: Android's `shouldCreateLabelView` is false
    /// for an embedded card (AMSUI.kt:279-286), whatever showLabel says, so
    /// neither a form nor an entry draws a header over its entries.
    override func getShowLabel() -> Bool {
        false
    }
}

class AMSFieldSet {
    let fieldSetId: Int
    /// Only Android's search reads it (SearchHelper.java:46); a form never
    /// shows it.
    let title: String?
    let visibilityConfig: VisibilityConfig?
    /// Its fields side by side in one row rather than stacked
    /// (AMSUI.kt:113-121).
    let layoutHorizontal: Bool

    init(fieldSetId: Int, title: String?, visibilityConfig: VisibilityConfig?, layoutHorizontal: Bool = false) {
        self.fieldSetId = fieldSetId
        self.title = title
        self.visibilityConfig = visibilityConfig
        self.layoutHorizontal = layoutHorizontal
    }
}

/// Consecutive fields of a form card that Android's `buildLayout` puts in one
/// container (AMSUI.kt:96-167): fields in the same field set, one after
/// another, share it — a field with no set, or with another set, closes it —
/// and a field with no set stands alone. A set's run is side by side in one
/// row when the set is horizontal, stacked otherwise.
struct AMSFieldRun: Identifiable {
    let fieldSet: AMSFieldSet?
    let fields: [AMSField]

    /// The first field, by instance, as the card's fields were told apart
    /// before they were grouped. Not by `fieldId`: nothing checks the
    /// template's externalIds are unique across field types, and two runs
    /// with one id are two rows a ForEach can't tell apart.
    var id: ObjectIdentifier? { fields.first.map { ObjectIdentifier($0) } }

    var isHorizontal: Bool { fieldSet?.layoutHorizontal ?? false }
}

extension AMSFormCard {

    /// The set a field belongs to, as Android resolves `fieldSetId` when it
    /// reads the card (`formCard.fieldSetWithId`, AMSIO.java:171-172): an id
    /// the card declares no set for is no set.
    func fieldSet(of field: AMSField) -> AMSFieldSet? {
        guard let id = field.fieldSetId else { return nil }
        return fieldSets?.first { $0.fieldSetId == id }
    }

    /// The card's fields as `buildLayout` groups them, in field order. The
    /// form card view and a pushed entry's form lay a card out this way; an
    /// embedded card's flat rows and a table's cells don't group
    /// (`viewForField` directly, AMSUIEmbeddedListCard.kt:96-112, AMSUITable).
    func fieldRuns() -> [AMSFieldRun] {
        var runs: [AMSFieldRun] = []
        var current: (set: AMSFieldSet, fields: [AMSField])?
        for field in fields {
            if let set = fieldSet(of: field) {
                if let open = current, open.set === set {
                    current?.fields.append(field)
                    continue
                }
                if let open = current { runs.append(AMSFieldRun(fieldSet: open.set, fields: open.fields)) }
                current = (set, [field])
            } else {
                if let open = current { runs.append(AMSFieldRun(fieldSet: open.set, fields: open.fields)) }
                current = nil
                runs.append(AMSFieldRun(fieldSet: nil, fields: [field]))
            }
        }
        if let open = current { runs.append(AMSFieldRun(fieldSet: open.set, fields: open.fields)) }
        return runs
    }
}

class AMSCommand: Hashable, Equatable, Identifiable {
    let id: UUID = UUID()
    let label: String
    let order: Int
    let showAsButton: Bool
    let visibilityConfig: VisibilityConfig?
    
    /// Weak, like `AMSCard.rootTemp`.
    weak var rootTemp: AMSTemplate?
    
    init(label: String, order: Int, showAsButton: Bool, visibilityConfig: VisibilityConfig?) {
        self.label = label
        self.order = order
        self.showAsButton = showAsButton
        self.visibilityConfig = visibilityConfig
    }
    
    static func == (lhs: AMSCommand, rhs: AMSCommand) -> Bool {
        return lhs.id == rhs.id
    }
    
    func getVisibility() -> Bool{
        guard let rootTemp else { return true }
        return ZinSetUp.getVisibility(vConfig: self.visibilityConfig, temp: rootTemp)
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

enum LinkCommandType {
    case card, template, conditional
}

class AMSLinkCommand: AMSCommand {
    let type: LinkCommandType
    let targetCardId: Int?
    let targetTemplateId: Int?
    /// The link's own dataId, 0 when the template gives none, as Android's
    /// `getDataId()` reads it: LINK_NAVIGATION is raised for it whatever the
    /// link does (EditMessageUtils.kt:1441). A direct template link's
    /// sub-form data is not kept here but at key 0, as Android keeps it
    /// (`ZinTemplateLinks.directLinkKey`), though the gateway maps it by this
    /// id (`LinkCommandDataElement(lc.getDataId)`) — to be investigated with
    /// the server team.
    let dataId: Int
    let validateCurrentCard: Bool
    let labelItems: [AMSSummaryTemplateItem]?
    let conditionals: [AMSLinkCommandConditional]?
    let showInToolbar: Bool
    
    init(label: String, order: Int, showAsButton: Bool, visibilityConfig: VisibilityConfig?,
         type: LinkCommandType, targetCardId: Int?, targetTemplateId: Int?, dataId: Int, validateCurrentCard: Bool,
         conditionals: [AMSLinkCommandConditional]?, labelItems: [AMSSummaryTemplateItem]?, showInToolbar: Bool
    ) {
        self.type = type
        self.targetCardId = targetCardId
        self.targetTemplateId = targetTemplateId
        self.dataId = dataId
        self.validateCurrentCard = validateCurrentCard
        self.conditionals = conditionals
        self.labelItems = labelItems
        self.showInToolbar = showInToolbar
        super.init(label: label, order: order, showAsButton: showAsButton, visibilityConfig: visibilityConfig)
    }
}

enum LinkCommandConditionalOperation {
    case equal, not_equal
}

class AMSLinkCommandConditional {
    let type: LinkCommandType
    let operation: LinkCommandConditionalOperation
    
    let targetCardId: Int?
    let targetTemplateId: Int?
    let targetDataId: Int?
    
    let dataId: Int
    let value: String
    
    init(type: LinkCommandType, operation: LinkCommandConditionalOperation, targetCardId: Int?, targetTemplateId: Int?, targetDataId: Int?,
         dataId: Int, value: String
    ) {
        self.type = type
        self.operation = operation
        self.targetCardId = targetCardId
        self.targetTemplateId = targetTemplateId
        self.targetDataId = targetDataId
        self.dataId = dataId
        self.value = value
    }
}

class AMSCallCommand: AMSCommand {
    let dataId: Int
    
    init(label: String, order: Int, showAsButton: Bool, visibilityConfig: VisibilityConfig?, dataId: Int) {
        self.dataId = dataId
        super.init(label: label, order: order, showAsButton: showAsButton, visibilityConfig: visibilityConfig)
    }
}

class AMSSetValueCommand: AMSCommand {
    let dataId: Int
    let value: String
    let sendFullMessage: Bool
    let validateOnSend: Bool
    
    init(label: String, order: Int, showAsButton: Bool, visibilityConfig: VisibilityConfig?, dataId: Int, value: String, sendFullMessage: Bool, validateOnSend: Bool) {
        self.dataId = dataId
        self.value = value
        self.sendFullMessage = sendFullMessage
        self.validateOnSend = validateOnSend
        super.init(label: label, order: order, showAsButton: showAsButton, visibilityConfig: visibilityConfig)
    }
}

class AMSRemoteLoadCommand: AMSCommand {
    let dataId: Int
    let loadingMessage: String?
    let requiredDataIds: Set<Int>?
    /// Title for the results chooser shown when the server returns more than
    /// one record.
    let resultsHeader: String?
    /// Summary templates rendering each row of that chooser.
    let resultsTitleItems: [AMSSummaryTemplateItem]?
    let resultsDetailItems: [AMSSummaryTemplateItem]?
    /// Server-supplied error text for no records matched.
    let emptyResultsMessage: String?
    /// For a lookup that couldn't be reached. Parsed, and deliberately never
    /// shown: Android reads it (AMSIO.java:1297-1299) and its error handler
    /// always says "Unable to contact Transsend server" instead
    /// (EditMessage.java:201-203).
    let unreachableErrorMessage: String?

    init(label: String, order: Int, showAsButton: Bool, visibilityConfig: VisibilityConfig?,
         dataId: Int, loadingMessage: String?, requiredDataIds: Set<Int>?,
         resultsHeader: String? = nil,
         resultsTitleItems: [AMSSummaryTemplateItem]? = nil,
         resultsDetailItems: [AMSSummaryTemplateItem]? = nil,
         emptyResultsMessage: String? = nil,
         unreachableErrorMessage: String? = nil
    ) {
        self.dataId = dataId
        self.loadingMessage = loadingMessage
        self.requiredDataIds = requiredDataIds
        self.resultsHeader = resultsHeader
        self.resultsTitleItems = resultsTitleItems
        self.resultsDetailItems = resultsDetailItems
        self.emptyResultsMessage = emptyResultsMessage
        self.unreachableErrorMessage = unreachableErrorMessage
        super.init(label: label, order: order, showAsButton: showAsButton, visibilityConfig: visibilityConfig)
    }
}

/// Stamp the device's current position into a metadata slot.
///
/// Android's `AMSLocationCommand` — `doCommandAction` posts
/// `CaptureLocationEvent(targetMetaDataId)` and the fix lands in that one
/// metadata id.
class AMSLocationCommand: AMSCommand {
    let targetMetaDataId: Int

    init(label: String, order: Int, showAsButton: Bool, visibilityConfig: VisibilityConfig?, targetMetaDataId: Int) {
        self.targetMetaDataId = targetMetaDataId
        super.init(label: label, order: order, showAsButton: showAsButton, visibilityConfig: visibilityConfig)
    }
}

/// The actions an `AMSActionCommand` can carry, mirroring
/// `Templates.Template.ActionCommand.Action` on the wire.
///
/// Android implements `triggerEvent` and logs a warning for the rest
/// (`EditMessageUtils.doCommandAction`); this client does the same, so a
/// template behaves identically on both.
enum ActionCommandAction {
    case triggerEvent, setValue, sendMsg, sendPartialMsg, phoneCall, validateAll, validateCurrentCard
}

/// A command carrying one or more actions to run in order.
///
/// Unlike the other command types this one isn't a single verb — the server
/// sends a list, and the client runs each in turn.
class AMSActionCommand: AMSCommand {
    let actions: [ActionCommandAction]
    let eventName: String?
    let dataId: Int?
    let value: String?

    init(label: String, order: Int, showAsButton: Bool, visibilityConfig: VisibilityConfig?,
         actions: [ActionCommandAction], eventName: String?, dataId: Int?, value: String?) {
        self.actions = actions
        self.eventName = eventName
        self.dataId = dataId
        self.value = value
        super.init(label: label, order: order, showAsButton: showAsButton, visibilityConfig: visibilityConfig)
    }
}

enum EventType {
    case none, value, linkNavigation, remoteLoad, tabNavigation, named, reply, create, save, addEntry, deleteEntry, editEntry
}

class AMSEvent {
    let type: EventType
    let sourceDataIds: [Int]?
    let sourceCardIds: [Int]?
    let sourceEventName: String?
    
    init(type: EventType, sourceDataIds: [Int]?, sourceCardIds: [Int]?, sourceEventName: String?) {
        self.type = type
        self.sourceDataIds = sourceDataIds
        self.sourceCardIds = sourceCardIds
        self.sourceEventName = sourceEventName
    }
    
}

enum ActionType {
    case none, js, geostamp, restoreDefault
}

/// What a button field does when tapped (proto `ButtonField.Action`). Android
/// only ever acts on `.event`; the other three are parsed and inert there too.
enum ButtonFieldAction {
    case event, command, send, saveDraft
}

class AMSAction {
    let type: ActionType
    let event: AMSEvent
    let jsFunctionName: String?
    let targetDataId: Int?
    
    init(type: ActionType, event: AMSEvent, jsFunctionName: String?, targetDataId: Int?) {
        self.type = type
        self.event = event
        self.jsFunctionName = jsFunctionName
        self.targetDataId = targetDataId
    }

}
