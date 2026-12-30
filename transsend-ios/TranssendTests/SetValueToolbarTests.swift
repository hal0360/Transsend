//
//  SetValueToolbarTests.swift
//  TranssendTests
//
//  The set-value command and the message form's send paths, against
//  Android's processSetValueAndSendCommand, processSendMessageEvent and
//  processPartialSendMessageEvent (EditMessageUtils.kt:928-1000, 1454-1481):
//  a STRING written at the id whatever holds it, its value change run before
//  anything is sent, a full send validated as any Send is, a partial send
//  posted as a hidden copy, entries sending the root message, and Retry /
//  Send on a queued message sending that message alone.
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class SetValueToolbarTests: XCTestCase {

    // MARK: - Fixtures and builders

    private nonisolated static let statusId: Int32 = 9801
    private nonisolated static let noteId: Int32 = 9802
    private nonisolated static let plateId: Int32 = 9803
    private nonisolated static let dateId: Int32 = 9804
    private nonisolated static let rangeId: Int32 = 9805
    private nonisolated static let choiceId: Int32 = 9806
    private nonisolated static let metaId: Int32 = 9810
    private nonisolated static let looseId: Int32 = 9899
    private nonisolated static let rowsId: Int32 = 50
    private nonisolated static let qtyId: Int32 = 9901
    private nonisolated static let echoId: Int32 = 9902
    private nonisolated static let mustId: Int32 = 9903
    private nonisolated static let rootNumericId: Int64 = 4242
    private nonisolated static let childNumericId: Int64 = 5151

    private var containers: [ModelContainer] = []

    /// A ZinData on its own in-memory store. Signed out unless asked, so a
    /// queued send stays queued for the test to read.
    private func store(signedIn: Bool = false) throws -> (ZinData, ModelContext) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let zinData = ZinData()
        zinData.isNowLogIn = signedIn
        zinData.modelContext = container.mainContext
        return (zinData, container.mainContext)
    }

    private func textField(_ id: Int32, _ label: String, required: Bool = false) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = .singleLine
        f.isRequired = required
        return f
    }

    private func onValueChange(_ fn: String, of id: Int32) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = .jsFunction
        a.jsFunctionName = fn
        var e = Ams_Protos_Template.Event()
        e.type = .valueChange
        e.sourceDataID = [id]
        a.event = e
        return a
    }

    /// One root card holding Status, Note and whatever `edit` adds, and a
    /// metadata entry "Seen".
    private func template(js: String = "", _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> AMSTemplate {
        var pb = Ams_Protos_Template()
        pb.name = "Set Value"
        pb.externalID = "sv-root"
        pb.externalNumericID = Self.rootNumericId
        pb.root = true
        var card = Ams_Protos_Template.FormCard()
        card.name = "Main"
        card.root = true
        card.externalID = 1
        card.showSendCommand = true
        card.textFields = [textField(Self.statusId, "Status"), textField(Self.noteId, "Note")]
        pb.formCards = [card]
        var meta = Ams_Protos_MetaData()
        meta.dataID = Self.metaId
        meta.key = "Seen"
        pb.metaData = [meta]
        pb.jsFunctions = js
        edit(&pb)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    /// Plate, required and empty, on the root card.
    private func withPlate(_ pb: inout Ams_Protos_Template) {
        pb.formCards[0].textFields.append(textField(Self.plateId, "Plate", required: true))
    }

    /// A message as the form opens it: loaded into its own template, which
    /// then knows it (the form's onAppear).
    @discardableResult
    private func open(_ message: ZinMessage, in template: AMSTemplate, zinData: ZinData) -> ZinMessage {
        _ = template.load(message, zinData: zinData)
        template.owningMessage = message
        return message
    }

    private func composed(_ template: AMSTemplate, zinData: ZinData) -> ZinMessage {
        template.creation = .compose
        return open(ZinMessage(externalId: "m-1", numericTemplateId: Self.rootNumericId, token: "tok-1", status: .newMessage),
                    in: template, zinData: zinData)
    }

    private func setValue(_ id: Int32 = statusId, _ value: String = "Picked", full: Bool, validate: Bool = false) -> AMSSetValueCommand {
        AMSSetValueCommand(label: "Picked Up", order: 0, showAsButton: true, visibilityConfig: nil,
                           dataId: Int(id), value: value, sendFullMessage: full, validateOnSend: validate)
    }

    private func run(_ cmd: AMSSetValueCommand, on form: AMSTemplate, zinData: ZinData) -> ZinMessageSend.Outcome {
        ZinMessageSend.setValue(cmd, form: form, message: form.messageRoot.owningMessage, location: nil, zinData: zinData)
    }

    private func posted(_ message: ZinMessage) throws -> Ams_Protos_Message {
        try Ams_Protos_PostMessageRequest(serializedBytes: XCTUnwrap(message.pendingRequest)).message
    }

    private func sent(_ id: Int32, in message: Ams_Protos_Message) -> Ams_Protos_Data.Item? {
        message.data.items.first { $0.id == id }
    }

    private func stored(_ id: Int32, in message: ZinMessage) -> MessageItem? {
        message.items.first { $0.id == id }
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", int: Int32 = 0) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: [], intValue: int,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func copies(in context: ModelContext) throws -> [ZinMessage] {
        try context.fetch(FetchDescriptor<ZinMessage>()).filter(\.isPartialCopy)
    }

    private func text(_ template: AMSTemplate, _ id: Int32) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? AMSTextField)
    }

    // MARK: - The value change runs before the send (#35, #2)

    /// EditMessageUtils.kt:1466: the "set value cmd" value change runs its
    /// JS before SendMessageEvent is posted, so what the JS writes goes with
    /// the message. Marking the write and then asking the view path to run
    /// it swallowed the JS: the view's mark was the command's own.
    func testSetValueRunsItsValueChangeBeforeTheSendAndItsResultGoes() throws {
        let (zinData, _) = try store()
        let template = try template(js: "function onStatus(m) { return { data: { Seen: 'saw ' + m.Status } }; }") { pb in
            pb.action = [self.onValueChange("onStatus", of: Self.statusId)]
        }
        let message = composed(template, zinData: zinData)

        XCTAssertEqual(run(setValue(full: true), on: template, zinData: zinData), .sent)

        let payload = try posted(message)
        XCTAssertEqual(sent(Self.statusId, in: payload)?.value.stringValue, "Picked")
        XCTAssertEqual(sent(Self.metaId, in: payload)?.value.stringValue, "saw Picked")
        XCTAssertEqual(message.sendState, .queued)
        XCTAssertTrue(message.pendingFullSend)
        // #273: the form reads as the queued message now, so its exit's
        // auto-save (guarded on messageEditable) can't save it again.
        XCTAssertFalse(template.messageEditable)
        XCTAssertEqual(template.androidStatus, .outbox)

        // The view reporting the command's write afterwards runs nothing.
        let seen = try XCTUnwrap(template.metaWithId(Int(Self.metaId)))
        seen.set(fromJS: "later")
        template.onJSvalue(dataId: Int(Self.statusId))
        XCTAssertEqual(seen.stringValue, "later")
    }

    // MARK: - Validation (#34, #191)

    /// processSendMessageEvent (EditMessageUtils.kt:928-984) runs performDone,
    /// the JS validation and the standard check on every full send, whatever
    /// validateOnSend says. The draft was saved before (saveMessage, :1465),
    /// and a failure leaves the form on it with nothing queued.
    func testAFullSendIsValidatedEvenWithoutValidateOnSend() throws {
        let (zinData, _) = try store()
        let template = try template { pb in
            self.withPlate(&pb)
            pb.jsDoneFunction = "function performDone(m) { return { data: { Note: 'done' } }; }"
            pb.jsValidationFunction = "function performValidation(m) { return { valid: false, errorMessage: 'Not yet: ' + m.Status }; }"
        }
        let message = composed(template, zinData: zinData)

        let outcome = run(setValue(full: true, validate: false), on: template, zinData: zinData)

        guard case .invalid(let report) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertTrue(report.hasPrefix("Not yet: Picked\n\n"), report)
        XCTAssertTrue(report.contains("Plate"), report)
        XCTAssertEqual(try text(template, Self.noteId).stringValue, "done", "performDone ran before validating")
        XCTAssertNil(message.pendingRequest)
        XCTAssertEqual(message.sendState, .none)
        XCTAssertNotNil(message.modelContext, "saved as a draft first")
        XCTAssertEqual(stored(Self.statusId, in: message)?.stringValue, "Picked")
        XCTAssertTrue(template.messageEditable)
    }

    /// validateOnSend is the standard check alone, on the form on top, and a
    /// failure writes nothing and runs no JS (EditMessageUtils.kt:1456-1479).
    func testValidateOnSendChecksOnlyTheFormAndWritesNothingWhenItFails() throws {
        let (zinData, _) = try store()
        let template = try template(js: "function onStatus(m) { return { data: { Seen: 'ran' } }; }") { pb in
            self.withPlate(&pb)
            pb.action = [self.onValueChange("onStatus", of: Self.statusId)]
            pb.jsDoneFunction = "function performDone(m) { return { data: { Note: 'done' } }; }"
            pb.jsValidationFunction = "function performValidation(m) { return { valid: false, errorMessage: 'JS says no' }; }"
        }
        let message = composed(template, zinData: zinData)

        let outcome = run(setValue(full: false, validate: true), on: template, zinData: zinData)

        guard case .invalid(let report) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertTrue(report.contains("Plate"), report)
        XCTAssertFalse(report.contains("JS says no"), report)
        XCTAssertFalse(try text(template, Self.statusId).hasValue)
        XCTAssertNotEqual(try text(template, Self.noteId).stringValue, "done")
        XCTAssertEqual(template.metaWithId(Int(Self.metaId))?.stringValue, "")
        XCTAssertNil(message.modelContext, "nothing saved")
    }

    // MARK: - Partial send: a hidden copy (#38, #173)

    /// createPartialMessage (CardManager.java:448-458, AMSMessage.java:120-137):
    /// a new id, the data as it is now, the same token and reply link, sent
    /// with no done, no validation. The message itself is saved as a draft
    /// and otherwise untouched, and stays editable.
    func testPartialSendLeavesTheOriginalAndPostsACopyWithItsToken() throws {
        let (zinData, context) = try store()
        let template = try template { pb in
            self.withPlate(&pb)
            pb.jsDoneFunction = "function performDone(m) { return { data: { Note: 'done' } }; }"
            pb.jsValidationFunction = "function performValidation(m) { return { valid: false, errorMessage: 'JS says no' }; }"
        }
        template.creation = .reply
        let message = ZinMessage(externalId: "m-1", numericTemplateId: Self.rootNumericId, token: "tok-1", status: .newMessage)
        message.replyToId = "orig-9"
        open(message, in: template, zinData: zinData)

        XCTAssertEqual(run(setValue(full: false), on: template, zinData: zinData), .stayed)

        XCTAssertEqual(message.externalId, "m-1")
        XCTAssertEqual(message.sendState, .none)
        XCTAssertNil(message.pendingRequest)
        XCTAssertFalse(message.isPartialCopy)
        XCTAssertNotNil(message.modelContext, "saved as a draft")
        XCTAssertEqual(stored(Self.statusId, in: message)?.stringValue, "Picked")
        XCTAssertTrue(template.messageEditable)
        XCTAssertEqual(template.androidStatus, .draft)
        XCTAssertNotEqual(try text(template, Self.noteId).stringValue, "done", "no performDone on a partial send")

        let copy = try XCTUnwrap(try copies(in: context).first)
        XCTAssertEqual(try copies(in: context).count, 1)
        XCTAssertNotEqual(copy.externalId, message.externalId)
        XCTAssertEqual(copy.token, "tok-1")
        XCTAssertEqual(copy.replyToId, "orig-9")
        XCTAssertFalse(copy.wasResent)
        XCTAssertEqual(copy.resendOfId, "")
        XCTAssertEqual(copy.sendState, .queued)
        XCTAssertFalse(copy.pendingFullSend)
        let payload = try posted(copy)
        XCTAssertEqual(payload.externalID, copy.externalId)
        XCTAssertEqual(payload.token, "tok-1")
        XCTAssertEqual(payload.replyToID, "orig-9")
        XCTAssertEqual(sent(Self.statusId, in: payload)?.value.stringValue, "Picked")
    }

    /// A received task takes a partial status update the same way, and stays
    /// the received task it was: nothing saved into it, still answerable.
    func testAPartialSendOnAReceivedTaskLeavesItReceived() throws {
        let (zinData, context) = try store()
        let template = try template()
        let task = ZinMessage(externalId: "srv-1", numericTemplateId: Self.rootNumericId, token: "tok-srv", status: .newMessage)
        task.incoming = true
        task.items = [item(Self.statusId, .STRING, string: "New")]
        context.insert(task)
        try context.save()
        open(task, in: template, zinData: zinData)
        XCTAssertFalse(template.messageEditable)

        XCTAssertEqual(run(setValue(full: false), on: template, zinData: zinData), .stayed)

        XCTAssertEqual(task.externalId, "srv-1")
        XCTAssertEqual(task.sendState, .none)
        XCTAssertTrue(task.incoming)
        XCTAssertEqual(stored(Self.statusId, in: task)?.stringValue, "New")
        XCTAssertEqual(template.androidStatus, .in)
        let copy = try XCTUnwrap(try copies(in: context).first)
        XCTAssertEqual(copy.token, "tok-srv")
        XCTAssertEqual(sent(Self.statusId, in: try posted(copy))?.value.stringValue, "Picked")
    }

    /// Mike, 2026-09-29, "as per Android": a full set-value send on a
    /// received, sent or failed message saves nothing, re-ids nothing and
    /// sends nothing, yet the form closes as though it had sent. Android's
    /// persist skips a message that isn't editable (CardManager.java:433-446)
    /// and its sender takes only OUTBOX / SENDING (MessageSenderExtensions.kt
    /// :237-238). The value is still written into the form and its value
    /// change still runs (EditMessageUtils.kt:1462-1466). Replaces the
    /// earlier iOS behaviour, which saved the value and queued the message
    /// under a new id (no test asserted it).
    func testAFullSetValueSendOnAMessageThatIsNotEditableSendsNothingAndCloses() throws {
        let cases: [(String, (ZinMessage) -> Void)] = [
            ("received", { $0.incoming = true }),
            ("sent", { $0.fullySent = true; $0.sendState = .sent }),
            ("failed", { $0.sendState = .failed; $0.pendingRequest = Data([0x0a, 0x00]); $0.pendingFullSend = true }),
        ]
        for (name, make) in cases {
            let (zinData, context) = try store()
            let template = try template(js: "function onStatus(m) { return { data: { Seen: 'saw ' + m.Status } }; }") { pb in
                pb.action = [self.onValueChange("onStatus", of: Self.statusId)]
            }
            let message = ZinMessage(externalId: "srv-1", numericTemplateId: Self.rootNumericId, token: "tok-srv", status: .newMessage)
            message.items = [item(Self.statusId, .STRING, string: "Before")]
            make(message)
            context.insert(message)
            try context.save()
            let state = message.sendState
            let request = message.pendingRequest
            open(message, in: template, zinData: zinData)
            XCTAssertFalse(template.messageEditable, name)

            XCTAssertEqual(run(setValue(full: true), on: template, zinData: zinData), .sent, name)

            XCTAssertEqual(message.externalId, "srv-1", name)
            XCTAssertEqual(message.sendState, state, name)
            XCTAssertEqual(message.pendingRequest, request, name)
            XCTAssertEqual(message.resendOfId, "", name)
            XCTAssertFalse(message.wasResent, name)
            XCTAssertEqual(stored(Self.statusId, in: message)?.stringValue, "Before", "\(name): nothing saved")
            XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessage>()).count, 1, "\(name): no copy, no new message")
            // In the form alone, with its JS run, as Android's cd.put and
            // "set value cmd" value change are.
            XCTAssertEqual(try text(template, Self.statusId).stringValue, "Picked", name)
            XCTAssertEqual(template.metaWithId(Int(Self.metaId))?.stringValue, "saw Picked", name)
            XCTAssertFalse(template.messageEditable, name)
        }
    }

    /// The send path's checks still run first on such a message, and a
    /// failure keeps the form open with the report, as processSendMessageEvent
    /// validates whatever the message's status (EditMessageUtils.kt:928-984).
    func testAFullSetValueSendOnAReceivedTaskIsStillValidated() throws {
        let (zinData, context) = try store()
        let template = try template { pb in self.withPlate(&pb) }
        let task = ZinMessage(externalId: "srv-1", numericTemplateId: Self.rootNumericId, token: "tok-srv", status: .newMessage)
        task.incoming = true
        context.insert(task)
        try context.save()
        open(task, in: template, zinData: zinData)

        let outcome = run(setValue(full: true), on: template, zinData: zinData)

        guard case .invalid(let report) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertTrue(report.contains("Plate"), report)
        XCTAssertEqual(task.sendState, .none)
        XCTAssertNil(task.pendingRequest)
        XCTAssertTrue(task.items.isEmpty, "nothing saved")
    }

    /// Hidden from the list and kept while it waits, like Android's PARTIAL
    /// rows; gone once the server has it, since nothing can open it.
    func testADeliveredPartialCopyIsPurgedAndAWaitingOneKept() throws {
        let (zinData, context) = try store()
        @discardableResult
        func copy(_ id: String, _ state: SendState) -> ZinMessage {
            let m = ZinMessage(externalId: id, numericTemplateId: Self.rootNumericId, token: "tok", status: .newMessage)
            m.isPartialCopy = true
            m.sendState = state
            context.insert(m)
            return m
        }
        copy("delivered", .sent)
        copy("waiting", .queued)
        copy("failed", .failed)
        try context.save()

        zinData.purgeCompletedMessages()

        let left = try context.fetch(FetchDescriptor<ZinMessage>()).map(\.externalId).sorted()
        XCTAssertEqual(left, ["failed", "waiting"])
    }

    // MARK: - A STRING at the id (#36)

    /// `cd.put(dataId, AMSStringDataValue(value))`: whatever holds the id,
    /// a STRING goes. Metadata a reply copied in as an INT, a date, a range,
    /// a choice group and an id nothing declares all used to go out typed,
    /// ignore the value, or drop it.
    func testSetValuePutsAStringWhateverHoldsTheId() throws {
        func payload(for id: Int32) throws -> (AMSTemplate, Ams_Protos_Data.Item?) {
            let (zinData, context) = try store()
            let template = try template { pb in
                var date = Ams_Protos_Template.DateField()
                date.label = "When"; date.externalLabel = "When"; date.externalID = Self.dateId; date.dataID = Self.dateId
                date.order = 10; date.dateType = .dateTime
                pb.formCards[0].dateFields = [date]
                var range = Ams_Protos_Template.RangeField()
                range.label = "Load"; range.externalLabel = "Load"; range.externalID = Self.rangeId; range.dataID = Self.rangeId
                range.order = 11; range.minValue = 0; range.maxValue = 10; range.initialValue = 1
                pb.formCards[0].rangeFields = [range]
                var choice = Ams_Protos_Template.ChoiceGroupField()
                choice.label = "Pick"; choice.externalLabel = "Pick"; choice.externalID = Self.choiceId; choice.dataID = Self.choiceId
                choice.order = 12; choice.type = .exclusive; choice.choices = ["A", "B"]
                pb.formCards[0].choiceGroupFields = [choice]
            }
            template.creation = .reply
            let message = ZinMessage(externalId: "m-1", numericTemplateId: Self.rootNumericId, token: "tok-1", status: .newMessage)
            // Typed metadata, as a reply copies it from the received task.
            message.items = [item(Self.metaId, .INT, int: 7)]
            open(message, in: template, zinData: zinData)
            _ = run(setValue(id, "42", full: false), on: template, zinData: zinData)
            let copy = try XCTUnwrap(try copies(in: context).first)
            return (template, sent(id, in: try posted(copy)))
        }

        for id in [Self.metaId, Self.dateId, Self.rangeId, Self.choiceId, Self.looseId, Self.statusId] {
            let (_, item) = try payload(for: id)
            XCTAssertEqual(item?.value.type, .string, "\(id)")
            XCTAssertEqual(item?.value.stringValue, "42", "\(id)")
        }

        // Each shows no value of its own while it holds the STRING.
        let (dated, _) = try payload(for: Self.dateId)
        XCTAssertFalse(try XCTUnwrap(dated.fieldWithDataId(Int(Self.dateId)) as? AMSDateField).hasValue)
        let (ranged, _) = try payload(for: Self.rangeId)
        XCTAssertFalse(try XCTUnwrap(ranged.fieldWithDataId(Int(Self.rangeId)) as? AMSRangeField).hasValue)

        // A choice group holds it until something writes the group, or a
        // view reads it, which gives an empty list (AMSModel.kt:78-95).
        let (chosen, _) = try payload(for: Self.choiceId)
        let choice = try XCTUnwrap(chosen.fieldWithDataId(Int(Self.choiceId)) as? AMSChoiceGroupField)
        XCTAssertFalse(choice.hasSelection)
        choice.singleValue = 1
        let picked = ZinMessage(externalId: "x", numericTemplateId: 0, token: "", status: .newMessage)
        _ = picked.saveItems(template: chosen)
        XCTAssertEqual(stored(Self.choiceId, in: picked)?.type, .INTARRAY)
        XCTAssertEqual(stored(Self.choiceId, in: picked)?.intArrayValue, [1])

        let (read, _) = try payload(for: Self.choiceId)
        try XCTUnwrap(read.fieldWithDataId(Int(Self.choiceId)) as? AMSChoiceGroupField).markDataEntry()
        let reread = ZinMessage(externalId: "y", numericTemplateId: 0, token: "", status: .newMessage)
        _ = reread.saveItems(template: read)
        XCTAssertEqual(stored(Self.choiceId, in: reread)?.type, .INTARRAY)
        XCTAssertEqual(stored(Self.choiceId, in: reread)?.intArrayValue, [])
    }

    // MARK: - Entries (#17, #39)

    /// A root with a list card whose entry holds Qty, Echo and a required
    /// Must, with JS on Qty. The root card has a required, empty Plate.
    private func rootWithEntry(zinData: ZinData) throws -> (root: AMSTemplate, entry: AMSTemplate, message: ZinMessage) {
        let root = try template { pb in
            self.withPlate(&pb)
            var list = Ams_Protos_Template.ListCard()
            list.name = "Rows"
            list.root = false
            list.externalLabel = "Rows"
            list.externalID = 2
            list.dataID = Self.rowsId
            list.childTemplateNumericID = Self.childNumericId
            list.childTemplateID = "sv-child"
            list.allowAdd = true
            pb.listCards = [list]
        }
        var child = Ams_Protos_Template()
        child.name = "Row"
        child.externalID = "sv-child"
        child.externalNumericID = Self.childNumericId
        child.root = false
        var card = Ams_Protos_Template.FormCard()
        card.name = "Row"
        card.root = true
        card.externalID = 1
        card.textFields = [textField(Self.qtyId, "Qty"), textField(Self.echoId, "Echo"), textField(Self.mustId, "Must", required: true)]
        child.formCards = [card]
        child.jsFunctions = "function onQty(m) { return { data: { Echo: 'got ' + m.Qty } }; }"
        child.action = [onValueChange("onQty", of: Self.qtyId)]
        let entry = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: child.serializedData()))
        let message = composed(root, zinData: zinData)
        let listCard = try XCTUnwrap(root.getAllListCards().first)
        entry.prepareAsNewEntry(of: root, in: listCard, zinData: zinData)
        listCard.append(entry)
        return (root, entry, message)
    }

    /// In an entry's form the value goes into the entry and its own value
    /// change runs there; the root message is what is validated by its JS,
    /// checked against the entry's form (CardManager.java:478-481), and sent.
    func testSetValueInAnEntryWritesTheEntryAndSendsTheRootMessage() throws {
        let (zinData, _) = try store()
        let (root, entry, message) = try rootWithEntry(zinData: zinData)
        try text(entry, Self.mustId).stringValue = "yes"

        XCTAssertTrue(entry.messageRoot === root)
        XCTAssertTrue(entry.messageRoot.owningMessage === message)
        XCTAssertEqual(run(setValue(Self.qtyId, "3", full: true), on: entry, zinData: zinData), .sent)

        XCTAssertEqual(try text(entry, Self.echoId).stringValue, "got 3")
        let rows = try XCTUnwrap(sent(Self.rowsId, in: try posted(message))).value.mapArrayValue
        let row = try XCTUnwrap(rows.first).items
        XCTAssertEqual(row.first { $0.id == Self.qtyId }?.value.stringValue, "3")
        XCTAssertEqual(row.first { $0.id == Self.echoId }?.value.stringValue, "got 3")
        XCTAssertFalse(root.messageEditable, "the root form below won't auto-save the queued message")
        XCTAssertFalse(entry.messageEditable)
    }

    /// validateOnSend in an entry checks the entry's form, not the root's.
    func testValidateOnSendInAnEntryReportsTheEntrysForm() throws {
        let (zinData, _) = try store()
        let (root, entry, message) = try rootWithEntry(zinData: zinData)
        XCTAssertTrue(entry.messageRoot === root)

        let outcome = run(setValue(Self.qtyId, "3", full: true, validate: true), on: entry, zinData: zinData)

        guard case .invalid(let report) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertTrue(report.contains("Must"), report)
        XCTAssertFalse(report.contains("Plate"), report)
        XCTAssertNil(message.pendingRequest)
    }

    /// A partial send from an entry posts a copy of the root message.
    func testAPartialSendInAnEntryCopiesTheRootMessage() throws {
        let (zinData, context) = try store()
        // Held, as the route holds it: an entry's parent link is weak.
        let (root, entry, message) = try rootWithEntry(zinData: zinData)
        XCTAssertTrue(entry.messageRoot === root)

        XCTAssertEqual(run(setValue(Self.qtyId, "3", full: false), on: entry, zinData: zinData), .stayed)

        XCTAssertEqual(message.sendState, .none)
        let copy = try XCTUnwrap(try copies(in: context).first)
        XCTAssertEqual(copy.token, message.token)
        let rows = try XCTUnwrap(sent(Self.rowsId, in: try posted(copy))).value.mapArrayValue
        XCTAssertEqual(rows.first?.items.first { $0.id == Self.qtyId }?.value.stringValue, "3")
    }

    // MARK: - Send, Resend and Retry (#50, #198, #232)

    /// Without a settings block Android allows resend (AMSTemplate.java:64,
    /// 127-135); inside one, the proto's value, false when unset.
    func testResendIsAllowedByDefaultOnlyWithoutSettings() throws {
        XCTAssertTrue(try template().settings.resendAllowed)
        XCTAssertFalse(try template { pb in pb.settings.replyAllowed = true }.settings.resendAllowed)
        XCTAssertTrue(try template { pb in pb.settings.resendAllowed = true }.settings.resendAllowed)
    }

    @discardableResult
    private func queued(_ id: String, in context: ModelContext, state: SendState = .queued) throws -> ZinMessage {
        let m = ZinMessage(externalId: id, numericTemplateId: Self.rootNumericId, token: "tok-\(id)", status: .newMessage)
        m.items = [item(Self.statusId, .STRING, string: "Queued")]
        m.pendingRequest = Data([0x0a, 0x00])
        m.pendingFullSend = true
        m.sendState = state
        context.insert(m)
        try context.save()
        return m
    }

    private func stubGateway() {
        StubGateway.reset()
        URLProtocol.registerClass(StubGateway.self)
        addTeardownBlock {
            URLProtocol.unregisterClass(StubGateway.self)
            StubGateway.reset()
        }
    }

    /// Retry sends that message alone (Android schedules a job for its id,
    /// EditMessageUtils.kt:913-925), not the whole outbox.
    func testRetrySendsOnlyThatMessage() async throws {
        stubGateway()
        let (zinData, context) = try store(signedIn: true)
        StubGateway.reply("pm", .status(200, Data()))
        let failed = try queued("failed", in: context, state: .failed)
        failed.retryCount = ZinSettings.maxSendRetries + 1
        let waiting = try queued("waiting", in: context)

        await zinData.retrySend(failed)?.value

        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(failed.sendState, .sent)
        XCTAssertEqual(failed.retryCount, 0)
        XCTAssertEqual(waiting.sendState, .queued)
    }

    /// Retry Skipping Attachments posts with nothing uploaded
    /// (MessageSenderExtensions.kt:281-290): an attachment that would go to
    /// S3 first is not even tried.
    func testRetrySkippingAttachmentsPostsWithoutUploading() async throws {
        stubGateway()
        let (zinData, context) = try store(signedIn: true)
        StubGateway.reply("pm", .status(200, Data()))
        let failed = try queued("failed", in: context, state: .failed)
        failed.retryCount = ZinSettings.maxSendRetries + 1
        failed.pendingAttachments = [QueuedAttachment(externalId: "photo-1", mimeType: "image/jpeg", data: Data([1, 2, 3]), isImageOrSignature: true)]

        await zinData.retrySend(failed, skipAttachments: true)?.value

        XCTAssertTrue(failed.skipAttachments)
        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(failed.sendState, .sent)
    }

    /// Send on a message already in the outbox sends what is stored, now:
    /// no re-save, no new id (CardManager.java:433-446, 465-466).
    func testSendOnAQueuedMessageSendsItAsItIs() async throws {
        stubGateway()
        let (zinData, context) = try store(signedIn: true)
        StubGateway.reply("pm", .delayed(0.2, 200, Data()))
        let template = try template()
        let message = try queued("q-1", in: context)
        open(message, in: template, zinData: zinData)
        XCTAssertFalse(template.messageEditable)
        try text(template, Self.statusId).stringValue = "Edited in memory"

        XCTAssertEqual(ZinMessageSend.sendFull(root: template, message: message, location: nil, zinData: zinData), .sent)

        XCTAssertEqual(message.externalId, "q-1")
        XCTAssertEqual(stored(Self.statusId, in: message)?.stringValue, "Queued")
        XCTAssertEqual(message.pendingRequest, Data([0x0a, 0x00]))
        for _ in 0..<500 where message.sendState != .sent {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(message.sendState, .sent)
    }

    /// A single message asked for while a pass is running goes when that
    /// pass ends, in the same task.
    func testARetryDuringAFlushGoesWhenThePassEnds() async throws {
        stubGateway()
        let (zinData, context) = try store(signedIn: true)
        StubGateway.reply("pm", .delayed(0.3, 200, Data()))
        try queued("first", in: context)
        let flush = try XCTUnwrap(zinData.flushOutbox())
        let failed = try queued("failed", in: context, state: .failed)
        failed.retryCount = ZinSettings.maxSendRetries + 1

        XCTAssertNil(zinData.retrySend(failed), "a pass is running")
        await flush.value

        XCTAssertEqual(StubGateway.hits("pm"), 2)
        XCTAssertEqual(failed.sendState, .sent)
    }

    /// A flush of the whole queue asked for while a Retry's pass runs — a
    /// new send's, the foreground's — isn't dropped: the retry's pass sends
    /// the retried message alone, so the rest would otherwise wait for the
    /// next foreground or reconnect.
    func testAFlushAskedForDuringARetryGoesWhenItEnds() async throws {
        stubGateway()
        let (zinData, context) = try store(signedIn: true)
        StubGateway.reply("pm", .delayed(0.3, 200, Data()))
        let failed = try queued("failed", in: context, state: .failed)
        failed.retryCount = ZinSettings.maxSendRetries + 1
        let retry = try XCTUnwrap(zinData.retrySend(failed))
        let waiting = try queued("waiting", in: context)

        XCTAssertNil(zinData.flushOutbox(), "a pass is running")
        await retry.value

        XCTAssertEqual(StubGateway.hits("pm"), 2)
        XCTAssertEqual(failed.sendState, .sent)
        XCTAssertEqual(waiting.sendState, .sent)
    }

    /// A set-value full send on a message being sent this moment leaves
    /// that send alone: saved into and queued again, its request was swapped
    /// mid-flight, and the send under way then settled it as sent and threw
    /// the new request away — with a new id on the row besides.
    func testASetValueSendOnAMessageInFlightLeavesItsSendAlone() async throws {
        stubGateway()
        let (zinData, context) = try store(signedIn: true)
        StubGateway.reply("pm", .delayed(0.4, 200, Data()))
        let template = try template()
        let message = try queued("q-1", in: context)
        open(message, in: template, zinData: zinData)
        let flush = try XCTUnwrap(zinData.flushOutbox())
        for _ in 0..<500 where message.sendState != .sending {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(message.sendState, .sending)

        XCTAssertEqual(run(setValue(full: true), on: template, zinData: zinData), .sent)

        XCTAssertEqual(message.externalId, "q-1")
        XCTAssertEqual(message.pendingRequest, Data([0x0a, 0x00]))
        XCTAssertEqual(stored(Self.statusId, in: message)?.stringValue, "Queued")
        await flush.value
        XCTAssertEqual(StubGateway.hits("pm"), 1)
        XCTAssertEqual(message.sendState, .sent)
    }

    /// A new send comes with its own attachments, which go up first: a
    /// Retry Skipping Attachments left on the message from an earlier send
    /// must not skip them.
    func testANewSendClearsARetrysSkipAttachments() throws {
        let (zinData, context) = try store()
        let message = ZinMessage(externalId: "m-1", numericTemplateId: Self.rootNumericId, token: "tok", status: .newMessage)
        message.skipAttachments = true
        context.insert(message)

        zinData.enqueueMessage(message, requestData: Data([1]), attachments: [], fullSend: true)

        XCTAssertFalse(message.skipAttachments)
    }

    // MARK: - Which actions the form offers (CardManager.java:372-419)

    private func offered(_ template: AMSTemplate, _ message: ZinMessage?) throws -> ZinMessageSend.MessageActions {
        template.adoptStatus(of: message)
        return ZinMessageSend.MessageActions(form: template, message: message, card: try XCTUnwrap(template.rootCard()))
    }

    private func message(_ state: SendState, fullySent: Bool = false, incoming: Bool = false,
                         in context: ModelContext) -> ZinMessage {
        let m = ZinMessage(externalId: UUID().uuidString, numericTemplateId: Self.rootNumericId, token: "tok", status: .newMessage)
        m.sendState = state
        m.fullySent = fullySent
        m.incoming = incoming
        context.insert(m)
        return m
    }

    /// Send on an editable or outbox message, Save Draft on an editable one,
    /// Reply on a received one, Resend on SENT / SENT_FAILED / SENDING, Retry
    /// on SENT_FAILED — and none of them off the message's own form.
    func testTheFormOffersTheMessageActionsAndroidDoes() throws {
        let (_, context) = try store()
        typealias Offer = ZinMessageSend.MessageActions
        let nothing = Offer(form: try template(), message: nil, card: nil)
        func offer(send: Bool = false, saveDraft: Bool = false, reply: Bool = false,
                   resend: Bool = false, retry: Bool = false) -> Offer {
            var o = nothing
            (o.send, o.saveDraft, o.reply, o.resend, o.retry) = (send, saveDraft, reply, resend, retry)
            return o
        }

        let draft = ZinMessage(externalId: "new", numericTemplateId: Self.rootNumericId, token: "tok", status: .newMessage)
        XCTAssertEqual(try offered(template(), draft), offer(send: true, saveDraft: true))
        XCTAssertEqual(try offered(template(), message(.queued, in: context)), offer(send: true))
        XCTAssertEqual(try offered(template(), message(.offlineQueued, in: context)), offer(send: true))
        XCTAssertEqual(try offered(template(), message(.sending, in: context)), offer(resend: true))
        XCTAssertEqual(try offered(template(), message(.failed, in: context)), offer(resend: true, retry: true))
        XCTAssertEqual(try offered(template(), message(.sent, fullySent: true, in: context)), offer(resend: true))

        // Reply needs the template's leave; with a settings block, Resend
        // needs its own too.
        let replying = try template { pb in pb.settings.replyAllowed = true }
        XCTAssertEqual(try offered(replying, message(.none, incoming: true, in: context)), offer(reply: true))
        XCTAssertEqual(try offered(replying, message(.failed, in: context)), offer(retry: true))
        XCTAssertEqual(try offered(template(), message(.none, incoming: true, in: context)), offer())

        // Advanced options put Send and Save Draft on the cards that ask.
        let advanced = try template { pb in
            pb.settings.advancedOptionsAllowed = true
            pb.formCards[0].showSendCommand = false
            pb.formCards[0].showSaveDraftCommand = true
        }
        XCTAssertEqual(try offered(advanced, draft), offer(saveDraft: true))

        // No card, no Send or Save Draft (CardManager.java:394, 407).
        let noCard = try template()
        noCard.adoptStatus(of: draft)
        XCTAssertEqual(Offer(form: noCard, message: draft, card: nil), offer())

        // An entry's form: its card's commands only.
        let (zinData, _) = try store()
        let (root, entry, rootMessage) = try rootWithEntry(zinData: zinData)
        XCTAssertTrue(entry.messageRoot === root)
        XCTAssertEqual(Offer(form: entry, message: nil, card: entry.rootCard()), offer())
        XCTAssertEqual(Offer(form: entry, message: rootMessage, card: entry.rootCard()), offer())
        XCTAssertEqual(Offer(form: root, message: rootMessage, card: root.rootCard()), offer(send: true, saveDraft: true))
    }
}
