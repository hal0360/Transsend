//
//  AutoSaveSettingsTests.swift
//  TranssendTests
//
//  Leaving and auto-saving a message as Android's EditMessage does — the
//  change baseline, the two-minute clock, the draft saved whenever the form
//  is covered or backgrounded, and nothing saved when a list-card entry is
//  opened — plus one default per setting, a managed configuration read
//  before the preference, and the template list grouped by tag.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class AutoSaveSettingsTests: XCTestCase {

    // MARK: - Fixtures and builders

    private nonisolated static let noteId: Int32 = 9701
    private nonisolated static let plateId: Int32 = 9702
    private nonisolated static let entryNoteId: Int32 = 9711
    private nonisolated static let rootNumericId: Int64 = 7070
    private nonisolated static let childNumericId: Int64 = 7071

    private var suite: UserDefaults!
    private var suiteName = ""
    private var savedStore: UserDefaults = .standard
    private var containers: [ModelContainer] = []

    override func setUp() async throws {
        try await super.setUp()
        // Every setting read goes through ZinSettings, so a suite of the
        // test's own stands in for the device's preferences.
        suiteName = "AutoSaveSettingsTests-\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
        savedStore = ZinSettings.store
        ZinSettings.store = suite
    }

    override func tearDown() async throws {
        ZinSettings.store = savedStore
        suite.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    private func managed(_ config: [String: Any]) {
        suite.set(config, forKey: SystemEnums.Settings.managedConfigurationKey)
    }

    private func store() throws -> (ZinData, ModelContext) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = container.mainContext
        return (zinData, container.mainContext)
    }

    private func textField(_ id: Int32, _ label: String) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = .singleLine
        return f
    }

    private func rootProto() -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = "Auto Save"
        pb.externalID = "as-root"
        pb.externalNumericID = Self.rootNumericId
        pb.root = true
        var card = Ams_Protos_Template.FormCard()
        card.name = "Main"
        card.root = true
        card.externalID = 1
        card.showSendCommand = true
        card.textFields = [textField(Self.noteId, "Note"), textField(Self.plateId, "Plate")]
        pb.formCards = [card]
        return pb
    }

    private func rootTemplate() throws -> AMSTemplate {
        try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: rootProto().serializedData()))
    }

    /// A child template, as a list-card entry's.
    private func entryTemplate(parent: AMSTemplate) throws -> AMSTemplate {
        var pb = Ams_Protos_Template()
        pb.name = "Entry"
        pb.externalID = "as-child"
        pb.externalNumericID = Self.childNumericId
        pb.root = false
        var card = Ams_Protos_Template.FormCard()
        card.name = "Entry"
        card.root = true
        card.externalID = 1
        card.textFields = [textField(Self.entryNoteId, "EntryNote")]
        pb.formCards = [card]
        let entry = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        entry.prepareAsNewEntry(of: parent, zinData: nil)
        return entry
    }

    private func text(_ template: AMSTemplate, _ id: Int32) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? AMSTextField)
    }

    /// A new message as composing opens it: loaded, then its card built.
    private func composed(_ template: AMSTemplate, zinData: ZinData) -> ZinMessage {
        template.creation = .compose
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: Self.rootNumericId,
                                 token: "tok", status: .newMessage)
        _ = template.load(message, zinData: zinData)
        template.owningMessage = message
        return message
    }

    private func render(_ template: AMSTemplate) throws {
        let card = try XCTUnwrap(template.rootCard())
        template.onCardRendered(card, editable: template.messageEditable, zinData: nil)
    }

    /// A stored draft reopened as the form opens it: a template of its own,
    /// loaded, the session begun, then the card built.
    private func reopen(_ message: ZinMessage, zinData: ZinData) throws -> (AMSTemplate, ZinOpenMessage) {
        let template = try rootTemplate()
        _ = template.load(message, zinData: zinData)
        template.owningMessage = message
        let open = ZinOpenMessage()
        open.begin(template: template, message: message, zinData: zinData)
        try render(template)
        return (template, open)
    }

    private func draft(zinData: ZinData, note: String = "first") throws -> ZinMessage {
        let template = try rootTemplate()
        let message = composed(template, zinData: zinData)
        try render(template)
        try text(template, Self.noteId).stringValue = note
        ZinMessageSend.saveDraft(root: template, message: message, zinData: zinData)
        return message
    }

    private func stored(_ id: Int32, in message: ZinMessage) -> String? {
        message.items.first { $0.id == id }?.stringValue
    }

    // MARK: - One default per setting (#268, #276, #277)

    func testEachSettingHasAndroidsDefaultUntilSet() {
        XCTAssertFalse(ZinSettings.autoSave, "off in code until Settings is first shown")
        XCTAssertTrue(ZinSettings.autoDelete)
        XCTAssertTrue(ZinSettings.automaticSync, "Android polls by default")
        XCTAssertEqual(ZinSettings.syncIntervalMinutes, 30)
        XCTAssertEqual(ZinSettings.messageLimit, "100", "strings.xml:82, not 500")
        XCTAssertFalse(ZinSettings.debugLogging, "HTTP debug logs stay off Loggly")
        XCTAssertFalse(ZinSettings.httpLogging)
        XCTAssertTrue(ZinSettings.remoteLogging)
        XCTAssertEqual(ZinSettings.autoDeleteType, 1)
        XCTAssertEqual(ZinSettings.expiryDays, 30)
        XCTAssertEqual(ZinSettings.compressPercent, 75)
        XCTAssertEqual(ZinUrl.gatewayURL(ZinUrl.DL), "https://" + SystemEnums.API.baseURLGlobalstr + ":443/g2/dl")
    }

    func testTheFirstVisitToSettingsTurnsAutoSaveOnAndAutoDeleteOff() {
        ZinSettings.applyFirstVisitDefaults()
        XCTAssertTrue(ZinSettings.autoSave)
        XCTAssertFalse(ZinSettings.autoDelete)
        XCTAssertEqual(suite.object(forKey: SystemEnums.Settings.Key.autoSave) as? Bool, true)
    }

    func testTheFirstVisitLeavesAChoiceAlreadyMade() {
        suite.set(false, forKey: SystemEnums.Settings.Key.autoSave)
        suite.set(true, forKey: SystemEnums.Settings.Key.autoDelete)
        ZinSettings.applyFirstVisitDefaults()
        XCTAssertFalse(ZinSettings.autoSave)
        XCTAssertTrue(ZinSettings.autoDelete)
    }

    func testAPreferenceSetByLaunchArgumentReadsAsAppStorageReadsIt() {
        // A launch argument lands as text: "YES", "60".
        suite.set("YES", forKey: SystemEnums.Settings.Key.autoSave)
        suite.set("60", forKey: SystemEnums.Settings.Key.syncInterval)
        XCTAssertTrue(ZinSettings.autoSave)
        XCTAssertEqual(ZinSettings.syncIntervalMinutes, 60)
    }

    // MARK: - Managed configuration (#275)

    func testAManagedConfigurationIsReadBeforeThePreference() {
        suite.set(false, forKey: SystemEnums.Settings.Key.autoSave)
        suite.set("user.example", forKey: SystemEnums.Settings.Key.hostname)
        suite.set(true, forKey: SystemEnums.Settings.Key.automaticSync)
        managed([
            "AMSAutoSave": true,
            "AMSGatewayHost": " mdm.example ",
            "AMSGatewayPort": 8443,
            "AMSGatewaySSL": false,
            "AMSSync": false,
            "AMSSyncInterval": 5,
            "AMSAutoDeleteType": "limit",
            "AMSAutoDeleteTimeExpiry": "1w",
            "AMSAutoDeleteLimitExpiry": 25,
            "AMSSendingCompressImagesPercentageQuality": 150,
        ])
        XCTAssertTrue(ZinSettings.autoSave)
        XCTAssertEqual(ZinSettings.hostname, "mdm.example", "trimmed, as Android trims it")
        XCTAssertEqual(ZinSettings.port, "8443")
        XCTAssertFalse(ZinSettings.automaticSync)
        XCTAssertEqual(ZinSettings.syncIntervalMinutes, 15, "never under 15 minutes")
        XCTAssertEqual(ZinSettings.autoDeleteType, 2)
        XCTAssertEqual(ZinSettings.expiryDays, 7)
        XCTAssertEqual(ZinSettings.messageLimit, "25")
        XCTAssertEqual(ZinSettings.compressPercent, 75, "a quality outside 0…100 is the default")
        XCTAssertEqual(ZinUrl.gatewayURL(ZinUrl.PM), "http://mdm.example:8443/g2/pm")
    }

    func testBothSpellingsOfTheManagedLoggingKeysAreRead() {
        managed(["AMRemoteLoggingDebug": true])
        XCTAssertTrue(ZinSettings.debugLogging, "the key Android's code reads")
        managed(["AMSRemoteLoggingHttp": "true", "AMSRemoteLogging": 0])
        XCTAssertTrue(ZinSettings.httpLogging, "the key app_restrictions.xml declares")
        XCTAssertFalse(ZinSettings.remoteLogging)
    }

    /// SettingsFragment greys out sync, interval, host, port, SSL and the
    /// logging rows when managed, and never Auto Save.
    func testSettingsLocksOnlyTheRowsAndroidLocks() {
        managed(["AMSGatewayHost": "mdm.example", "AMSAutoSave": true, "AMSSyncInterval": 60])
        let rows = SettingView.ManagedRows()
        XCTAssertEqual(rows.hostname, "mdm.example")
        XCTAssertEqual(rows.syncInterval, 60)
        XCTAssertNil(rows.port)
        XCTAssertNil(rows.automaticSync)
        // ManagedRows has no Auto Save row to lock: its toggle stays live
        // while the managed value is the one acted on.
        XCTAssertTrue(ZinSettings.autoSave)
    }

    func testAManagedDeleteTypeAndroidDoesntKnowDeletesNothing() throws {
        let (zinData, context) = try store()
        managed(["AMSAutoDelete": true, "AMSAutoDeleteType": "never"])
        let old = ZinMessage(externalId: "old", numericTemplateId: 1, token: "", status: .deliveredToDevice)
        old.fullySent = true
        old.sendState = .sent
        old.lastUpdated = Date().addingTimeInterval(-400 * 86_400)
        context.insert(old)
        try context.save()
        zinData.purgeCompletedMessages()
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessage>()).count, 1)

        managed(["AMSAutoDelete": true, "AMSAutoDeleteType": "time", "AMSAutoDeleteTimeExpiry": "1d"])
        zinData.purgeCompletedMessages()
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessage>()).count, 0)
    }

    // MARK: - The change baseline (#270)

    func testANewMessageAlwaysCountsAsChanged() throws {
        let (zinData, _) = try store()
        let template = try rootTemplate()
        let message = composed(template, zinData: zinData)
        let open = ZinOpenMessage()
        open.begin(template: template, message: message, zinData: zinData)
        XCTAssertTrue(open.hasChanges(), "NEW's checksum starts at 0 (AMSMessage.java:79)")
    }

    func testAReopenedDraftHasNoChangesUntilSomethingIsEdited() throws {
        let (zinData, _) = try store()
        let message = try draft(zinData: zinData)
        let (template, open) = try reopen(message, zinData: zinData)
        XCTAssertEqual(template.androidStatus, .draft)
        XCTAssertFalse(open.hasChanges(), "opened and rendered, nothing touched")

        try text(template, Self.plateId).stringValue = "ABC123"
        XCTAssertTrue(open.hasChanges())
    }

    func testASaveResetsTheBaseline() throws {
        let (zinData, _) = try store()
        let message = try draft(zinData: zinData)
        let (template, open) = try reopen(message, zinData: zinData)
        try text(template, Self.noteId).stringValue = "second"
        open.persist()
        XCTAssertFalse(open.hasChanges())
        XCTAssertEqual(stored(Self.noteId, in: message), "second")
    }

    // MARK: - Saves when covered or backgrounded (#272)

    func testCoveringOrBackgroundingSavesANewMessageAsADraftWithAutoSaveOff() throws {
        let (zinData, context) = try store()
        let template = try rootTemplate()
        let message = composed(template, zinData: zinData)
        let open = ZinOpenMessage()
        open.begin(template: template, message: message, zinData: zinData)
        try text(template, Self.noteId).stringValue = "typed"

        zinData.persistOpenMessage()

        XCTAssertNotNil(message.modelContext, "inserted, as Android's persist inserts a NEW message")
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessage>()).count, 1)
        XCTAssertEqual(stored(Self.noteId, in: message), "typed")
        XCTAssertEqual(template.androidStatus, .draft, "a draft from now on")
        XCTAssertFalse(open.hasChanges())
    }

    func testAReadOnlyMessageIsNotSavedWhenCovered() throws {
        let (zinData, context) = try store()
        let received = ZinMessage(externalId: "in-1", numericTemplateId: Self.rootNumericId, token: "t", status: .newMessage)
        received.incoming = true
        context.insert(received)
        try context.save()
        let before = received.lastUpdated
        let template = try rootTemplate()
        _ = template.load(received, zinData: zinData)
        suite.set(true, forKey: SystemEnums.Settings.Key.autoSave)
        let open = ZinOpenMessage()
        open.begin(template: template, message: received, zinData: zinData)
        XCTAssertTrue(open.isClockRunning)

        zinData.persistOpenMessage()
        XCTAssertEqual(received.lastUpdated, before, "not editable: nothing saved")
        XCTAssertFalse(open.isClockRunning, "the clock stops all the same, as onSaveInstanceState stops it")
    }

    func testAMessageOpenedOverAnotherSavesTheOneItCovers() throws {
        let (zinData, _) = try store()
        let first = try rootTemplate()
        let firstMessage = composed(first, zinData: zinData)
        let firstOpen = ZinOpenMessage()
        firstOpen.begin(template: first, message: firstMessage, zinData: zinData)

        let second = try rootTemplate()
        let secondMessage = composed(second, zinData: zinData)
        let secondOpen = ZinOpenMessage()
        secondOpen.begin(template: second, message: secondMessage, zinData: zinData)

        XCTAssertNotNil(firstMessage.modelContext, "the covered message is saved")
        XCTAssertNil(secondMessage.modelContext)
        XCTAssertTrue(zinData.openMessage === secondOpen)

        // Back on the first once the second has gone.
        secondOpen.end()
        firstOpen.resume(message: firstMessage, zinData: zinData)
        XCTAssertTrue(zinData.openMessage === firstOpen)
    }

    func testClearingTheStackEndsTheOpenMessage() throws {
        let (zinData, _) = try store()
        suite.set(true, forKey: SystemEnums.Settings.Key.autoSave)
        let template = try rootTemplate()
        let message = composed(template, zinData: zinData)
        let open = ZinOpenMessage()
        open.begin(template: template, message: message, zinData: zinData)
        XCTAssertTrue(open.isClockRunning)
        zinData.backToRoot()
        XCTAssertNil(zinData.openMessage)
        XCTAssertFalse(open.isClockRunning)
        zinData.persistOpenMessage()
        XCTAssertNil(message.modelContext, "nothing left to save")
    }

    // MARK: - The two-minute clock (#271)

    func testTheClockRunsOnlyWhenAutoSaveIsOnAsTheMessageOpens() throws {
        let (zinData, _) = try store()
        let template = try rootTemplate()
        let message = composed(template, zinData: zinData)
        let off = ZinOpenMessage()
        off.begin(template: template, message: message, zinData: zinData)
        XCTAssertFalse(off.isClockRunning)

        suite.set(true, forKey: SystemEnums.Settings.Key.autoSave)
        let on = ZinOpenMessage()
        on.begin(template: template, message: message, zinData: zinData)
        XCTAssertTrue(on.isClockRunning)
        on.end()
        XCTAssertFalse(on.isClockRunning)
    }

    func testATickSavesAChangedDraftAndGoesBackToTheList() throws {
        let (zinData, _) = try store()
        suite.set(true, forKey: SystemEnums.Settings.Key.autoSave)
        let message = try draft(zinData: zinData)
        let (template, open) = try reopen(message, zinData: zinData)
        zinData.path.append(Route.templatesDetail(template, message))

        open.tick()
        XCTAssertEqual(zinData.path.count, 1, "nothing changed: the form stays")

        try text(template, Self.plateId).stringValue = "XYZ"
        open.tick()
        XCTAssertEqual(stored(Self.plateId, in: message), "XYZ")
        XCTAssertTrue(zinData.path.isEmpty, "back to the message list (returnToMessageList)")
        XCTAssertFalse(open.isClockRunning)
    }

    func testATickWithAutoSaveSinceTurnedOffSavesNothing() throws {
        let (zinData, _) = try store()
        suite.set(true, forKey: SystemEnums.Settings.Key.autoSave)
        let template = try rootTemplate()
        let message = composed(template, zinData: zinData)
        let open = ZinOpenMessage()
        open.begin(template: template, message: message, zinData: zinData)
        suite.set(false, forKey: SystemEnums.Settings.Key.autoSave)
        open.tick()
        XCTAssertNil(message.modelContext)
    }

    // MARK: - Back on the message's own form (#188)

    func testBackAsksBeforeDiscardingANewMessageEvenWithAutoSaveOn() throws {
        let (zinData, _) = try store()
        suite.set(true, forKey: SystemEnums.Settings.Key.autoSave)
        let template = try rootTemplate()
        let message = composed(template, zinData: zinData)
        let open = ZinOpenMessage()
        open.begin(template: template, message: message, zinData: zinData)
        try text(template, Self.noteId).stringValue = "typed"
        XCTAssertEqual(open.exit(), .confirm(SystemEnums.DefaultStrings.DiscardMessageTitle),
                       "isNew is asked about before auto-save is looked at (EditMessage.java:277-290)")
        XCTAssertNil(message.modelContext, "asking saves nothing")
    }

    func testBackOnAnEditedDraftSavesWithAutoSaveOnAndAsksWithItOff() throws {
        let (zinData, _) = try store()
        let message = try draft(zinData: zinData)
        let (template, open) = try reopen(message, zinData: zinData)
        XCTAssertEqual(open.exit(), .close, "unchanged: just closes")

        try text(template, Self.plateId).stringValue = "ABC123"
        XCTAssertEqual(open.exit(), .confirm(SystemEnums.DefaultStrings.DiscardChangesTitle))
        suite.set(true, forKey: SystemEnums.Settings.Key.autoSave)
        XCTAssertEqual(open.exit(), .saveAndClose, "SaveDraftEvent(false)")
    }

    func testBackOnAReceivedMessageJustClosesWhateverItHolds() throws {
        let (zinData, context) = try store()
        let received = ZinMessage(externalId: "in-2", numericTemplateId: Self.rootNumericId, token: "t", status: .newMessage)
        received.incoming = true
        context.insert(received)
        try context.save()
        let template = try rootTemplate()
        _ = template.load(received, zinData: zinData)
        let open = ZinOpenMessage()
        open.begin(template: template, message: received, zinData: zinData)
        try text(template, Self.noteId).stringValue = "not editable"
        XCTAssertEqual(open.exit(), .close)
    }

    /// A set-value command saves the message and, for a partial send,
    /// leaves the form open. Android's save resets the checksum, so Back
    /// afterwards finds nothing to ask about (AMSMessage.java:350-357).
    func testASetValueCommandsSaveLeavesNothingToAskAbout() throws {
        let (zinData, _) = try store()
        let message = try draft(zinData: zinData)
        let (template, open) = try reopen(message, zinData: zinData)
        try text(template, Self.noteId).stringValue = "edited"
        let cmd = AMSSetValueCommand(label: "Mark", order: 0, showAsButton: true, visibilityConfig: nil,
                                     dataId: Int(Self.plateId), value: "SET", sendFullMessage: false, validateOnSend: false)
        XCTAssertEqual(ZinMessageSend.setValue(cmd, form: template, message: message, location: nil, zinData: zinData), .stayed)
        XCTAssertEqual(stored(Self.plateId, in: message), "SET")
        XCTAssertFalse(open.hasChanges())
        XCTAssertEqual(open.exit(), .close)

        // A save of some other message is no save of this one.
        try text(template, Self.noteId).stringValue = "edited again"
        let other = try draft(zinData: zinData, note: "other")
        let otherTemplate = try rootTemplate()
        _ = otherTemplate.load(other, zinData: zinData)
        ZinMessageSend.saveDraft(root: otherTemplate, message: other, zinData: zinData)
        XCTAssertTrue(open.hasChanges())
    }

    // MARK: - The form itself (#188, #269)

    /// Opening a list-card entry is a fragment swap on Android: nothing is
    /// saved. The auto-save on disappear saved a NEW message as a draft
    /// whenever an entry was pushed over it, which the discard dialog would
    /// then have left behind.
    func testOpeningAnEntrySavesNothingAndTheFormHoldsItsMessageUntilItLeaves() throws {
        let (zinData, context) = try store()
        suite.set(true, forKey: SystemEnums.Settings.Key.autoSave)
        let template = try rootTemplate()
        template.creation = .compose
        let message = ZinMessage(externalId: "new-1", numericTemplateId: Self.rootNumericId, token: "tok", status: .newMessage)
        let container = try XCTUnwrap(containers.last)

        let window = try show(FormHost(zinData: zinData).modelContainer(container), zinData: zinData)
        defer { hide(window) }
        zinData.path.append(Route.templatesDetail(template, message))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let open = try XCTUnwrap(zinData.openMessage, "the message's form registers as it opens")
        XCTAssertTrue(open.message === message)
        XCTAssertTrue(open.isClockRunning, "auto-save on as it opened")

        zinData.path.append(Route.templatesDetail(try entryTemplate(parent: template), nil))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertNil(message.modelContext, "no draft made by opening an entry")
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessage>()).count, 0)
        XCTAssertTrue(zinData.openMessage === open, "still the open message under the entry")
        XCTAssertTrue(open.isClockRunning, "the clock survives the entry")

        // Backgrounded with the entry on top: the root message is saved.
        zinData.persistOpenMessage()
        XCTAssertNotNil(message.modelContext)
        XCTAssertFalse(open.isClockRunning)

        zinData.path.removeLast()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(zinData.openMessage === open)

        // Every way the form leaves ends it explicitly — its Back, Send,
        // Save Draft, a reply taking its place — rather than waiting on
        // SwiftUI to let its state go.
        zinData.backToRoot()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertNil(zinData.openMessage, "gone with the form")
        XCTAssertFalse(open.isClockRunning)
    }

    /// The list chooser is an activity of its own on Android (ViewListActivity),
    /// and EditMessage saves as it goes behind it: once, as it opens, and
    /// not again on coming back to it from a row's detail.
    func testOpeningTheListChooserSavesTheMessageOnce() throws {
        let (zinData, context) = try store()
        var pb = rootProto()
        var lf = Ams_Protos_Template.ListField()
        lf.label = "Site"
        lf.externalLabel = "Site"
        lf.externalID = 9703
        lf.dataID = 9703
        lf.order = 9703
        lf.numericListID = 424242
        pb.formCards[0].listFields = [lf]
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.creation = .compose
        let listField = try XCTUnwrap(template.getAllFields().compactMap { $0 as? AMSListField }.first)
        let message = ZinMessage(externalId: "new-2", numericTemplateId: Self.rootNumericId, token: "tok", status: .newMessage)
        let container = try XCTUnwrap(containers.last)

        let window = try show(FormHost(zinData: zinData).modelContainer(container), zinData: zinData)
        defer { hide(window) }
        zinData.path.append(Route.templatesDetail(template, message))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        try text(template, Self.noteId).stringValue = "before the chooser"
        XCTAssertNil(message.modelContext)

        zinData.path.append(Route.listsIndex(listId: 424242, listField))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertNotNil(message.modelContext, "saved as a draft as the chooser opens")
        XCTAssertEqual(stored(Self.noteId, in: message), "before the chooser")
        XCTAssertEqual(template.androidStatus, .draft)
        let savedAt = message.lastUpdated

        // A row's detail over the chooser, and back: no second save.
        zinData.path.append(Route.settings)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        zinData.path.removeLast()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertEqual(message.lastUpdated, savedAt)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessage>()).count, 1)

        zinData.backToRoot()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
    }

    private func show<V: View>(_ view: V, zinData: ZinData) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view.environment(zinData))
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        return window
    }

    private func hide(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    // MARK: - Template grouping (#233)

    func testTemplatesGroupUnderEachTagInStringOrder() {
        let tags: [String: [String]] = ["Delivery": ["Fleet_Ops", "Admin"], "Pre Start": [], "Timesheet": ["Admin"],
                                        "Yard": ["alpha"], "Zed": ["Zeta"]]
        let groups = ZinTemplateView.groups(of: ["Delivery", "Pre Start", "Timesheet", "Yard", "Zed"]) { tags[$0] ?? [] }
        XCTAssertEqual(groups.map(\.tag), ["Admin", "Fleet Ops", "Other", "Zeta", "alpha"],
                       "a TreeMap's order: upper case before lower")
        XCTAssertEqual(groups.first { $0.tag == "Admin" }?.templates, ["Delivery", "Timesheet"])
        XCTAssertEqual(groups.first { $0.tag == "Fleet Ops" }?.templates, ["Delivery"])
        XCTAssertEqual(groups.first { $0.tag == "Other" }?.templates, ["Pre Start"])

        // Java compares UTF-16 units: past the BMP a surrogate pair sorts
        // before a high BMP character, where Swift's scalar order puts it after.
        let wide = ZinTemplateView.groups(of: ["A", "B"]) { $0 == "A" ? ["\u{FF21}"] : ["\u{1F600}"] }
        XCTAssertEqual(wide.map(\.tag), ["\u{1F600}", "\u{FF21}"])
    }

    func testATemplateSyncStoresEachTemplatesTags() throws {
        let (zinData, context) = try store()
        var pb = rootProto()
        pb.tags = ["Fleet_Ops", "Admin"].map { label in
            var tag = Ams_Protos_Tag()
            tag.label = label
            return tag
        }
        var response = Ams_Protos_TemplateDownloadResponse()
        response.templates = [pb]
        XCTAssertNil(zinData.storeTemplates(response))
        let stored = try XCTUnwrap(context.fetch(FetchDescriptor<ZinTemplate>()).first)
        XCTAssertEqual(stored.tags, ["Fleet_Ops", "Admin"])
    }
}

private struct FormHost: View {
    @Bindable var zinData: ZinData

    var body: some View {
        NavigationStack(path: $zinData.path) {
            Text("list")
                .navigationDestination(for: Route.self) { route in
                    if case .templatesDetail(let template, let message) = route {
                        ZinTemplateDetailView(template: template, message: message)
                    } else if case .listsIndex(let listId, let listField) = route {
                        ZinListIndexView(listId: listId, listField: listField)
                    } else {
                        Text("sub-screen")
                    }
                }
        }
    }
}
