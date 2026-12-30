//
//  SyncOutboxTests.swift
//  TranssendTests
//
//  The outbox and sync between screens, against Android's AMSApplication
//  jobs, DownloadMessagesAction, MessageSenderExtensions and
//  MessageManager.save: the five-minute unsent-message flush and the
//  background runs, a cancelled task's open screen, answers that outlive
//  their session, messages an older build's partial send stranded, the
//  position each attempt posts from, and Auto Delete On Reply for a
//  partial send.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
import CoreLocation
@testable import Transsend

@MainActor
final class SyncOutboxTests: XCTestCase {

    // MARK: - Fixtures

    private var containers: [ModelContainer] = []
    private var suite: UserDefaults!
    private var suiteName = ""
    private var savedStore: UserDefaults = .standard

    override func setUp() async throws {
        try await super.setUp()
        // Every setting read goes through ZinSettings; nothing ages out
        // underneath these unless a test says so.
        suiteName = "SyncOutboxTests-\(UUID().uuidString)"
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

    private func yellowCard(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> Ams_Protos_Template {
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

    /// A ZinData on its own in-memory store holding the Yellow Card.
    private func store(signedIn: Bool = true,
                       _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> (ZinData, ModelContext, Ams_Protos_Template) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        let pb = try yellowCard(edit)
        context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                   sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                   longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = signedIn
        zinData.modelContext = context
        return (zinData, context, pb)
    }

    /// A full send waiting in the outbox with the request a Send builds, the
    /// position the device had then in it.
    @discardableResult
    private func queued(_ externalId: String, template: Int64, at location: CLLocation?,
                        in context: ModelContext) throws -> ZinMessage {
        let m = ZinMessage(externalId: externalId, numericTemplateId: template, token: "tok-\(externalId)", status: .newMessage)
        m.pendingRequest = try XCTUnwrap(TranssendSwiftProtoIO.postMessageRequest(
            forMessage: m, withAttachments: [], withLocation: location,
            inS3Region: "us-east-1", inS3Bucket: "ioamsattachments"))
        m.pendingFullSend = true
        m.sendState = .queued
        context.insert(m)
        try context.save()
        return m
    }

    @discardableResult
    private func stored(_ externalId: String, template: Int64, in context: ModelContext,
                        _ configure: (ZinMessage) -> Void = { _ in }) -> ZinMessage {
        let m = ZinMessage(externalId: externalId, numericTemplateId: template, token: "tok-\(externalId)", status: .newMessage)
        configure(m)
        context.insert(m)
        return m
    }

    private func messages(_ context: ModelContext) throws -> [ZinMessage] {
        try context.fetch(FetchDescriptor<ZinMessage>())
    }

    private func postedMessages() throws -> [Ams_Protos_Message] {
        try StubGateway.bodies("pm").map { try Ams_Protos_PostMessageRequest(serializedBytes: $0).message }
    }

    private func waitForRequest(_ code: String, count: Int = 1) async throws {
        for _ in 0..<500 where StubGateway.hits(code) < count {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(StubGateway.hits(code), count)
    }

    /// The owner of the data on this device (claimSession), put back after
    /// the test: it lives in the app's own defaults.
    private func keepDataOwner() {
        let key = "DataOwnerDeviceId"
        let saved = UserDefaults.standard.object(forKey: key)
        addTeardownBlock {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    private func downloadResponse(_ externalId: String, template: Int64) throws -> Data {
        var m = Ams_Protos_Message()
        m.externalID = externalId
        m.numericTemplateID = template
        m.token = "job-\(externalId)"
        var res = Ams_Protos_DownloadMessagesResponse()
        res.messages = [m]
        return try res.serializedData()
    }

    // MARK: - The unsent-message clock (F4)

    /// AMSApplication.scheduleUnsentMsgsJob (:204-234): every five minutes,
    /// whatever the sync settings. Here only while someone is signed in,
    /// and only once the app has armed it.
    func testTheUnsentClockRunsOnlyWhileSignedIn() throws {
        suite.set(false, forKey: SystemEnums.Settings.Key.automaticSync)
        let zinData = ZinData()
        zinData.isNowLogIn = true
        XCTAssertNil(zinData.unsentMessagesClock, "a ZinData the app hasn't armed runs none")

        zinData.startUnsentMessagesClock()
        let clock = try XCTUnwrap(zinData.unsentMessagesClock, "independent of Automatic Syncing")
        XCTAssertEqual(clock.timeInterval, 300)
        XCTAssertTrue(clock.isValid)

        zinData.isNowLogIn = false
        XCTAssertNil(zinData.unsentMessagesClock)
        XCTAssertFalse(clock.isValid)

        zinData.isNowLogIn = true
        XCTAssertNotNil(zinData.unsentMessagesClock, "signing in again starts it again")
        zinData.isNowLogIn = false
    }

    /// Each tick is processUnsentMessages: a message the server refused
    /// goes again without waiting for anything else.
    func testATickOfTheClockSendsTheQueue() async throws {
        let (zinData, context, pb) = try store()
        StubGateway.reply("pm", .status(200, Data()))
        let message = try queued("m1", template: pb.externalNumericID, at: nil, in: context)
        zinData.startUnsentMessagesClock()
        defer { zinData.isNowLogIn = false }

        zinData.unsentMessagesClock?.fire()
        try await waitForRequest("pm")
        for _ in 0..<200 where message.sendState != .sent {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(message.sendState, .sent)
    }

    // MARK: - In the background (F4)

    /// What is asked of BGTaskScheduler: the flush at Android's five
    /// minutes, the poll at the Sync Interval while Automatic Syncing is on
    /// (schedulePollingJob cancels its work when it is off), nothing at all
    /// while signed out.
    func testBackgroundRequestsFollowTheSettings() throws {
        suite.set(true, forKey: SystemEnums.Settings.Key.automaticSync)
        suite.set(20, forKey: SystemEnums.Settings.Key.syncInterval)

        let flush = try XCTUnwrap(ZinBackgroundSync.nextRequest(for: ZinBackgroundSync.unsentMessages, signedIn: true))
        XCTAssertEqual(flush.identifier, "com.exodesk.transsend.Transsend.unsentMessages")
        XCTAssertEqual(try XCTUnwrap(flush.earliestBeginDate).timeIntervalSinceNow, 300, accuracy: 5)
        let poll = try XCTUnwrap(ZinBackgroundSync.nextRequest(for: ZinBackgroundSync.pollingSync, signedIn: true))
        XCTAssertEqual(try XCTUnwrap(poll.earliestBeginDate).timeIntervalSinceNow, 20 * 60, accuracy: 5)

        // getPollingInterval's floor.
        suite.set(5, forKey: SystemEnums.Settings.Key.syncInterval)
        let floored = try XCTUnwrap(ZinBackgroundSync.nextRequest(for: ZinBackgroundSync.pollingSync, signedIn: true))
        XCTAssertEqual(try XCTUnwrap(floored.earliestBeginDate).timeIntervalSinceNow, 15 * 60, accuracy: 5)

        suite.set(false, forKey: SystemEnums.Settings.Key.automaticSync)
        XCTAssertNil(ZinBackgroundSync.nextRequest(for: ZinBackgroundSync.pollingSync, signedIn: true))
        XCTAssertNotNil(ZinBackgroundSync.nextRequest(for: ZinBackgroundSync.unsentMessages, signedIn: true),
                        "the flush doesn't depend on it")

        XCTAssertNil(ZinBackgroundSync.nextRequest(for: ZinBackgroundSync.unsentMessages, signedIn: false))
    }

    /// How a run starts. Signed in and unlocked: work, and the next run
    /// asked for. Signed out: neither. Locked, the keychain can't say who
    /// is signed in: no work — no request could be signed — but the next
    /// run is still asked for, where reading the lock as a sign-out would
    /// withdraw it for a user who never signed out.
    func testARunStartsOnlyUnlockedAndKeepsItsScheduleWhileLocked() throws {
        let zinData = ZinData()
        zinData.isNowLogIn = true
        let signedIn = ZinBackgroundSync.start(ZinBackgroundSync.unsentMessages, zinData: zinData)
        XCTAssertTrue(signedIn.work === zinData)
        XCTAssertNotNil(signedIn.next)

        zinData.deviceUnlocked = { false }
        let locked = ZinBackgroundSync.start(ZinBackgroundSync.unsentMessages, zinData: zinData)
        XCTAssertNil(locked.work)
        XCTAssertEqual(locked.next?.identifier, ZinBackgroundSync.unsentMessages)

        zinData.deviceUnlocked = { true }
        zinData.isNowLogIn = false
        let signedOut = ZinBackgroundSync.start(ZinBackgroundSync.unsentMessages, zinData: zinData)
        XCTAssertNil(signedOut.work)
        XCTAssertNil(signedOut.next, "withdrawn")
        XCTAssertNil(ZinBackgroundSync.start(ZinBackgroundSync.unsentMessages, zinData: nil).next)
    }

    /// A launch while the device was locked reads no sign-in from the
    /// keychain. Unlocked, the next run reads it again and works; a
    /// sign-out in this process is never undone that way.
    func testASignInTheLockHidAtLaunchIsReadOnceUnlocked() throws {
        let launchedLocked = ZinData()
        try XCTSkipIf(launchedLocked.isNowLogIn, "the simulator's app is signed in, so no launch here reads as signed out")
        launchedLocked.keychainHoldsSignIn = { true }
        let run = ZinBackgroundSync.start(ZinBackgroundSync.unsentMessages, zinData: launchedLocked)
        XCTAssertTrue(run.work === launchedLocked)
        XCTAssertTrue(launchedLocked.isNowLogIn)
        XCTAssertNotNil(run.next)
        launchedLocked.isNowLogIn = false

        let signedOut = ZinData()
        signedOut.isNowLogIn = false
        signedOut.keychainHoldsSignIn = { true }
        signedOut.recheckSignIn()
        XCTAssertFalse(signedOut.isNowLogIn)
    }

    /// Locked, the gateway refuses an unsigned post, so nothing is sent and
    /// no attempt spent; unlocked, the queue goes.
    func testALockedDeviceSendsNothingAndSpendsNoAttempt() async throws {
        let (zinData, context, pb) = try store()
        StubGateway.reply("pm", .status(200, Data()))
        let message = try queued("m1", template: pb.externalNumericID, at: nil, in: context)
        zinData.deviceUnlocked = { false }

        XCTAssertNil(zinData.flushOutbox())
        await ZinBackgroundSync.perform(ZinBackgroundSync.unsentMessages, zinData: zinData)
        XCTAssertEqual(StubGateway.hits("pm"), 0)
        XCTAssertEqual(message.sendState, .queued)
        XCTAssertEqual(message.retryCount, 0)

        zinData.deviceUnlocked = { true }
        await zinData.flushOutbox()?.value
        XCTAssertEqual(message.sendState, .sent)
    }

    /// A pass the device locks during stops there: the rest would each be
    /// refused and spend an attempt.
    func testAPassStopsWhenTheDeviceLocks() async throws {
        let (zinData, context, pb) = try store()
        StubGateway.reply("pm", .delayed(0.5, 200, Data()))
        let first = try queued("m1", template: pb.externalNumericID, at: nil, in: context)
        let second = try queued("m2", template: pb.externalNumericID, at: nil, in: context)
        let flush = try XCTUnwrap(zinData.flushOutbox())
        try await waitForRequest("pm")
        zinData.deviceUnlocked = { false }
        await flush.value

        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(Set([first.sendState, second.sendState]), [.sent, .queued])
        XCTAssertEqual(first.retryCount + second.retryCount, 0)
    }

    /// A run: the flush sends the queue; the poll downloads messages then
    /// lists (AMSPolllingSyncWorker.doWork), only while Automatic Syncing is
    /// on; neither does anything signed out.
    func testBackgroundRunsFlushAndPoll() async throws {
        let (zinData, context, pb) = try store()
        StubGateway.reply("pm", .status(200, Data()))
        StubGateway.reply("dl", .status(200, Data()))
        StubGateway.reply("ld", .status(200, Data()))
        let message = try queued("m1", template: pb.externalNumericID, at: nil, in: context)

        await ZinBackgroundSync.perform(ZinBackgroundSync.unsentMessages, zinData: zinData)
        XCTAssertEqual(message.sendState, .sent)
        XCTAssertEqual(StubGateway.hits("dl"), 0)

        suite.set(false, forKey: SystemEnums.Settings.Key.automaticSync)
        await ZinBackgroundSync.perform(ZinBackgroundSync.pollingSync, zinData: zinData)
        XCTAssertEqual(StubGateway.hits("dl") + StubGateway.hits("ld"), 0)

        suite.set(true, forKey: SystemEnums.Settings.Key.automaticSync)
        await ZinBackgroundSync.perform(ZinBackgroundSync.pollingSync, zinData: zinData)
        XCTAssertEqual(StubGateway.hits("dl"), 1)
        XCTAssertEqual(StubGateway.hits("ld"), 1)

        zinData.isNowLogIn = false
        try queued("m2", template: pb.externalNumericID, at: nil, in: context)
        await ZinBackgroundSync.perform(ZinBackgroundSync.unsentMessages, zinData: zinData)
        await ZinBackgroundSync.perform(ZinBackgroundSync.pollingSync, zinData: zinData)
        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(StubGateway.hits("dl"), 1)
    }

    /// BGTaskScheduler traps on registering an identifier Info.plist doesn't
    /// permit, and runs no app refresh without the fetch mode.
    func testTheBackgroundTasksArePermitted() throws {
        let permitted = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])
        XCTAssertTrue(permitted.contains(SystemEnums.BackgroundSync.unsentMessagesTask))
        XCTAssertTrue(permitted.contains(SystemEnums.BackgroundSync.pollingSyncTask))
        let modes = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])
        XCTAssertTrue(modes.contains("fetch"))
        XCTAssertTrue(modes.contains("remote-notification"))
    }

    /// The app hands ZinData its container's main context as it starts, for
    /// a background launch with no screen; RootView later hands it the
    /// environment's, which must be the same one.
    func testTheEnvironmentsContextIsTheContainersMainOne() throws {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        var seen: ModelContext?
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ContextProbe { seen = $0 }.modelContainer(container))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertTrue(try XCTUnwrap(seen) === container.mainContext)
    }

    // MARK: - Answers that outlive their session (F12)

    /// A download in flight across Reset Local Data (and so across a
    /// different identity's sign-in, which resets) stores nothing of the
    /// session that asked. The same download, left alone, stores its task.
    func testMessagesAnsweredAfterAResetAreNotStored() async throws {
        let (zinData, context, pb) = try store()
        StubGateway.reply("dl", .delayed(0.5, 200, try downloadResponse("srv-1", template: pb.externalNumericID)))
        let control = await zinData.getMessages()
        XCTAssertNil(control)
        XCTAssertEqual(try messages(context).map(\.externalId), ["srv-1"])

        StubGateway.reset()
        StubGateway.reply("dl", .delayed(0.5, 200, try downloadResponse("srv-2", template: pb.externalNumericID)))
        let download = Task { await zinData.getMessages() }
        try await waitForRequest("dl")
        XCTAssertNil(zinData.resetLocalData())
        let error = await download.value
        XCTAssertNil(error, "nothing to tell whoever is here now")
        XCTAssertTrue(try messages(context).isEmpty)
    }

    /// Templates, lists and views asked for before another user signed in
    /// don't become that user's.
    func testCatalogueAnsweredAfterAnotherUserSignsInIsNotStored() async throws {
        keepDataOwner()
        UserDefaults.standard.set("previous-user", forKey: "DataOwnerDeviceId")
        let (zinData, context, pb) = try store()
        var templates = Ams_Protos_TemplateDownloadResponse()
        templates.templates = [pb]
        var list = Ams_Protos_List()
        list.externalID = "list-2"
        list.externalNumericID = 8
        list.name = "Trucks"
        var lists = Ams_Protos_ListDownloadResponse()
        lists.lists = [list]
        var view = Ams_Protos_MessageView()
        view.externalID = "mv-2"
        view.name = "Closed"
        var config = Ams_Protos_ConfigResponse()
        config.messageView = [view]
        StubGateway.reply("tg", .delayed(0.5, 200, try templates.serializedData()))
        StubGateway.reply("ld", .delayed(0.5, 200, try lists.serializedData()))
        StubGateway.reply("cg", .delayed(0.5, 200, try config.serializedData()))

        let sync = Task { () -> [String?] in
            async let t = zinData.getTemplates()
            async let l = zinData.getLists()
            async let c = zinData.getConfig()
            return await [t, l, c]
        }
        try await waitForRequest("tg")
        try await waitForRequest("ld")
        try await waitForRequest("cg")
        zinData.claimSession(deviceKey: "next-user")
        let errors = await sync.value
        XCTAssertEqual(errors, [nil, nil, nil])

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinTemplate>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinList>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinMessageView>()), 0)
    }

    /// A sign-out while a download is in flight: what it brings is the
    /// data's owner's, kept as logout keeps the rest — the gateway has
    /// marked those messages delivered, so dropped they would be gone for
    /// good. Skipped when the simulator's app is signed in: logout() clears
    /// the keychain it shares.
    func testMessagesAnsweredAfterSignOutAreKeptForTheirOwner() async throws {
        try XCTSkipIf(ZinData().isNowLogIn, "the simulator's app is signed in, and logout() would sign it out")
        let savedName = UserDefaults.standard.object(forKey: "Username")
        defer {
            if let savedName { UserDefaults.standard.set(savedName, forKey: "Username") }
        }
        let (zinData, context, pb) = try store()
        StubGateway.reply("dl", .delayed(0.5, 200, try downloadResponse("srv-1", template: pb.externalNumericID)))
        let download = Task { await zinData.getMessages() }
        try await waitForRequest("dl")
        zinData.logout()
        let error = await download.value
        XCTAssertNil(error)
        XCTAssertEqual(try messages(context).map(\.externalId), ["srv-1"])
    }

    /// The same identity signing in again while downloads are in flight
    /// keeps its data, and what those downloads bring with it.
    func testAnswersAcrossTheSameUsersSignInAreKept() async throws {
        keepDataOwner()
        UserDefaults.standard.set("same-user", forKey: "DataOwnerDeviceId")
        let (zinData, context, pb) = try store()
        var templates = Ams_Protos_TemplateDownloadResponse()
        templates.templates = [pb]
        StubGateway.reply("tg", .delayed(0.5, 200, try templates.serializedData()))
        StubGateway.reply("dl", .delayed(0.5, 200, try downloadResponse("srv-1", template: pb.externalNumericID)))

        let sync = Task { () -> [String?] in
            async let t = zinData.getTemplates()
            async let m = zinData.getMessages()
            return await [t, m]
        }
        try await waitForRequest("tg")
        try await waitForRequest("dl")
        zinData.claimSession(deviceKey: "same-user")
        let errors = await sync.value
        XCTAssertEqual(errors, [nil, nil])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ZinTemplate>()), 1)
        XCTAssertEqual(try messages(context).map(\.externalId), ["srv-1"])
    }

    /// A send in flight across the same identity signing in again is
    /// settled, and the pass goes on to the rest: the queue is that user's.
    func testASendAcrossTheSameUsersSignInIsSettledAndThePassGoesOn() async throws {
        keepDataOwner()
        UserDefaults.standard.set("same-user", forKey: "DataOwnerDeviceId")
        let (zinData, context, pb) = try store()
        StubGateway.reply("pm", .delayed(0.5, 200, Data()))
        let first = try queued("m1", template: pb.externalNumericID, at: nil, in: context)
        let second = try queued("m2", template: pb.externalNumericID, at: nil, in: context)
        let flush = try XCTUnwrap(zinData.flushOutbox())

        try await waitForRequest("pm")
        zinData.claimSession(deviceKey: "same-user")
        await flush.value

        XCTAssertEqual(StubGateway.hits("pm"), 2)
        XCTAssertEqual([first.sendState, second.sendState], [.sent, .sent])
    }

    /// A reset while a send is in flight: the message it was sending is
    /// gone and is left alone — reading it would trap — and the pass sends
    /// nothing more.
    func testASendAcrossAResetStopsThePass() async throws {
        let (zinData, context, pb) = try store()
        StubGateway.reply("pm", .delayed(0.5, 200, Data()))
        try queued("m1", template: pb.externalNumericID, at: nil, in: context)
        try queued("m2", template: pb.externalNumericID, at: nil, in: context)
        let flush = try XCTUnwrap(zinData.flushOutbox())

        try await waitForRequest("pm")
        XCTAssertNil(zinData.resetLocalData())
        await flush.value

        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertTrue(try messages(context).isEmpty)
    }

    // MARK: - A cancelled task on screen (F11)

    // ReceivedMessagesTests.testCancellingTheTaskOnScreenLeavesTheScreensAlone
    // drives the screens.

    // MARK: - Partial sends an older build stranded (F32)

    /// Rows an older build's partial send left `.sent` without being fully
    /// sent go back to what Android's untouched original is: a draft to
    /// finish and Send, or the received task its Reply answers. Partial
    /// copies, full sends and everything else stay; once only.
    func testPartiallySentMessagesAreRestoredOnceOnDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: dir.appendingPathComponent("t.store")))
        let defaultsName = "SyncOutboxTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let context = container.mainContext
        let pb = try yellowCard { $0.settings.replyAllowed = true }

        // Composed here in 2.03 and partly sent: the send stamped its status,
        // and it has no token.
        let composed = ZinMessage(externalId: "srv-9", numericTemplateId: pb.externalNumericID, token: "", status: .deliveredToDevice)
        composed.sendState = .sent
        // Downloaded on 2.03 — its own id stamped as its reply link, no
        // `incoming` — then partly sent, under the id the post was given.
        let received = stored("srv-task", template: pb.externalNumericID, in: context) {
            $0.replyToId = "task"
            $0.status = .deliveredToDevice
            $0.openedDate = Date()
            $0.sendState = .sent
        }
        context.insert(composed)
        let copy = stored("copy", template: pb.externalNumericID, in: context) { $0.isPartialCopy = true; $0.sendState = .sent }
        let done = stored("done", template: pb.externalNumericID, in: context) { $0.sendState = .sent; $0.fullySent = true }
        let failed = stored("failed", template: pb.externalNumericID, in: context) { $0.sendState = .failed; $0.retryCount = 11 }
        try context.save()

        // In the app's order.
        ZinStore.markLegacyIncoming(in: container, defaults: defaults)
        ZinStore.restorePartiallySentMessages(in: container, defaults: defaults)

        XCTAssertEqual(composed.sendState, .none)
        XCTAssertFalse(composed.incoming, "still the user's own, not taken for a received task")
        XCTAssertEqual(received.sendState, .none)
        XCTAssertTrue(received.incoming)
        XCTAssertEqual(received.externalId, "task", "the task's own id again")
        XCTAssertEqual(received.replyToId, "")
        XCTAssertEqual(copy.sendState, .sent)
        XCTAssertEqual(done.sendState, .sent)
        XCTAssertEqual(failed.sendState, .failed)

        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: try pb.serializedData()))
        template.adoptStatus(of: composed)
        XCTAssertEqual(template.androidStatus, .draft)
        XCTAssertTrue(template.messageEditable)
        let draftActions = ZinMessageSend.MessageActions(form: template, message: composed, card: try XCTUnwrap(template.rootCard()))
        XCTAssertTrue(draftActions.send, "Send is offered again")
        XCTAssertEqual(MessageStatusIcon.kind(for: composed), .draft)

        let task = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: try pb.serializedData()))
        task.adoptStatus(of: received)
        XCTAssertEqual(task.androidStatus, .in)
        XCTAssertFalse(task.messageEditable)
        XCTAssertTrue(ZinMessageSend.MessageActions(form: task, message: received, card: try XCTUnwrap(task.rootCard())).reply)

        // Once.
        let later = stored("later", template: pb.externalNumericID, in: context) { $0.sendState = .sent }
        try context.save()
        ZinStore.restorePartiallySentMessages(in: container, defaults: defaults)
        XCTAssertEqual(later.sendState, .sent)
    }

    /// As the legacy pass: the in-memory fallback is thrown away at quit.
    func testThePartialSendPassLeavesTheInMemoryFallbackAlone() throws {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let defaultsName = "SyncOutboxTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let m = ZinMessage(externalId: "srv-9", numericTemplateId: 1, token: "", status: .deliveredToDevice)
        m.sendState = .sent
        container.mainContext.insert(m)
        try container.mainContext.save()

        ZinStore.restorePartiallySentMessages(in: container, defaults: defaults)
        XCTAssertEqual(m.sendState, .sent)
        XCTAssertFalse(defaults.bool(forKey: "PartialSendsRestored"))
    }

    // MARK: - Where each attempt posts from (S14)

    /// captureLocation (MessageSenderExtensions.kt:348, 407-434) reads the
    /// last location on every attempt: a queued message goes with where it
    /// was finally sent, and what is stored stays as queued.
    func testEachAttemptPostsFromWhereTheDeviceIsThen() async throws {
        let (zinData, context, pb) = try store { $0.settings.captureLocation = true }
        let tapped = CLLocation(latitude: -36.8, longitude: 174.7)
        var now: CLLocation? = CLLocation(coordinate: CLLocationCoordinate2D(latitude: -41.2, longitude: 174.8), altitude: 12,
                                          horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: Date())
        zinData.sendLocation = { now }
        let message = try queued("m1", template: pb.externalNumericID, at: tapped, in: context)

        StubGateway.reply("pm", .status(500, Data()))
        await zinData.flushOutbox()?.value
        let stored = try Ams_Protos_PostMessageRequest(serializedBytes: try XCTUnwrap(message.pendingRequest)).message
        XCTAssertEqual(stored.latitude, -36.8, "the queued request is left as it was")

        now = CLLocation(latitude: -43.5, longitude: 172.6)
        StubGateway.reply("pm", .status(200, Data()))
        await zinData.flushOutbox()?.value

        let posted = try postedMessages()
        XCTAssertEqual(posted.map(\.latitude), [-41.2, -43.5])
        XCTAssertEqual(posted.map(\.longitude), [174.8, 172.6])
        XCTAssertEqual(posted.first?.altitude, 12)
        XCTAssertEqual(message.sendState, .sent)
    }

    /// No fix now: the one taken as the message was queued goes, the last
    /// position the device had for it.
    func testWithNoFixNowTheQueuedPositionGoes() async throws {
        let (zinData, context, pb) = try store { $0.settings.captureLocation = true }
        zinData.sendLocation = { nil }
        try queued("m1", template: pb.externalNumericID, at: CLLocation(latitude: -36.8, longitude: 174.7), in: context)
        StubGateway.reply("pm", .status(200, Data()))
        await zinData.flushOutbox()?.value

        let posted = try XCTUnwrap(try postedMessages().first)
        XCTAssertEqual(posted.latitude, -36.8)
        XCTAssertEqual(posted.longitude, 174.7)
    }

    /// The template read at the attempt, as `msg.template.isCaptureLocation`
    /// is: one that no longer asks for a position sends none. One gone from
    /// the device leaves the request as it was queued.
    func testTheTemplateAsItStandsDecides() async throws {
        let (zinData, context, pb) = try store { $0.settings.captureLocation = false }
        zinData.sendLocation = { CLLocation(latitude: -41.2, longitude: 174.8) }
        try queued("m1", template: pb.externalNumericID, at: CLLocation(latitude: -36.8, longitude: 174.7), in: context)
        StubGateway.reply("pm", .status(200, Data()))
        await zinData.flushOutbox()?.value
        let plain = try XCTUnwrap(try postedMessages().first)
        XCTAssertFalse(plain.hasLatitude)
        XCTAssertFalse(plain.hasLongitude)
        XCTAssertFalse(plain.hasAltitude)

        StubGateway.reset()
        StubGateway.reply("pm", .status(200, Data()))
        try queued("m2", template: 999_999, at: CLLocation(latitude: -36.8, longitude: 174.7), in: context)
        await zinData.flushOutbox()?.value
        let orphan = try XCTUnwrap(try postedMessages().first)
        XCTAssertEqual(orphan.latitude, -36.8)
    }

    // MARK: - Auto Delete On Reply for a partial send (S16)

    /// MessageManager.save (:473-479): any message with a reply link saved
    /// SENT takes the task it replied to, a partial send's copy included.
    /// The reply draft, holding the task's data, stays; a copy still queued
    /// takes nothing.
    func testAPartialSendFromAReplyTakesTheTask() throws {
        let (zinData, context, pb) = try store { $0.settings.autoDeleteReply = true }
        let tid = pb.externalNumericID
        stored("task", template: tid, in: context) { $0.incoming = true; $0.openedDate = Date() }
        stored("reply", template: tid, in: context) { $0.replyToId = "task" }
        let copy = stored("copy", template: tid, in: context) { $0.isPartialCopy = true; $0.replyToId = "task"; $0.sendState = .queued }
        try context.save()

        zinData.purgeCompletedMessages()
        XCTAssertEqual(Set(try messages(context).map(\.externalId)), ["task", "reply", "copy"], "not until the server has it")

        copy.sendState = .sent
        try context.save()
        zinData.purgeCompletedMessages()
        XCTAssertEqual(try messages(context).map(\.externalId), ["reply"])
    }

    /// Without the template's flag, nothing is taken; a full send still is.
    func testOnlyAnAutoDeleteTemplateTakesTheTask() throws {
        let (zinData, context, pb) = try store { $0.settings.autoDeleteReply = false }
        let tid = pb.externalNumericID
        stored("task", template: tid, in: context) { $0.incoming = true }
        stored("copy", template: tid, in: context) { $0.isPartialCopy = true; $0.replyToId = "task"; $0.sendState = .sent }
        stored("reply", template: tid, in: context) { $0.replyToId = "task"; $0.sendState = .sent; $0.fullySent = true }
        try context.save()
        zinData.purgeCompletedMessages()
        XCTAssertEqual(Set(try messages(context).map(\.externalId)), ["task", "reply"], "the delivered copy goes, as any does")

        let (auto, autoContext, autoPb) = try store { $0.settings.autoDeleteReply = true }
        stored("task", template: autoPb.externalNumericID, in: autoContext) { $0.incoming = true }
        stored("reply", template: autoPb.externalNumericID, in: autoContext) {
            $0.replyToId = "task"; $0.sendState = .sent; $0.fullySent = true
        }
        try autoContext.save()
        auto.purgeCompletedMessages()
        XCTAssertEqual(try messages(autoContext).map(\.externalId), ["reply"])
    }

    /// A task a screen is showing goes once the screen lets go — the copy
    /// that named it is purged in the same sweep, so no later one would find
    /// it — and is as good as gone meanwhile.
    func testAnAnsweredTaskOnScreenGoesWhenTheScreenLetsGo() throws {
        let (zinData, context, pb) = try store { $0.settings.autoDeleteReply = true }
        let tid = pb.externalNumericID
        let task = stored("task", template: tid, in: context) { $0.incoming = true }
        stored("copy", template: tid, in: context) { $0.isPartialCopy = true; $0.replyToId = "task"; $0.sendState = .sent }
        try context.save()
        zinData.beginDisplaying(task)

        zinData.purgeCompletedMessages()
        XCTAssertEqual(try messages(context).map(\.externalId), ["task"])
        XCTAssertTrue(zinData.isAwaitingDeletion(task))
        XCTAssertTrue(task.cancelled, "stored, so a purge takes it if the app is killed first")
        XCTAssertNil(zinData.incomingMessage(withToken: "tok-task"), "an UPDATE can't reach it")

        zinData.endDisplaying(task)
        XCTAssertTrue(try messages(context).isEmpty)
    }
}

/// Reports the model context its environment holds.
private struct ContextProbe: View {
    @Environment(\.modelContext) private var context
    let seen: (ModelContext) -> Void

    var body: some View {
        Text("probe").onAppear { seen(context) }
    }
}
