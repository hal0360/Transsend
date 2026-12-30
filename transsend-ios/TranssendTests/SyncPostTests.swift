//
//  SyncPostTests.swift
//  TranssendTests
//
//  What a failed sync and a post's reply do to the device, against Android's
//  HttpAction, the Download*Actions and MessageSenderExtensions: a failed
//  download leaves what is stored alone, the post's HTTP status decides, the
//  retry cap, the values the server assigned while filing a message, and a
//  message deleted while its send is in flight.
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

/// Stands in for the gateway: answers `/g2/{code}` from a table the test
/// fills, and anything else (Loggly) with an empty 200.
final class StubGateway: URLProtocol {

    enum Reply {
        case status(Int, Data)
        case offline
        /// Answers only after the given time, so a test can act while the
        /// request is in flight.
        case delayed(TimeInterval, Int, Data)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [String: Reply] = [:]
    nonisolated(unsafe) private static var calls: [String] = []
    nonisolated(unsafe) private static var posted: [String: [Data]] = [:]

    static func reply(_ code: String, _ reply: Reply) { lock.withLock { replies[code] = reply } }
    static func hits(_ code: String) -> Int { lock.withLock { calls.filter { $0 == code }.count } }
    /// Every `/g2/{code}` asked for, in the order asked.
    static func order() -> [String] { lock.withLock { calls } }
    /// The bodies posted to `/g2/{code}`, in the order they came.
    static func bodies(_ code: String) -> [Data] { lock.withLock { posted[code] ?? [] } }
    static func reset() { lock.withLock { replies = [:]; calls = []; posted = [:] } }

    /// URLSession hands a protocol the body as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return data
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        var reply = Reply.status(200, Data())
        if url.path.hasPrefix("/g2/") {
            let code = String(url.path.dropFirst(4))
            let body = Self.body(of: request)
            Self.lock.withLock {
                Self.calls.append(code)
                Self.posted[code, default: []].append(body)
                if let stubbed = Self.replies[code] { reply = stubbed }
            }
        }
        if case .delayed(let delay, let code, let body) = reply {
            // Blocks URLSession's loading thread only, never the main actor.
            Thread.sleep(forTimeInterval: delay)
            reply = .status(code, body)
        }
        switch reply {
        case .offline:
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        case .delayed:
            break
        case .status(let code, let body):
            let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

@MainActor
final class SyncPostTests: XCTestCase {

    // MARK: - Fixtures

    /// Route URLSession.shared through the stub for this test only.
    private func stubGateway() {
        StubGateway.reset()
        URLProtocol.registerClass(StubGateway.self)
        addTeardownBlock {
            URLProtocol.unregisterClass(StubGateway.self)
            StubGateway.reset()
        }
    }

    private func yellowCardProto() throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        return try Ams_Protos_Template(textFormatString: text, options: opts)
    }

    private var containers: [ModelContainer] = []

    /// A ZinData on its own in-memory store holding one template, one list
    /// and one message view — the catalogue a sync replaces.
    private func store(signedIn: Bool = false) throws -> (ZinData, ModelContext, Ams_Protos_Template) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        let pb = try yellowCardProto()
        context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                   sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                   longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        context.insert(ZinList(externalId: "list-1", externalNumericId: 7, name: "Jobs", noSelectionMessage: "", template: nil,
                               identityClassType: .STRING, identityFieldId: 1, serverFilterFieldId: 0,
                               sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0))
        var view = Ams_Protos_MessageView()
        view.externalID = "mv-1"
        view.name = "Open"
        context.insert(ZinMessageView(fromProto: view))
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = signedIn
        zinData.modelContext = context
        return (zinData, context, pb)
    }

    private func counts(_ context: ModelContext) throws -> (templates: Int, lists: Int, views: Int) {
        (try context.fetchCount(FetchDescriptor<ZinTemplate>()),
         try context.fetchCount(FetchDescriptor<ZinList>()),
         try context.fetchCount(FetchDescriptor<ZinMessageView>()))
    }

    private func wireItem(_ id: Int32, _ value: String) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        item.value.type = .string
        item.value.stringValue = value
        return item
    }

    private func messageItem(_ id: Int32, _ value: String) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: .STRING, stringValue: value, stringArrayValue: [], intValue: 0,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func value(_ message: ZinMessage, _ id: Int32) -> String? {
        message.items.first { $0.id == id }?.stringValue
    }

    /// A full send waiting in the outbox, as enqueueMessage leaves one.
    @discardableResult
    private func queued(_ externalId: String, in context: ModelContext, items: [MessageItem] = []) throws -> ZinMessage {
        let m = ZinMessage(externalId: externalId, numericTemplateId: 1, token: "tok-\(externalId)", status: .newMessage)
        m.items = items
        m.pendingRequest = Data([0x0a, 0x00])
        m.pendingFullSend = true
        m.sendState = .queued
        context.insert(m)
        try context.save()
        return m
    }

    // MARK: - A failed sync keeps the catalogue (#288)

    /// HttpAction.java:72-88: only a successful response is read, and the
    /// Download*Actions reset their store only after parseFrom. A 500 with
    /// the gateway's empty body, or no connection at all, must leave the
    /// templates, lists and views in place — even once the main context's
    /// autosave has committed whatever the sync left pending.
    func testFailedSyncKeepsTemplatesListsAndViews() async throws {
        stubGateway()
        let (zinData, context, _) = try store()
        let listsVersion = zinData.listsVersion

        for failure in [StubGateway.Reply.status(500, Data()), .status(503, Data("down".utf8)), .offline] {
            for code in ["tg", "ld", "cg"] { StubGateway.reply(code, failure) }

            let templateError = await zinData.getTemplates()
            let listError = await zinData.getLists()
            let configError = await zinData.getConfig()
            XCTAssertNotNil(templateError)
            XCTAssertNotNil(listError)
            XCTAssertNotNil(configError)

            // What RootView's autosaving main context would commit.
            try context.save()
            let stored = try counts(context)
            XCTAssertEqual(stored.templates, 1, "\(failure)")
            XCTAssertEqual(stored.lists, 1, "\(failure)")
            XCTAssertEqual(stored.views, 1, "\(failure)")
        }
        // Nothing was replaced, so open list screens have nothing to rebuild.
        XCTAssertEqual(zinData.listsVersion, listsVersion)
    }

    /// A body that won't parse is no response either.
    func testUnreadableSyncResponseKeepsTheCatalogue() async throws {
        stubGateway()
        let (zinData, context, _) = try store()
        for code in ["tg", "ld", "cg"] { StubGateway.reply(code, .status(200, Data([0xff, 0xff, 0xff]))) }

        let templateError = await zinData.getTemplates()
        let listError = await zinData.getLists()
        let configError = await zinData.getConfig()
        XCTAssertNotNil(templateError)
        XCTAssertNotNil(listError)
        XCTAssertNotNil(configError)
        try context.save()
        let stored = try counts(context)
        XCTAssertEqual(stored.templates, 1)
        XCTAssertEqual(stored.lists, 1)
        XCTAssertEqual(stored.views, 1)
    }

    /// A successful download replaces each set whole, in one save.
    func testSuccessfulSyncReplacesTheCatalogue() async throws {
        stubGateway()
        let (zinData, context, pb) = try store()
        let listsVersion = zinData.listsVersion

        var template = pb
        template.externalNumericID = pb.externalNumericID + 1000
        template.name = "Yellow Card v2"
        var templates = Ams_Protos_TemplateDownloadResponse()
        templates.templates = [template]
        StubGateway.reply("tg", .status(200, try templates.serializedData()))

        var list = Ams_Protos_List()
        list.externalID = "list-2"
        list.externalNumericID = 8
        list.name = "Trucks"
        var lists = Ams_Protos_ListDownloadResponse()
        lists.lists = [list]
        StubGateway.reply("ld", .status(200, try lists.serializedData()))

        var view = Ams_Protos_MessageView()
        view.externalID = "mv-2"
        view.name = "Closed"
        var config = Ams_Protos_ConfigResponse()
        config.messageView = [view]
        StubGateway.reply("cg", .status(200, try config.serializedData()))

        let templateError = await zinData.getTemplates()
        let listError = await zinData.getLists()
        let configError = await zinData.getConfig()
        XCTAssertNil(templateError)
        XCTAssertNil(listError)
        XCTAssertNil(configError)

        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinTemplate>()).map(\.name), ["Yellow Card v2"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinList>()).map(\.externalId), ["list-2"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessageView>()).map(\.externalId), ["mv-2"])
        XCTAssertEqual(zinData.listsVersion, listsVersion + 1)
    }

    /// Android parity: a 200 whose response names no templates is the
    /// server saying none are assigned, and resets the set to empty
    /// (DownloadTemplatesAction.java:33-41) — unlike a failed one.
    func testSuccessfulEmptyDownloadClearsTemplates() async throws {
        stubGateway()
        let (zinData, context, _) = try store()
        StubGateway.reply("tg", .status(200, Data()))

        let error = await zinData.getTemplates()
        XCTAssertNil(error)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinTemplate>()), 0)
    }

    // MARK: - The post's status decides (#281)

    /// The gateway fails a post with 500 and no body, which decodes as an
    /// empty PostMessageResponse. That read as a confirmed send with a blank
    /// id and dropped the payload; now it stays queued, id and all, and
    /// spends one attempt (MessageSenderExtensions.kt:389-390, 440-448).
    func testRejectedPostStaysQueuedWithItsId() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)
        for status in [500, 400] {
            StubGateway.reset()
            StubGateway.reply("pm", .status(status, Data()))
            let message = try queued("draft-\(status)", in: context)

            await zinData.flushOutbox()?.value

            XCTAssertEqual(StubGateway.hits("pm"), 1)
            XCTAssertEqual(message.sendState, .queued)
            XCTAssertEqual(message.externalId, "draft-\(status)")
            XCTAssertEqual(message.retryCount, 1)
            XCTAssertNotNil(message.pendingRequest)
            XCTAssertFalse(message.fullySent)
            XCTAssertNil(message.completedDate)
            context.delete(message)
            try context.save()
        }
    }

    /// Past maxSendRetries the message is failed and the queue stops
    /// retrying it; the user's Retry gives it a fresh set of attempts
    /// (CardManager.prepareMessageForRetrySend, CardManager.java:468-476).
    func testRetryCapFailsTheMessageUntilTheUserRetries() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)
        StubGateway.reply("pm", .status(500, Data()))
        let message = try queued("draft-1", in: context)
        message.retryCount = ZinSettings.maxSendRetries

        await zinData.flushOutbox()?.value
        XCTAssertEqual(message.retryCount, ZinSettings.maxSendRetries + 1)
        XCTAssertEqual(message.sendState, .failed)
        XCTAssertNotNil(message.pendingRequest)

        // Android's unsentMessages is OUTBOX and SENDING only.
        XCTAssertNil(zinData.flushOutbox())
        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(message.sendState, .failed)

        StubGateway.reply("pm", .status(200, Data()))
        await zinData.retrySend(message)?.value
        XCTAssertEqual(StubGateway.hits("pm"), 2)
        XCTAssertEqual(message.sendState, .sent)
        XCTAssertEqual(message.retryCount, 0)
    }

    /// Rows failed by builds that retried for ever carry no count, and get
    /// the cap's attempts rather than reading as given up.
    func testFailedRowFromBeforeTheCapIsRetried() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)
        StubGateway.reply("pm", .status(500, Data()))
        let message = try queued("draft-1", in: context)
        message.sendState = .failed

        await zinData.flushOutbox()?.value
        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(message.sendState, .queued)
        XCTAssertEqual(message.retryCount, 1)
    }

    /// A 401 takes the superseded path Android's logout does
    /// (MessageSenderExtensions.kt:392-394), counts against the message,
    /// and ends the pass: the rest would only be refused too.
    func testUnauthorisedPostSignsOutAndStopsTheFlush() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)
        StubGateway.reply("pm", .status(401, Data("Credentials invalid".utf8)))
        let first = try queued("draft-1", in: context)
        let second = try queued("draft-2", in: context)
        let superseded = expectation(forNotification: ZinUrl.deviceSupersededNotification, object: nil)

        await zinData.flushOutbox()?.value
        await fulfillment(of: [superseded], timeout: 5)

        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual([first.sendState, second.sendState], [.queued, .queued])
        XCTAssertEqual(first.retryCount + second.retryCount, 1)
        XCTAssertNotNil(first.pendingRequest)
        XCTAssertNotNil(second.pendingRequest)
    }

    /// A dropped connection is Android's exception path: the message goes
    /// back to the queue without spending an attempt.
    func testDroppedConnectionIsNotCounted() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)
        StubGateway.reply("pm", .offline)
        let message = try queued("draft-1", in: context)

        await zinData.flushOutbox()?.value
        XCTAssertEqual(message.sendState, .queued)
        XCTAssertEqual(message.retryCount, 0)
        XCTAssertNotNil(message.pendingRequest)
    }

    /// A confirmed post with no id, or an empty one, keeps the message's own.
    func testConfirmedPostWithoutAnIdKeepsItsOwn() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)

        StubGateway.reply("pm", .status(200, Data()))
        let unnamed = try queued("draft-1", in: context)
        await zinData.flushOutbox()?.value
        XCTAssertEqual(unnamed.sendState, .sent)
        XCTAssertTrue(unnamed.fullySent)
        XCTAssertNil(unnamed.pendingRequest)
        XCTAssertEqual(unnamed.externalId, "draft-1")

        var blank = Ams_Protos_PostMessageResponse()
        blank.messageID = ""
        StubGateway.reply("pm", .status(200, try blank.serializedData()))
        let blanked = try queued("draft-2", in: context)
        await zinData.flushOutbox()?.value
        XCTAssertEqual(blanked.sendState, .sent)
        XCTAssertEqual(blanked.externalId, "draft-2")
    }

    /// A new send starts with a full set of attempts.
    func testEnqueueStartsAFreshCount() throws {
        let (zinData, context, _) = try store()
        let message = ZinMessage(externalId: "draft-1", numericTemplateId: 1, token: "tok", status: .newMessage)
        message.retryCount = 7
        context.insert(message)
        zinData.enqueueMessage(message, requestData: Data([1]), attachments: [], fullSend: true)
        XCTAssertEqual(message.retryCount, 0)
        XCTAssertEqual(message.sendState, .queued)
    }

    /// setMessageStatusAfterAttempt (MessageSenderExtensions.kt:461-472): a
    /// pass that got another attachment up is progress and resets the
    /// count; one that got nothing up counts like any failure.
    func testAttachmentProgressResetsTheCount() throws {
        let (zinData, context, _) = try store()
        let message = try queued("draft-1", in: context)

        message.retryCount = 5
        zinData.settle(message, after: .attachmentsIncomplete(progressed: true))
        XCTAssertEqual(message.retryCount, 0)
        XCTAssertEqual(message.sendState, .queued)

        message.retryCount = ZinSettings.maxSendRetries
        zinData.settle(message, after: .attachmentsIncomplete(progressed: false))
        XCTAssertEqual(message.retryCount, ZinSettings.maxSendRetries + 1)
        XCTAssertEqual(message.sendState, .failed)
        XCTAssertNotNil(message.pendingRequest)
    }

    // MARK: - modifiedData (#282)

    /// MessageSenderExtensions.kt:362-370: the server's id replaces the
    /// message's, and modifiedData is put over its data top level only —
    /// replaced where the id is already there, added where it isn't, the
    /// rest untouched.
    func testConfirmedPostTakesTheServerIdAndAssignedValues() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)
        var res = Ams_Protos_PostMessageResponse()
        res.messageID = "srv-9"
        res.modifiedData.items = [wireItem(5, "SEQ-42"), wireItem(6, "D-7")]
        StubGateway.reply("pm", .status(200, try res.serializedData()))
        let message = try queued("draft-1", in: context, items: [messageItem(5, "pending"), messageItem(7, "kept")])
        let before = Date()

        await zinData.flushOutbox()?.value

        XCTAssertEqual(message.sendState, .sent)
        XCTAssertEqual(message.externalId, "srv-9")
        XCTAssertEqual(message.items.map(\.id), [5, 7, 6])
        XCTAssertEqual(value(message, 5), "SEQ-42")
        XCTAssertEqual(value(message, 6), "D-7")
        XCTAssertEqual(value(message, 7), "kept")
        // mm.update: the row re-renders, dated by the confirmed send.
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(message.lastUpdated), before)
    }

    /// The parser keeps what the guarded wire decoder keeps, and reports no
    /// id rather than an empty one when the server sent none.
    func testPostMessageResponseParsesModifiedData() throws {
        var res = Ams_Protos_PostMessageResponse()
        res.numericMessageID = 42
        var valueless = Ams_Protos_Data.Item()
        valueless.id = 9
        valueless.key = "k9"
        res.modifiedData.items = [wireItem(5, "SEQ-42"), valueless]

        let parsed = try XCTUnwrap(TranssendSwiftProtoIO.postMessageResponse(fromData: try res.serializedData()))
        XCTAssertNil(parsed.messageId)
        XCTAssertEqual(parsed.numericMessageId, 42)
        XCTAssertEqual(parsed.modifiedItems.map(\.id), [5])
        XCTAssertEqual(parsed.modifiedItems.first?.stringValue, "SEQ-42")

        let bare = try XCTUnwrap(TranssendSwiftProtoIO.postMessageResponse(fromData: Data()))
        XCTAssertNil(bare.messageId)
        XCTAssertTrue(bare.modifiedItems.isEmpty)
    }

    // MARK: - A message deleted mid-send

    /// Wait, on the main actor, until the stub has been asked for `code`.
    private func waitForRequest(_ code: String) async throws {
        for _ in 0..<500 where StubGateway.hits(code) == 0 {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(StubGateway.hits(code), 1)
    }

    /// Swiped away while its post was in flight: the pass leaves it deleted
    /// rather than reading it again, which traps, and goes on to the next.
    /// Android's mm.update of a deleted row changes nothing.
    func testMessageDeletedMidSendIsLeftAlone() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)
        var res = Ams_Protos_PostMessageResponse()
        res.messageID = "srv-1"
        // Merging these reads the message's items, which is what trapped.
        res.modifiedData.items = [wireItem(5, "SEQ-42")]
        StubGateway.reply("pm", .delayed(0.5, 200, try res.serializedData()))
        let doomed = try queued("draft-1", in: context, items: [messageItem(5, "pending")])
        let flush = try XCTUnwrap(zinData.flushOutbox())

        try await waitForRequest("pm")
        context.delete(doomed)
        try context.save()
        await flush.value

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinMessage>()), 0)
    }

    /// Reset Local Data during a pass: a batch delete leaves the instances
    /// looking attached, and saving a change to one traps — the one in
    /// flight and the ones still waiting their turn alike.
    func testResetMidSendDoesNotTouchTheDeletedMessages() async throws {
        stubGateway()
        let (zinData, context, _) = try store(signedIn: true)
        StubGateway.reply("pm", .delayed(0.5, 500, Data()))
        try queued("draft-1", in: context)
        try queued("draft-2", in: context)
        let flush = try XCTUnwrap(zinData.flushOutbox())

        try await waitForRequest("pm")
        XCTAssertNil(zinData.resetLocalData())
        await flush.value

        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinMessage>()), 0)
    }
}
