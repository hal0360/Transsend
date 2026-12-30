//
//  ListCardModelTests.swift
//  TranssendTests
//
//  List-card entries as the model holds them, against Android's one
//  MAP_LIST per card: made when the message loads, the single source for
//  JS, validation, the room check and the save, inheriting the message's
//  editability and status, and kept verbatim when the child is missing.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ListCardModelTests: XCTestCase {

    // MARK: - Fixtures

    private func fixture(_ name: String, _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        edit(&pb)
        return pb
    }

    private var containers: [ModelContainer] = []

    /// A signed-out ZinData on its own store, holding the Daily Timesheet and,
    /// unless `withChild` is false, its "Timesheet Hour Entry" child.
    private func store(parent parentEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       child childEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       withChild: Bool = true) throws -> (ZinData, ModelContext, Int64) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        var pbs = [try fixture("3. Daily Timesheet_proto.txt", parentEdit)]
        if withChild { pbs.append(try fixture("Timesheet Hour Entry_proto.txt", childEdit)) }
        for pb in pbs {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        return (zinData, context, pbs[0].externalNumericID)
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", ints: [Int32] = [],
                      long: Int64 = 0, rows: [MapArray] = []) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: [], intValue: 0,
                    intArrayValue: ints, floatValue: 0, doubleValue: 0, longValue: long, mapArrayValue: rows)
    }

    private func today(_ hour: Int, _ minute: Int) -> Int64 {
        Int64(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!.timeIntervalSince1970) * 1000
    }

    /// One stored timesheet entry as a saved draft carries it: dates, the
    /// Break choice as an index, Hours, the Employee metadata and an id no
    /// child field owns.
    private func entryRow(_ start: (Int, Int), _ finish: (Int, Int), breakIndex: Int32, hours: String) -> MapArray {
        MapArray(items: [
            item(5, .DATE, long: today(start.0, start.1)),
            item(6, .DATE, long: today(finish.0, finish.1)),
            item(19, .INTARRAY, ints: [breakIndex]),
            item(12, .STRING, string: hours),
            item(13, .STRING, string: "Bob"),
            item(9900, .STRING, string: "keep me"),
        ])
    }

    private var twoRows: [MapArray] {
        [entryRow((7, 0), (15, 30), breakIndex: 2, hours: "8.00"),
         entryRow((16, 0), (17, 0), breakIndex: 0, hours: "1.00")]
    }

    /// A draft in the store, opened the way ZinTemplateDetailView.onAppear
    /// opens it, on a template decoded for it alone.
    private func open(_ items: [MessageItem], zinData: ZinData, context: ModelContext, templateId: Int64,
                      incoming: Bool = false) throws -> (AMSTemplate, ZinMessage) {
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: templateId, token: "", status: .newMessage)
        message.items = items
        message.incoming = incoming
        context.insert(message)
        let template = try XCTUnwrap(zinData.templateFor(numericId: templateId))
        template.adoptStatus(of: message)
        template.repopulate(mssItems: message.items, zinData: zinData)
        template.popolateMeta(mssItems: message.items)
        return (template, message)
    }

    private func saved(_ id: Int32, _ message: ZinMessage) -> MessageItem? {
        message.items.first { $0.id == id }
    }

    // MARK: - Hydrated at load (#146, #171)

    /// A draft saved from the root card, with the list card never shown,
    /// still carries its entries — Android serialises the MAP_LIST it loaded.
    func testDraftEntriesSurviveASaveWithoutVisitingTheCard() throws {
        let (zinData, context, id) = try store()
        let (parent, message) = try open([item(41, .MAPARRAY, rows: twoRows)], zinData: zinData, context: context, templateId: id)

        let card = try XCTUnwrap(parent.getAllListCards().first)
        XCTAssertTrue(card.isHydrated)
        XCTAssertTrue(card.mapArrayValue.isEmpty, "the entries are the one source now")
        XCTAssertEqual(card.templates.count, 2)
        XCTAssertTrue(card.templates[0] !== card.templates[1], "each entry is its own instance")
        XCTAssertTrue(card.templates[0].parentTemplate === parent)
        XCTAssertTrue(card.templates[0].parentListCard === card)

        _ = message.saveItems(template: parent, zinData: zinData)
        let rows = try XCTUnwrap(saved(41, message)).mapArrayValue
        XCTAssertEqual(rows.count, 2)
        let first = rows[0].items
        XCTAssertEqual(first.first { $0.id == 5 }?.longValue, today(7, 0))
        XCTAssertEqual(first.first { $0.id == 6 }?.longValue, today(15, 30))
        XCTAssertEqual(first.first { $0.id == 19 }?.intArrayValue, [2])
        XCTAssertEqual(first.first { $0.id == 12 }?.stringValue, "8.00")
        XCTAssertEqual(first.first { $0.id == 13 }?.stringValue, "Bob")
        XCTAssertEqual(first.first { $0.id == 9900 }?.stringValue, "keep me", "an entry keeps what no field owns")
        XCTAssertEqual(rows[1].items.first { $0.id == 12 }?.stringValue, "1.00")
    }

    /// A reply is opened from the original's items and sent from its root
    /// card: its entries go with it (CardManager.java:102-106).
    func testAReplySentFromTheRootCardCarriesTheEntries() throws {
        let (zinData, _, id) = try store()
        let original = [item(41, .MAPARRAY, rows: twoRows)]
        let reply = ZinMessage(externalId: "reply", numericTemplateId: id, token: "", status: .newMessage)
        reply.items = original
        reply.replyToId = "orig"
        let template = try XCTUnwrap(zinData.templateFor(numericId: id))
        template.adoptStatus(of: reply)
        template.repopulate(mssItems: reply.items, zinData: zinData)
        _ = reply.saveItems(template: template, zinData: zinData)
        XCTAssertEqual(saved(41, reply)?.mapArrayValue.count, 2)
    }

    // MARK: - One source of truth (#147, #9)

    /// Deleted entries stay deleted: nothing holds the loaded rows to bring
    /// them back, JS sees an empty list, and the save sends none.
    func testDeletingEveryEntryKeepsThemGone() throws {
        let (zinData, context, id) = try store()
        let (parent, message) = try open([item(41, .MAPARRAY, rows: twoRows)], zinData: zinData, context: context, templateId: id)
        let card = try XCTUnwrap(parent.getAllListCards().first)

        parent.onJSlink(dataId: 91, zinData: zinData)
        XCTAssertEqual((parent.fieldWithDataId(45) as? AMSTextField)?.stringValue, "9.00")

        for entry in card.templates { card.remove(entry) }
        XCTAssertEqual(card.entryCount, 0)

        // Leaving the card and coming back: nothing re-hydrates.
        parent.hydrateListCardEntries(zinData: zinData)
        XCTAssertTrue(card.templates.isEmpty)

        let msgData = ZinJSON.msgData(for: parent, zinData: zinData)
        XCTAssertEqual((msgData["Timesheet"] as? [Any])?.count, 0, "Android keeps the emptied list, so JS gets []")
        parent.onJSlink(dataId: 91, zinData: zinData)
        XCTAssertEqual((parent.fieldWithDataId(45) as? AMSTextField)?.stringValue, "0.00", "deleted rows aren't counted")

        _ = message.saveItems(template: parent, zinData: zinData)
        XCTAssertNil(saved(41, message), "an empty list isn't sent")
    }

    /// Before the card is ever drawn, JS sees each entry through the child
    /// template: choice labels, Date objects, keys by external label.
    func testJSSeesEntriesThroughTheChildTemplateBeforeTheCardIsShown() throws {
        let (zinData, context, id) = try store()
        let (parent, _) = try open([item(41, .MAPARRAY, rows: twoRows)], zinData: zinData, context: context, templateId: id)

        let entries = try XCTUnwrap(ZinJSON.msgData(for: parent, zinData: zinData)["Timesheet"] as? [[String: Any]])
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0]["TSBreak"] as? [String], ["1/2"], "a label, not the stored index")
        XCTAssertEqual((entries[0]["Start"] as? Date).map { Int64($0.timeIntervalSince1970 * 1000) }, today(7, 0))
        XCTAssertEqual(entries[0]["Hours"] as? String, "8.00")
        XCTAssertEqual(entries[0]["Employee"] as? String, "Bob")
        XCTAssertNil(entries[0]["k19"], "no wire keys")
    }

    /// A card with nothing in it and never shown isn't in Android's data, so
    /// JS doesn't get the label at all.
    func testACardWithNoEntryListIsAbsentFromJS() throws {
        let (zinData, context, id) = try store()
        let (parent, _) = try open([], zinData: zinData, context: context, templateId: id)
        XCTAssertNil(ZinJSON.msgData(for: parent, zinData: zinData)["Timesheet"])
        try XCTUnwrap(parent.getAllListCards().first).entryListInData = true   // the card was shown
        XCTAssertEqual((ZinJSON.msgData(for: parent, zinData: zinData)["Timesheet"] as? [Any])?.count, 0)
    }

    /// Validation checks the entries the user has, not throwaway copies of
    /// the loaded rows: once the invalid entry is deleted, it's gone.
    func testValidationReadsTheCardsOwnEntries() throws {
        let (zinData, context, id) = try store()
        // Remedials, Out Division, Job and Stock are required and absent.
        let (parent, _) = try open([item(41, .MAPARRAY, rows: [twoRows[0]])], zinData: zinData, context: context, templateId: id)
        let card = try XCTUnwrap(parent.getAllListCards().first)

        XCTAssertTrue(parent.listCardContainsInvalidData(card, zinData: zinData))
        card.remove(card.templates[0])
        XCTAssertFalse(parent.listCardContainsInvalidData(card, zinData: zinData), "the deleted entry isn't validated")
    }

    // MARK: - Switching cards (#264)

    /// Two list cards, each with its own stored rows: each has its own
    /// entries from load, so adding to the second never loses its rows.
    func testEachListCardHasItsOwnEntries() throws {
        let (zinData, context, id) = try store(parent: { pb in
            var second = pb.listCards[0]
            second.dataID = 141
            second.externalID = 4
            second.externalLabel = "Timesheet2"
            second.name = "Second"
            pb.listCards.append(second)
        })
        let items = [item(41, .MAPARRAY, rows: [twoRows[0]]), item(141, .MAPARRAY, rows: twoRows)]
        let (parent, message) = try open(items, zinData: zinData, context: context, templateId: id)
        let cards = parent.getAllListCards()
        XCTAssertEqual(cards.map(\.dataId), [41, 141])
        XCTAssertEqual(cards.map { $0.templates.count }, [1, 2])

        let added = try XCTUnwrap(zinData.templateFor(numericId: cards[1].childTemplateId))
        added.prepareAsNewEntry(of: cards[1].rootTemp, in: cards[1], zinData: zinData)
        cards[1].append(added)

        _ = message.saveItems(template: parent, zinData: zinData)
        XCTAssertEqual(saved(41, message)?.mapArrayValue.count, 1)
        XCTAssertEqual(saved(141, message)?.mapArrayValue.count, 3, "the stored rows are still there")
    }

    // MARK: - Room (#253, #264)

    func testRoomIsCountedFromTheCardsEntries() throws {
        let (zinData, context, id) = try store(parent: { $0.listCards[0].maxEntries = 2 })
        let (parent, _) = try open([item(41, .MAPARRAY, rows: twoRows)], zinData: zinData, context: context, templateId: id)
        let card = try XCTUnwrap(parent.getAllListCards().first)
        XCTAssertFalse(card.hasRoomForAnotherEntry)
        card.remove(card.templates[0])
        XCTAssertTrue(card.hasRoomForAnotherEntry)
    }

    // MARK: - Missing child template (#253)

    /// No child template on the device: the rows are kept as they came, sent
    /// back unchanged, counted for room and minimums, and hidden from JS.
    func testMissingChildTemplateKeepsTheRowsVerbatim() throws {
        let (zinData, context, id) = try store(parent: { $0.listCards[0].maxEntries = 2 }, withChild: false)
        let (parent, message) = try open([item(41, .MAPARRAY, rows: twoRows)], zinData: zinData, context: context, templateId: id)
        let card = try XCTUnwrap(parent.getAllListCards().first)

        XCTAssertFalse(card.isHydrated)
        XCTAssertTrue(card.templates.isEmpty)
        XCTAssertEqual(card.entryCount, 2)
        XCTAssertFalse(card.hasRoomForAnotherEntry, "held rows fill the card")
        XCTAssertFalse(parent.listCardContainsInvalidData(card, zinData: zinData), "rows with no template can't be judged")
        XCTAssertNil(ZinJSON.msgData(for: parent, zinData: zinData)["Timesheet"], "Android skips a card with no child template")

        _ = message.saveItems(template: parent, zinData: zinData)
        let rows = try XCTUnwrap(saved(41, message)).mapArrayValue
        XCTAssertEqual(rows.map { $0.items.map(\.id) }, twoRows.map { $0.items.map(\.id) })
        XCTAssertEqual(rows[0].items.first { $0.id == 19 }?.intArrayValue, [2])
        XCTAssertEqual(rows[1].items.first { $0.id == 12 }?.stringValue, "1.00")

        card.removeRows(atOffsets: IndexSet(integer: 0))
        XCTAssertEqual(card.entryCount, 1)
        XCTAssertTrue(card.hasRoomForAnotherEntry)
    }

    /// The child template arrives (a sync) after the message loaded without
    /// it: the held rows become entries when the card next asks, so a new
    /// entry goes out with them rather than being dropped beside rows the
    /// save sends in its place.
    func testHeldRowsBecomeEntriesOnceTheChildTemplateArrives() throws {
        let (zinData, context, id) = try store(withChild: false)
        let (parent, message) = try open([item(41, .MAPARRAY, rows: twoRows)], zinData: zinData, context: context, templateId: id)
        let card = try XCTUnwrap(parent.getAllListCards().first)
        XCTAssertFalse(card.isHydrated)

        let child = try fixture("Timesheet Hour Entry_proto.txt")
        context.insert(ZinTemplate(externalNumericId: child.externalNumericID, externalId: child.externalID, name: child.name,
                                   sourceSummaryTemplate: child.sourceSummaryTemplate, sourceTitleTemplate: child.sourceTitleTemplate,
                                   longName: child.longName, root: child.root, fullTemplate: try child.serializedData()))
        try context.save()

        // What ZinListCardView and ZinEmbeddedView do on open and on Insert New.
        card.rootTemp?.hydrateListCardEntries(zinData: zinData)
        XCTAssertTrue(card.isHydrated)
        XCTAssertTrue(card.mapArrayValue.isEmpty)
        XCTAssertEqual(card.templates.count, 2)

        let added = try XCTUnwrap(zinData.templateFor(numericId: card.childTemplateId))
        added.prepareAsNewEntry(of: parent, in: card, zinData: zinData)
        card.append(added)
        _ = message.saveItems(template: parent, zinData: zinData)
        let rows = try XCTUnwrap(saved(41, message)).mapArrayValue
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[1].items.first { $0.id == 12 }?.stringValue, "1.00")
    }

    // MARK: - Summary rows

    /// The record a summary row draws from carries a captured photo's value
    /// without encoding it (that runs on every draw); the save still does.
    func testAnEntryRecordCarriesAPhotoWithoutEncodingIt() throws {
        let (zinData, context, id) = try store(child: { pb in
            var media = Ams_Protos_Template.MediaField()
            media.label = "Photo"
            media.externalLabel = "EntryPhoto"
            media.externalID = 90
            media.dataID = 40
            media.order = 20
            media.type = .image
            pb.formCards[0].mediaFields.append(media)
        })
        let (parent, message) = try open([item(41, .MAPARRAY, rows: [twoRows[0]])], zinData: zinData, context: context, templateId: id)
        let entry = try XCTUnwrap(parent.getAllListCards().first?.templates.first)
        let media = try XCTUnwrap(entry.fieldWithDataId(40) as? AMSMediaField)
        media.capture(image: UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        })

        let record = ZinMessage.record(of: entry, zinData: zinData)
        XCTAssertEqual(record.first { $0.id == 40 }?.type, .STRING)
        XCTAssertEqual(record.first { $0.id == 12 }?.stringValue, "8.00")

        let attachments = message.saveItems(template: parent, zinData: zinData)
        XCTAssertEqual(attachments.count, 1)
        XCTAssertEqual(attachments.first?.mimeType, "image/jpeg")
        let sentId = saved(41, message)?.mapArrayValue.first?.items.first { $0.id == 40 }?.stringValue
        XCTAssertEqual(sentId, attachments.first?.externalId)
    }

    // MARK: - Message state (#153, #196)

    /// Entries of a received message are as read-only as the message and see
    /// its real status — nested entries too.
    func testEntriesInheritTheMessagesEditabilityAndStatus() throws {
        let (zinData, context, id) = try store(child: { pb in
            // The child nests itself under dataId 99, so an entry has entries.
            var sub = Ams_Protos_Template.ListCard()
            sub.childTemplateNumericID = pb.externalNumericID
            sub.childTemplateID = pb.externalID
            sub.root = false
            sub.dataID = 99
            sub.externalID = 77
            sub.externalLabel = "Sub"
            sub.name = "Sub"
            sub.allowEdit = true
            pb.listCards.append(sub)
        })
        var outer = twoRows[0]
        // A Break choice, or showing the popup would default it and rerun
        // calculateHours over the Hours below.
        outer.items.append(item(99, .MAPARRAY, rows: [MapArray(items: [item(19, .INTARRAY, ints: [0]),
                                                                       item(12, .STRING, string: "0.50")])]))
        let (parent, message) = try open([item(41, .MAPARRAY, rows: [outer])], zinData: zinData, context: context,
                                         templateId: id, incoming: true)
        XCTAssertEqual(parent.androidStatus, .in)
        XCTAssertFalse(parent.messageEditable)

        let entry = try XCTUnwrap(parent.getAllListCards().first?.templates.first)
        XCTAssertFalse(entry.messageEditable)
        XCTAssertEqual(entry.androidStatus, .in)
        XCTAssertFalse(try XCTUnwrap(entry.fieldWithDataId(12)).isEditable(in: entry))

        let subCard = try XCTUnwrap(entry.getAllListCards().first)
        let grandchild = try XCTUnwrap(subCard.templates.first, "nested rows hydrate inside the entry")
        XCTAssertTrue(grandchild.parentTemplate === entry)
        XCTAssertTrue(grandchild.parentListCard === subCard)
        XCTAssertFalse(grandchild.messageEditable)
        XCTAssertEqual(grandchild.androidStatus, .in)
        XCTAssertEqual((grandchild.fieldWithDataId(12) as? AMSTextField)?.stringValue, "0.50")

        // Status adopted later reaches the entries already made.
        parent.adoptStatus(of: nil)
        XCTAssertTrue(entry.messageEditable)
        XCTAssertEqual(grandchild.androidStatus, .new)

        // The nested row goes back out inside its entry.
        _ = message.saveItems(template: parent, zinData: zinData)
        let savedRow = try XCTUnwrap(saved(41, message)?.mapArrayValue.first)
        XCTAssertEqual(savedRow.items.first { $0.id == 99 }?.mapArrayValue.first?.items.first { $0.id == 12 }?.stringValue, "0.50")
    }

    /// Insert New on a read-only message's entry form (a pushed entry) makes
    /// a read-only entry, as the whole form stack shares one editability.
    func testANewEntryTakesItsParentsState() throws {
        let (zinData, context, id) = try store()
        let (parent, _) = try open([], zinData: zinData, context: context, templateId: id, incoming: true)
        let card = try XCTUnwrap(parent.getAllListCards().first)
        let entry = try XCTUnwrap(zinData.templateFor(numericId: card.childTemplateId))
        entry.prepareAsNewEntry(of: parent, in: card, zinData: zinData)
        XCTAssertFalse(entry.messageEditable)
        XCTAssertEqual(entry.androidStatus, .in)
        XCTAssertTrue(entry.parentListCard === card)
    }

    // MARK: - JS-created entries (#25)

    /// A MAP_LIST result makes entries holding exactly what the script
    /// returned: no default data, no date or popup defaults, no JS.
    func testJSEntriesHoldOnlyTheReturnedValues() throws {
        let (zinData, context, id) = try store(parent: { pb in
            pb.jsFunctions += "\nfunction makeEntries(m) { return {data: {Timesheet: [{Hours: '3', Notes: 'n'}]}}; }"
            pb.jsFunctions += "\nfunction dropEntries(m) { return {data: {}, delete: ['Timesheet']}; }"
        })
        let (parent, message) = try open([item(41, .MAPARRAY, rows: twoRows)], zinData: zinData, context: context, templateId: id)
        let card = try XCTUnwrap(parent.getAllListCards().first)

        ZinJSON(template: parent, zinData: zinData).trigger(funcName: "makeEntries")
        XCTAssertEqual(card.templates.count, 1)
        XCTAssertTrue(card.mapArrayValue.isEmpty)
        let entry = card.templates[0]
        XCTAssertEqual((entry.fieldWithDataId(12) as? AMSTextField)?.stringValue, "3")
        XCTAssertEqual((entry.fieldWithDataId(25) as? AMSTextField)?.stringValue, "n")
        XCTAssertEqual((entry.fieldWithDataId(28) as? AMSChoiceGroupField)?.singleValue, -1, "no default data")
        XCTAssertEqual(entry.metaWithId(13)?.stringValue, "", "no default data")
        XCTAssertEqual((entry.fieldWithDataId(19) as? AMSChoiceGroupField)?.singleValue, -1, "no popup default")
        XCTAssertTrue(entry.parentTemplate === parent)
        XCTAssertTrue(entry.parentListCard === card)
        XCTAssertEqual(entry.androidStatus, parent.androidStatus)

        // `delete` with the card's label removes its list outright.
        ZinJSON(template: parent, zinData: zinData).trigger(funcName: "dropEntries")
        XCTAssertTrue(card.templates.isEmpty)
        XCTAssertNil(ZinJSON.msgData(for: parent, zinData: zinData)["Timesheet"])
        _ = message.saveItems(template: parent, zinData: zinData)
        XCTAssertNil(saved(41, message))
    }

    // MARK: - Parse (#169)

    /// `dataId` is a required field on the wire, so a card without one never
    /// decodes at all; the optional child id is the case the guard meets.
    func testListCardWithoutAChildTemplateIdIsDropped() throws {
        let noChild = try fixture("3. Daily Timesheet_proto.txt") { $0.listCards[0].clearChildTemplateNumericID() }
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: noChild.serializedData()))
        XCTAssertTrue(template.getAllListCards().isEmpty)
        XCTAssertNil(template.cardWithId(3), "never offered in the card picker")
        let both = try fixture("3. Daily Timesheet_proto.txt")
        XCTAssertEqual(try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: both.serializedData())).getAllListCards().count, 1)
    }

    // MARK: - Loaded without a ZinData

    /// Rows loaded with nothing to decode them stay rows and round-trip.
    func testRowsLoadedWithoutZinDataRoundTrip() throws {
        let parent = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: fixture("3. Daily Timesheet_proto.txt").serializedData()))
        let message = ZinMessage(externalId: "m", numericTemplateId: parent.templateId, token: "", status: .newMessage)
        message.items = [item(41, .MAPARRAY, rows: twoRows)]
        parent.repopulate(mssItems: message.items)
        XCTAssertEqual(parent.getAllListCards().first?.entryCount, 2)
        _ = message.saveItems(template: parent)
        XCTAssertEqual(saved(41, message)?.mapArrayValue.count, 2)
    }
}
