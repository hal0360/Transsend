//
//  UpgradeFirstSyncTests.swift
//  TranssendTests
//
//  What a 2.03 device holds when it upgrades, and a new device's first
//  sync. 2.03 stored every download with its own id as `replyToId` and had
//  no `incoming` (6dec180 ZinData.swift:826-827), answered a task by sending
//  the task itself under a new id, and posted a partial send in place; the
//  rows here are built as it left them. Android's sign-in sync is a chain —
//  templates, lists, config, then messages (MessageListActivity.java:
//  1005-1047) — so a task's row text is rendered with its template there.
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class UpgradeFirstSyncTests: XCTestCase {

    // MARK: - Fixtures

    private var containers: [ModelContainer] = []
    private var suite: UserDefaults!
    private var suiteName = ""
    private var savedStore: UserDefaults = .standard

    override func setUp() async throws {
        try await super.setUp()
        // Nothing ages out underneath these.
        suiteName = "UpgradeFirstSyncTests-\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
        savedStore = ZinSettings.store
        ZinSettings.store = suite
        suite.set(false, forKey: SystemEnums.Settings.Key.autoDelete)
        StubGateway.reset()
        URLProtocol.registerClass(StubGateway.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(StubGateway.self)
        StubGateway.reset()
        ZinSettings.store = savedStore
        suite.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    private func yellowCard() throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: text, options: opts)
        pb.settings.replyAllowed = true
        return pb
    }

    /// A store on disk, as the launch passes only touch one, and defaults
    /// of its own for their flags.
    private func diskStore() throws -> (ModelContainer, UserDefaults) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: dir.appendingPathComponent("t.store")))
        containers.append(container)
        let name = "UpgradeFirstSyncTests.flags.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return (container, defaults)
    }

    private func memoryStore(signedIn: Bool = false) throws -> (ZinData, ModelContext) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let zinData = ZinData()
        zinData.isNowLogIn = signedIn
        zinData.modelContext = container.mainContext
        return (zinData, container.mainContext)
    }

    /// A task as 2.03's getMessages stored it: the wire's id, token and
    /// status, and `replyToId` = its own id.
    @discardableResult
    private func download203(_ id: String, token: String = "", template: Int64 = 1, in context: ModelContext,
                             _ configure: (ZinMessage) -> Void = { _ in }) -> ZinMessage {
        let m = ZinMessage(externalId: id, numericTemplateId: template, token: token, status: .newMessage)
        m.replyToId = id
        m.messageDate = Date()
        configure(m)
        context.insert(m)
        return m
    }

    /// A task 2.03 then sent (in part or in full): sendDraft minted a new id
    /// to post it under, and the post's answer gave it the server's; the
    /// reply link its download stamped stayed.
    @discardableResult
    private func sent203(_ taskId: String, as id: String, token: String = "", full: Bool, template: Int64 = 1,
                         in context: ModelContext, _ configure: (ZinMessage) -> Void = { _ in }) -> ZinMessage {
        download203(id, token: token, template: template, in: context) {
            $0.replyToId = taskId
            $0.status = .deliveredToDevice
            $0.sendState = .sent
            $0.fullySent = full
            $0.pendingFullSend = full
            $0.openedDate = Date(timeIntervalSinceNow: -3600)
            configure($0)
        }
    }

    private func item(_ id: Int32, _ value: String) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: .STRING, stringValue: value, stringArrayValue: [], intValue: 0,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func form(_ pb: Ams_Protos_Template, for message: ZinMessage) throws -> AMSTemplate {
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: try pb.serializedData()))
        template.adoptStatus(of: message)
        return template
    }

    private func actions(_ template: AMSTemplate, _ message: ZinMessage) throws -> ZinMessageSend.MessageActions {
        ZinMessageSend.MessageActions(form: template, message: message, card: try XCTUnwrap(template.rootCard()))
    }

    // MARK: - 2.03 received tasks (V1)

    /// Every task a 2.03 device holds names itself as its reply. That is
    /// what makes it a received task — read-only, answered with Reply,
    /// purgeable once opened — and, cleared, no longer a reply link that a
    /// partial send's copy would carry out and Auto Delete On Reply would
    /// answer. Its own drafts and what it sent stay as they were.
    func test203ReceivedTasksAreReceivedTasks() throws {
        let (container, defaults) = try diskStore()
        let context = container.mainContext
        let pb = try yellowCard()
        let template = pb.externalNumericID

        let untouched = download203("T1", token: "job-1", template: template, in: context)
        let noToken = download203("T2", template: template, in: context)
        // Opened, filled in and saved on 2.03, which offered Save Draft on
        // a task (its status was the wire's, NEW).
        let worked = download203("T3", token: "job-3", template: template, in: context) {
            $0.openedDate = Date()
            $0.items = [self.item(5, "edited")]
        }
        // A 2.03 compose: no reply link, no token.
        let compose = ZinMessage(externalId: UUID().uuidString.lowercased(), numericTemplateId: template, token: "", status: .newMessage)
        context.insert(compose)
        // A task 2.03 answered in full: the reply it became.
        let answered = sent203("T4", as: "srv-4", token: "job-4", full: true, template: template, in: context)
        try context.save()

        ZinStore.markLegacyIncoming(in: container, defaults: defaults)

        for task in [untouched, noToken, worked] {
            XCTAssertTrue(task.incoming, task.externalId)
            XCTAssertEqual(task.replyToId, "", "no reply to itself: \(task.externalId)")
            XCTAssertEqual(task.sendState, .none)
            let form = try form(pb, for: task)
            XCTAssertEqual(form.androidStatus, .in, task.externalId)
            XCTAssertFalse(form.messageEditable)
            let offered = try actions(form, task)
            XCTAssertTrue(offered.reply, task.externalId)
            XCTAssertFalse(offered.send)
            XCTAssertFalse(offered.saveDraft)
        }
        XCTAssertEqual(untouched.token, "job-1")
        XCTAssertEqual(noToken.token, "T2", "a download's token without one: its own id")
        XCTAssertEqual(worked.items.first?.stringValue, "edited", "what was entered stays")
        XCTAssertEqual(MessageStatusIcon.kind(for: untouched), .unopened)
        XCTAssertEqual(MessageStatusIcon.kind(for: worked), .opened)

        XCTAssertFalse(compose.incoming)
        XCTAssertEqual(compose.token.count, 36)
        XCTAssertEqual(try form(pb, for: compose).androidStatus, .draft)

        XCTAssertFalse(answered.incoming)
        XCTAssertEqual(answered.replyToId, "T4", "a sent reply keeps its link")
        XCTAssertEqual(answered.externalId, "srv-4")
        XCTAssertEqual(MessageStatusIcon.kind(for: answered), .sent)
    }

    /// Where the earlier pass already ran — a test build before this rule —
    /// the rule still runs, under its own flag; the rest doesn't run again,
    /// so a draft composed since, token and all, stays a draft. Once.
    func testTheSelfReplyRuleRunsWhereTheEarlierPassAlreadyHas() throws {
        let (container, defaults) = try diskStore()
        let context = container.mainContext
        defaults.set(true, forKey: "LegacyIncomingMarked")
        let task = download203("T1", token: "job-1", in: context)
        let draft = ZinMessage(externalId: UUID().uuidString.lowercased(), numericTemplateId: 1,
                               token: UUID().uuidString.lowercased(), status: .newMessage)
        context.insert(draft)
        try context.save()

        ZinStore.markLegacyIncoming(in: container, defaults: defaults)

        XCTAssertTrue(task.incoming)
        XCTAssertEqual(task.replyToId, "")
        XCTAssertFalse(draft.incoming, "the token rule doesn't run twice")
        XCTAssertTrue(defaults.bool(forKey: "LegacyDownloadsMarked"))

        // Once: a row naming itself stored after this is left alone.
        let later = download203("T9", token: "job-9", in: context)
        try context.save()
        ZinStore.markLegacyIncoming(in: container, defaults: defaults)
        XCTAssertFalse(later.incoming)
    }

    /// As the rest of the pass: never against the in-memory fallback.
    func testTheSelfReplyRuleLeavesTheInMemoryFallbackAlone() throws {
        let (_, context) = try memoryStore()
        let task = download203("T1", token: "job-1", in: context)
        try context.save()
        let name = "UpgradeFirstSyncTests.flags.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        ZinStore.markLegacyIncoming(in: context.container, defaults: defaults)

        XCTAssertFalse(task.incoming)
        XCTAssertEqual(task.replyToId, "T1")
        XCTAssertFalse(defaults.bool(forKey: "LegacyDownloadsMarked"))
    }

    /// A task 2.03 partly sent ("Picked Up") comes back as the received task
    /// Android's untouched original is: its own id again — the one its
    /// download stamped as the reply link, and the one the server cancels
    /// it by and a Reply names — incoming, read-only, answered with Reply.
    /// A compose partly sent is a draft to finish; one whose reply link
    /// names a task still on the device is that task's reply, a draft too.
    func test203PartiallySentTaskComesBackAsTheReceivedTask() throws {
        let (container, defaults) = try diskStore()
        let context = container.mainContext
        let pb = try yellowCard()
        let template = pb.externalNumericID

        let pickedUp = sent203("T1", as: "srv-1", token: "job-1", full: false, template: template, in: context) {
            $0.items = [self.item(5, "Picked Up")]
        }
        let noToken = sent203("T2", as: "srv-2", full: false, template: template, in: context)
        let compose = ZinMessage(externalId: "srv-3", numericTemplateId: template, token: "", status: .deliveredToDevice)
        compose.sendState = .sent
        context.insert(compose)
        // The task itself still here, as 2.03 stored it — delivered twice,
        // which its download didn't dedupe: the partly sent row is its reply.
        let task = download203("T5", token: "job-5", template: template, in: context)
        let reply = sent203("T5", as: "srv-5", token: "job-5", full: false, template: template, in: context)
        let done = sent203("T6", as: "srv-6", token: "job-6", full: true, template: template, in: context)
        try context.save()

        // In the app's order.
        ZinStore.markLegacyIncoming(in: container, defaults: defaults)
        ZinStore.restorePartiallySentMessages(in: container, defaults: defaults)

        XCTAssertEqual(pickedUp.sendState, .none)
        XCTAssertTrue(pickedUp.incoming)
        XCTAssertEqual(pickedUp.externalId, "T1")
        XCTAssertEqual(pickedUp.replyToId, "")
        XCTAssertEqual(pickedUp.token, "job-1")
        XCTAssertEqual(pickedUp.items.first?.stringValue, "Picked Up")
        let taskForm = try form(pb, for: pickedUp)
        XCTAssertEqual(taskForm.androidStatus, .in)
        XCTAssertFalse(taskForm.messageEditable)
        XCTAssertTrue(try actions(taskForm, pickedUp).reply)
        XCTAssertEqual(MessageStatusIcon.kind(for: pickedUp), .opened)
        XCTAssertEqual(noToken.externalId, "T2")
        XCTAssertEqual(noToken.token, "T2")

        XCTAssertEqual(compose.sendState, .none)
        XCTAssertFalse(compose.incoming)
        XCTAssertEqual(compose.externalId, "srv-3")
        let draftForm = try form(pb, for: compose)
        XCTAssertEqual(draftForm.androidStatus, .draft)
        XCTAssertTrue(try actions(draftForm, compose).send)

        XCTAssertEqual(reply.sendState, .none)
        XCTAssertFalse(reply.incoming)
        XCTAssertEqual(reply.externalId, "srv-5")
        XCTAssertEqual(reply.replyToId, "T5")
        XCTAssertTrue(task.incoming)
        XCTAssertEqual(task.externalId, "T5")

        XCTAssertEqual(done.sendState, .sent)
        XCTAssertTrue(done.fullySent)
        XCTAssertEqual(done.externalId, "srv-6")
        XCTAssertEqual(done.replyToId, "T6")
    }

    /// The restored task is the one the server's cancellation names, and
    /// the one a later delivery of it is deduped against.
    func testARestoredTaskIsTheOneTheServerNames() throws {
        let (container, defaults) = try diskStore()
        let context = container.mainContext
        let pickedUp = sent203("T1", as: "srv-1", token: "job-1", full: false, in: context)
        try context.save()
        ZinStore.markLegacyIncoming(in: container, defaults: defaults)
        ZinStore.restorePartiallySentMessages(in: container, defaults: defaults)
        XCTAssertEqual(pickedUp.externalId, "T1")

        let zinData = ZinData()
        zinData.modelContext = context
        var again = Ams_Protos_Message()
        again.type = .standard
        again.externalID = "T1"
        again.numericTemplateID = 1
        again.token = "job-1"
        var redelivered = Ams_Protos_DownloadMessagesResponse()
        redelivered.messages = [again]
        try zinData.applyDownload(redelivered)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinMessage>()), 1, "not stored twice")

        var cancel = Ams_Protos_DownloadMessagesResponse()
        cancel.canceledMessageIds = ["T1"]
        try zinData.applyDownload(cancel)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinMessage>()), 0)
    }

    // MARK: - A partial send confirmed after the upgrade (V3)

    /// A partial send 2.03 queued on the message itself, confirmed by this
    /// build: the server's answer is Android's copy's, and the message goes
    /// back to its untouched original — the received task, or a draft —
    /// unsent, with its photo, not `.sent` without being fully sent.
    func testALegacyPartialSendConfirmedNowLeavesTheOriginalUnsent() throws {
        let (zinData, context) = try memoryStore()
        let pb = try yellowCard()
        let template = pb.externalNumericID
        func queued203(_ taskId: String, as id: String) -> ZinMessage {
            download203(id, token: "job-\(id)", template: template, in: context) {
                $0.replyToId = taskId
                $0.status = .unknown
                $0.sendState = .sending
                $0.pendingFullSend = false
                $0.pendingRequest = Data([0x0a, 0x00])
                $0.pendingAttachments = [QueuedAttachment(externalId: "photo-\(id)", mimeType: "image/jpeg",
                                                          data: Data([1, 2, 3]), isImageOrSignature: true)]
                $0.items = [self.item(5, "Picked Up")]
            }
        }
        let task = queued203("T1", as: "posted-1")
        let compose = queued203("", as: "posted-2")
        try context.save()
        addTeardownBlock { ZinAttachmentFiles.delete(task.attachmentFileNames + compose.attachmentFileNames) }

        let answer = AMSPostMessageResponse(messageId: "srv-9", numericMessageId: 9, modifiedItems: [item(7, "D-100")])
        zinData.settle(task, after: .sent(answer))
        zinData.settle(compose, after: .sent(answer))

        XCTAssertEqual(task.sendState, .none)
        XCTAssertFalse(task.fullySent)
        XCTAssertNil(task.pendingRequest)
        XCTAssertTrue(task.incoming)
        XCTAssertEqual(task.externalId, "T1", "its own id, not the copy's")
        XCTAssertEqual(task.replyToId, "")
        XCTAssertEqual(task.items.map(\.id), [5], "the values filed with the copy are the copy's")
        XCTAssertEqual(task.storedAttachmentsWithBytes.map(\.externalId), ["photo-posted-1"])
        XCTAssertTrue(task.pendingAttachmentsWithBytes.isEmpty)
        XCTAssertEqual(try form(pb, for: task).androidStatus, .in)
        XCTAssertEqual(MessageStatusIcon.kind(for: task), .unopened)

        XCTAssertEqual(compose.sendState, .none)
        XCTAssertFalse(compose.incoming)
        XCTAssertEqual(compose.externalId, "posted-2")
        XCTAssertEqual(compose.storedAttachmentsWithBytes.map(\.externalId), ["photo-posted-2"])
        XCTAssertEqual(try form(pb, for: compose).androidStatus, .draft)
        XCTAssertTrue(try actions(try form(pb, for: compose), compose).send)
    }

    /// A set-value 2.03 ran on a reply it had already sent in full — it ran
    /// them on any form, and never cleared `fullySent` — still queued at the
    /// upgrade. Confirmed now, it is the sent message it was: not the task
    /// its reply link names, nor a draft still marked sent.
    func testALegacyPartialSendOfASentMessageLeavesItSent() throws {
        let (zinData, context) = try memoryStore()
        let pb = try yellowCard()
        // Sent in full as srv-4; the partial send then stamped that id as
        // its resend link and minted posted-4 to post under.
        let sent = sent203("T4", as: "posted-4", token: "job-4", full: true, template: pb.externalNumericID, in: context) {
            $0.resendOfId = "srv-4"
            $0.wasResent = true
            $0.status = .unknown
            $0.sendState = .queued
            $0.pendingFullSend = false
            $0.pendingRequest = Data([0x0a, 0x00])
            $0.items = [self.item(5, "Picked Up")]
        }
        try context.save()

        let answer = AMSPostMessageResponse(messageId: "posted-4", numericMessageId: 4, modifiedItems: [item(7, "D-100")])
        zinData.settle(sent, after: .sent(answer))

        XCTAssertEqual(sent.sendState, .sent)
        XCTAssertTrue(sent.fullySent)
        XCTAssertNil(sent.pendingRequest)
        XCTAssertFalse(sent.incoming)
        XCTAssertEqual(sent.replyToId, "T4", "still the reply it was")
        XCTAssertEqual(sent.items.map(\.id), [5], "the values filed with the copy are the copy's")
        XCTAssertEqual(try form(pb, for: sent).androidStatus, .sent)
        XCTAssertEqual(MessageStatusIcon.kind(for: sent), .sent)
    }

    /// Through the outbox as it runs: the same, while a partial copy and a
    /// full send confirm as they always have.
    func testTheOutboxLeavesALegacyPartialSendUnsent() async throws {
        let (zinData, context) = try memoryStore(signedIn: true)
        StubGateway.reply("pm", .status(200, Data()))
        func queued(_ id: String, _ configure: (ZinMessage) -> Void) -> ZinMessage {
            let m = ZinMessage(externalId: id, numericTemplateId: 1, token: "tok-\(id)", status: .unknown)
            m.pendingRequest = Data([0x0a, 0x00])
            m.sendState = .queued
            configure(m)
            context.insert(m)
            return m
        }
        let legacy = queued("posted-1") { $0.replyToId = "T1" }
        let copy = queued("copy-1") { $0.isPartialCopy = true }
        let full = queued("full-1") { $0.pendingFullSend = true }
        try context.save()

        await zinData.flushOutbox()?.value

        XCTAssertEqual(StubGateway.hits("pm"), 3)
        XCTAssertEqual(legacy.sendState, .none)
        XCTAssertTrue(legacy.incoming)
        XCTAssertEqual(legacy.externalId, "T1")
        XCTAssertEqual(full.sendState, .sent)
        XCTAssertTrue(full.fullySent)
        // The delivered copy goes with the sweep that follows, as before.
        _ = copy
        XCTAssertEqual(Set(try context.fetch(FetchDescriptor<ZinMessage>()).map(\.externalId)), ["T1", "full-1"])
    }

    // MARK: - The first sync's order (V2)

    private static let templateId: Int64 = 88_501
    private static let codeListId: Int64 = 88_601
    private static let noteId: Int32 = 10, codeId: Int32 = 18

    private func parts(_ pieces: Any...) -> Ams_Protos_Template.SummaryTemplate {
        var template = Ams_Protos_Template.SummaryTemplate()
        template.part = pieces.enumerated().map { index, piece in
            var p = Ams_Protos_Template.SummaryTemplate.Part()
            p.order = Int32(index)
            if let id = piece as? Int32 {
                p.type = .data
                p.dataID = id
            } else {
                p.type = .string
                p.stringPart = "\(piece)"
            }
            return p
        }
        return template
    }

    private func text(_ id: Int32, _ label: String) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label; f.externalLabel = label
        f.externalID = id; f.dataID = id; f.order = 1000 + id
        f.type = .singleLine
        return f
    }

    private func wire(_ id: Int32, _ value: String) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        item.value.type = .string
        item.value.stringValue = value
        return item
    }

    /// "Delivery": a Note and a Code list field; summary "Note {note} @
    /// {code}", the code shown as its row's name; title "{note}".
    private func templates() throws -> Data {
        var card = Ams_Protos_Template.FormCard()
        card.name = "Main"; card.externalID = 1; card.root = true
        card.textFields = [text(Self.noteId, "Note")]
        var code = Ams_Protos_Template.ListField()
        code.label = "Code"; code.externalLabel = "Code"
        code.externalID = Self.codeId; code.dataID = Self.codeId; code.order = 1018
        code.numericListID = Self.codeListId
        card.listFields = [code]
        var pb = Ams_Protos_Template()
        pb.name = "Delivery"
        pb.externalID = "delivery"
        pb.externalNumericID = Self.templateId
        pb.root = true
        pb.formCards = [card]
        pb.summaryTemplate = parts("Note ", Self.noteId, " @ ", Self.codeId)
        pb.titleTemplate = parts(Self.noteId)
        var res = Ams_Protos_TemplateDownloadResponse()
        res.templates = [pb]
        return try res.serializedData()
    }

    private func lists() throws -> Data {
        var card = Ams_Protos_Template.FormCard()
        card.name = "CodeRow"; card.externalID = 1; card.root = true
        card.textFields = [text(1, "Code"), text(2, "Name")]
        var rowTemplate = Ams_Protos_Template()
        rowTemplate.name = "CodeRow"; rowTemplate.externalID = "code-row"; rowTemplate.externalNumericID = 88_701
        rowTemplate.root = true
        rowTemplate.formCards = [card]
        rowTemplate.summaryTemplate = parts(Int32(2))
        var list = Ams_Protos_List()
        list.name = "Codes"; list.externalID = "codes"; list.externalNumericID = Self.codeListId
        list.identityClassType = .string; list.identityFieldID = 1
        list.indexFieldID = 1
        list.template = [rowTemplate]
        var row = Ams_Protos_Data()
        row.items = [wire(1, "Z-1"), wire(2, "North")]
        var items = Ams_Protos_ListItems()
        items.listID = "codes"
        items.items = [row]
        var res = Ams_Protos_ListDownloadResponse()
        res.lists = [list]
        res.items = [items]
        return try res.serializedData()
    }

    private func messages() throws -> Data {
        var m = Ams_Protos_Message()
        m.type = .standard
        m.externalID = "task-1"
        m.numericTemplateID = Self.templateId
        m.token = "job-1"
        m.data.items = [wire(Self.noteId, "Hello"), wire(Self.codeId, "Z-1")]
        var res = Ams_Protos_DownloadMessagesResponse()
        res.messages = [m]
        return try res.serializedData()
    }

    private var syncCodes: [String] { StubGateway.order().filter { ["tg", "ld", "cg", "dl"].contains($0) } }

    /// A new device's first sync, as Android's chain: templates, lists and
    /// config before messages, so each task's stored row text is rendered
    /// with its template and the lists it names — not "Template Missing",
    /// which nothing would render again.
    func testTheFirstSyncStoresTasksAfterTheirTemplatesAndLists() async throws {
        let (zinData, context) = try memoryStore()
        StubGateway.reply("tg", .status(200, try templates()))
        StubGateway.reply("ld", .status(200, try lists()))
        StubGateway.reply("cg", .status(200, try Ams_Protos_ConfigResponse().serializedData()))
        StubGateway.reply("dl", .status(200, try messages()))

        let failure = await zinData.syncAllInOrder()

        XCTAssertNil(failure)
        XCTAssertEqual(syncCodes, ["tg", "ld", "cg", "dl"])
        let task = try XCTUnwrap(try context.fetch(FetchDescriptor<ZinMessage>()).first)
        XCTAssertEqual(task.summaryText, "Note Hello @ North")
        XCTAssertEqual(task.titleText, "Hello")
        XCTAssertFalse(zinData.isOrderedSyncBeforeMessages)
    }

    /// A step that fails fails the rest, as a WorkManager chain does
    /// (HttpWorker.java:43-65): nothing after it is asked for, and its
    /// failure is what is reported.
    func testAFailedStepStopsTheChain() async throws {
        let (zinData, _) = try memoryStore()
        StubGateway.reply("tg", .status(500, Data()))
        let templateFailure = await zinData.syncAllInOrder()
        XCTAssertNotNil(templateFailure)
        XCTAssertEqual(syncCodes, ["tg"])
        XCTAssertFalse(zinData.isOrderedSyncBeforeMessages)

        StubGateway.reset()
        StubGateway.reply("tg", .status(200, try templates()))
        StubGateway.reply("ld", .offline)
        let listFailure = await zinData.syncAllInOrder()
        XCTAssertNotNil(listFailure)
        XCTAssertEqual(syncCodes, ["tg", "ld"])
        XCTAssertFalse(zinData.isOrderedSyncBeforeMessages)
    }

    /// While the chain is still before its messages, the foreground's own
    /// download waits for it (RootView); from its message step on, not.
    func testTheChainSaysWhileItIsBeforeItsMessages() async throws {
        let (zinData, _) = try memoryStore()
        StubGateway.reply("tg", .delayed(0.3, 200, try templates()))
        StubGateway.reply("ld", .status(200, try lists()))
        StubGateway.reply("cg", .status(200, try Ams_Protos_ConfigResponse().serializedData()))
        StubGateway.reply("dl", .delayed(0.3, 200, try messages()))

        let chain = Task { await zinData.syncAllInOrder() }
        for _ in 0..<500 where StubGateway.hits("tg") == 0 { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(zinData.isOrderedSyncBeforeMessages)
        for _ in 0..<500 where StubGateway.hits("dl") == 0 { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertFalse(zinData.isOrderedSyncBeforeMessages)
        let failure = await chain.value
        XCTAssertNil(failure)
    }
}
