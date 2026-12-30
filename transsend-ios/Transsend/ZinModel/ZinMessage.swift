import Foundation
import SwiftUI
import SwiftData

@Model
class ZinMessage {

    var externalId: String
    var numericTemplateId: Int64
    var token: String
    var items: [MessageItem]
    var replyToId: String
    var wasResent: Bool
    var status: MessageSentStatus

    /// When the message itself is dated, for display in the task list.
    ///
    /// Optional, and defaulted, so adding it migrates existing stores instead
    /// of breaking them — see `ZinTemplate.titleParts`. Rows downloaded before
    /// this shipped have no timestamp and simply show none; inventing one from
    /// the migration date would date every old message to the upgrade.
    var messageDate: Date? = nil

    // Outbound send-queue state (separate from the AMS protocol `status`).
    var sendState: SendState = SendState.none
    // Self-contained payload so a queued send can be retried/persisted without
    // the live template (e.g. after going offline or relaunching).
    var pendingRequest: Data? = nil
    /// A queued send's attachments held with their bytes in the row: an
    /// older build's, or any whose file couldn't be written. The rest are
    /// in `pendingAttachmentFiles`; read both through
    /// `pendingAttachmentsWithBytes`.
    var pendingAttachments: [QueuedAttachment] = []
    // True once a *full* (final) send has been confirmed. A partial submit
    // (e.g. a "Picked Up" command with sendFullMessage == false) leaves this
    // false so the message stays in-progress in filtered views.
    var fullySent: Bool = false
    // Whether the currently-queued send is a full/final send (vs a partial
    // submit). Carried across the async flush so success can set `fullySent`.
    var pendingFullSend: Bool = false
    /// When the full send was confirmed, which is what the auto-delete expiry
    /// is measured from. Optional and defaulted so it migrates implicitly;
    /// messages completed before this shipped have none and fall back to
    /// `messageDate`, since inventing a completion date would make every one
    /// of them look freshly sent.
    var completedDate: Date? = nil

    /// When the user first opened this message, and nil while it is still
    /// unopened.
    ///
    /// Auto-delete needs it: Android ages out incoming messages the user has
    /// opened (status `IN`) but spares ones they haven't (`IN_UNOPENED`), and
    /// this is the only thing on the iOS side that draws that line. Optional
    /// and defaulted so it migrates implicitly; messages already on the device
    /// when this shipped have none and read as unopened, which errs towards
    /// keeping them.
    var openedDate: Date? = nil

    /// The external id this message is a resend *of*, and empty on a first
    /// send.
    ///
    /// A resend mints a new external id, so without this the server has no way
    /// to tie it back to the original — and since attachments are stored in S3
    /// under the *message's* external id, the photos uploaded the first time
    /// would be orphaned under the old prefix. Android carries the same field
    /// (`AMSMessage.resendOfId`, written as `resendOfId` on the wire), which is
    /// how a resend there keeps its attachments without re-uploading them.
    ///
    /// Defaulted so it migrates implicitly, like `completedDate`.
    var resendOfId: String = ""

    /// True for a message that came down from the server, and false for
    /// anything composed, replied to or resent on this device.
    ///
    /// This is what Android's IN_UNOPENED / IN statuses mark: every STANDARD
    /// download is stored as IN_UNOPENED whatever the wire says
    /// (DownloadMessagesAction.java:295), because the gateway clears
    /// `Message.status` before sending (MessageActions.scala:186) — so the
    /// wire status can't tell a received task from a local draft. Read-only,
    /// answerable with Reply, and purgeable once opened; `openedDate` draws
    /// the unopened / opened line.
    ///
    /// Defaulted so it migrates implicitly. Rows stored before it existed are
    /// marked once at launch by `ZinStore.markLegacyIncoming`, and a task an
    /// older build partly sent in place once that send is settled
    /// (`ZinStore.restoreUnsentOriginal`).
    var incoming: Bool = false

    /// Android's `last_updated`: bumped by every save of the message
    /// (`MessageManager.save` → `AMSMessage.update` → `updateTimestamp`,
    /// AMSMessage.java:350-357) — arrival, the first open of a received
    /// task, an applied UPDATE, a draft save, queueing and each step of the
    /// send, each through `ZinData.noteSaved`. The task list orders and
    /// dates rows by it, and auto-delete ages messages from it.
    /// `messageDate` stays the creation stamp.
    ///
    /// Defaulted so it migrates implicitly; rows from before it existed fall
    /// back to `messageDate` (see `listDate`).
    var lastUpdated: Date? = nil

    /// Android's `AMSMessage.summary`: the summary template as it rendered
    /// the message's data at its last save (`update()`, AMSMessage.java:
    /// 350-357) — "Template Missing" when the device hadn't the template
    /// then (ParserUtils.java:32-35). The task list shows and sorts by this
    /// text, not by rendering again (MessageManager.java:84,
    /// MessageViewHolder.java:74), so a row keeps what it said when its
    /// template goes, or a list it names changes. Set with `lastUpdated`, by
    /// `ZinData.noteSaved`.
    ///
    /// Defaulted so it migrates implicitly. Nil only on a row no save of
    /// this build has touched, which the list renders as it did before.
    var summaryText: String? = nil

    /// Android's `titleSummary`: the title template rendered at a save
    /// whose template had one (AMSMessage.java:352-354), and nil until such
    /// a save — the row is then titled with its template's name. Never
    /// cleared: a later save under a template without title items leaves
    /// the last one, as there. Defaulted, as `summaryText`.
    var titleText: String? = nil

    /// The server cancelled this task while a screen was showing it, or a
    /// sent reply's Auto Delete On Reply took it then, so it waits for that
    /// screen to close before it is deleted (see `ZinData.applyDownload`,
    /// `purgeCompletedMessages`). Stored rather than only held in memory: the
    /// gateway sends a cancellation once, so if the app is killed before the
    /// screen lets go, the next purge must still know to delete it. Hidden
    /// from the task list meanwhile.
    ///
    /// Defaulted so it migrates implicitly.
    var cancelled: Bool = false

    /// Android's `AMSMessage.retryCount`: send attempts the server rejected,
    /// or that uploaded no attachment, since the last success or manual
    /// retry. Past `ZinSettings.maxSendRetries` the message stops
    /// retrying by itself and waits, `.failed`, for the user
    /// (MessageSenderExtensions.kt:440-448). A dropped connection doesn't
    /// count — Android leaves that one SENDING for the next pass.
    ///
    /// Defaulted so it migrates implicitly.
    var retryCount: Int = 0

    /// The bytes behind this message's photos and signatures, by uuid: a
    /// draft's captures until a send queues them, a sent message's once the
    /// send is confirmed, and the server's signatures — those a received
    /// task came down with, or a remote load returned — for good. Its
    /// entries' too — one flat list.
    ///
    /// Android serialises the message's data map with every attachment in it,
    /// uri or signature file included (CardManager.java:433-446,
    /// MessageManager.java:488-513), and shows them again from there
    /// (AMSUIMediaField.kt:216-331). `items` hold only the uuid, so a draft
    /// saved without these reopened with the field empty and sent a uuid that
    /// was never uploaded. Written by every draft save (`saveDraftItems`), a
    /// download and a send; a send leaves only the server's signatures,
    /// since the queued send carries the rest to S3, and takes those back
    /// once it is confirmed (`keepSentAttachments`). A reply or resend
    /// copies them.
    ///
    /// Only what this row holds inline: an older build's, a reply's or
    /// resend's copy until it is first saved, or any whose file couldn't be
    /// written. The rest are in `storedAttachmentFiles`; read both through
    /// `storedAttachmentsWithBytes`.
    ///
    /// Defaulted so it migrates implicitly.
    var storedAttachments: [StoredAttachment] = []

    /// A copy a partial send posted in the message's place: Android's
    /// `AMSMessage.createPartialMessage` (AMSMessage.java:120-137), a new id
    /// with the original's data, token and reply link, while the original
    /// stays as it was. Never listed (every list query filters `PARTIAL = 0`,
    /// MessageManager.java:84, 92, 132, 141), and purged once its send is
    /// confirmed, since nothing can open it.
    ///
    /// Defaulted so it migrates implicitly.
    var isPartialCopy: Bool = false

    /// Android's `AMSMessage.skipAttachments`, set by "Retry Skipping
    /// Attachments" (CardManager.prepareMessageForRetrySend, :468-476): the
    /// send posts the message without uploading any attachment
    /// (MessageSenderExtensions.kt:281-290).
    ///
    /// Defaulted so it migrates implicitly.
    var skipAttachments: Bool = false

    /// The kept attachments (`storedAttachments`' role) whose bytes are in
    /// files (`ZinAttachmentFiles`), so loading the row — as the message
    /// list does for every message — loads no photo. Android keeps its
    /// attachments as files the same way, the data map holding their uri
    /// (CardManager.java:433-446, MessageManager.java:488-513).
    ///
    /// New and defaulted, so the store migrates implicitly: a row from an
    /// older build has none, holds its bytes inline, and moves them here when
    /// it is next opened (`moveInlineAttachmentsToFiles`).
    var storedAttachmentFiles: [AttachmentFile] = []

    /// The queued send's attachments (`pendingAttachments`' role) whose bytes
    /// are in files. Defaulted, as `storedAttachmentFiles`.
    var pendingAttachmentFiles: [AttachmentFile] = []

    /// The uuids at media fields that are, in Android's data map, the plain
    /// STRING the server sent rather than an attachment: a received photo's
    /// copied into a reply, a remote-loaded row's (AMSIO.java:1366-1370,
    /// 1390-1398). Android's map keeps each value's own type, so a reopen, a
    /// send and a resend all still see those as STRINGs, and a photo taken
    /// here beside them as an attachment. Decided for the message as a whole,
    /// a sent reply's copied photo read as one taken for the reply, and a
    /// never-sent draft dropped a server's uuid it had no bytes for. Written
    /// by every save from the fields holding one (`AMSMediaField
    /// .uploadedIdIsString`), entries and sub-forms included; a reopen holds
    /// each again as the server's (`AMSTemplate.MessageAttachments`).
    ///
    /// Defaulted so it migrates implicitly; a row from before it is judged
    /// for the whole message, as it was.
    var serverAttachmentIds: [String] = []

    /// The uuids a media field holds as a value it doesn't show: a remote
    /// load's STRING with no attachment beside it, held and sent back as it
    /// came (`AMSMediaField.passthroughItem`). A reopen holds each the same
    /// way rather than dropping it as a uuid never uploaded. Defaulted, as
    /// `serverAttachmentIds`.
    var heldMediaStringIds: [String] = []

    /// When the task list says this message last changed: `lastUpdated`,
    /// else the creation stamp for rows older than it.
    var listDate: Date? { lastUpdated ?? messageDate }

    init(externalId: String, numericTemplateId: Int64, token: String, status: MessageSentStatus){
        self.externalId = externalId
        self.numericTemplateId = numericTemplateId
        self.token = token
        self.items = []
        self.replyToId = ""
        self.wasResent = false
        self.status = status
    }

    /// The message's own date, preferring the earliest thing the server states
    /// about it: when it was created, else when a device sent it, else when it
    /// reached us. A task pushed by the dispatcher has only `creationDate`; one
    /// submitted from a handset has the other two.
    ///
    /// The wire carries milliseconds since the epoch (see
    /// `sendFromDeviceDateTime` in TranssendSwiftProtoIO); `TimeInterval` is
    /// seconds. Unset fields are skipped rather than read as 0, which would
    /// date the message to 1970.
    static func date(from message: Ams_Protos_Message) -> Date? {
        let millis: Int64?
        if message.hasCreationDate {
            millis = message.creationDate
        } else if message.hasSendFromDeviceDateTime {
            millis = message.sendFromDeviceDateTime
        } else if message.hasDeliveredDateTime {
            millis = message.deliveredDateTime
        } else {
            millis = nil
        }
        guard let millis, millis != 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
    }
    
    /// Android's `IntMapWrapper.putAll`: each item replaces the one stored
    /// at its id, or is added, and the rest are left as they were. Top level
    /// only, as there — a list card's entries are replaced whole, not merged.
    /// How server-sent data reaches a stored message: an UPDATE download and
    /// the values a post's response assigned.
    func putAll(_ incoming: [MessageItem]) {
        for item in incoming {
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index] = item
            } else {
                items.append(item)
            }
        }
    }

    @MainActor
    func saveItems(template: AMSTemplate, zinData: ZinData? = nil) -> [AMSAttachment] {
        let saved = ZinMessage.innerSave(template: template, zinData: zinData)
        self.items = saved.items
        // Which uuids are the server's STRINGs, per value, as the data map
        // types each (see `serverAttachmentIds`).
        serverAttachmentIds = saved.serverIds.uniqued()
        heldMediaStringIds = saved.heldIds.uniqued()
        return saved.attachments
    }

    /// A draft save: the items, and the bytes behind them, so the draft
    /// reopens with its photos and sends them (see `storedAttachments`).
    /// The data as Android's map holds it before a send: a dynamic choice
    /// group as its indices, which only the sender turns into labels
    /// (MessageSenderExtensions.kt:185-222, 342) — so a summary naming one
    /// reads "a, b" on the draft's row, not "[a, b]".
    @MainActor
    func saveDraftItems(template: AMSTemplate, zinData: ZinData? = nil) {
        let saved = ZinMessage.innerSave(template: template, zinData: zinData, purpose: .draft)
        items = saved.items
        serverAttachmentIds = saved.serverIds.uniqued()
        heldMediaStringIds = saved.heldIds.uniqued()
        setStoredAttachments(saved.attachments.map(StoredAttachment.init))
    }

    /// After a send's request is built from `saveItems`: the message holds
    /// its data as Android's does until the post, a dynamic group as its
    /// indices, since Android's sender converts them in place only as it
    /// posts (MessageSenderExtensions.kt:342) — the OUTBOX and SENDING saves
    /// between keep the indices, and the row's summary with them. The
    /// request keeps the labels; `takePostedLabels` brings them in once the
    /// server has answered the post.
    @MainActor
    func holdUnpostedItems(of template: AMSTemplate, zinData: ZinData?) {
        items = ZinMessage.innerSave(template: template, zinData: zinData, purpose: .draft).items
    }

    /// The conversion Android's sender made before a post the server then
    /// answered, which the save after it keeps (`setDynamicChoiceGroupValues`,
    /// MessageSenderExtensions.kt:185-222, 342; saved with SENT or by
    /// `setMessageStatusAfterError`, :384, :447): each value the request
    /// posted as labels where the message holds indices or a STRING, top
    /// level and in each list-card entry. A sub-form's map is left as it is,
    /// as the sender leaves it (:225-227). Nothing without a request.
    func takePostedLabels() {
        guard let pendingRequest,
              let request = try? Ams_Protos_PostMessageRequest(serializedBytes: pendingRequest) else { return }
        items = Self.withPostedLabels(items, from: MessageItem.items(fromWire: request.message.data))
    }

    static func withPostedLabels(_ held: [MessageItem], from posted: [MessageItem]) -> [MessageItem] {
        var sent: [Int32: MessageItem] = [:]
        for item in posted { sent[item.id] = item }
        return held.map { item in
            guard let wire = sent[item.id] else { return item }
            if wire.type == .STRINGARRAY, item.type == .INTARRAY || item.type == .STRING {
                var labels = item
                labels.type = .STRINGARRAY
                labels.stringArrayValue = wire.stringArrayValue
                labels.stringValue = ""
                labels.intArrayValue = []
                return labels
            }
            if wire.type == .MAPARRAY, item.type == .MAPARRAY, wire.mapArrayValue.count == item.mapArrayValue.count {
                var rows = item
                rows.mapArrayValue = zip(item.mapArrayValue, wire.mapArrayValue).map {
                    MapArray(items: withPostedLabels($0.items, from: $1.items))
                }
                return rows
            }
            return item
        }
    }

    /// A send's attachments, split as they travel: the rest queued for S3,
    /// returned; the server's signatures inline in the request, and kept by
    /// the message as the send found them — not one cleared since the last
    /// draft save (see `storedAttachments`). Queued before the kept ones are
    /// replaced, so a draft's photos go in the files they already have.
    func queueForSend(_ attachments: [AMSAttachment]) -> [StoredAttachment] {
        let queued = attachments.filter { !$0.sendsInline }.map(StoredAttachment.init)
        setPendingAttachments(queued)
        setStoredAttachments(attachments.filter(\.sendsInline).map(StoredAttachment.init))
        return queued
    }

    /// The photos, signatures and signature bytes a form hands over from
    /// one of its forms without saving it: what `innerSave` would send for
    /// it, and which of its uuids are the server's STRINGs or values held as
    /// they came. A linked sub-form opened in another's place shows them
    /// (`AMSTemplate.linkedForm`).
    @MainActor
    static func heldAttachments(of form: AMSTemplate, zinData: ZinData?) -> (attachments: [AMSAttachment], serverIds: [String], heldIds: [String]) {
        let saved = innerSave(template: form, zinData: zinData)
        return (saved.attachments, saved.serverIds, saved.heldIds)
    }

    /// The signatures a downloaded message carries, kept for the top-level
    /// STRING items that name them: Android's DownloadMessagesAction
    /// (:268-291) puts each in place of the item whose value is its uuid,
    /// top level only. One with no bytes has nothing to show or send back.
    static func receivedSignatures(_ attachments: [Ams_Protos_Attachment], for items: [MessageItem]) -> [StoredAttachment] {
        let named = Set(items.filter { $0.type == .STRING }.map(\.stringValue))
        return attachments.compactMap { a in
            guard a.type == .signature, !a.data.isEmpty, named.contains(a.uuid) else { return nil }
            return StoredAttachment(externalId: a.uuid, type: .signature,
                                    mimeType: a.hasMimeType && a.mimeType.isNotBlank() ? a.mimeType : "image/png",
                                    data: a.data, inline: true)
        }
    }

    /// The items a list-card entry holds, as the save would write them —
    /// Android's entry `IntMapWrapper` — for rendering its row: a dynamic
    /// group as its indices, as that map holds them until the send, or, on
    /// a message no longer editable, the labels it was stored with
    /// (`keepsLoadedLabels`). Attachments
    /// are left out: nothing is being sent, and this runs while a view draws,
    /// where compressing a photo or reading a video on every pass would stall
    /// the list.
    @MainActor
    static func record(of entry: AMSTemplate, zinData: ZinData?) -> [MessageItem] {
        innerSave(template: entry, zinData: zinData, purpose: .record).items
    }

    /// What a remote load posts as `remoteData`: Android's
    /// `AMSIO.toProtoData(cm.currentData())` (EditMessageUtils.kt:1383,
    /// LoadRemoteData.java:109-116) — the form's whole data map, list-card
    /// entries, typed metadata and every key no field owns included. It is
    /// the map as it stands, not as a send rewrites it: a dynamic group goes
    /// as its indices, since only the sender turns them into labels
    /// (MessageSenderExtensions.kt:185-222, 342), and no bytes go with it.
    /// An attachment is its uuid, except a photo or video not yet uploaded,
    /// which toProtoData leaves out (AMSIO.java:1602-1613).
    @MainActor
    static func remoteLoadItems(of template: AMSTemplate, zinData: ZinData?) -> [MessageItem] {
        innerSave(template: template, zinData: zinData, purpose: .remoteLoad).items
    }

    /// What `innerSave` builds: the items, the attachments to send beside
    /// them, and the uuids at media fields that aren't attachments of this
    /// device's (`serverAttachmentIds`, `heldMediaStringIds`).
    private struct Saved {
        var items: [MessageItem] = []
        var attachments: [AMSAttachment] = []
        var serverIds: [String] = []
        var heldIds: [String] = []

        mutating func take(_ inner: Saved) {
            attachments += inner.attachments
            serverIds += inner.serverIds
            heldIds += inner.heldIds
        }
    }

    /// What `innerSave` builds the items for.
    private enum ItemsPurpose {
        /// A send: attachments encoded beside the items, a dynamic group as
        /// the labels the sender posts.
        case save
        /// A draft save: attachments encoded, the data map as it stands.
        case draft
        /// A list-card row's record, for display: values, no bytes.
        case record
        /// A remote load's request (`remoteLoadItems`).
        case remoteLoad
    }

    /// Whether a dynamic choice group goes as its labels: only in a send.
    /// Android's map holds the indices until its sender converts them
    /// (MessageSenderExtensions.kt:185-222, 342), and an entry's row reads
    /// the map (ParserUtils.java:74-88 labels indices "a, b").
    private static func convertsDynamicGroups(_ purpose: ItemsPurpose) -> Bool {
        purpose == .save
    }

    /// Whether a dynamic group still holding the labels its message carried
    /// goes as those (`AMSChoiceGroupField.loadedLabels`): in the record of
    /// a message no longer editable, whose map is as stored — the labels a
    /// sent or received message holds, the indices a queued one does.
    /// Editable, the form resolved them into the indices a save writes.
    private static func keepsLoadedLabels(_ purpose: ItemsPurpose, in template: AMSTemplate) -> Bool {
        purpose == .record && !template.messageEditable
    }

    @MainActor
    private static func innerSave(template: AMSTemplate, zinData: ZinData?, purpose: ItemsPurpose = .save) -> Saved {
        let encodeAttachments = purpose == .save || purpose == .draft
        let convertsDynamic = convertsDynamicGroups(purpose)
        let keepsLabels = keepsLoadedLabels(purpose, in: template)

        // Managed first, as Android's getCompression / getCompressionQuality
        // read (AMSLibController.java:388-424).
        var tempCompPer = 1.0
        if ZinSettings.compressImage {
            tempCompPer = ZinSettings.compressPercent/100
        }
        
        var mssItems: [MessageItem] = []
        var attachments: [AMSAttachment] = []
        var nested = Saved()
        for field in template.getAllFields(){
            // At the slot the value lives at: a dynamic field's valueDataId
            // (toProtoData sends the data map by key, AMSIO.java:1543-1556),
            // once, from the field holding it where several share it.
            // A slot shared with metadata keeps the metadata's key, as its
            // item always went out under.
            guard template.sendsSlot(of: field) else { continue }
            let sharedMeta = field.isDynamicField ? template.metaWithId(field.realDataId) : nil
            var itm = MessageItem(id: Int32(field.realDataId), key: sharedMeta?.key ?? field.externalLabel ?? field.key, type: MessageItemType.UNKNOWN, stringValue: "", stringArrayValue: [], intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
            if let passthrough = field.passthroughItem {
                // The message held another type at this dataId and nothing
                // has written the field since. Android's data map still has
                // it and toProtoData sends it back as that type
                // (AMSIO.java:1543-1728), so an INT at a text field stays INT.
                itm = passthrough
                if field is AMSMediaField, passthrough.type == .STRING, passthrough.stringValue.isNotBlank() {
                    // A uuid the field doesn't show, held so again on reopen.
                    nested.heldIds.append(passthrough.stringValue)
                }
            }else if field is AMSTextField{
                let txtField = field as! AMSTextField
                // Whatever the data map holds: typed text already stripped,
                // and a JS or remote "" sent as "" — toProtoData skips only a
                // missing value (AMSIO.java:1556).
                if txtField.hasValue {
                    itm.stringValue = txtField.stringValue
                    itm.type = MessageItemType.STRING
                }
            }else if field is AMSDateField{
                let dateField = field as! AMSDateField
                // Only a date the data map holds: an unset one is omitted,
                // while one set to the epoch is 1970-01-01 and sent.
                if dateField.hasValue {
                    itm.longValue = dateField.longValue
                    itm.type = MessageItemType.DATE
                }
            }else if field is AMSRangeField{
                let rangeField = field as! AMSRangeField
                // Only a value the data map holds: one no card has rendered,
                // cleared or deleted by JS goes out as nothing
                // (toProtoData skips a missing key, AMSIO.java:1556).
                if rangeField.hasValue {
                    itm.intValue = rangeField.setValue
                    itm.type = MessageItemType.INT
                }
            }else if let listField = field as? AMSListField, let row = listField.rowValue {
                // A dynamic list's value is the picked row itself, every
                // column with its own id and type: Android stores
                // AMSMapDataValue(row) and posts it as a MAP
                // (CardManager.java:206-209, AMSIO.java:1588-1591). It is
                // also what a draft reopens with.
                itm.type = MessageItemType.MAP
                itm.mapArrayValue = [MapArray(items: row.items)]
            }else if field is AMSListField{
                let listField = field as! AMSListField
                // Send the selected row's identity value (not just the first
                // column, which isn't the identity for every list).
                // The value has to carry the list's own identity *type*, not
                // just its digits — see ZinList.typedIdentity. An id the list
                // has no row for goes out too, as Android posts whatever id
                // its data holds (AMSIO.java:1543-1556).
                // An empty STRING id is one too — JS, a default or a remote
                // value put it there (AMSJsAPI.java:263-270) — and is posted.
                if let identity = listField.wireIdentity(zinData: zinData) {
                    itm.stringValue = identity.value
                    if let asInt = identity.intValue {
                        itm.intValue = asInt
                        itm.type = MessageItemType.INT
                    } else {
                        itm.type = MessageItemType.STRING
                    }
                }
                // Keep the full selected record so a saved draft can restore the
                // selection on reopen. The send path serialises by type (STRING),
                // so this mapArrayValue is ignored when uploading.
                if let selected = listField.listItm {
                    itm.mapArrayValue = [MapArray(items: selected.items)]
                    if itm.type == .UNKNOWN { itm.type = .STRING }
                }
            }else if let mediaField = field as? AMSMediaField{
                // The uuid fixed at capture (AMSMediaField.attachmentId), so
                // every save of the message names the same attachment. The
                // item goes out only with its attachment beside it, or for
                // one already sent: a uuid with nothing behind it would name
                // an S3 object that never exists.
                if let image = mediaField.capturedImage {
                    let isPhoto = (mediaField.sourceAttachment?.type ?? (mediaField.type == .drawing || mediaField.type == .signature ? .signature : .image)) != .signature
                    let uuid = purpose == .record ? (mediaField.attachmentId ?? "") : mediaField.ensureAttachmentId()
                    if purpose == .remoteLoad && isPhoto {
                        // Not uploaded yet: toProtoData sends a photo only
                        // once it has been (AMSIO.java:1605-1609), and a
                        // remote load uploads nothing. A signature goes as
                        // its uuid.
                    } else if !encodeAttachments {
                        // A row's record: the value, not the bytes.
                        itm.stringValue = uuid
                        itm.type = MessageItemType.STRING
                    } else if let source = mediaField.sourceAttachment, source.externalId == uuid {
                        // Bytes that are already an attachment go as they
                        // are: a draft's, or a server's, inline.
                        attachments.append(source)
                        itm.stringValue = uuid
                        itm.type = MessageItemType.STRING
                    } else {
                        let attype: AttachmentType
                        let compressData: Data?
                        let typeStr: String
                        if mediaField.type == .drawing || mediaField.type == .signature{
                            attype = .signature
                            compressData = image.pngData()
                            typeStr = "image/png"
                        }else{
                            attype = .image
                            compressData = image.jpegData(compressionQuality: tempCompPer)
                            typeStr = "image/jpeg"
                        }
                        if let compData = compressData{
                            let encoded = AMSAttachment(externalId: uuid, type: attype, status: .send, data: compData, url: nil, height: nil, width: nil, mimeType: typeStr, localIdentifier: nil)
                            attachments.append(encoded)
                            // Encoded once: every later save of this value —
                            // the draft save before the camera, the pad or
                            // the viewer, auto-save, the send — takes these
                            // bytes as they are, as Android keeps the file
                            // and compresses only at upload
                            // (MessageSenderExtensions.kt:258-262).
                            mediaField.keepEncoding(encoded)
                            itm.stringValue = uuid
                            itm.type = MessageItemType.STRING
                        }
                    }

                }else if let url = mediaField.videoURL{
                    // Nothing on this form sets one now: Android never gives
                    // a video or file field a value (EditMessageUtils.kt:
                    // 334-337; AMSUIMediaField.kt:336-339).
                    let uuid = purpose == .record ? (mediaField.attachmentId ?? "") : mediaField.ensureAttachmentId()
                    if purpose == .remoteLoad && mediaField.type == .video {
                        // A video not yet uploaded, as a photo above.
                    } else if !encodeAttachments {
                        itm.stringValue = uuid
                        itm.type = MessageItemType.STRING
                    } else if url.startAccessingSecurityScopedResource() {
                        defer { url.stopAccessingSecurityScopedResource() }
                        if let fileData = try? Data(contentsOf: url) {
                            attachments.append(AMSAttachment(externalId: uuid, type: mediaField.type == .video ? .video : .file, status: .send, data: fileData, url: nil, height: nil, width: nil, mimeType: "video/file", localIdentifier: nil))
                            itm.stringValue = uuid
                            itm.type = MessageItemType.STRING
                        }
                    }

                }else if let uploaded = mediaField.uploadedAttachmentId, uploaded.isNotBlank() {
                    // Nothing newly captured, but this field already has an
                    // attachment uploaded under a previous send. Re-emit its
                    // uuid so the value survives: without it the item would
                    // stay UNKNOWN and be dropped below, and a resent message
                    // would arrive looking as though it never had a photo.
                    // No AMSAttachment is added — the bytes are already in S3
                    // and `resendOfId` tells the server where to find them.
                    itm.stringValue = uploaded
                    itm.type = MessageItemType.STRING
                    if mediaField.uploadedIdIsString {
                        // The server's STRING, still one on reopen.
                        nested.serverIds.append(uploaded)
                    }
                }

            }else if let choiceField = field as? AMSChoiceGroupField, choiceField.isDynamic, convertsDynamic {
                // Sent as the labels picked, a STRING_LIST, in entries too
                // (MessageSenderExtensions.kt:185-222) — see dynamicWireLabels.
                // An entry with nothing selected converts to an empty one,
                // which toProtoData still sends (AMSIO.java:1703-1708).
                itm.stringArrayValue = choiceField.dynamicWireLabels(in: template)
                if !itm.stringArrayValue.isEmpty || choiceField.hasDataEntry {
                    itm.type = MessageItemType.STRINGARRAY
                }
            }else if let choiceField = field as? AMSChoiceGroupField, let pending = choiceField.pendingItem {
                // A dynamic group whose value nothing has read yet, where
                // the map goes as it stands (`convertsDynamicGroups`): still
                // as the message carried it (AMSModel.kt:55-83).
                itm = pending
            }else if keepsLabels, let choiceField = field as? AMSChoiceGroupField, let loaded = choiceField.loadedLabels {
                // The labels as stored, which nothing has written over.
                itm = loaded
            }else if let choiceField = field as? AMSChoiceGroupField{
                // The selected indices, always: Android sends an INT_ARRAY,
                // never data values. A group with an entry but nothing
                // selected sends an empty one — toProtoData skips only a
                // missing value (AMSIO.java:1571-1581, 1716-1719) — and one
                // with no entry sends nothing.
                itm.intArrayValue = ZinSetUp.selectedIndices(of: choiceField)
                if !itm.intArrayValue.isEmpty || choiceField.hasDataEntry {
                    itm.type = MessageItemType.INTARRAY
                }
            }

            // Android's sender turns a STRING or an INT_LIST at a dynamic
            // choice group's slot into a STRING_LIST, whichever field sharing
            // the slot put it there (setDynamicChoiceGroupValues,
            // MessageSenderExtensions.kt:185-222) — the labels here taken as
            // the group itself sends them (`dynamicWireLabels`).
            if convertsDynamic, let group = template.dynamicGroup(sharingSlotOf: field) {
                if itm.type == .STRING {
                    itm.stringArrayValue = [itm.stringValue]
                    itm.stringValue = ""
                    itm.type = .STRINGARRAY
                } else if itm.type == .INTARRAY {
                    itm.stringArrayValue = group.wireLabels(for: itm.intArrayValue, in: template)
                    itm.intArrayValue = []
                    itm.type = .STRINGARRAY
                }
            }

            if itm.type != .UNKNOWN {
                mssItems.append(itm)
            }
            
        }
        
        if let metas = template.metaData{
            for meta in metas{
                // A dynamic field that shares this slot sent it above; the
                // metadata only mirrors it, and one id goes out once.
                if template.dynamicOwner(ofMetaDataId: meta.dataId) != nil { continue }
                // Typed, as Android keeps its data map (an INT stays INT). A
                // value still as the message delivered it goes back as it
                // came, which is the only form an array or map metadata has.
                // Whatever the map holds is sent, "" included — JS setting
                // `data['SelectedPlantItemModel'] = ''` sends an empty STRING
                // — and metadata it doesn't hold isn't.
                if meta.hasValue {
                    mssItems.append(meta.messageItem())
                }
            }
        }

        for listCar in template.getAllListCards(){
            if let held = listCar.passthroughItem {
                // A value at the card's dataId that is no list, sent back as
                // it came (toProtoData writes the data map by key,
                // AMSIO.java:1543-1556).
                mssItems.append(held)
                continue
            }
            let rows: [MapArray]
            if listCar.isHydrated {
                let recurDik = recurMss(temps: listCar.templates, zinData: zinData, purpose: purpose)
                rows = recurDik.mapArrays
                nested.take(recurDik.saved)
            } else {
                // Rows whose child template isn't on the device never became
                // entries. Android keeps the MAP_LIST it loaded whatever it
                // can show, and sends it back as it came (AMSIO.java:1593-1601).
                rows = listCar.mapArrayValue
            }
            let itrm = MessageItem(id: Int32(listCar.dataId), key: listCar.externalLabel ?? listCar.name, type: MessageItemType.MAPARRAY, stringValue: "", stringArrayValue: [], intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: rows)

            if !itrm.mapArrayValue.isEmpty{
                mssItems.append(itrm)
            }
        }

        // Each linked sub-form a link opened, as the MAP Android keeps it as
        // inside this form's data (CardManager.java:292-327), at the key it
        // was opened at — 0 for a direct link, a branch's dataId for a
        // conditional one (`ZinTemplateLinks.target`) — empty or not:
        // toProtoData writes a MAP whatever it holds (AMSIO.java:1588-1592).
        // Its photos and signatures go with the message. One the message
        // carried goes in its stored MAP's place among the items below; one
        // no link opened is still in `extraItems`, as it came.
        func linkedMap(_ key: Int, _ sibling: AMSTemplate) -> MessageItem {
            let inner = innerSave(template: sibling, zinData: zinData, purpose: purpose)
            nested.take(inner)
            return MessageItem(id: Int32(clamping: key), key: sibling.linkItemKey, type: .MAP, stringValue: "",
                               stringArrayValue: [], intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0,
                               longValue: 0, mapArrayValue: [MapArray(items: inner.items)])
        }
        let carried = Set(template.extraItems.map { Int($0.id) })
        for (key, sibling) in template.linkedForms.sorted(by: { $0.key < $1.key }) where !carried.contains(key) {
            mssItems.append(linkedMap(key, sibling))
        }

        // Last, whatever the message carried that nothing above owns. Android
        // serialises every entry of its data map, and reply and resend copy
        // the whole map (CardManager.java:102-106, 145), so those ids survive
        // a save there; rebuilt from the form alone they vanished here.
        for item in template.extraItems {
            if let sibling = template.linkedForms[Int(item.id)] {
                mssItems.append(linkedMap(Int(item.id), sibling))
            } else {
                mssItems.append(item)
            }
        }

        var saved = Saved(items: mssItems, attachments: attachments)
        saved.take(nested)
        return saved
        
    }
    
    @MainActor
    private static func recurMss(temps: [AMSTemplate], zinData: ZinData?, purpose: ItemsPurpose) -> (mapArrays: [MapArray], saved: Saved) {
        var mapArrs: [MapArray] = []
        var saved = Saved()
        for temp in temps{
            let amDict = innerSave(template: temp, zinData: zinData, purpose: purpose)
            saved.take(amDict)
            mapArrs.append(MapArray(items: amDict.items))
        }
        return (mapArrs, saved)
    }
    
}

// MARK: - Task list text

extension ZinMessage {

    /// Android `AMSMessage.update()`'s texts (AMSMessage.java:350-357): the
    /// summary rendered from the message's data as it now is, against
    /// `template` — the device's, nil when it hasn't one — and the title
    /// only when that template has title items. `ZinData.noteSaved` runs it
    /// with every save.
    @MainActor
    func storeListTexts(template: AMSTemplate?, zinData: ZinData?) {
        summaryText = ZinSummary.messageSummary(template: template, items: items, zinData: zinData)
        if let title = ZinSummary.messageTitle(template: template, items: items, zinData: zinData) {
            titleText = title
        }
    }
}

// MARK: - Attachment bytes

extension ZinMessage {

    /// The kept attachments with their bytes: its files', read now, then
    /// any the row holds inline. A file that can't be read is left out, as
    /// a uuid with no bytes (and logged).
    var storedAttachmentsWithBytes: [StoredAttachment] {
        storedAttachmentFiles.compactMap { ref in ZinAttachmentFiles.read(ref.fileName).map(ref.stored) } + storedAttachments
    }

    /// The queued send's attachments with their bytes, as they go to S3.
    var pendingAttachmentsWithBytes: [StoredAttachment] {
        pendingAttachmentFiles.compactMap { ref in ZinAttachmentFiles.read(ref.fileName).map(ref.stored) }
            + pendingAttachments.map(\.storedForm)
    }

    /// Every file the row names, for deleting with it.
    var attachmentFileNames: [String] {
        (storedAttachmentFiles + pendingAttachmentFiles).map(\.fileName)
    }

    /// Replace the kept attachments, their bytes into files.
    func setStoredAttachments(_ attachments: [StoredAttachment]) {
        let refs = filed(attachments)
        storedAttachmentFiles = refs.compactMap { $0 }
        storedAttachments = zip(attachments, refs).filter { $0.1 == nil }.map(\.0)
    }

    /// Replace the queued send's attachments, their bytes into files.
    func setPendingAttachments(_ attachments: [StoredAttachment]) {
        let refs = filed(attachments)
        pendingAttachmentFiles = refs.compactMap { $0 }
        pendingAttachments = zip(attachments, refs).filter { $0.1 == nil }.map { QueuedAttachment($0.0) }
    }

    /// Move the bytes the row holds inline — an older build kept them there,
    /// and a reply's or resend's copy until it is saved — into files. Each
    /// leaves the row only once its file is written and read back; one that
    /// can't be written stays where it is, so nothing is lost and a later
    /// open tries again. A crash before the row is saved leaves it as it was,
    /// its bytes inline, and the files written meanwhile to the next
    /// launch's sweep (`ZinStore.sweepAttachmentFiles`).
    func moveInlineAttachmentsToFiles() {
        if !storedAttachments.isEmpty {
            let refs = filed(storedAttachments)
            storedAttachmentFiles += refs.compactMap { $0 }
            storedAttachments = zip(storedAttachments, refs).filter { $0.1 == nil }.map(\.0)
        }
        if !pendingAttachments.isEmpty {
            let refs = filed(pendingAttachments.map(\.storedForm))
            pendingAttachmentFiles += refs.compactMap { $0 }
            pendingAttachments = zip(pendingAttachments, refs).filter { $0.1 == nil }.map(\.0)
        }
    }

    /// A confirmed send's attachments, kept by the message rather than
    /// thrown away. Android's sent message keeps its data map, attachments
    /// and their files included: it shows them again, and a resend marks
    /// them PENDING and uploads them under the new message
    /// (CardManager.java:141-146), a photo the send skipped included. The
    /// files stay as they are; only the row's list changes.
    func keepSentAttachments() {
        let kept = Set(storedAttachmentFiles.map(\.externalId) + storedAttachments.map(\.externalId))
        storedAttachmentFiles += pendingAttachmentFiles.filter { !kept.contains($0.externalId) }
        storedAttachments += pendingAttachments.filter { !kept.contains($0.externalId) }.map(\.storedForm)
        pendingAttachmentFiles = []
        pendingAttachments = []
    }

    /// What a reply takes from the message it answers besides its items
    /// (`ZinTemplateDetailView.startReply`): the bytes behind them — a
    /// received signature shows and goes back with the reply
    /// (DownloadMessagesAction.java:268-291) — and which of its uuids are the
    /// server's STRINGs or values held as they came. Held by the copy itself
    /// until its first save files them: it never shares the original's
    /// files, which go when the original does.
    func copyAttachments(forReplyTo original: ZinMessage) {
        storedAttachments = original.storedAttachmentsWithBytes
        serverAttachmentIds = original.serverAttachmentIds
        heldMediaStringIds = original.heldMediaStringIds
    }

    /// The same for a resend (`ZinTemplateDetailView.startResend`). Android
    /// copies the data map with the attachments in it and marks them PENDING
    /// (CardManager.java:141-146), so the duplicate takes the bytes — a sent
    /// original's kept ones, a failed or still-sending one's queued send —
    /// and uploads them under its own id; a server's signature still goes
    /// back inline. Which uuids are the server's STRINGs goes with the data,
    /// as each value's type does in Android's copy. Held by the copy until
    /// its first save files them, as a reply's are.
    func copyAttachments(forResendOf original: ZinMessage) {
        let kept = original.storedAttachmentsWithBytes
        let keptIds = Set(kept.map(\.externalId))
        storedAttachments = kept + original.pendingAttachmentsWithBytes.filter { !keptIds.contains($0.externalId) }
        serverAttachmentIds = original.serverAttachmentIds
        heldMediaStringIds = original.heldMediaStringIds
    }

    /// Each attachment's file, aligned with them: one this message already
    /// has holding it — a draft's photo saved again or queued, which keeps
    /// its uuid and bytes from capture on — else a new one, else nil where
    /// the bytes couldn't be written.
    private func filed(_ attachments: [StoredAttachment]) -> [AttachmentFile?] {
        let own = storedAttachmentFiles + pendingAttachmentFiles
        return attachments.map { a in
            let fileName: String?
            if let same = own.first(where: { $0.externalId == a.externalId && $0.type == a.type && $0.byteCount == a.data.count }),
               ZinAttachmentFiles.exists(same.fileName) {
                fileName = same.fileName
            } else {
                fileName = ZinAttachmentFiles.write(a.data)
            }
            return fileName.map { AttachmentFile(externalId: a.externalId, type: a.type, mimeType: a.mimeType,
                                                 inline: a.inline, fileName: $0, byteCount: a.data.count) }
        }
    }
}

fileprivate extension Sequence where Element: Hashable {
    /// In order, each once.
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}

struct MessageItem: Codable, Identifiable {
    var id: Int32
    var key: String
    var type: MessageItemType
    var stringValue: String
    var stringArrayValue: [String]
    var intValue: Int32
    var intArrayValue: [Int32]
    var floatValue: Float
    var doubleValue: Double
    var longValue: Int64
    var mapArrayValue: [MapArray]
}

struct MapArray: Codable {
    var items: [MessageItem]
}

extension MessageItem {

    /// The stored form of one wire item, or nil where Android's
    /// `AMSIO.fromProtoData` (AMSIO.java:1357-1407) keeps nothing.
    ///
    /// Android needs an id and a value, reads the type through its getter
    /// (unset means STRING), and keeps a value only when its own slot is
    /// present: a STRING needs a string, an INT an int, DATE and LONG a long,
    /// a MAP a map, and the array types at least one element. DOUBLE, FLOAT,
    /// BOOLEAN, BYTES, TIMESTAMP and LIST have no data value there and are
    /// dropped. Copying every item with the generated defaults instead stored
    /// a key-only item as a phantom value at id 0, and an INT with no int as 0.
    ///
    /// `MessageItem` has no slot of its own for a MAP, so its entries are
    /// kept as the single row of `mapArrayValue` — the shape that is already
    /// Codable, so the SwiftData store needs no migration. Nested maps recurse,
    /// inside MAP_ARRAY rows too.
    static func fromWire(_ item: Ams_Protos_Data.Item) -> MessageItem? {
        guard item.hasID, item.hasValue else { return nil }
        let v = item.value
        var m = MessageItem(id: item.id, key: item.key, type: .UNKNOWN, stringValue: "", stringArrayValue: [],
                            intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        switch v.type {
        case .string:
            guard v.hasStringValue else { return nil }
            m.type = .STRING
            m.stringValue = v.stringValue
        case .int:
            guard v.hasIntValue else { return nil }
            m.type = .INT
            m.intValue = v.intValue
        case .intArray:
            guard !v.intArrayValue.isEmpty else { return nil }
            m.type = .INTARRAY
            m.intArrayValue = v.intArrayValue
        case .date:
            guard v.hasLongValue else { return nil }
            m.type = .DATE
            m.longValue = v.longValue
        case .long:
            guard v.hasLongValue else { return nil }
            m.type = .LONG
            m.longValue = v.longValue
        case .map:
            guard v.hasMapValue else { return nil }
            m.type = .MAP
            m.mapArrayValue = [MapArray(items: items(fromWire: v.mapValue))]
        case .mapArray:
            guard !v.mapArrayValue.isEmpty else { return nil }
            m.type = .MAPARRAY
            m.mapArrayValue = v.mapArrayValue.map { MapArray(items: items(fromWire: $0)) }
        case .stringArray:
            guard !v.stringArrayValue.isEmpty else { return nil }
            m.type = .STRINGARRAY
            m.stringArrayValue = v.stringArrayValue
        case .double, .float, .boolean, .bytes, .timestamp, .list:
            return nil
        }
        return m
    }

    /// Every item of a wire data map that `fromWire` keeps, in order.
    static func items(fromWire data: Ams_Protos_Data) -> [MessageItem] {
        data.items.compactMap(fromWire)
    }

    /// The item for one value of a decoded data map (`dictionaryFromProtoData`,
    /// which is how default data and remote records arrive): typed as the
    /// wire had it, or nil for a value no item holds. An Int64 is a LONG
    /// whatever its size, as is an Int past Int32; an empty array isn't a
    /// value there.
    static func fromValue(_ value: Any, id: Int32, key: String = "") -> MessageItem? {
        var m = MessageItem(id: id, key: key, type: .UNKNOWN, stringValue: "", stringArrayValue: [],
                            intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        switch value {
        case let s as String:
            m.type = .STRING
            m.stringValue = s
        case let i as Int:
            if let exact = Int32(exactly: i) {
                m.type = .INT
                m.intValue = exact
            } else {
                m.type = .LONG
                m.longValue = Int64(i)
            }
        case let l as Int64:
            m.type = .LONG
            m.longValue = l
        case let d as Date:
            let ms = d.timeIntervalSince1970 * 1000
            guard ms.isFinite, abs(ms) < 9.2e18 else { return nil }
            m.type = .DATE
            m.longValue = Int64(ms.rounded())
        case let ints as [Int]:
            guard !ints.isEmpty else { return nil }
            m.type = .INTARRAY
            m.intArrayValue = ints.map { Int32(clamping: $0) }
        case let strings as [String]:
            guard !strings.isEmpty else { return nil }
            m.type = .STRINGARRAY
            m.stringArrayValue = strings
        case let map as TranssendDictionary:
            m.type = .MAP
            m.mapArrayValue = [MapArray(items: items(fromValues: map))]
        case let rows as [TranssendDictionary]:
            guard !rows.isEmpty else { return nil }
            m.type = .MAPARRAY
            m.mapArrayValue = rows.map { MapArray(items: items(fromValues: $0)) }
        default:
            return nil
        }
        return m
    }

    /// Every value of a decoded data map as items, in dataId order.
    static func items(fromValues map: TranssendDictionary) -> [MessageItem] {
        map.dict.sorted { $0.key < $1.key }.compactMap { fromValue($0.value, id: Int32(clamping: $0.key)) }
    }

    /// The reverse: items as a decoded data map's values, for a payload built
    /// as one (`currentData`). Only the values `fromValue` reads back; a
    /// MAP with no row is no map.
    static func dictionary(of items: [MessageItem]) -> TranssendDictionary {
        let map = TranssendDictionary()
        for item in items {
            let value: Any?
            switch item.type {
            case .STRING:      value = item.stringValue
            case .INT:         value = Int(item.intValue)
            case .LONG:        value = item.longValue
            case .DATE:        value = Date(timeIntervalSince1970: Double(item.longValue) / 1000.0)
            case .INTARRAY:    value = item.intArrayValue.isEmpty ? nil : item.intArrayValue.map { Int($0) }
            case .STRINGARRAY: value = item.stringArrayValue.isEmpty ? nil : item.stringArrayValue
            case .MAP:         value = item.mapArrayValue.first.map { dictionary(of: $0.items) }
            case .MAPARRAY:    value = item.mapArrayValue.isEmpty ? nil : item.mapArrayValue.map { dictionary(of: $0.items) }
            default:           value = nil
            }
            if let value { map[Int(item.id)] = value }
        }
        return map
    }

    /// Whether a stored item is one `fromWire` could have produced: a value
    /// Android's data map can hold at all.
    ///
    /// Messages downloaded before `fromWire` were stored item for item, so a
    /// DOUBLE, a BOOLEAN or a MAP reduced to an empty shell (no row) can still
    /// be in the store. Android never held those, so they must not start going
    /// back to the server now that unowned items are carried through a save.
    var isAndroidDataValue: Bool {
        switch type {
        case .STRING, .INT, .DATE, .LONG: return true
        case .INTARRAY:                   return !intArrayValue.isEmpty
        case .STRINGARRAY:                return !stringArrayValue.isEmpty
        case .MAP:                        return mapArrayValue.count == 1
        case .MAPARRAY:                   return !mapArrayValue.isEmpty
        default:                          return false
        }
    }
}

/*
@Model
class ZinMessageItem {
    var id: Int32
    var key: String
    var type: MessageItemType
    var stringValue: String
    var intValue: Int32
    var belongsTo: ZinMessage
    
    init(id: Int32, key: String, type: MessageItemType, stringValue: String, intValue: Int32, belongsTo: ZinMessage) {
        self.id = id
        self.key = key
        self.type = type
        self.stringValue = stringValue
        self.intValue = intValue
        self.belongsTo = belongsTo
    }
   
}

@Observable
class MssTempItem{
    var id: Int32
    var key: String
    var stringValue: String
    //var stringArrayValue: [String]
    var intValue: Int32
    //var intArrayValue: [Int32]
    //var floatValue: Float
    //var doubleValue: Double
    //var longValue: Int64
    
    init(id: Int32, key: String, stringValue: String, intValue: Int32) {
        self.id = id
        self.key = key
        self.stringValue = stringValue
        //self.stringArrayValue = []
        self.intValue = intValue
        //self.intArrayValue = []
        //self.floatValue = floatValue
        //self.doubleValue = doubleValue
        //self.longValue = longValue
    }
}
 */

enum MessageItemType: Int, Codable {
    case STRING = 1
    case STRINGARRAY // = 2
    case INT // = 3
    case INTARRAY // = 4
    case LIST // = 5
    case MAP // = 6
    case BYTES // = 7
    case FLOAT // = 8
    case DOUBLE // = 9
    case LONG // = 10
    case DATE // = 11
    case TIMESTAMP // = 12
    case BOOLEAN // = 13
    case MAPARRAY // = 14
    case UNKNOWN
}

/// Outbound delivery lifecycle for a message the user has sent.
enum SendState: Int, Codable {
    case none = 0           // draft / received (see `incoming`) — not in the outbound queue
    case queued = 1         // waiting to send (online)
    case offlineQueued = 2  // waiting for service — user should just wait
    case sending = 3        // actively uploading
    case failed = 4         // gave up past the retry cap; waits for the user's Retry (Android SENT_FAILED)
    case sent = 5           // confirmed sent
}

/// Persisted copy of an attachment so a queued send survives offline/relaunch.
/// The row's inline shape (`ZinMessage.pendingAttachments`), unchanged so
/// the store needs no migration; a queued send's bytes are now in files.
struct QueuedAttachment: Codable {
    var externalId: String
    var mimeType: String
    var data: Data
    var isImageOrSignature: Bool

    init(externalId: String, mimeType: String, data: Data, isImageOrSignature: Bool) {
        self.externalId = externalId
        self.mimeType = mimeType
        self.data = data
        self.isImageOrSignature = isImageOrSignature
    }

    init(_ attachment: StoredAttachment) {
        self.init(externalId: attachment.externalId, mimeType: attachment.mimeType, data: attachment.data,
                  isImageOrSignature: attachment.type == .image || attachment.type == .signature)
    }

    /// With a type, which this shape never stored: a PNG among the images
    /// and signatures is a signature, as it was shown while it waited.
    var storedForm: StoredAttachment {
        let type: AttachmentType
        if isImageOrSignature {
            type = mimeType == "image/png" ? .signature : .image
        } else {
            type = mimeType.hasPrefix("video") ? .video : .file
        }
        return StoredAttachment(externalId: externalId, type: type, mimeType: mimeType, data: data, inline: false)
    }
}

/// One of a message's attachments whose bytes are in a file
/// (`ZinAttachmentFiles`): what the row holds in their place.
struct AttachmentFile: Codable, Equatable {
    var externalId: String
    var type: AttachmentType
    var mimeType: String
    /// A server's signature, sent back inline (`StoredAttachment.inline`).
    var inline: Bool
    var fileName: String
    var byteCount: Int

    /// What goes to S3 (`sendQueued`).
    var isImageOrSignature: Bool { type == .image || type == .signature }

    func stored(_ data: Data) -> StoredAttachment {
        StoredAttachment(externalId: externalId, type: type, mimeType: mimeType, data: data, inline: inline)
    }
}

/// One of `ZinMessage.storedAttachments`: an attachment's bytes, and enough
/// to send them again as they were.
struct StoredAttachment: Codable {
    var externalId: String
    var type: AttachmentType
    var mimeType: String
    var data: Data
    /// Came from the server — with the message, or from a remote load — so
    /// it goes back inline rather than to S3 (`AMSAttachment.sendsInline`).
    var inline: Bool

    init(externalId: String, type: AttachmentType, mimeType: String, data: Data, inline: Bool) {
        self.externalId = externalId
        self.type = type
        self.mimeType = mimeType
        self.data = data
        self.inline = inline
    }

    init(_ attachment: AMSAttachment) {
        self.init(externalId: attachment.externalId, type: attachment.type,
                  mimeType: attachment.mimeType ?? (attachment.isSignature() ? "image/png" : "image/jpeg"),
                  data: attachment.data, inline: attachment.sendsInline)
    }

    var attachment: AMSAttachment {
        AMSAttachment(externalId: externalId, type: type, status: inline ? .received : .send,
                      data: data, url: nil, height: nil, width: nil, mimeType: mimeType, localIdentifier: nil)
    }
}

enum MessageSentStatus: Int, Codable {
    case newMessage = 1
    case deliveredToDevice // = 2
    case received // = 3
    case downloadedViaApi // = 4
    case exportedToFile // = 5
    case toBeRouted // = 6
    case routed // = 7
    case unknown // = 8
}
