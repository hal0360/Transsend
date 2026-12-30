//
//  MessageListTextTests.swift
//  TranssendTests
//
//  The task list's text as Android keeps it: a message's summary and title
//  rendered at each save (AMSMessage.update, AMSMessage.java:350-357) and
//  listed from there (MessageManager.java:84, MessageViewHolder.java:49-74);
//  a dynamic choice group held as its indices until the sender posts
//  (MessageSenderExtensions.kt:185-222, 342); the message actions only on a
//  root template (CardManager.java:372-389, 623-626); and the list screens
//  drawing from the renderer's copy of a list.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class MessageListTextTests: XCTestCase {

    // MARK: - Fixtures and builders

    private static let templateId: Int64 = 88_001
    private static let codeListId: Int64 = 88_101
    private static let noteId: Int32 = 10, dynamicId: Int32 = 15, choicesId: Int32 = 16, codeId: Int32 = 18

    private var containers: [ModelContainer] = []

    private func text(_ id: Int32, _ label: String) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label; f.externalLabel = label
        f.externalID = id; f.dataID = id; f.order = 1000 + id
        f.type = .singleLine
        return f
    }

    /// Summary template parts: a String is a STRING part, an Int32 a DATA part.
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

    /// "Inspection": a Note, a dynamic multiple group whose choices are the
    /// Choices field's comma-separated text, and a Code list field; summary
    /// "Note {note} / {dynamic} @ {code}", title "{note}".
    private func templateProto(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) -> Ams_Protos_Template {
        var card = Ams_Protos_Template.FormCard()
        card.name = "Main"; card.externalID = 1; card.root = true
        card.textFields = [text(Self.noteId, "Note"), text(Self.choicesId, "Choices")]
        var dynamic = Ams_Protos_Template.ChoiceGroupField()
        dynamic.label = "Dyn"; dynamic.externalLabel = "Dyn"
        dynamic.externalID = Self.dynamicId; dynamic.dataID = Self.dynamicId; dynamic.order = 1015
        dynamic.type = .multiple
        dynamic.choices = ["S1", "S2"]
        dynamic.isDynamic = true
        dynamic.valueDataID = Self.dynamicId
        dynamic.choicesDataID = Self.choicesId
        card.choiceGroupFields = [dynamic]
        var code = Ams_Protos_Template.ListField()
        code.label = "Code"; code.externalLabel = "Code"
        code.externalID = Self.codeId; code.dataID = Self.codeId; code.order = 1018
        code.numericListID = Self.codeListId
        card.listFields = [code]
        var pb = Ams_Protos_Template()
        pb.name = "Inspection"
        pb.externalID = "inspection"
        pb.externalNumericID = Self.templateId
        pb.root = true
        pb.formCards = [card]
        pb.summaryTemplate = parts("Note ", Self.noteId, " / ", Self.dynamicId, " @ ", Self.codeId)
        pb.titleTemplate = parts(Self.noteId)
        edit(&pb)
        return pb
    }

    /// The Codes list (STRING ids at 1), its rows' summary "{name}".
    private func codeList(name: String) -> Ams_Protos_ListDownloadResponse {
        var card = Ams_Protos_Template.FormCard()
        card.name = "CodeRow"; card.externalID = 1; card.root = true
        card.textFields = [text(1, "Code"), text(2, "Name")]
        var rowTemplate = Ams_Protos_Template()
        rowTemplate.name = "CodeRow"; rowTemplate.externalID = "code-row"; rowTemplate.externalNumericID = 88_201
        rowTemplate.root = true
        rowTemplate.formCards = [card]
        rowTemplate.summaryTemplate = parts(Int32(2))
        var list = Ams_Protos_List()
        list.name = "Codes"; list.externalID = "codes"; list.externalNumericID = Self.codeListId
        list.identityClassType = .string; list.identityFieldID = 1
        list.noSelectionMessage = "Pick a code"
        list.indexFieldID = 1
        list.template = [rowTemplate]
        func wire(_ id: Int32, _ value: String) -> Ams_Protos_Data.Item {
            var item = Ams_Protos_Data.Item()
            item.id = id
            item.key = "k\(id)"
            item.value.type = .string
            item.value.stringValue = value
            return item
        }
        var row = Ams_Protos_Data()
        row.items = [wire(1, "Z-1"), wire(2, name)]
        var items = Ams_Protos_ListItems()
        items.listID = "codes"
        items.items = [row]
        var res = Ams_Protos_ListDownloadResponse()
        res.lists = [list]
        res.items = [items]
        return res
    }

    /// A signed-out ZinData on its own store, holding the template and the
    /// Codes list. Signed out so nothing queued reaches the outbox flush.
    private func store(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> (ZinData, ModelContext) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        let pb = templateProto(edit)
        context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                   sourceSummaryTemplate: "", sourceTitleTemplate: "", longName: pb.longName,
                                   root: pb.root, fullTemplate: try pb.serializedData()))
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        XCTAssertNil(zinData.storeLists(codeList(name: "North")))
        return (zinData, context)
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", strings: [String] = [],
                      ints: [Int32] = [], rows: [MapArray] = []) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: strings, intValue: 0,
                    intArrayValue: ints, floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: rows)
    }

    /// Note "Hello", choices "a,b,c" with a and c picked, code Z-1.
    private var filled: [MessageItem] {
        [item(Self.noteId, .STRING, string: "Hello"), item(Self.choicesId, .STRING, string: "a,b,c"),
         item(Self.dynamicId, .INTARRAY, ints: [0, 2]), item(Self.codeId, .STRING, string: "Z-1")]
    }

    /// `filled` with the group as a sent or received message holds it: the
    /// labels picked, a STRING_LIST.
    private var labelled: [MessageItem] {
        filled.map { $0.id == Self.dynamicId ? item(Self.dynamicId, .STRINGARRAY, strings: ["a", "c"]) : $0 }
    }

    private static let rowsId: Int32 = 30
    private static let childTemplateId: Int64 = 88_002

    /// "Inspection Row", the Rows card's child: the Choices field and the
    /// dynamic group on them, titled "{dynamic}".
    private func storeChildTemplate(_ context: ModelContext) throws {
        var card = Ams_Protos_Template.FormCard()
        card.name = "Row"; card.externalID = 1; card.root = true
        card.textFields = [text(Self.choicesId, "Choices")]
        var dynamic = Ams_Protos_Template.ChoiceGroupField()
        dynamic.label = "Dyn"; dynamic.externalLabel = "Dyn"
        dynamic.externalID = Self.dynamicId; dynamic.dataID = Self.dynamicId; dynamic.order = 1015
        dynamic.type = .multiple
        dynamic.isDynamic = true
        dynamic.valueDataID = Self.dynamicId
        dynamic.choicesDataID = Self.choicesId
        card.choiceGroupFields = [dynamic]
        var pb = Ams_Protos_Template()
        pb.name = "Inspection Row"
        pb.externalID = "inspection-row"
        pb.externalNumericID = Self.childTemplateId
        pb.root = false
        pb.formCards = [card]
        pb.titleTemplate = parts(Self.dynamicId)
        context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                   sourceSummaryTemplate: "", sourceTitleTemplate: "", longName: pb.longName,
                                   root: pb.root, fullTemplate: try pb.serializedData()))
        try context.save()
    }

    /// The message's own form, loaded with `items` as a form loads them.
    private func form(_ zinData: ZinData, for message: ZinMessage?, items: [MessageItem]) throws -> AMSTemplate {
        let template = try XCTUnwrap(zinData.templateFor(numericId: Self.templateId))
        template.adoptStatus(of: message)
        template.repopulate(mssItems: items, zinData: zinData)
        template.popolateMeta(mssItems: items)
        template.resolveDynamicChoiceSelections()
        return template
    }

    private func newMessage() -> ZinMessage {
        ZinMessage(externalId: UUID().uuidString, numericTemplateId: Self.templateId, token: "tok", status: .newMessage)
    }

    private func value(_ id: Int32, in items: [MessageItem]) -> MessageItem? {
        items.first { $0.id == id }
    }

    private func catalogue(_ zinData: ZinData) throws -> AMSTemplate {
        try XCTUnwrap(zinData.templateFor(numericId: Self.templateId))
    }

    // MARK: - Draft saves (F22, F23, S8)

    /// A draft save stores the row's text, and holds a dynamic group as its
    /// indices, so the summary reads "a, c" as Android's does before a send.
    func testADraftSaveStoresItsRowTextWithTheGroupsIndices() throws {
        let (zinData, _) = try store()
        let message = newMessage()
        let root = try form(zinData, for: message, items: filled)

        message.saveDraftItems(template: root, zinData: zinData)
        zinData.safeDraft(message: message)

        XCTAssertEqual(value(Self.dynamicId, in: message.items)?.type, .INTARRAY)
        XCTAssertEqual(value(Self.dynamicId, in: message.items)?.intArrayValue, [0, 2])
        XCTAssertEqual(message.summaryText, "Note Hello / a, c @ North")
        XCTAssertEqual(message.titleText, "Hello")
        XCTAssertNotNil(message.lastUpdated)
        let temp = try catalogue(zinData)
        XCTAssertEqual(MainPageView.rowSummary(message: message, template: temp, zinData: zinData), "Note Hello / a, c @ North")
        XCTAssertEqual(MainPageView.rowTitle(message: message, template: temp, zinData: zinData), "Hello")

        // Reopened, the draft picks the same choices.
        let reopened = try form(zinData, for: message, items: message.items)
        let group = try XCTUnwrap(reopened.fieldWithDataId(Int(Self.dynamicId)) as? AMSChoiceGroupField)
        XCTAssertEqual(group.selections, [0, 2])
    }

    /// The send still posts the labels, whatever the draft holds.
    func testASendStillPostsTheLabels() throws {
        let (zinData, _) = try store()
        let message = newMessage()
        let root = try form(zinData, for: message, items: filled)
        _ = message.saveItems(template: root, zinData: zinData)
        XCTAssertEqual(value(Self.dynamicId, in: message.items)?.type, .STRINGARRAY)
        XCTAssertEqual(value(Self.dynamicId, in: message.items)?.stringArrayValue, ["a", "c"])
    }

    /// The row keeps its stored text when the template goes, and when a list
    /// it names changes, as Android lists what it stored; a later save
    /// renders it afresh.
    func testTheRowKeepsItsStoredTextUntilTheNextSave() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        let root = try form(zinData, for: message, items: filled)
        message.saveDraftItems(template: root, zinData: zinData)
        zinData.safeDraft(message: message)

        XCTAssertNil(zinData.storeLists(codeList(name: "South")))
        let temp = try catalogue(zinData)
        XCTAssertEqual(MainPageView.rowSummary(template: temp, items: message.items, zinData: zinData),
                       "Note Hello / a, c @ South", "rendered now it would change")
        XCTAssertEqual(MainPageView.rowSummary(message: message, template: temp, zinData: zinData), "Note Hello / a, c @ North")

        zinData.safeDraft(message: message)
        XCTAssertEqual(message.summaryText, "Note Hello / a, c @ South")

        try context.delete(model: ZinTemplate.self)
        try context.save()
        XCTAssertEqual(MainPageView.rowTitle(message: message, template: nil, zinData: zinData), "Error Template Missing")
        XCTAssertEqual(MainPageView.rowSummary(message: message, template: nil, zinData: zinData), "Note Hello / a, c @ South",
                       "the summary it stored, not 'Template Missing'")

        // Saved with no template: what ParserUtils stores then.
        zinData.safeDraft(message: message)
        XCTAssertEqual(message.summaryText, "Template Missing")
        XCTAssertEqual(message.titleText, "Hello", "the title needs a template to change")
    }

    /// A row no save of this build has touched renders as before.
    func testARowStoredBeforeRendersLive() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        message.items = filled
        context.insert(message)
        let temp = try catalogue(zinData)
        XCTAssertNil(message.summaryText)
        XCTAssertEqual(MainPageView.rowSummary(message: message, template: temp, zinData: zinData), "Note Hello / a, c @ North")
        XCTAssertEqual(MainPageView.rowTitle(message: message, template: temp, zinData: zinData), "Hello")
        XCTAssertEqual(MainPageView.rowSummary(message: message, template: nil, zinData: zinData), "Template Missing")
        XCTAssertEqual(MainPageView.rowTitle(message: message, template: nil, zinData: zinData), "Error Template Missing")
    }

    /// Android stores a title only from a template with title items, and
    /// never clears it; without one the row is titled with the template's
    /// name as it is now.
    func testTheTitleIsStoredOnlyFromATemplateWithTitleItems() throws {
        let (zinData, _) = try store { $0.clearTitleTemplate() }
        let message = newMessage()
        message.items = filled
        let untitled = try catalogue(zinData)
        message.storeListTexts(template: untitled, zinData: zinData)
        XCTAssertNil(message.titleText)
        XCTAssertEqual(MainPageView.rowTitle(message: message, template: untitled, zinData: zinData), "Inspection")

        var titledProto = templateProto()
        titledProto.titleTemplate = parts("Job ", Self.noteId)
        let titled = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: titledProto.serializedData()))
        message.storeListTexts(template: titled, zinData: zinData)
        XCTAssertEqual(message.titleText, "Job Hello")

        message.storeListTexts(template: untitled, zinData: zinData)
        XCTAssertEqual(message.titleText, "Job Hello", "kept")
        XCTAssertEqual(MainPageView.rowTitle(message: message, template: untitled, zinData: zinData), "Job Hello")
    }

    // MARK: - Sends

    /// Queued and sending, the message holds the indices and its row reads
    /// "a, c"; once the server answers the post, the labels the request
    /// carried, and the server's values over them, as Android's SENT save.
    func testASendHoldsTheIndicesUntilThePostIsAnswered() throws {
        let (zinData, _) = try store()
        let message = newMessage()
        let root = try form(zinData, for: message, items: filled)

        XCTAssertEqual(ZinMessageSend.sendFull(root: root, message: message, location: nil, zinData: zinData), .sent)

        XCTAssertEqual(value(Self.dynamicId, in: message.items)?.type, .INTARRAY)
        XCTAssertEqual(message.summaryText, "Note Hello / a, c @ North")
        let request = try Ams_Protos_PostMessageRequest(serializedBytes: try XCTUnwrap(message.pendingRequest))
        let posted = MessageItem.items(fromWire: request.message.data)
        XCTAssertEqual(value(Self.dynamicId, in: posted)?.stringArrayValue, ["a", "c"], "the request posts the labels")

        let answer = AMSPostMessageResponse(messageId: nil, numericMessageId: 1,
                                            modifiedItems: [item(Self.noteId, .STRING, string: "Filed")])
        zinData.settle(message, after: .sent(answer))

        XCTAssertEqual(value(Self.dynamicId, in: message.items)?.type, .STRINGARRAY)
        XCTAssertEqual(value(Self.dynamicId, in: message.items)?.stringArrayValue, ["a", "c"])
        XCTAssertEqual(value(Self.codeId, in: message.items)?.stringValue, "Z-1")
        XCTAssertEqual(message.summaryText, "Note Filed / [a, c] @ North", "rendered after the server's values")
        XCTAssertEqual(message.titleText, "Filed")
    }

    /// Only a post the server answered converts: a refusal does, as
    /// `setMessageStatusAfterError` saves the converted map; attachments
    /// not all up, a dropped connection and nothing to post don't.
    func testOnlyAnAnsweredPostTakesTheLabels() throws {
        let (zinData, _) = try store()
        let message = newMessage()
        let root = try form(zinData, for: message, items: filled)
        XCTAssertEqual(ZinMessageSend.sendFull(root: root, message: message, location: nil, zinData: zinData), .sent)

        for outcome: ZinData.SendOutcome in [.attachmentsIncomplete(progressed: false), .interrupted, .rejected(status: nil)] {
            let before = message.lastUpdated
            zinData.settle(message, after: outcome)
            XCTAssertEqual(value(Self.dynamicId, in: message.items)?.type, .INTARRAY, "\(outcome)")
            XCTAssertEqual(message.summaryText, "Note Hello / a, c @ North")
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(message.lastUpdated), try XCTUnwrap(before), "each is a save")
        }

        zinData.settle(message, after: .rejected(status: 500))
        XCTAssertEqual(value(Self.dynamicId, in: message.items)?.stringArrayValue, ["a", "c"])
        XCTAssertEqual(message.summaryText, "Note Hello / [a, c] @ North")
        XCTAssertNotNil(message.pendingRequest, "kept for the next attempt")
    }

    /// The conversion reaches each list-card entry's row, and leaves any
    /// value the request didn't post as labels alone.
    func testPostedLabelsReachEntriesAndNothingElse() {
        let held = [
            item(20, .INTARRAY, ints: [1]),
            item(21, .STRING, string: "x"),
            item(22, .INTARRAY, ints: [0]),
            item(41, .MAPARRAY, rows: [MapArray(items: [item(5, .INTARRAY, ints: [0])]),
                                       MapArray(items: [item(5, .INTARRAY, ints: [1]), item(6, .STRING, string: "keep")])]),
            item(50, .MAP, rows: [MapArray(items: [item(5, .INTARRAY, ints: [0])])]),
        ]
        let posted = [
            item(20, .STRINGARRAY, strings: ["b"]),
            item(21, .STRINGARRAY, strings: ["x"]),
            item(22, .INTARRAY, ints: [0]),
            item(41, .MAPARRAY, rows: [MapArray(items: [item(5, .STRINGARRAY, strings: ["p"])]),
                                       MapArray(items: [item(5, .STRINGARRAY, strings: ["q"]), item(6, .STRING, string: "keep")])]),
            item(50, .MAP, rows: [MapArray(items: [item(5, .STRINGARRAY, strings: ["p"])])]),
        ]
        let merged = ZinMessage.withPostedLabels(held, from: posted)
        XCTAssertEqual(merged[0].type, .STRINGARRAY)
        XCTAssertEqual(merged[0].stringArrayValue, ["b"])
        XCTAssertEqual(merged[0].intArrayValue, [])
        XCTAssertEqual(merged[0].key, "k20")
        XCTAssertEqual(merged[1].stringArrayValue, ["x"])
        XCTAssertEqual(merged[1].stringValue, "")
        XCTAssertEqual(merged[2].type, .INTARRAY, "a static group's indices")
        XCTAssertEqual(merged[3].mapArrayValue.map { $0.items[0].stringArrayValue }, [["p"], ["q"]])
        XCTAssertEqual(merged[3].mapArrayValue[1].items[1].stringValue, "keep")
        XCTAssertEqual(merged[4].mapArrayValue[0].items[0].type, .INTARRAY, "a sub-form's map, as the sender leaves it")
    }

    /// A Retry is a save too (CardManager.prepareMessageForRetrySend).
    func testARetryStoresTheRowText() throws {
        let (zinData, context) = try store()
        let message = newMessage()
        message.items = filled
        message.sendState = .failed
        context.insert(message)
        zinData.retrySend(message)
        XCTAssertEqual(message.summaryText, "Note Hello / a, c @ North")
    }

    /// An entry's row reads its record: the indices while the message is
    /// editable, as Android's entry map holds them once the form has them;
    /// on a message no longer editable, the map as stored — labels the
    /// message carried stay labels until something writes the group, and
    /// indices stay indices.
    func testARecordHoldsTheIndicesWhileTheMessageIsEditable() throws {
        let (zinData, _) = try store()
        let editable = try form(zinData, for: nil, items: labelled)
        XCTAssertEqual(value(Self.dynamicId, in: ZinMessage.record(of: editable, zinData: zinData))?.intArrayValue, [0, 2])

        let received = newMessage()
        received.incoming = true
        let readOnly = try form(zinData, for: received, items: labelled)
        XCTAssertFalse(readOnly.messageEditable)
        XCTAssertEqual(value(Self.dynamicId, in: ZinMessage.record(of: readOnly, zinData: zinData))?.stringArrayValue, ["a", "c"])
        XCTAssertEqual(value(Self.dynamicId, in: ZinMessage.record(of: readOnly, zinData: zinData))?.type, .STRINGARRAY)

        // Stored as indices — a queued message's, or a server's INT_LIST —
        // they stay indices.
        let asIndices = try form(zinData, for: received, items: filled)
        XCTAssertEqual(value(Self.dynamicId, in: ZinMessage.record(of: asIndices, zinData: zinData))?.intArrayValue, [0, 2])

        // A write (JS, a remote load) replaces the labels with indices, as
        // it replaces Android's STRING_LIST with an INT_LIST.
        let group = try XCTUnwrap(readOnly.fieldWithDataId(Int(Self.dynamicId)) as? AMSChoiceGroupField)
        group.setSelections([1], choiceCount: 3)
        XCTAssertNil(group.loadedLabels)
        XCTAssertEqual(value(Self.dynamicId, in: ZinMessage.record(of: readOnly, zinData: zinData))?.intArrayValue, [1])
    }

    /// Resizing a group's slots to its choices, or a view reading it, is no
    /// write: the labels stand. A value loaded again replaces them.
    func testOnlyAWriteReplacesTheLoadedLabels() throws {
        let (zinData, _) = try store()
        let received = newMessage()
        received.incoming = true
        let readOnly = try form(zinData, for: received, items: labelled)
        let group = try XCTUnwrap(readOnly.fieldWithDataId(Int(Self.dynamicId)) as? AMSChoiceGroupField)
        XCTAssertEqual(group.loadedLabels?.stringArrayValue, ["a", "c"])
        group.markDataEntry()
        group.fitSelections(toChoiceCount: 5)
        XCTAssertEqual(group.loadedLabels?.stringArrayValue, ["a", "c"])

        readOnly.repopulate(mssItems: filled, zinData: zinData)
        readOnly.resolveDynamicChoiceSelections()
        XCTAssertNil(group.loadedLabels, "indices loaded over them")
    }

    /// A list-card entry's row on each kind of message: a queued one's
    /// entry holds the indices its draft had and reads "a, c"; a sent or
    /// received one's holds the labels and reads "[a, c]", as Android's
    /// row prints the STRING_LIST it holds (ParserUtils.java:74-112).
    func testAnEntryRowReadsItsMapAsTheMessageHoldsIt() throws {
        let (zinData, context) = try store { pb in
            var lc = Ams_Protos_Template.ListCard()
            lc.name = "Rows"; lc.externalLabel = "Rows"; lc.externalID = 3; lc.order = 3; lc.root = false
            lc.dataID = Self.rowsId; lc.childTemplateNumericID = Self.childTemplateId; lc.childTemplateID = "inspection-row"
            pb.listCards = [lc]
        }
        try storeChildTemplate(context)

        func entryTitle(of message: ZinMessage, entry items: [MessageItem]) throws -> String {
            message.items = filled + [item(Self.rowsId, .MAPARRAY, rows: [MapArray(items: items)])]
            let root = try XCTUnwrap(zinData.templateFor(numericId: Self.templateId))
            _ = root.load(message, zinData: zinData)
            let entry = try XCTUnwrap(root.getAllListCards().first?.templates.first)
            return ZinListCardRows.title(of: entry, data: ZinListCardRows.data(of: entry, zinData: zinData), zinData: zinData)
        }
        let indices = [item(Self.choicesId, .STRING, string: "a,b,c"), item(Self.dynamicId, .INTARRAY, ints: [0, 2])]
        let labels = [item(Self.choicesId, .STRING, string: "a,b,c"), item(Self.dynamicId, .STRINGARRAY, strings: ["a", "c"])]

        let queued = newMessage()
        context.insert(queued)
        queued.sendState = .queued
        XCTAssertEqual(try entryTitle(of: queued, entry: indices), "a, c")

        let sent = newMessage()
        context.insert(sent)
        sent.sendState = .sent
        sent.fullySent = true
        XCTAssertEqual(try entryTitle(of: sent, entry: labels), "[a, c]")

        let received = newMessage()
        context.insert(received)
        received.incoming = true
        XCTAssertEqual(try entryTitle(of: received, entry: labels), "[a, c]")
        XCTAssertEqual(try entryTitle(of: received, entry: indices), "a, c", "a server's INT_LIST")

        // A draft reopened with labels reads its indices, which the form
        // resolved them into and its save writes.
        let draft = newMessage()
        context.insert(draft)
        XCTAssertEqual(try entryTitle(of: draft, entry: labels), "a, c")
    }

    // MARK: - Downloads and opening

    private func wire(_ id: Int32, _ value: String) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        item.value.type = .string
        item.value.stringValue = value
        return item
    }

    /// An arrival, an applied UPDATE and the first open of the task are
    /// each a save that renders the row's text (DownloadMessagesAction.java
    /// :233, 296; CardManager.java:166-170).
    func testDownloadsUpdatesAndTheFirstOpenStoreTheRowText() throws {
        let (zinData, context) = try store()
        var task = Ams_Protos_Message()
        task.externalID = "srv-1"
        task.numericTemplateID = Self.templateId
        task.token = "job-1"
        task.data.items = [wire(Self.noteId, "Arrived"), wire(Self.codeId, "Z-1")]
        var missing = Ams_Protos_Message()
        missing.externalID = "srv-2"
        missing.numericTemplateID = 99_999
        missing.data.items = [wire(Self.noteId, "Orphan")]
        var response = Ams_Protos_DownloadMessagesResponse()
        response.messages = [task, missing]
        try zinData.applyDownload(response)

        let stored = try context.fetch(FetchDescriptor<ZinMessage>())
        let received = try XCTUnwrap(stored.first { $0.externalId == "srv-1" })
        let orphan = try XCTUnwrap(stored.first { $0.externalId == "srv-2" })
        XCTAssertEqual(received.summaryText, "Note Arrived /  @ North")
        XCTAssertEqual(received.titleText, "Arrived")
        XCTAssertEqual(orphan.summaryText, "Template Missing")
        XCTAssertNil(orphan.titleText)

        var update = Ams_Protos_Message()
        update.externalID = "upd-1"
        update.numericTemplateID = Self.templateId
        update.token = "job-1"
        update.type = .update
        update.data.items = [wire(Self.noteId, "Updated")]
        var second = Ams_Protos_DownloadMessagesResponse()
        second.messages = [update]
        try zinData.applyDownload(second)
        XCTAssertEqual(received.summaryText, "Note Updated /  @ North")

        received.summaryText = "stale"
        XCTAssertTrue(zinData.open(received))
        XCTAssertEqual(received.summaryText, "Note Updated /  @ North", "the first open saves it")
        received.summaryText = "stale"
        zinData.backToRoot()
        XCTAssertTrue(zinData.open(received))
        XCTAssertEqual(received.summaryText, "stale", "only the first")
        zinData.backToRoot()
    }

    // MARK: - Message actions (#232)

    /// Android asks `currentForm().isRoot()` before every message action,
    /// so a message on a template that isn't a root template offers none.
    func testATemplateThatIsntRootOffersNoMessageActions() throws {
        let (zinData, context) = try store { pb in
            pb.root = false
            pb.settings.replyAllowed = true
            pb.settings.resendAllowed = true
        }
        let card = try catalogue(zinData).rootCard()
        for state in [SendState.none, .queued, .sending, .failed, .sent] {
            for incoming in [false, true] {
                let message = newMessage()
                message.sendState = state
                message.fullySent = state == .sent
                message.incoming = incoming
                context.insert(message)
                let template = try catalogue(zinData)
                template.adoptStatus(of: message)
                XCTAssertEqual(ZinMessageSend.MessageActions(form: template, message: message, card: card),
                               ZinMessageSend.MessageActions(form: template, message: nil, card: nil),
                               "\(state), incoming \(incoming)")
            }
        }

        let (rooted, rootedContext) = try store { pb in pb.settings.replyAllowed = true }
        let task = newMessage()
        task.incoming = true
        rootedContext.insert(task)
        let root = try catalogue(rooted)
        root.adoptStatus(of: task)
        XCTAssertTrue(ZinMessageSend.MessageActions(form: root, message: task, card: root.rootCard()).reply)
    }

    // MARK: - The list screens' copy of a list (F24)

    /// Fields and screens read the list's name, prompt and categories from
    /// the renderer's copy, taken again when a sync replaces the lists.
    func testTheListFormatCarriesWhatTheScreensDraw() throws {
        let (zinData, _) = try store()
        let format = try XCTUnwrap(zinData.listFormat(numericId: Self.codeListId))
        XCTAssertEqual(format.name, "Codes")
        XCTAssertEqual(format.noSelectionMessage, "Pick a code")
        XCTAssertEqual(format.categoryNames, ["Z-1"])
        XCTAssertFalse(format.usesSummaryTemplate)
        XCTAssertNotNil(format.templateData)
        XCTAssertEqual(ZinListFieldView.prompt(noSelectionMessage: format.noSelectionMessage), "Pick a code")
        XCTAssertEqual(ZinListFieldView.prompt(noSelectionMessage: "  "), "Select Item From List")

        let stored = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.codeListId)))
        let row = try XCTUnwrap(stored.listItems.first).items
        XCTAssertEqual(ZinListDetailView.selectionText(list: format, row: row, displayItems: nil, zinData: zinData), "North")
        XCTAssertEqual(ZinListDetailView.selectionText(list: stored, row: row, displayItems: nil, zinData: zinData), "North")

        XCTAssertNil(zinData.storeLists(codeList(name: "South")))
        XCTAssertEqual(zinData.listFormat(numericId: Self.codeListId)?.template.map { $0 === format.template }, false,
                       "a sync replaces it")
    }
}
