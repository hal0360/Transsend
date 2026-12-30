//
//  ReceivedMessagesTests.swift
//  TranssendTests
//
//  What a message download does to the device, against Android's
//  DownloadMessagesAction: received tasks, UPDATE merges, cancellations,
//  tokens, the list's last-updated clock and the local notifications.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ReceivedMessagesTests: XCTestCase {

    // MARK: - Fixtures

    private func yellowCardProto(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: text, options: opts)
        edit(&pb)
        return pb
    }

    private func inMemoryContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    /// A signed-out ZinData on its own store, holding the Yellow Card. Signed
    /// out so nothing a test queues can reach the real outbox flush.
    private func store(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> (ZinData, ModelContext, Ams_Protos_Template) {
        let container = try inMemoryContainer()
        containers.append(container)
        let context = container.mainContext
        let pb = try yellowCardProto(edit)
        context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                   sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                   longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        return (zinData, context, pb)
    }
    private var containers: [ModelContainer] = []

    private func item(_ id: Int32, _ value: String) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        item.value.type = .string
        item.value.stringValue = value
        return item
    }

    private func wire(_ externalId: String, template: Int64, token: String? = nil,
                      type: Ams_Protos_Message.TypeEnum? = nil, items: [Ams_Protos_Data.Item] = []) -> Ams_Protos_Message {
        var m = Ams_Protos_Message()
        m.externalID = externalId
        m.numericTemplateID = template
        if let token { m.token = token }
        if let type { m.type = type }
        m.data.items = items
        return m
    }

    private func response(_ messages: [Ams_Protos_Message], cancelled: [String] = []) -> Ams_Protos_DownloadMessagesResponse {
        var r = Ams_Protos_DownloadMessagesResponse()
        r.messages = messages
        r.canceledMessageIds = cancelled
        return r
    }

    private func messages(_ context: ModelContext) throws -> [ZinMessage] {
        try context.fetch(FetchDescriptor<ZinMessage>())
    }

    private func value(_ message: ZinMessage?, _ id: Int32) -> String? {
        message?.items.first { $0.id == id }?.stringValue
    }

    /// A stored message, as the device would hold one.
    @discardableResult
    private func stored(_ externalId: String, template: Int64, token: String, incoming: Bool, in context: ModelContext,
                        items: [MessageItem] = [], lastUpdated: Date? = nil) -> ZinMessage {
        let m = ZinMessage(externalId: externalId, numericTemplateId: template, token: token, status: .newMessage)
        m.incoming = incoming
        m.items = items
        m.lastUpdated = lastUpdated
        context.insert(m)
        return m
    }

    private func messageItem(_ id: Int32, _ value: String) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: .STRING, stringValue: value, stringArrayValue: [], intValue: 0,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    // MARK: - Received tasks (#278, #287)

    /// DownloadMessagesAction.java:295: every STANDARD download is IN_UNOPENED,
    /// whatever the (cleared) wire status says, and read-only until Reply.
    func testDownloadStoresAReceivedTaskReadOnly() throws {
        let (zinData, context, pb) = try store()
        var m = wire("srv-1", template: pb.externalNumericID, token: "job-7", items: [item(28, "PL-1")])
        m.wasResent = true
        let before = Date()
        try zinData.applyDownload(response([m]))

        let task = try XCTUnwrap(try messages(context).first)
        XCTAssertTrue(task.incoming)
        XCTAssertEqual(task.status, .newMessage, "the gateway clears the status, so it reads NEW")
        XCTAssertEqual(task.token, "job-7")
        XCTAssertFalse(task.wasResent, "Android doesn't store the wire's wasResent")
        XCTAssertNil(task.openedDate)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(task.lastUpdated), before, "stamped with its arrival")
        XCTAssertEqual(value(task, 28), "PL-1")

        let template = try XCTUnwrap(zinData.templateFor(numericId: pb.externalNumericID))
        template.adoptStatus(of: task)
        XCTAssertEqual(template.androidStatus, .in)
        XCTAssertFalse(template.messageEditable, "no Save Draft or Send; Reply makes a new message")
        XCTAssertEqual(MessageStatusIcon.kind(for: task), .unopened)
    }

    /// DownloadMessagesAction.java:263: no token, or an empty one, falls back
    /// to the message's own id.
    func testDownloadTokenFallsBackToTheExternalId() throws {
        let (zinData, context, pb) = try store()
        try zinData.applyDownload(response([
            wire("no-token", template: pb.externalNumericID),
            wire("empty-token", template: pb.externalNumericID, token: ""),
        ]))
        let byId = Dictionary(uniqueKeysWithValues: try messages(context).map { ($0.externalId, $0.token) })
        XCTAssertEqual(byId["no-token"], "no-token")
        XCTAssertEqual(byId["empty-token"], "empty-token")
    }

    /// messageExistsWithId: a task already stored, or twice in one response,
    /// is stored once.
    func testDownloadNeverDuplicatesATask() throws {
        let (zinData, context, pb) = try store()
        stored("srv-1", template: pb.externalNumericID, token: "t", incoming: true, in: context)
        try context.save()
        try zinData.applyDownload(response([
            wire("srv-1", template: pb.externalNumericID, token: "t"),
            wire("srv-2", template: pb.externalNumericID, token: "u"),
            wire("srv-2", template: pb.externalNumericID, token: "u"),
        ]))
        XCTAssertEqual(try messages(context).map(\.externalId).sorted(), ["srv-1", "srv-2"])
    }

    // MARK: - UPDATE (#279)

    /// messageWithToken + putAll: the newest received task with the token
    /// takes the update's top-level items; nothing is inserted.
    func testUpdateMergesIntoTheNewestReceivedTaskWithItsToken() throws {
        let (zinData, context, pb) = try store()
        let tid = pb.externalNumericID
        let older = stored("old", template: tid, token: "job", incoming: true, in: context,
                           items: [messageItem(28, "A")], lastUpdated: Date(timeIntervalSinceNow: -600))
        let newer = stored("new", template: tid, token: "job", incoming: true, in: context,
                           items: [messageItem(28, "A"), messageItem(5, "keep")], lastUpdated: Date(timeIntervalSinceNow: -60))
        // Newer still, but not IN / IN_UNOPENED: a local draft and a sent one.
        let draft = stored("draft", template: tid, token: "job", incoming: false, in: context,
                           items: [messageItem(28, "A")], lastUpdated: Date())
        let sent = stored("sent", template: tid, token: "job", incoming: true, in: context,
                          items: [messageItem(28, "A")], lastUpdated: Date())
        sent.sendState = .sent; sent.fullySent = true
        try context.save()

        let before = Date()
        try zinData.applyDownload(response([
            wire("upd-1", template: tid, token: "job", type: .update, items: [item(28, "B"), item(77, "added")]),
        ]))

        XCTAssertEqual(try messages(context).count, 4, "an UPDATE is never a message of its own")
        XCTAssertEqual(value(newer, 28), "B", "top-level id replaced")
        XCTAssertEqual(value(newer, 77), "added", "new id added")
        XCTAssertEqual(value(newer, 5), "keep", "the rest left as it was")
        XCTAssertEqual(newer.items.filter { $0.id == 28 }.count, 1)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(newer.lastUpdated), before)
        XCTAssertEqual(value(older, 28), "A")
        XCTAssertEqual(value(draft, 28), "A")
        XCTAssertEqual(value(sent, 28), "A")
    }

    /// No match is NO_MATCH: dropped. The token falls back to the update's own
    /// id like a STANDARD one, and an update is exempt from the id dedupe.
    func testUpdateWithoutAMatchIsDroppedAndFallsBackToItsId() throws {
        let (zinData, context, pb) = try store()
        let tid = pb.externalNumericID
        let task = stored("srv-9", template: tid, token: "srv-9", incoming: true, in: context, items: [messageItem(28, "A")])
        try context.save()

        try zinData.applyDownload(response([
            wire("nothing-has-this", template: tid, token: "no-such-token", type: .update, items: [item(28, "X")]),
            // Same id as the stored task and no token: matches it by its id.
            wire("srv-9", template: tid, type: .update, items: [item(28, "B")]),
        ]))
        XCTAssertEqual(try messages(context).map(\.externalId), ["srv-9"])
        XCTAssertEqual(value(task, 28), "B")
    }

    /// Android applies updates after the STANDARD inserts, so one in the same
    /// response reaches a task that arrived with it.
    func testUpdateReachesATaskFromTheSameResponse() throws {
        let (zinData, context, pb) = try store()
        let tid = pb.externalNumericID
        try zinData.applyDownload(response([
            wire("srv-1", template: tid, token: "job", items: [item(28, "A")]),
            wire("upd-1", template: tid, token: "job", type: .update, items: [item(28, "B")]),
        ]))
        let all = try messages(context)
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(value(all.first, 28), "B")
    }

    // MARK: - Cancellations (#280)

    /// DownloadMessagesAction.java:314-322: deleted whatever state it's in;
    /// unknown ids are skipped.
    func testCancellationDeletesTheTaskWhateverItsState() throws {
        let (zinData, context, pb) = try store()
        let tid = pb.externalNumericID
        let opened = stored("a", template: tid, token: "a", incoming: true, in: context)
        opened.openedDate = Date()
        let sent = stored("b", template: tid, token: "b", incoming: false, in: context)
        sent.sendState = .sent; sent.fullySent = true
        stored("c", template: tid, token: "c", incoming: true, in: context)
        try context.save()

        let alerts = try zinData.applyDownload(response([wire("d", template: tid, token: "d")],
                                                         cancelled: ["a", "b", "d", "unknown"]))
        XCTAssertEqual(try messages(context).map(\.externalId), ["c"])
        XCTAssertTrue(alerts.isEmpty, "a task cancelled in the same response announces nothing")
    }

    /// Cancelling the task on screen deletes it and nothing else: Android's
    /// cancellation only deletes the record (DownloadMessagesAction.java
    /// :314-322), leaving its EditMessage — and a draft opened over it —
    /// where they are. The task goes once its screen has let go of it:
    /// reading a deleted model traps. Repeated, since whether SwiftUI
    /// evaluates the screen once more on its way out is a matter of timing.
    func testCancellingTheTaskOnScreenLeavesTheScreensAlone() throws {
        for _ in 0..<3 { try cancelTheTaskOnScreen() }
    }

    private func cancelTheTaskOnScreen() throws {
        let (zinData, context, pb) = try store()
        let task = stored("shown", template: pb.externalNumericID, token: "shown", incoming: true, in: context,
                          items: [messageItem(28, "PL-1")])
        let draft = stored("draft", template: pb.externalNumericID, token: "draft", incoming: false, in: context,
                           items: [messageItem(28, "mine")])
        try context.save()
        let container = try XCTUnwrap(containers.last)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: DetailHost(zinData: zinData).modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertTrue(zinData.open(task))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        // A draft opened over the task, as a notification tap opens one.
        XCTAssertTrue(zinData.open(draft))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(zinData.isDisplayed(task))
        XCTAssertTrue(zinData.isDisplayed(draft))

        // An update for it in the same response finds nothing: on Android
        // the task is already gone by then.
        try zinData.applyDownload(response([wire("upd", template: pb.externalNumericID, token: "shown", type: .update,
                                                 items: [item(28, "PL-2")])],
                                           cancelled: ["shown"]))
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(zinData.path.count, 2, "nothing is popped, the draft on top included")
        XCTAssertTrue(zinData.isDisplayed(draft))
        XCTAssertTrue(zinData.isAwaitingDeletion(task))
        XCTAssertEqual(value(task, 28), "PL-1")
        XCTAssertEqual(try messages(context).count, 2, "kept while its screen holds it")

        // The user leaves. The pop is let finish before the window goes: a
        // window torn down mid-transition keeps the screens' views, whose
        // queries then redraw one over the deleted task at the next save.
        zinData.backToRoot()
        for _ in 0..<30 where zinData.isDisplayed(task) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertFalse(zinData.isDisplayed(task))
        XCTAssertEqual(try messages(context).map(\.externalId), ["draft"], "the task gone once the screen let go, the draft kept")
    }

    /// A cancellation is sent once. If the app dies while the task's screen
    /// still holds it, the next launch must still treat it as gone — no
    /// UPDATE, no opening from a notification — and the next purge must
    /// delete it, whatever the auto-delete settings.
    func testCancellationOnScreenSurvivesTheAppBeingKilled() throws {
        UserDefaults.standard.set(false, forKey: "AutoDelMss")
        let (zinData, context, pb) = try store()
        let tid = pb.externalNumericID
        let task = stored("shown", template: tid, token: "shown", incoming: true, in: context,
                          items: [messageItem(28, "PL-1")])
        try context.save()
        let container = try XCTUnwrap(containers.last)

        zinData.beginDisplaying(task)
        try zinData.applyDownload(response([], cancelled: ["shown"]))
        XCTAssertTrue(zinData.isAwaitingDeletion(task))
        XCTAssertEqual(try messages(context).count, 1, "kept while the screen holds it")

        // Killed before the screen let go: a new process, a new context.
        let relaunched = ZinData()
        relaunched.isNowLogIn = false
        let freshContext = ModelContext(container)
        relaunched.modelContext = freshContext
        let survivor = try XCTUnwrap(try messages(freshContext).first)
        XCTAssertTrue(survivor.cancelled, "stored, not only remembered")
        XCTAssertTrue(relaunched.isAwaitingDeletion(survivor))

        relaunched.openMessage(externalId: "shown")
        XCTAssertTrue(relaunched.path.isEmpty, "a notification for it opens nothing")
        XCTAssertNil(relaunched.incomingMessage(withToken: "shown"), "an UPDATE can't reach it")

        // The next sync's purge. Nothing is read from the task after this:
        // it has been deleted.
        try relaunched.applyDownload(response([]))
        XCTAssertTrue(try messages(freshContext).isEmpty, "the purge that sync ran took it")
    }

    // MARK: - Opening and the list's clock (#285, #274)

    /// CardManager.viewMessage: IN_UNOPENED → IN is a save, so it bumps
    /// last_updated; opening a draft saves nothing.
    func testFirstOpenOfAReceivedTaskMovesItToIn() throws {
        let (zinData, context, pb) = try store()
        let long = Date(timeIntervalSinceNow: -3600)
        let task = stored("t", template: pb.externalNumericID, token: "t", incoming: true, in: context, lastUpdated: long)
        let draft = stored("d", template: pb.externalNumericID, token: "d", incoming: false, in: context, lastUpdated: long)
        try context.save()

        XCTAssertTrue(zinData.open(task))
        XCTAssertNotNil(task.openedDate)
        XCTAssertGreaterThan(try XCTUnwrap(task.lastUpdated), long)
        XCTAssertEqual(MessageStatusIcon.kind(for: task), .opened)

        let firstOpen = task.lastUpdated
        XCTAssertTrue(zinData.open(task))
        XCTAssertEqual(task.lastUpdated, firstOpen, "only the first open moves it")

        XCTAssertTrue(zinData.open(draft))
        XCTAssertEqual(draft.lastUpdated, long)
        XCTAssertEqual(zinData.path.count, 3)

        // Each open decodes a template of its own.
        zinData.backToRoot()
        XCTAssertFalse(zinData.open(ZinMessage(externalId: "x", numericTemplateId: 42, token: "x", status: .newMessage)),
                       "no template, nothing opened")
    }

    /// Every save bumps last_updated: a draft save and queueing a send.
    func testSavingAndQueueingBumpLastUpdated() throws {
        let (zinData, context, pb) = try store()
        let long = Date(timeIntervalSinceNow: -3600)
        let draft = ZinMessage(externalId: "d", numericTemplateId: pb.externalNumericID, token: "d", status: .newMessage)
        draft.messageDate = long
        zinData.safeDraft(message: draft)
        let saved = try XCTUnwrap(draft.lastUpdated)
        XCTAssertGreaterThan(saved, long)
        XCTAssertEqual(draft.messageDate, long, "messageDate stays the creation stamp")
        XCTAssertEqual(draft.listDate, draft.lastUpdated)

        draft.lastUpdated = long
        zinData.enqueueMessage(draft, requestData: Data(), attachments: [], fullSend: true)
        XCTAssertGreaterThan(try XCTUnwrap(draft.lastUpdated), long)
        XCTAssertEqual(MessageStatusIcon.kind(for: draft), .outbox)
        XCTAssertEqual(try messages(context).count, 1)
    }

    /// Utility.iconIdForMessageStatus, state by state.
    func testRowIconFollowsAndroidStatus() {
        func message(_ configure: (ZinMessage) -> Void) -> ZinMessage {
            let m = ZinMessage(externalId: "m", numericTemplateId: 1, token: "t", status: .newMessage)
            configure(m)
            return m
        }
        XCTAssertEqual(MessageStatusIcon.kind(for: message { _ in }), .draft)
        XCTAssertEqual(MessageStatusIcon.kind(for: message { $0.incoming = true }), .unopened)
        XCTAssertEqual(MessageStatusIcon.kind(for: message { $0.incoming = true; $0.openedDate = Date() }), .opened)
        XCTAssertEqual(MessageStatusIcon.kind(for: message { $0.sendState = .queued }), .outbox)
        XCTAssertEqual(MessageStatusIcon.kind(for: message { $0.sendState = .offlineQueued }), .outbox)
        XCTAssertEqual(MessageStatusIcon.kind(for: message { $0.sendState = .sending }), .sending)
        XCTAssertEqual(MessageStatusIcon.kind(for: message { $0.sendState = .failed }), .failed)
        XCTAssertEqual(MessageStatusIcon.kind(for: message { $0.sendState = .sent; $0.fullySent = true }), .sent)
        XCTAssertEqual(MessageStatusIcon.kind(for: message { $0.sendState = .sent }), .partial)
    }

    // MARK: - Auto-delete (#278)

    private let purgeKeys = ["AutoDelMss", "TypeOfAutoDel", "ExpiryTime", "MessageLimit"]
    private var savedDefaults: [String: Any?] = [:]

    override func setUp() async throws {
        try await super.setUp()
        savedDefaults = Dictionary(uniqueKeysWithValues: purgeKeys.map { ($0, UserDefaults.standard.object(forKey: $0)) })
    }

    override func tearDown() async throws {
        for (key, value) in savedDefaults {
            if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        containers = []
        try await super.tearDown()
    }

    /// Android ages out SENT and IN by last_updated and spares IN_UNOPENED and
    /// drafts, however old.
    func testAutoDeleteTakesOpenedTasksByLastUpdated() throws {
        UserDefaults.standard.set(true, forKey: "AutoDelMss")
        UserDefaults.standard.set(1, forKey: "TypeOfAutoDel")
        UserDefaults.standard.set(7, forKey: "ExpiryTime")
        let (zinData, context, pb) = try store()
        let tid = pb.externalNumericID
        let old = Date(timeIntervalSinceNow: -60 * 86_400)
        let openedOld = stored("opened-old", template: tid, token: "1", incoming: true, in: context, lastUpdated: old)
        openedOld.openedDate = old
        // Opened long ago, but an UPDATE since moved last_updated on.
        let refreshed = stored("refreshed", template: tid, token: "2", incoming: true, in: context, lastUpdated: Date())
        refreshed.openedDate = old
        stored("unopened-old", template: tid, token: "3", incoming: true, in: context, lastUpdated: old)
        let draft = stored("draft-old", template: tid, token: "4", incoming: false, in: context, lastUpdated: old)
        draft.openedDate = old
        try context.save()

        zinData.purgeCompletedMessages()
        XCTAssertEqual(try messages(context).map(\.externalId).sorted(), ["draft-old", "refreshed", "unopened-old"])
    }

    // MARK: - Notifications (#225)

    /// Parts in the order given; `order` and `type` are required on the wire.
    private func parts(_ pieces: Any...) -> [Ams_Protos_Template.SummaryTemplate.Part] {
        pieces.enumerated().map { index, piece in
            var p = Ams_Protos_Template.SummaryTemplate.Part()
            p.order = Int32(index)
            if let dataId = piece as? Int32 {
                p.type = .data
                p.dataID = dataId
            } else {
                p.type = .string
                p.stringPart = "\(piece)"
            }
            return p
        }
    }

    /// DownloadMessagesAction.java:185-197: the notification's own title and
    /// content templates, else the template name and the message summary.
    func testDownloadedTasksAreAnnouncedFromTheTemplatesNotification() throws {
        // 151 is the Operator text field. (28, the Plant, is a list field,
        // which renders as its row's summary — nothing, with no Plant list.)
        let (zinData, _, pb) = try store { pb in
            pb.notification.titleTemplate.part = self.parts("Job ", Int32(151))
            pb.notification.contentTemplate.part = self.parts("Plant ", Int32(151), " is yours")
        }
        let alerts = try zinData.applyDownload(response([
            wire("srv-1", template: pb.externalNumericID, token: "t", items: [item(151, "PL-1")]),
            wire("upd", template: pb.externalNumericID, token: "t", type: .update, items: [item(151, "PL-2")]),
            wire("orphan", template: 99, token: "o"),
        ]))
        XCTAssertEqual(alerts, [ZinData.MessageAlert(externalId: "srv-1", title: "Job PL-1", body: "Plant PL-1 is yours")],
                       "one per inserted task with a template, rendered before the update, as Android posts it")

        // Re-delivered: not inserted, so not announced again.
        XCTAssertTrue(try zinData.applyDownload(response([wire("srv-1", template: pb.externalNumericID, token: "t")])).isEmpty)
    }

    func testNotificationFallsBackToTheNameAndSummary() throws {
        let plain = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: try yellowCardProto().serializedData()))
        XCTAssertNil(plain.notificationTitleItems)
        XCTAssertNil(plain.notificationContentItems)
        // The summary is "Inspection Template {PlantCode}", and PlantCode is
        // a list field: ParserUtils renders its row's summary, and nothing
        // with no Plant list on the device (ParserUtils.java:91-106).
        let text = plain.notificationText(for: [messageItem(28, "PL-1")])
        XCTAssertEqual(text.title, "1.1 Pre Start Check- Yellow Card")
        XCTAssertEqual(text.body, "Inspection Template ")

        // A notification with a title only: the body still falls back.
        let titled = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: try yellowCardProto { pb in
            pb.notification.titleTemplate.part = self.parts("New ", Int32(151))
        }.serializedData()))
        let titledText = titled.notificationText(for: [messageItem(28, "PL-1"), messageItem(151, "Ann")])
        XCTAssertEqual(titledText.title, "New Ann")
        XCTAssertEqual(titledText.body, "Inspection Template ")

        // One with a body only: the title falls back to the name.
        let bodied = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: try yellowCardProto { pb in
            pb.notification.contentTemplate.part = self.parts("Body")
        }.serializedData()))
        XCTAssertEqual(bodied.notificationText(for: []).title, "1.1 Pre Start Check- Yellow Card")
        XCTAssertEqual(bodied.notificationText(for: []).body, "Body")
    }

    // MARK: - Tokens on the wire (#174)

    /// AMSMessage.java:474: the token goes out with the message.
    func testTheTokenGoesOutWithTheMessage() {
        let m = ZinMessage(externalId: "e", numericTemplateId: 1, token: UUID().uuidString.lowercased(), status: .newMessage)
        let pb = TranssendSwiftProtoIO.message(forMessage: m, withAttachments: nil, withLocation: nil, inS3Region: "r", inS3Bucket: "b")
        XCTAssertTrue(pb.hasToken)
        XCTAssertEqual(pb.token, m.token)

        let legacy = ZinMessage(externalId: "e", numericTemplateId: 1, token: "", status: .newMessage)
        XCTAssertFalse(TranssendSwiftProtoIO.message(forMessage: legacy, withAttachments: nil, withLocation: nil,
                                                     inS3Region: "r", inS3Bucket: "b").hasToken)
    }

    // MARK: - Rows from older builds (#278)

    /// The one-time launch pass: received tasks an older build stored as
    /// drafts become received tasks; local drafts, replies, resends and
    /// anything queued or sent don't, and get the token Android would give.
    func testLegacyRowsAreMarkedOnceOnDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: dir.appendingPathComponent("t.store")))
        let suite = "ReceivedMessagesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let context = container.mainContext

        func row(_ id: String, token: String, status: MessageSentStatus = .newMessage, _ configure: (ZinMessage) -> Void = { _ in }) -> ZinMessage {
            let m = ZinMessage(externalId: id, numericTemplateId: 1, token: token, status: status)
            configure(m)
            context.insert(m)
            return m
        }
        let download = row("download", token: "job-1")
        let stamped = row("stamped", token: "", status: .deliveredToDevice)
        let viewed = row("viewed", token: "job-2") { $0.openedDate = Date() }
        let compose = row("compose", token: "")
        let reply = row("reply", token: "") { $0.replyToId = "download" }
        let resend = row("resend", token: "job-1") { $0.resendOfId = "old" }
        let queued = row("queued", token: "job-3") { $0.sendState = .queued; $0.pendingRequest = Data([1]) }
        let sent = row("sent", token: "job-4", status: .deliveredToDevice) { $0.sendState = .sent; $0.fullySent = true }
        let partial = row("partial", token: "job-5", status: .deliveredToDevice) { $0.sendState = .sent }
        // Composed before each draft had an id of its own: all "NEW ID", and
        // before d9ca65b given a UUID token on the first save — a local draft
        // with a token, which mustn't be taken for a received task.
        let oldestToken = UUID().uuidString.lowercased()
        let oldestCompose = row(ZinStore.legacyComposeId, token: oldestToken)
        let oldCompose = row(ZinStore.legacyComposeId, token: "")
        try context.save()

        ZinStore.markLegacyIncoming(in: container, defaults: defaults)

        XCTAssertTrue(download.incoming)
        XCTAssertTrue(stamped.incoming, "a status only the server stamps")
        XCTAssertEqual(stamped.token, "stamped", "the token a download now gets without one")
        XCTAssertTrue(viewed.incoming)
        XCTAssertEqual(MessageStatusIcon.kind(for: viewed), .opened)
        for local in [compose, reply, resend, queued, sent, partial, oldestCompose, oldCompose] {
            XCTAssertFalse(local.incoming, local.externalId)
        }
        XCTAssertEqual(MessageStatusIcon.kind(for: oldestCompose), .draft, "still the user's own, editable draft")
        XCTAssertEqual(oldestCompose.token, oldestToken)
        XCTAssertEqual(oldCompose.token.count, 36)
        XCTAssertEqual(compose.token.count, 36, "an unsent compose gets a token of its own")
        XCTAssertEqual(reply.token, "download", "a reply takes its original's")
        XCTAssertEqual(resend.token, "job-1")
        XCTAssertEqual(sent.token, "job-4")

        // Once: a draft composed from now on has a token too, and stays a draft.
        let fresh = row("fresh", token: UUID().uuidString.lowercased())
        try context.save()
        ZinStore.markLegacyIncoming(in: container, defaults: defaults)
        XCTAssertFalse(fresh.incoming)
    }

    /// The in-memory fallback is thrown away at quit; marking it would skip
    /// the real store when it next opens.
    func testLegacyPassLeavesTheInMemoryFallbackAlone() throws {
        let container = try inMemoryContainer()
        let suite = "ReceivedMessagesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let m = ZinMessage(externalId: "download", numericTemplateId: 1, token: "job-1", status: .newMessage)
        container.mainContext.insert(m)
        try container.mainContext.save()

        ZinStore.markLegacyIncoming(in: container, defaults: defaults)
        XCTAssertFalse(m.incoming)
        XCTAssertFalse(defaults.bool(forKey: "LegacyIncomingMarked"))
    }

    /// A store written by the build before `incoming`, `lastUpdated` and
    /// `cancelled` existed opens in place: defaulted properties migrate
    /// implicitly, so the launch pass finds the old rows rather than the
    /// in-memory fallback.
    func testAStoreFromBeforeTheseFieldsOpensInPlace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("old.store")

        do {
            let schema = Schema(versionedSchema: PreReceivedSchema.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            old.mainContext.insert(PreReceivedSchema.ZinMessage(externalId: "download", token: "job-1"))
            old.mainContext.insert(PreReceivedSchema.ZinMessage(externalId: "compose", token: ""))
            try old.mainContext.save()
        }

        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, migrationPlan: ZinMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let rows = try container.mainContext.fetch(FetchDescriptor<ZinMessage>())
        XCTAssertEqual(rows.map(\.externalId).sorted(), ["compose", "download"])
        for row in rows {
            XCTAssertFalse(row.incoming)
            XCTAssertFalse(row.cancelled)
            XCTAssertNil(row.lastUpdated)
        }

        let suite = "ReceivedMessagesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        ZinStore.markLegacyIncoming(in: container, defaults: defaults)
        XCTAssertEqual(rows.filter(\.incoming).map(\.externalId), ["download"])
    }
}

/// `ZinMessage` as the build before this package stored it (e2b222a), under
/// the same version label, as existing installs have it on disk.
enum PreReceivedSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [ZinMessage.self] }

    @Model
    final class ZinMessage {
        var externalId: String
        var numericTemplateId: Int64
        var token: String
        var items: [MessageItem]
        var replyToId: String
        var wasResent: Bool
        var status: MessageSentStatus
        var messageDate: Date? = nil
        var sendState: SendState = SendState.none
        var pendingRequest: Data? = nil
        var pendingAttachments: [QueuedAttachment] = []
        var fullySent: Bool = false
        var pendingFullSend: Bool = false
        var completedDate: Date? = nil
        var openedDate: Date? = nil
        var resendOfId: String = ""

        init(externalId: String, token: String) {
            self.externalId = externalId
            self.numericTemplateId = 1
            self.token = token
            self.items = []
            self.replyToId = ""
            self.wasResent = false
            self.status = .newMessage
        }
    }
}

/// The app's navigation in miniature, resolving the detail route to the real
/// screen.
private struct DetailHost: View {
    @Bindable var zinData: ZinData

    var body: some View {
        NavigationStack(path: $zinData.path) {
            Text("root")
                .navigationDestination(for: Route.self) { route in
                    if case .templatesDetail(let template, let message) = route {
                        ZinTemplateDetailView(template: template, message: message)
                    } else {
                        Text("sub-screen")
                    }
                }
        }
    }
}
