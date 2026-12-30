//
//  DynamicListTests.swift
//  TranssendTests
//
//  Dynamic lists (listType DYNAMIC, the gateway's mobile-account list): the
//  field holds the whole picked row, every column with its own id and type,
//  and posts it as a MAP rather than the row's id (EditMessage.java:552-556,
//  CardManager.java:199-213, AMSIO.java:1588-1591). The row is shown as it
//  is, with no lookup (AMSUIListField.kt:154-155), and JS reads and writes
//  it through the list template (AMSJsAPI.java:232-273, 397-415).
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class DynamicListTests: XCTestCase {

    // MARK: - Fixtures and builders

    private static let peopleListId: Int64 = 80  // dynamic, INT ids
    private static let jobListId: Int64 = 81     // static, INT ids
    private static let personId: Int32 = 9800
    private static let jobId: Int32 = 9801
    private static let probeId: Int32 = 9890

    private var containers: [ModelContainer] = []

    private func item(_ id: Int32, _ key: String, string: String? = nil, int: Int32? = nil) -> MessageItem {
        MessageItem(id: id, key: key, type: int == nil ? .STRING : .INT, stringValue: string ?? "", stringArrayValue: [],
                    intValue: int ?? 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func person(_ username: String, _ id: Int32, _ name: String) -> ListItem {
        var row = ListItem()
        row.items = [item(1, "username", string: username), item(2, "id", int: id), item(3, "displayName", string: name)]
        return row
    }

    private func textField(_ id: Int32, _ label: String) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label; f.externalLabel = label
        f.externalID = id; f.dataID = id; f.order = id
        f.type = .singleLine
        return f
    }

    /// The people list's template: username and displayName as text, the
    /// account id as a range, so each column has its own type to be read by.
    private func personTemplate() throws -> Data {
        var pb = Ams_Protos_Template()
        pb.name = "Person"
        pb.externalID = "person"
        pb.externalNumericID = 880
        pb.root = false
        var card = Ams_Protos_Template.FormCard()
        card.name = "Person"
        card.externalID = 1
        card.root = true
        card.textFields = [textField(1, "username"), textField(3, "displayName")]
        var id = Ams_Protos_Template.RangeField()
        id.label = "id"; id.externalLabel = "id"
        id.externalID = 2; id.dataID = 2; id.order = 2
        id.minValue = 0; id.maxValue = 100_000; id.initialValue = 0
        card.rangeFields = [id]
        pb.formCards = [card]
        return try pb.serializedData()
    }

    /// A ZinData on its own in-memory store holding a dynamic people list
    /// (bob 11, amy 12) and a static job list (123 Alpha).
    private func store() throws -> (ZinData, ModelContext) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        let people = ZinList(externalId: "people", externalNumericId: Self.peopleListId, name: "People", noSelectionMessage: "",
                             template: try personTemplate(), identityClassType: .INT, identityFieldId: 2, identityField: "id",
                             serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0,
                             isDynamic: true)
        people.listItems = [person("bob", 11, "Bob Smith"), person("amy", 12, "Amy Jones")]
        let jobs = ZinList(externalId: "jobs", externalNumericId: Self.jobListId, name: "Jobs", noSelectionMessage: "",
                           template: nil, identityClassType: .INT, identityFieldId: 1, identityField: "JobID",
                           serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        var alpha = ListItem()
        alpha.items = [item(1, "JobID", int: 123), item(2, "Name", string: "Alpha")]
        jobs.listItems = [alpha]
        context.insert(people)
        context.insert(jobs)
        try context.save()
        let zinData = ZinData()
        zinData.modelContext = context
        return (zinData, context)
    }

    private func listField(_ id: Int32, _ label: String, list: Int64) -> Ams_Protos_Template.ListField {
        var f = Ams_Protos_Template.ListField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.numericListID = list
        return f
    }

    /// The Yellow Card with a person (dynamic) and a job (static) list field
    /// on its root card, a "Probe" metadata entry, and whatever `edit` adds.
    private func template(_ edit: (inout Ams_Protos_Template, Int) -> Void = { _, _ in }) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        pb.formCards[root].listFields.append(listField(Self.personId, "LFPerson", list: Self.peopleListId))
        pb.formCards[root].listFields.append(listField(Self.jobId, "LFJob", list: Self.jobListId))
        var probe = Ams_Protos_MetaData()
        probe.dataID = Self.probeId
        probe.key = "Probe"
        pb.metaData.append(probe)
        edit(&pb, root)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private func saved(_ template: AMSTemplate, zinData: ZinData?) -> [MessageItem] {
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: template.templateId, token: "", status: .newMessage)
        _ = message.saveItems(template: template, zinData: zinData)
        return message.items
    }

    private func sent(_ id: Int32, in items: [MessageItem]) -> MessageItem? {
        items.first { $0.id == id }
    }

    private func person(_ template: AMSTemplate) throws -> AMSListField {
        try XCTUnwrap(template.fieldWithDataId(Int(Self.personId)) as? AMSListField)
    }

    private func job(_ template: AMSTemplate) throws -> AMSListField {
        try XCTUnwrap(template.fieldWithDataId(Int(Self.jobId)) as? AMSListField)
    }

    private func column(_ id: Int32, of items: [MessageItem]?) -> MessageItem? {
        items?.first { $0.id == id }
    }

    private func mapItem(_ id: Int32, key: String, row: [MessageItem]) -> MessageItem {
        MessageItem(id: id, key: key, type: .MAP, stringValue: "", stringArrayValue: [], intValue: 0, intArrayValue: [],
                    floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [MapArray(items: row)])
    }

    // MARK: - The list's type

    /// `listType` DYNAMIC is read off the download (AMSList.java:161-163);
    /// a list without one, or STANDARD, is keyed by id.
    func testStoredListsKeepTheirListType() throws {
        let (zinData, _) = try store()
        func list(_ numericId: Int64, _ type: Ams_Protos_List.ListType?) -> Ams_Protos_List {
            var l = Ams_Protos_List()
            l.externalID = "l\(numericId)"
            l.externalNumericID = numericId
            l.name = "L\(numericId)"
            if let type { l.listType = type }
            return l
        }
        var res = Ams_Protos_ListDownloadResponse()
        res.lists = [list(90, .dynamic), list(91, .standard), list(92, nil)]
        XCTAssertNil(zinData.storeLists(res))

        XCTAssertEqual(zinData.getListByNumeric(numericId: 90)?.isDynamic, true)
        XCTAssertEqual(zinData.getListByNumeric(numericId: 91)?.isDynamic, false)
        XCTAssertEqual(zinData.getListByNumeric(numericId: 92)?.isDynamic, false)
    }

    // MARK: - Picking, sending and reopening

    /// A row picked from a dynamic list is stored whole and posted as a MAP
    /// of every column with its own id and type; it comes back from the
    /// server, or a draft, as that row with no lookup.
    func testPickedRowIsSentAsAMapAndRoundTrips() throws {
        let (zinData, _) = try store()
        let people = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.peopleListId)))
        let template = try template()
        let field = try person(template)
        let before = field.valueToken

        field.pick(people.listItems[1], in: people)

        XCTAssertNotEqual(field.valueToken, before, "a pick is a value change")
        XCTAssertNotNil(field.rowValue)
        XCTAssertNil(field.identity, "a MAP is no id")
        XCTAssertFalse(field.showsItemMissing)
        let item = try XCTUnwrap(sent(Self.personId, in: saved(template, zinData: zinData)))
        XCTAssertEqual(item.type, .MAP)
        XCTAssertEqual(column(1, of: item.mapArrayValue.first?.items)?.stringValue, "amy")
        XCTAssertEqual(column(2, of: item.mapArrayValue.first?.items)?.type, .INT)
        XCTAssertEqual(column(2, of: item.mapArrayValue.first?.items)?.intValue, 12)

        // On the wire: a MAP, each column typed.
        let wire = TranssendSwiftProtoIO.commonData(fromDictionary: [item])
        let value = try XCTUnwrap(wire.items.first { $0.id == Self.personId }).value
        XCTAssertEqual(value.type, .map)
        XCTAssertEqual(value.mapValue.items.map(\.id), [1, 2, 3])
        XCTAssertEqual(value.mapValue.items[1].value.type, .int)
        XCTAssertEqual(value.mapValue.items[1].value.intValue, 12)
        XCTAssertEqual(value.mapValue.items[2].value.stringValue, "Amy Jones")

        // Downloaded back, as a received message's data is stored.
        let downloaded = MessageItem.items(fromWire: wire)
        let reopened = try self.template()
        reopened.repopulate(mssItems: downloaded, zinData: zinData)
        let back = try person(reopened)
        XCTAssertEqual(column(1, of: back.listItm?.items)?.stringValue, "amy")
        XCTAssertNotNil(back.rowValue)
        XCTAssertFalse(back.showsItemMissing)
        let resent = try XCTUnwrap(sent(Self.personId, in: saved(reopened, zinData: zinData)))
        XCTAssertEqual(resent.type, .MAP)
        XCTAssertEqual(column(2, of: resent.mapArrayValue.first?.items)?.intValue, 12)
    }

    /// The row is the value: a MAP whose row the list no longer has — or
    /// never had — is shown as it is, never as missing, and resent whole.
    func testAMapShowsAsItIsWithNoLookup() throws {
        let (zinData, _) = try store()
        let template = try template()
        let gone = [item(1, "username", string: "zed"), item(2, "id", int: 99), item(3, "displayName", string: "Zed Gone")]
        template.repopulate(mssItems: [mapItem(Self.personId, key: "LFPerson", row: gone)], zinData: zinData)

        let field = try person(template)
        XCTAssertEqual(column(3, of: field.listItm?.items)?.stringValue, "Zed Gone")
        XCTAssertFalse(field.showsItemMissing)
        XCTAssertTrue(field.hasValidValue())
        let resent = try XCTUnwrap(sent(Self.personId, in: saved(template, zinData: zinData)))
        XCTAssertEqual(resent.type, .MAP)
        XCTAssertEqual(column(1, of: resent.mapArrayValue.first?.items)?.stringValue, "zed")
    }

    /// A draft an older build saved for a dynamic list carries the id with
    /// the picked row beside it: the row is taken as the value.
    func testOldDraftOfADynamicListTakesTheSavedRow() throws {
        let (zinData, _) = try store()
        let template = try template()
        let draft = MessageItem(id: Self.personId, key: "LFPerson", type: .STRING, stringValue: "bob", stringArrayValue: [],
                                intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0,
                                mapArrayValue: [MapArray(items: person("bob", 11, "Bob Smith").items)])
        template.repopulate(mssItems: [draft], zinData: zinData)

        let field = try person(template)
        XCTAssertNotNil(field.rowValue)
        XCTAssertEqual(sent(Self.personId, in: saved(template, zinData: zinData))?.type, .MAP)
    }

    /// An id at a dynamic list's field is no row there: Android shows it as
    /// missing and posts the id, while JS still finds its row.
    func testAnIdAtADynamicListShowsMissingAndIsSentAsTheId() throws {
        let (zinData, _) = try store()
        let template = try template()
        let field = try person(template)
        field.assign(ListIdentity(value: "11", intValue: 11), zinData: zinData)

        XCTAssertNil(field.listItm)
        XCTAssertTrue(field.showsItemMissing)
        XCTAssertEqual(field.rawIdentity, ListIdentity(value: "11", intValue: 11))
        let item = try XCTUnwrap(sent(Self.personId, in: saved(template, zinData: zinData)))
        XCTAssertEqual(item.type, .INT)
        XCTAssertEqual(item.intValue, 11)

        let js = try XCTUnwrap(ZinJSON.msgData(for: template, zinData: zinData)["LFPerson"] as? [String: Any])
        XCTAssertEqual(js["username"] as? String, "bob", "toJS looks an id up (AMSJsAPI.java:409)")
    }

    /// A MAP at a list keyed by id finds no row: shown as missing, sent back
    /// as it came, and still given to JS as the row it holds. With no list on
    /// the device it is the row to show.
    func testAMapAtAStaticListIsHeldAndSentBack() throws {
        let (zinData, context) = try store()
        let row = [item(1, "JobID", int: 456), item(2, "Name", string: "Beta")]
        let template = try template()
        template.repopulate(mssItems: [mapItem(Self.jobId, key: "LFJob", row: row)], zinData: zinData)

        let field = try job(template)
        XCTAssertNil(field.listItm)
        XCTAssertTrue(field.showsItemMissing)
        XCTAssertNil(field.rawIdentity)
        let resent = try XCTUnwrap(sent(Self.jobId, in: saved(template, zinData: zinData)))
        XCTAssertEqual(resent.type, .MAP)
        XCTAssertEqual(column(1, of: resent.mapArrayValue.first?.items)?.intValue, 456)
        let js = try XCTUnwrap(ZinJSON.msgData(for: template, zinData: zinData)["LFJob"] as? [String: Any])
        XCTAssertEqual(js["Name"] as? String, "Beta")
        // A remote load posts the whole data map, the MAP with it
        // (LoadRemoteData.java:113).
        let posted = try XCTUnwrap(template.remoteLoadPayload()[Int(Self.jobId)] as? TranssendDictionary)
        XCTAssertEqual(posted[1] as? Int, 456)
        XCTAssertEqual(posted[2] as? String, "Beta")

        let jobs = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.jobListId)))
        context.delete(jobs)
        try context.save()
        let noList = try self.template()
        noList.repopulate(mssItems: [mapItem(Self.jobId, key: "LFJob", row: row)], zinData: zinData)
        XCTAssertEqual(column(2, of: try job(noList).listItm?.items)?.stringValue, "Beta")
        XCTAssertEqual(sent(Self.jobId, in: saved(noList, zinData: zinData))?.type, .MAP, "never turned into an id")
    }

    // MARK: - Remote records and default data

    /// A remote record's MAP at a dynamic list's field is the row; the next
    /// remote payload carries it back as a MAP.
    func testRemoteRecordMapBuildsTheRow() throws {
        let (zinData, _) = try store()
        let template = try template()
        let record = TranssendDictionary()
        let row = TranssendDictionary()
        row[1] = "cat"
        row[2] = 13
        row[3] = "Cat Lee"
        record[Int(Self.personId)] = row
        template.mergeRemoteData(record, zinData: zinData)

        let field = try person(template)
        XCTAssertNotNil(field.rowValue)
        XCTAssertEqual(column(2, of: field.listItm?.items)?.intValue, 13)
        XCTAssertEqual(sent(Self.personId, in: saved(template, zinData: zinData))?.type, .MAP)

        let payload = try XCTUnwrap(template.remoteLoadPayload()[Int(Self.personId)] as? TranssendDictionary)
        XCTAssertEqual(payload[1] as? String, "cat")
        XCTAssertEqual(payload[2] as? Int, 13)
        let wire = TranssendSwiftProtoIO.protoData(fromDictionary: template.remoteLoadPayload())
        XCTAssertEqual(wire.items.first { $0.id == Self.personId }?.value.type, .map)
    }

    /// Default data carrying a MAP fills a new message's dynamic list field.
    func testDefaultDataMapFillsANewMessage() throws {
        let (zinData, _) = try store()
        var inner = Ams_Protos_Data()
        for (id, text) in [(Int32(1), "dan"), (3, "Dan Park")] {
            var i = Ams_Protos_Data.Item()
            i.id = id
            i.value.type = .string
            i.value.stringValue = text
            inner.items.append(i)
        }
        let template = try template { pb, _ in
            var d = Ams_Protos_Data.Item()
            d.id = Self.personId
            d.value.type = .map
            d.value.mapValue = inner
            var data = Ams_Protos_Data()
            data.items = [d]
            pb.messageDefaultData = data
        }
        template.creation = .compose
        _ = template.load(ZinMessage(externalId: UUID().uuidString, numericTemplateId: template.templateId, token: "", status: .newMessage),
                          zinData: zinData)

        let field = try person(template)
        XCTAssertEqual(column(1, of: field.rowValue?.items)?.stringValue, "dan")
        XCTAssertFalse(field.showsItemMissing)
    }

    // MARK: - JS

    /// JS gets the row keyed by the list template's labels, and an object
    /// written back is the row: every key mapped to the list template's field
    /// with that label and typed by it, no id read out, no lookup, and keys
    /// the template hasn't got left out.
    func testJSObjectAssignmentStoresEveryMappedColumn() throws {
        let (zinData, _) = try store()
        let template = try template { pb, _ in
            pb.jsFunctions += """

            function newPerson(m) { return { data: { LFPerson: { username: 'cat', id: 13, displayName: 'Cat Lee', shoe: 9 } } }; }
            function copyPerson(m) { return { data: { Probe: m.LFPerson.username + ':' + m.LFPerson.id, LFPerson: m.LFPerson } }; }
            function personById(m) { return { data: { LFPerson: 12 } }; }
            function personByText(m) { return { data: { LFPerson: '11' } }; }
            """
        }
        let field = try person(template)
        func run(_ fn: String) { ZinJSON(template: template, zinData: zinData).trigger(funcName: fn) }

        run("newPerson")
        let row = try XCTUnwrap(field.rowValue?.items)
        XCTAssertEqual(column(1, of: row)?.stringValue, "cat")
        XCTAssertEqual(column(2, of: row)?.type, .INT, "typed by the list template's field")
        XCTAssertEqual(column(2, of: row)?.intValue, 13)
        XCTAssertEqual(column(3, of: row)?.stringValue, "Cat Lee")
        XCTAssertEqual(row.count, 3, "a key the list template hasn't got is left out")
        XCTAssertFalse(field.showsItemMissing, "no lookup: the row is the value")
        let item = try XCTUnwrap(sent(Self.personId, in: saved(template, zinData: zinData)))
        XCTAssertEqual(item.type, .MAP)

        run("copyPerson")
        XCTAssertEqual(template.metaWithId(Int(Self.probeId))?.stringValue, "cat:13", "msgData gives the row as an object")
        XCTAssertEqual(column(3, of: field.rowValue?.items)?.stringValue, "Cat Lee", "and it goes back whole")

        run("personById")
        XCTAssertNil(field.rowValue)
        XCTAssertEqual(field.rawIdentity, ListIdentity(value: "12", intValue: 12), "anything but an object is an id")
        XCTAssertTrue(field.showsItemMissing)
        XCTAssertEqual(sent(Self.personId, in: saved(template, zinData: zinData))?.intValue, 12)

        run("personByText")
        XCTAssertEqual(field.rawIdentity?.intValue, 12, "a string is no id of an INT-id list")
    }

    /// A JS write that changes nothing leaves its mark; a row the user picks
    /// next is still their change, and runs its value-change JS.
    func testAUserPickAfterAnIgnoredJSWriteStillRaisesItsChange() throws {
        let (zinData, _) = try store()
        let people = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.peopleListId)))
        let template = try template { pb, _ in
            pb.jsFunctions += """

            function ignored(m) { return { data: { LFPerson: '11' } }; }
            function tally(m) { return { data: { Probe: (m.Probe || '') + 'P' } }; }
            """
            var a = Ams_Protos_Template.Action()
            a.type = .jsFunction
            a.jsFunctionName = "tally"
            var e = Ams_Protos_Template.Event()
            e.type = .valueChange
            e.sourceDataID = [Self.personId]
            a.event = e
            pb.action.append(a)
        }
        let field = try person(template)
        field.pick(people.listItems[0], in: people)
        template.onJSvalue(dataId: Int(Self.personId), zinData: zinData)
        XCTAssertEqual(template.metaWithId(Int(Self.probeId))?.stringValue, "P")

        ZinJSON(template: template, zinData: zinData).trigger(funcName: "ignored")
        field.pick(people.listItems[1], in: people)
        template.onJSvalue(dataId: Int(Self.personId), zinData: zinData)
        XCTAssertEqual(template.metaWithId(Int(Self.probeId))?.stringValue, "PP")
    }

    /// A MAP another client sent carries no column keys: JS names its columns
    /// by the list template's labels.
    func testMsgDataNamesAKeylessMapByTheListTemplate() throws {
        let (zinData, _) = try store()
        let template = try template()
        let keyless = [item(1, "", string: "eve"), item(2, "", int: 14), item(3, "", string: "Eve Wu"), item(7, "", string: "stray")]
        template.repopulate(mssItems: [mapItem(Self.personId, key: "", row: keyless)], zinData: zinData)

        let js = try XCTUnwrap(ZinJSON.msgData(for: template, zinData: zinData)["LFPerson"] as? [String: Any])
        XCTAssertEqual(js["username"] as? String, "eve")
        XCTAssertEqual(js["id"] as? Int, 14)
        XCTAssertEqual(js["displayName"] as? String, "Eve Wu")
        XCTAssertEqual(js.count, 3, "a column the list template has no data item for is left out")
    }

    /// A list whose template has a list field on the same list (a manager)
    /// finds a row by id at every level: a row that names itself would nest
    /// without end, where Android overflows its stack. It stops.
    func testASelfReferencingRowStopsNesting() throws {
        let (zinData, context) = try store()
        var pb = Ams_Protos_Template()
        pb.name = "Staff"
        pb.externalID = "staff"
        pb.externalNumericID = 882
        pb.root = false
        var card = Ams_Protos_Template.FormCard()
        card.name = "Staff"
        card.externalID = 1
        card.root = true
        card.textFields = [textField(1, "name")]
        card.listFields = [listField(3, "manager", list: 82)]
        pb.formCards = [card]
        let staff = ZinList(externalId: "staff", externalNumericId: 82, name: "Staff", noSelectionMessage: "",
                            template: try pb.serializedData(), identityClassType: .INT, identityFieldId: 2, identityField: "id",
                            serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        var ann = ListItem()
        ann.items = [item(1, "name", string: "Ann"), item(2, "id", int: 1), item(3, "manager", int: 1)]
        staff.listItems = [ann]
        context.insert(staff)
        try context.save()

        let template = try template { pb, root in
            pb.formCards[root].listFields.append(self.listField(9802, "LFStaff", list: 82))
        }
        let field = try XCTUnwrap(template.fieldWithDataId(9802) as? AMSListField)
        field.assign(ListIdentity(value: "1", intValue: 1), zinData: zinData)
        XCTAssertNotNil(field.listItm)

        var level = ZinJSON.msgData(for: template, zinData: zinData)["LFStaff"] as? [String: Any]
        var rows = 0
        while let row = level {
            XCTAssertEqual(row["name"] as? String, "Ann")
            level = row["manager"] as? [String: Any]
            rows += 1
        }
        XCTAssertEqual(rows, 9, "the row and eight nested under it")
    }

    // MARK: - A MAP is no id

    /// Nothing reads a MAP as an id: not the stored-id reader (which used to
    /// say "0"), not a rule, not a link condition. Its text form is its
    /// columns, so a row still reads as a value and another row as a change.
    func testAMapIsNoIdAnywhere() throws {
        let (zinData, _) = try store()
        let template = try template()
        let people = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.peopleListId)))
        let field = try person(template)
        field.pick(people.listItems[0], in: people)

        XCTAssertEqual(ZinJSON.idString(mapItem(1, key: "", row: [])), "")
        XCTAssertEqual(ZinSetUp.stringValue(of: field, temp: template), "bob 11 Bob Smith")
        guard case .other = ZinSetUp.ruleValue(at: Int(Self.personId), temp: template) else {
            return XCTFail("a MAP is a value no rule compares")
        }
        let cond = AMSLinkCommandConditional(type: .card, operation: .not_equal, targetCardId: 1, targetTemplateId: nil,
                                             targetDataId: nil, dataId: Int(Self.personId), value: "bob")
        XCTAssertFalse(ZinSetUp.linkConditionMet(cond, temp: template, currentCard: template.rootCard()))
    }

    /// A call command pointed at a dynamic list's field finds no number: the
    /// row is a MAP (EditMessageUtils.kt:1538-1542). Its columns' digits run
    /// together would dial one nobody entered. An INT id is no STRING
    /// either, so it isn't dialled.
    func testACallCommandFindsNoNumberInARow() throws {
        let (zinData, _) = try store()
        let template = try template()
        let field = try person(template)
        var row = ListItem()
        row.items = [item(1, "username", string: "bob"), item(2, "id", int: 11), item(3, "displayName", string: "0400 123 456")]
        field.selectRow(row)
        XCTAssertNotNil(ZinPhone.dialURL(from: ZinSetUp.stringValue(of: field, temp: template)),
                        "the joined columns would dial")
        XCTAssertNil(ZinTemplateDetailView.callNumber(at: Int(Self.personId), in: template, zinData: zinData))

        try job(template).assign(ListIdentity(value: "123", intValue: 123), zinData: zinData)
        XCTAssertNil(ZinTemplateDetailView.callNumber(at: Int(Self.jobId), in: template, zinData: zinData),
                     "the jobs list has INT ids: AMSIntDataValue, not a string")
    }

    /// A remote load that needs the field goes ahead once it holds a row, an
    /// empty one too: any map is a value (AMSAbstractDataValue.java:43-45).
    func testAnEmptyRowMeetsARemoteLoadRequirement() throws {
        let template = try template()
        let field = try person(template)
        let cmd = AMSRemoteLoadCommand(label: "Load", order: 1, showAsButton: true, visibilityConfig: nil,
                                       dataId: 1, loadingMessage: nil, requiredDataIds: [Int(Self.personId)])
        let report = try XCTUnwrap(ZinRemoteLoad.validationReport(for: cmd, form: template, zinData: nil))
        XCTAssertTrue(report.contains("Please enter a value for LFPerson."), report)

        field.selectRow(ListItem())
        XCTAssertNil(ZinRemoteLoad.validationReport(for: cmd, form: template, zinData: nil))
    }

    // MARK: - Store upgrade

    /// A store written before `isDynamic` existed opens in place: the
    /// defaulted property migrates implicitly, and every list reads as keyed
    /// by id until the next list sync says otherwise.
    func testAStoreFromBeforeIsDynamicOpensInPlace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("old.store")

        do {
            let schema = Schema(versionedSchema: PreDynamicListSchema.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            old.mainContext.insert(PreDynamicListSchema.ZinList(externalId: "people", externalNumericId: 80))
            try old.mainContext.save()
        }

        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, migrationPlan: ZinMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let rows = try container.mainContext.fetch(FetchDescriptor<ZinList>())
        XCTAssertEqual(rows.map(\.externalId), ["people"])
        XCTAssertEqual(rows.first?.isDynamic, false)
    }
}

/// `ZinList` as the build before this package stored it, under the same
/// version label, as existing installs have it on disk.
enum PreDynamicListSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [ZinList.self] }

    @Model
    final class ZinList {
        var name: String
        var externalId: String
        var externalNumericId: Int64
        var itemLabelParts: [SummaryPart]
        var itemSelectedParts: [SummaryPart]
        var summaryParts: [SummaryPart]
        var tempItemLabelParts: [SummaryPart]
        var tempSummaryParts: [SummaryPart]
        var noSelectionMessage: String
        var template: Data?
        var identityClassType: IdentityClassType
        var filterFields: [ListFilterField] = []
        var identityFieldId: Int32
        var identityField: String = ""
        var serverFilterFieldId: Int32
        var indexFieldID: Int32
        var listItems: [ListItem]
        var sourceSummaryTemplate: String
        var sourceItemLabelTemplate: String

        init(externalId: String, externalNumericId: Int64) {
            self.name = externalId
            self.externalId = externalId
            self.externalNumericId = externalNumericId
            self.itemLabelParts = []
            self.itemSelectedParts = []
            self.summaryParts = []
            self.tempItemLabelParts = []
            self.tempSummaryParts = []
            self.noSelectionMessage = ""
            self.template = nil
            self.identityClassType = .INT
            self.identityFieldId = 0
            self.serverFilterFieldId = 0
            self.indexFieldID = 0
            self.listItems = []
            self.sourceSummaryTemplate = ""
            self.sourceItemLabelTemplate = ""
        }
    }
}
