//
//  RemoteLocationCallTests.swift
//  TranssendTests
//
//  Remote load, location stamps and the call command as Android runs them:
//  the request posts the form's data map, the required check is the
//  standard one against the command's ids, a record is put into the data
//  map whole and raises one value change per key; a stamp is written at
//  once, formatted as Location.convert does, and runs no JS; a message
//  carries its position only when its template asks; a call dials only a
//  STRING.
//

import XCTest
import SwiftData
import SwiftProtobuf
import CoreLocation
@testable import Transsend

extension AMSTemplate {
    /// What a remote load posts, decoded as a data map: test shorthand.
    @MainActor
    func remoteLoadPayload(zinData: ZinData? = nil) -> TranssendDictionary {
        MessageItem.dictionary(of: ZinMessage.remoteLoadItems(of: self, zinData: zinData))
    }
}

@MainActor
final class RemoteLocationCallTests: XCTestCase {

    // MARK: - Fixtures and builders

    private nonisolated static let textId: Int32 = 9951
    private nonisolated static let otherTextId: Int32 = 9952
    private nonisolated static let logId: Int32 = 9953
    private nonisolated static let dateId: Int32 = 9954
    private nonisolated static let phoneMetaId: Int32 = 9955
    private nonisolated static let listFieldId: Int32 = 9956
    private nonisolated static let photoId: Int32 = 9957
    private nonisolated static let commandDataId: Int32 = 9959
    private nonisolated static let codesListId: Int64 = 95

    /// The Daily Timesheet's list card of hour entries, its metadata entry,
    /// and its signature field.
    private static let entriesId = 41
    private static let metaId = 73
    private static let signId = 44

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

    private func textField(_ id: Int32, _ label: String) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.type = .singleLine
        return f
    }

    private func action(_ fn: String, event: Ams_Protos_Template.Event.TypeEnum, dataIds: [Int32]) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = .jsFunction
        a.jsFunctionName = fn
        var e = Ams_Protos_Template.Event()
        e.type = event
        e.sourceDataID = dataIds
        a.event = e
        return a
    }

    /// The Yellow Card with two text fields, a date, a list field on a list
    /// with STRING ids, a log metadata entry the JS below appends to, a
    /// STRING metadata entry, and `js` appended to its functions.
    private func yellowCard(js: String = "", _ edit: (inout Ams_Protos_Template, Int) -> Void = { _, _ in }) throws -> AMSTemplate {
        let pb = try yellowCardProto(js: js, edit)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private func yellowCardProto(js: String = "", _ edit: (inout Ams_Protos_Template, Int) -> Void = { _, _ in }) throws -> Ams_Protos_Template {
        var pb = try fixture("1.1 Pre Start Check- Yellow Card_proto.txt")
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        pb.formCards[root].textFields.append(textField(Self.textId, "RText"))
        pb.formCards[root].textFields.append(textField(Self.otherTextId, "ROther"))
        var date = Ams_Protos_Template.DateField()
        date.label = "RDate"; date.externalLabel = "RDate"; date.externalID = Self.dateId; date.dataID = Self.dateId
        date.order = 1100; date.dateType = .dateTime
        pb.formCards[root].dateFields.append(date)
        var list = Ams_Protos_Template.ListField()
        list.label = "RCode"; list.externalLabel = "RCode"; list.externalID = Self.listFieldId; list.dataID = Self.listFieldId
        list.order = 1101; list.numericListID = Self.codesListId
        pb.formCards[root].listFields.append(list)
        for (id, key) in [(Self.logId, "RLog"), (Self.phoneMetaId, "RPhone")] {
            var meta = Ams_Protos_MetaData()
            meta.dataID = id
            meta.key = key
            pb.metaData.append(meta)
        }
        pb.jsFunctions += "\n" + js
        edit(&pb, root)
        return pb
    }

    /// Appends to RLog, so the order and count of runs can be read back.
    private let logJS = """
        function onValue(m) { return { data: { RLog: (m.RLog || '') + 'v' } }; }
        function onLoad(m) { return { data: { RLog: (m.RLog || '') + 'r' } }; }
        """

    private var containers: [ModelContainer] = []

    /// A signed-out ZinData on its own store, holding the Daily Timesheet —
    /// with a photo beside its signature — and, unless `withChild` is false,
    /// its "Timesheet Hour Entry" child.
    private func store(parent parentEdit: @escaping (inout Ams_Protos_Template) -> Void = { _ in },
                       child childEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       withChild: Bool = true) throws -> (ZinData, ModelContext, Int64) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        var pbs = [try fixture("3. Daily Timesheet_proto.txt") { pb in
            let root = pb.formCards.firstIndex(where: { $0.root }) ?? 0
            var photo = Ams_Protos_Template.MediaField()
            photo.label = "RPhoto"; photo.externalLabel = "RPhoto"; photo.externalID = Self.photoId; photo.dataID = Self.photoId
            photo.order = 50; photo.type = .image
            pb.formCards[root].mediaFields.append(photo)
            parentEdit(&pb)
        }]
        if withChild { pbs.append(try fixture("Timesheet Hour Entry_proto.txt", childEdit)) }
        for pb in pbs {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        context.insert(ZinList(externalId: "codes", externalNumericId: Self.codesListId, name: "Codes", noSelectionMessage: "", template: nil,
                               identityClassType: .STRING, identityFieldId: 1, serverFilterFieldId: 0,
                               sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0))
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        return (zinData, context, pbs[0].externalNumericID)
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", int: Int32 = 0, ints: [Int32] = [],
                      long: Int64 = 0, rows: [MapArray] = []) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: [], intValue: int,
                    intArrayValue: ints, floatValue: 0, doubleValue: 0, longValue: long, mapArrayValue: rows)
    }

    /// One stored timesheet entry with every required value the child asks
    /// for, the Employee metadata and an id no child field owns. Without
    /// `hours` the entry misses its required Hours.
    private func entryRow(hours: String?) -> MapArray {
        var items = [item(5, .DATE, long: 1_600_000_000_000), item(6, .DATE, long: 1_600_003_600_000),
                     item(19, .INTARRAY, ints: [1]), item(28, .INTARRAY, ints: [0]), item(30, .INTARRAY, ints: [0]),
                     item(7, .STRING, string: "J1"), item(4, .STRING, string: "A1"), item(29, .STRING, string: "D1"),
                     item(13, .STRING, string: "Bob"), item(9900, .STRING, string: "keep me")]
        if let hours { items.append(item(12, .STRING, string: hours)) }
        return MapArray(items: items)
    }

    /// A draft in the store, opened as ZinTemplateDetailView.onAppear
    /// opens it, on a template decoded for it alone.
    private func open(_ items: [MessageItem], zinData: ZinData, context: ModelContext, templateId: Int64) throws -> (AMSTemplate, ZinMessage) {
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: templateId, token: "t", status: .newMessage)
        message.items = items
        context.insert(message)
        let template = try XCTUnwrap(zinData.templateFor(numericId: templateId))
        _ = template.load(message, zinData: zinData)
        return (template, message)
    }

    private func command(required: Set<Int>? = nil, loading: String? = nil, header: String? = nil,
                         titleItems: [AMSSummaryTemplateItem]? = nil, detailItems: [AMSSummaryTemplateItem]? = nil,
                         empty: String? = nil, unreachable: String? = nil) -> AMSRemoteLoadCommand {
        AMSRemoteLoadCommand(label: "Lookup", order: 1, showAsButton: true, visibilityConfig: nil,
                             dataId: Int(Self.commandDataId), loadingMessage: loading, requiredDataIds: required,
                             resultsHeader: header, resultsTitleItems: titleItems, resultsDetailItems: detailItems,
                             emptyResultsMessage: empty, unreachableErrorMessage: unreachable)
    }

    private func record(_ values: [Int: Any]) -> TranssendDictionary {
        let d = TranssendDictionary()
        for (k, v) in values { d[k] = v }
        return d
    }

    private func saved(_ template: AMSTemplate, zinData: ZinData? = nil) -> [MessageItem] {
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: 0, token: "", status: .newMessage)
        _ = message.saveItems(template: template, zinData: zinData)
        return message.items
    }

    private func value(_ id: Int, in items: [MessageItem]) -> MessageItem? {
        items.last { $0.id == Int32(id) }
    }

    private func text(_ template: AMSTemplate, _ id: Int32 = textId) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? AMSTextField)
    }

    private func log(_ template: AMSTemplate) -> String? {
        let meta = template.metaWithId(Int(Self.logId))
        return meta?.hasValue == true ? meta?.stringValue : nil
    }

    private func image() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    private func stubGateway() {
        StubGateway.reset()
        URLProtocol.registerClass(StubGateway.self)
        addTeardownBlock {
            URLProtocol.unregisterClass(StubGateway.self)
            StubGateway.reset()
        }
    }

    // MARK: - The request (#46)

    /// The request posts the form's data map, as `toProtoData(currentData())`:
    /// the list card's entries, metadata as the message typed it, a key
    /// nothing owns, a signature by its uuid — and no photo that was never
    /// uploaded, and no bytes at all.
    func testTheRequestPostsTheFormsDataMap() throws {
        let (zinData, context, id) = try store()
        let (form, _) = try open([item(Int32(Self.entriesId), .MAPARRAY, rows: [entryRow(hours: "8.00"), entryRow(hours: "1.00")]),
                                  item(Int32(Self.metaId), .INT, int: 7),
                                  item(9990, .STRING, string: "loose")],
                                 zinData: zinData, context: context, templateId: id)
        let sign = try XCTUnwrap(form.fieldWithDataId(Self.signId) as? AMSMediaField)
        let photo = try XCTUnwrap(form.fieldWithDataId(Int(Self.photoId)) as? AMSMediaField)
        sign.capture(image: image())
        photo.capture(image: image())

        let items = ZinMessage.remoteLoadItems(of: form, zinData: zinData)
        XCTAssertEqual(value(Self.entriesId, in: items)?.type, .MAPARRAY)
        XCTAssertEqual(value(Self.entriesId, in: items)?.mapArrayValue.count, 2)
        XCTAssertEqual(value(Self.metaId, in: items)?.type, .INT, "typed, not a string")
        XCTAssertEqual(value(Self.metaId, in: items)?.intValue, 7)
        XCTAssertEqual(value(9990, in: items)?.stringValue, "loose")
        XCTAssertEqual(value(Self.signId, in: items)?.stringValue, sign.attachmentId)
        XCTAssertNil(value(Int(Self.photoId), in: items), "a photo goes only once uploaded")

        let body = try XCTUnwrap(TranssendSwiftProtoIO.remoteLoadRequest(forTemplate: form, usingCommand: command(), withItems: items))
        let request = try Ams_Protos_RemoteLoadRequest(serializedBytes: body)
        XCTAssertEqual(request.numericTemplateID, id)
        XCTAssertEqual(request.dataID, Self.commandDataId)
        let posted = request.remoteData.items
        XCTAssertEqual(posted.first { $0.id == Int32(Self.entriesId) }?.value.mapArrayValue.count, 2)
        XCTAssertEqual(posted.first { $0.id == Int32(Self.metaId) }?.value.type, .int)
        XCTAssertEqual(posted.first { $0.id == 9990 }?.value.stringValue, "loose")

        // The signature's uuid stays the one the send will use.
        let sent = saved(form, zinData: zinData)
        XCTAssertEqual(value(Self.signId, in: sent)?.stringValue, sign.attachmentId)
        XCTAssertNotNil(value(Int(Self.photoId), in: sent), "the send carries the photo")
    }

    // MARK: - The required check (#44, #194)

    /// Only a command that lists required ids is checked, and then as
    /// `isDataValidForForm`: the listed fields must hold a value, list cards
    /// are checked, and metadata never is. The report is the standard one.
    func testTheRequiredCheckIsTheStandardValidationWithTheCommandsIds() throws {
        let (zinData, context, id) = try store()
        let (valid, _) = try open([item(Int32(Self.entriesId), .MAPARRAY, rows: [entryRow(hours: "8.00")])],
                                  zinData: zinData, context: context, templateId: id)
        XCTAssertNil(ZinRemoteLoad.validationReport(for: command(), form: valid, zinData: zinData),
                     "nothing listed, nothing checked: its required fields are empty")
        XCTAssertNil(ZinRemoteLoad.validationReport(for: command(required: []), form: valid, zinData: zinData))
        XCTAssertNil(ZinRemoteLoad.validationReport(for: command(required: [Self.metaId]), form: valid, zinData: zinData),
                     "metadata is never a field to check")

        let report = try XCTUnwrap(ZinRemoteLoad.validationReport(for: command(required: [43]), form: valid, zinData: zinData))
        XCTAssertTrue(report.contains("Please enter a value for Work Date."), report)
        XCTAssertFalse(report.contains("Name"), "only the listed id is required: \(report)")

        let (invalid, _) = try open([item(Int32(Self.entriesId), .MAPARRAY, rows: [entryRow(hours: nil)])],
                                    zinData: zinData, context: context, templateId: id)
        let cards = try XCTUnwrap(ZinRemoteLoad.validationReport(for: command(required: [Self.metaId]), form: invalid, zinData: zinData))
        XCTAssertTrue(cards.contains("Invalid values exists in Timesheet Entry."), cards)
    }

    // MARK: - The command as parsed (#45, #231, #51)

    /// Android never reads a remote-load command's visibility, so it always
    /// shows; a location command's is read as before. No loading message,
    /// or a blank one, is "Loading".
    func testARemoteLoadCommandAlwaysShowsAndDefaultsItsLoadingText() throws {
        var hide = Ams_Protos_Template.VisibilityConfig()
        hide.action = .hide
        let template = try yellowCard { pb, root in
            for (label, loading) in [("A", nil), ("B", "  "), ("C", "Finding…")] as [(String, String?)] {
                var rl = Ams_Protos_Template.RemoteLoadCommand()
                rl.label = label
                rl.dataID = 1
                rl.showAsButton = true
                rl.visibility = hide
                if let loading { rl.loadingMessage = loading }
                pb.formCards[root].remoteLoadCommands.append(rl)
            }
            var loc = Ams_Protos_Template.LocationCommand()
            loc.label = "Here"
            loc.targetMetaDataID = Self.textId
            loc.visibility = hide
            pb.formCards[root].locationCommands.append(loc)
        }
        let commands = try XCTUnwrap(template.rootCard()).commands
        let loads = commands.compactMap { $0 as? AMSRemoteLoadCommand }
        XCTAssertEqual(loads.count, 3)
        for cmd in loads {
            XCTAssertNil(cmd.visibilityConfig)
            XCTAssertTrue(cmd.getVisibility())
        }
        XCTAssertEqual(loads.map(ZinRemoteLoad.loadingText(for:)), ["Loading", "Loading", "Finding…"])
        XCTAssertNotNil(commands.first { $0 is AMSLocationCommand }?.visibilityConfig)
    }

    // MARK: - The merge (#47, #162, #4, #54)

    /// Rows at a list card's dataId replace its entries: a fresh child per
    /// row, parented, holding the row's values and none of the child's
    /// defaults, sent with the message.
    func testRemoteRowsAtAListCardsDataIdReplaceItsEntries() throws {
        let (zinData, context, id) = try store(child: { pb in
            var data = Ams_Protos_Data()
            var note = Ams_Protos_Data.Item()
            note.id = 25
            note.value.type = .string
            note.value.stringValue = "child default"
            data.items.append(note)
            pb.messageDefaultData = data
        })
        let (form, message) = try open([item(Int32(Self.entriesId), .MAPARRAY, rows: [entryRow(hours: "8.00"), entryRow(hours: "1.00")])],
                                       zinData: zinData, context: context, templateId: id)
        let card = try XCTUnwrap(form.getAllListCards().first)
        let before = card.templates
        XCTAssertEqual(before.count, 2)

        ZinRemoteLoad.apply(record([Self.entriesId: [record([12: "3.50", 13: "Remote Bob", 9901: "extra"])]]),
                            attachments: [:], command: command(), form: form, zinData: zinData)

        XCTAssertEqual(card.templates.count, 1)
        let entry = card.templates[0]
        XCTAssertFalse(before.contains { $0 === entry }, "a new entry")
        XCTAssertTrue(entry.parentTemplate === form)
        XCTAssertTrue(entry.parentListCard === card)
        XCTAssertEqual(try text(entry, 12).stringValue, "3.50")
        XCTAssertEqual(entry.metaWithId(13)?.stringValue, "Remote Bob")
        XCTAssertFalse(try text(entry, 25).hasValue, "no child defaults")
        XCTAssertTrue(card.mapArrayValue.isEmpty)

        _ = message.saveItems(template: form, zinData: zinData)
        let rows = try XCTUnwrap(value(Self.entriesId, in: message.items)).mapArrayValue
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(value(12, in: rows[0].items)?.stringValue, "3.50")
        XCTAssertEqual(value(9901, in: rows[0].items)?.stringValue, "extra")
        XCTAssertNil(value(25, in: rows[0].items))
    }

    /// A uuid in a remote row names the server's attachment: kept and sent
    /// back as its STRING, in a draft that has never left the device too,
    /// whose own values' rule is untouched.
    func testARemoteRowKeepsItsAttachmentUuid() throws {
        let rowPhotoId: Int32 = 9960
        let (zinData, context, id) = try store(child: { pb in
            let root = pb.formCards.firstIndex(where: { $0.root }) ?? 0
            var photo = Ams_Protos_Template.MediaField()
            photo.label = "RowPhoto"; photo.externalLabel = "RowPhoto"; photo.externalID = rowPhotoId; photo.dataID = rowPhotoId
            photo.order = 60; photo.type = .image
            pb.formCards[root].mediaFields.append(photo)
        })
        let (form, message) = try open([], zinData: zinData, context: context, templateId: id)
        ZinRemoteLoad.apply(record([Self.entriesId: [record([12: "3.50", Int(rowPhotoId): "server-uuid"])]]),
                            attachments: [:], command: command(), form: form, zinData: zinData)

        let entry = try XCTUnwrap(form.getAllListCards().first?.templates.first)
        XCTAssertEqual((entry.fieldWithDataId(Int(rowPhotoId)) as? AMSMediaField)?.uploadedAttachmentId, "server-uuid")
        // A STRING to the entry's visibility rules too, as the row read with
        // no attachments is on Android (AMSIO.java:1390-1398).
        guard case .string("server-uuid") = ZinSetUp.ruleValue(at: Int(rowPhotoId), temp: entry) else {
            return XCTFail("a remote row's uuid is a STRING to a rule")
        }
        _ = message.saveItems(template: form, zinData: zinData)
        let rows = try XCTUnwrap(value(Self.entriesId, in: message.items)).mapArrayValue
        XCTAssertEqual(value(Int(rowPhotoId), in: rows[0].items)?.type, .STRING)
        XCTAssertEqual(value(Int(rowPhotoId), in: rows[0].items)?.stringValue, "server-uuid")
        XCTAssertEqual(form.messageAttachments?.uuidsLeftDevice, false, "the draft's own rule is restored")
    }

    /// A LONG in a remote row stays a LONG (AMSIO.java:1381-1383): held at
    /// the entry's text field, which shows its digits and puts nothing in
    /// the input, kept typed at the entry's metadata and at an id the child
    /// doesn't own, and sent back as LONG, where decoding it as an Int sent
    /// a small one as INT.
    func testRemoteRowsKeepALongAsALong() throws {
        let (zinData, context, id) = try store()
        let (form, message) = try open([], zinData: zinData, context: context, templateId: id)
        ZinRemoteLoad.apply(record([Self.entriesId: [record([12: Int64(8), 13: Int64(77), 9901: Int64(5)])]]),
                            attachments: [:], command: command(), form: form, zinData: zinData)

        let entry = try XCTUnwrap(form.getAllListCards().first?.templates.first)
        let hours = try text(entry, 12)
        XCTAssertEqual(hours.passthroughItem?.type, .LONG)
        XCTAssertEqual(hours.displayText, "8")
        XCTAssertEqual(hours.editText, "")
        XCTAssertEqual(entry.metaWithId(13)?.messageItem().type, .LONG)

        _ = message.saveItems(template: form, zinData: zinData)
        let row = try XCTUnwrap(value(Self.entriesId, in: message.items)?.mapArrayValue.first).items
        XCTAssertEqual(value(12, in: row)?.type, .LONG)
        XCTAssertEqual(value(12, in: row)?.longValue, 8)
        XCTAssertEqual(value(13, in: row)?.type, .LONG)
        XCTAssertEqual(value(13, in: row)?.longValue, 77)
        XCTAssertEqual(value(9901, in: row)?.type, .LONG)
    }

    /// With the child template missing, the rows are held as they came and
    /// sent back so.
    func testRemoteRowsForAMissingChildAreHeldAsTheyCame() throws {
        let (zinData, context, id) = try store(withChild: false)
        let (form, message) = try open([], zinData: zinData, context: context, templateId: id)
        let card = try XCTUnwrap(form.getAllListCards().first)
        form.mergeRemoteData(record([Self.entriesId: [record([12: "2.00"]), record([12: "4.00"])]]), zinData: zinData)
        XCTAssertFalse(card.isHydrated)
        XCTAssertEqual(card.entryCount, 2)
        _ = message.saveItems(template: form, zinData: zinData)
        XCTAssertEqual(value(Self.entriesId, in: message.items)?.mapArrayValue.count, 2)
    }

    /// Every key lands: metadata keeps the value's type, and a key nothing on
    /// the form owns is kept and posted — by the save and the next remote
    /// load alike.
    func testEveryMergedKeyIsKeptTyped() throws {
        let (zinData, context, id) = try store()
        let (form, message) = try open([], zinData: zinData, context: context, templateId: id)
        let meta = try XCTUnwrap(form.metaWithId(Self.metaId))
        let when = Date(timeIntervalSince1970: 1_600_000_000)

        form.mergeRemoteData(record([Self.metaId: 7, 9990: "loose", 9991: 5, 9992: when]), zinData: zinData)
        XCTAssertEqual(meta.messageItem().type, .INT)
        XCTAssertEqual(meta.messageItem().intValue, 7)
        _ = message.saveItems(template: form, zinData: zinData)
        XCTAssertEqual(value(9990, in: message.items)?.stringValue, "loose")
        XCTAssertEqual(value(9991, in: message.items)?.type, .INT)
        XCTAssertEqual(value(9992, in: message.items)?.type, .DATE)
        XCTAssertEqual(value(9992, in: message.items)?.longValue, 1_600_000_000_000)
        XCTAssertEqual(form.remoteLoadPayload(zinData: zinData)[9990] as? String, "loose", "posted by the next load too")

        form.mergeRemoteData(record([Self.metaId: Int(Int32.max) + 1]), zinData: zinData)
        XCTAssertEqual(meta.messageItem().type, .LONG)
        form.mergeRemoteData(record([Self.metaId: when]), zinData: zinData)
        XCTAssertEqual(meta.messageItem().type, .DATE)
        XCTAssertEqual(meta.messageItem().longValue, 1_600_000_000_000)
        form.mergeRemoteData(record([Self.metaId: "text"]), zinData: zinData)
        XCTAssertEqual(meta.messageItem().type, .STRING)
        XCTAssertEqual(meta.stringValue, "text")
    }

    /// A value a field has no form of its own for still replaces what the
    /// field held, as `putAll` does: a "" at a date, a date at a text field,
    /// an array at a list field. Each shows none of it, sends it back as it
    /// came, and its view reporting the write runs no JS.
    func testAValueAFieldCantTakeStillReplacesItsOwn() throws {
        let template = try yellowCard(js: logJS) { pb, _ in
            pb.action.append(self.action("onValue", event: .valueChange,
                                         dataIds: [Self.dateId, Self.textId, Self.listFieldId]))
        }
        let date = try XCTUnwrap(template.fieldWithDataId(Int(Self.dateId)) as? AMSDateField)
        date.longValue = 1_600_000_000_000
        try text(template).stringValue = "old"
        let code = try XCTUnwrap(template.fieldWithDataId(Int(Self.listFieldId)) as? AMSListField)
        code.assign(ListIdentity(value: "A", intValue: nil), zinData: nil)
        let when = Date(timeIntervalSince1970: 1_700_000_000)

        template.mergeRemoteData(record([Int(Self.dateId): "", Int(Self.textId): when, Int(Self.listFieldId): [1, 2]]))

        XCTAssertEqual(date.longValue, 0, "the date the server replaced is gone")
        XCTAssertFalse(try text(template).stringValue == "old")
        XCTAssertTrue(code.showsItemMissing, "no id of its list")
        let out = saved(template)
        XCTAssertEqual(value(Int(Self.dateId), in: out)?.type, .STRING)
        XCTAssertEqual(value(Int(Self.dateId), in: out)?.stringValue, "")
        XCTAssertEqual(value(Int(Self.textId), in: out)?.type, .DATE)
        XCTAssertEqual(value(Int(Self.textId), in: out)?.longValue, 1_700_000_000_000)
        XCTAssertEqual(value(Int(Self.listFieldId), in: out)?.type, .INTARRAY)
        XCTAssertEqual(value(Int(Self.listFieldId), in: out)?.intArrayValue, [1, 2])
        XCTAssertNil(template.extraItems.first { [Self.dateId, Self.textId, Self.listFieldId].contains($0.id) },
                     "held by the fields, not beside them")

        for id in [Self.dateId, Self.textId, Self.listFieldId] { template.onJSvalue(dataId: Int(id)) }
        XCTAssertNil(log(template), "the merge's writes are code's")
    }

    /// One value change for the merge — each key's actions, a function on
    /// two keys twice — then REMOTE_LOAD for the command. The views
    /// reporting the merged writes afterwards run nothing again.
    func testAMergeRunsValueChangeOncePerKeyThenRemoteLoad() throws {
        let template = try yellowCard(js: logJS) { pb, _ in
            pb.action.append(self.action("onValue", event: .valueChange, dataIds: [Self.textId, Self.otherTextId, 9990]))
            pb.action.append(self.action("onLoad", event: .remoteLoad, dataIds: [Self.commandDataId]))
        }
        ZinRemoteLoad.apply(record([Int(Self.textId): "a", Int(Self.otherTextId): "b", 9990: "c"]),
                            attachments: [:], command: command(), form: template, zinData: nil)
        XCTAssertEqual(log(template), "vvvr")
        XCTAssertEqual(try text(template).stringValue, "a")

        // What the fields' onChange reports once SwiftUI redraws them.
        template.onJSvalue(dataId: Int(Self.textId))
        template.onJSvalue(dataId: Int(Self.otherTextId))
        XCTAssertEqual(log(template), "vvvr", "the merge's writes are code's")

        // A later edit is the user's, and runs.
        template.onJSuserEdit(dataId: Int(Self.textId))
        XCTAssertEqual(log(template), "vvvrv")
    }

    // MARK: - Errors and the chooser (#55)

    /// Android's failure texts: unreachable only offline — a status is
    /// Retrofit's "HTTP <code> <reason>" (UIBehaviourTests has the rest) —
    /// a refusal is the server's message verbatim, none is
    /// emptyResultsMessage or "No results returned.".
    func testRemoteLoadFailuresReadAsAndroidsDo() async throws {
        stubGateway()
        let template = try yellowCard()
        let zinData = ZinData()
        func failure(_ cmd: AMSRemoteLoadCommand) async -> String? {
            if case .failure(let text) = await zinData.remoteLoad(template: template, command: cmd) { return text }
            return nil
        }

        StubGateway.reply("rl", .offline)
        let offline = await failure(command(unreachable: "Server says unreachable"))
        XCTAssertEqual(offline, "Unable to contact Transsend server")
        StubGateway.reply("rl", .status(500, Data()))
        let serverDown = await failure(command(unreachable: "Server says unreachable"))
        XCTAssertEqual(serverDown, "HTTP 500 Internal Server Error")

        var refused = Ams_Protos_RemoteLoadResponse()
        refused.status = .error
        StubGateway.reply("rl", .status(200, try refused.serializedData()))
        let blank = await failure(command())
        XCTAssertEqual(blank, "", "a refusal with no message shows none")
        refused.errorMessage = "No such patient"
        StubGateway.reply("rl", .status(200, try refused.serializedData()))
        let named = await failure(command())
        XCTAssertEqual(named, "No such patient")

        StubGateway.reply("rl", .status(200, try Ams_Protos_RemoteLoadResponse().serializedData()))
        let none = await failure(command())
        XCTAssertEqual(none, "No results returned.")
        let custom = await failure(command(empty: "Nobody found"))
        XCTAssertEqual(custom, "Nobody found")

        var found = Ams_Protos_RemoteLoadResponse()
        var data = Ams_Protos_Data()
        var cell = Ams_Protos_Data.Item()
        cell.id = Self.textId
        cell.value.type = .string
        cell.value.stringValue = "hit"
        data.items.append(cell)
        found.remoteData = [data]
        StubGateway.reply("rl", .status(200, try found.serializedData()))
        guard case .results(let response) = await zinData.remoteLoad(template: template, command: command()) else {
            return XCTFail("one record is a result")
        }
        XCTAssertEqual(response.results.first?[Int(Self.textId)] as? String, "hit")
    }

    /// The chooser's title is "Results" for a header absent or empty; a row
    /// falls back to the template's name only when the command has no title
    /// items, and to its summary only when it has no detail items.
    func testTheChooserFallsBackOnlyWithoutItems() throws {
        let template = try yellowCard()
        XCTAssertEqual(ZinRemoteLoadResultsView.header(for: command()), "Results")
        XCTAssertEqual(ZinRemoteLoadResultsView.header(for: command(header: "")), "Results")
        XCTAssertEqual(ZinRemoteLoadResultsView.header(for: command(header: " ")), " ", "TextUtils.isEmpty: blank is not empty")
        XCTAssertEqual(ZinRemoteLoadResultsView.header(for: command(header: "Patients")), "Patients")

        let row = record([Int(Self.textId): "Ann"])
        XCTAssertEqual(ZinRemoteLoadResultsView.title(for: row, command: command(), template: template), template.name)
        XCTAssertEqual(ZinRemoteLoadResultsView.title(for: row, command: command(titleItems: []), template: template), template.name)
        let blank = [AMSDataSummaryTemplateItem(dataId: 1)]
        XCTAssertEqual(ZinRemoteLoadResultsView.title(for: row, command: command(titleItems: blank), template: template), "",
                       "rendered blank, shown blank")
        let named = [AMSDataSummaryTemplateItem(dataId: Int(Self.textId))]
        XCTAssertEqual(ZinRemoteLoadResultsView.title(for: row, command: command(titleItems: named), template: template), "Ann")
        XCTAssertEqual(ZinRemoteLoadResultsView.detail(for: row, command: command(detailItems: blank), template: template), "")
        XCTAssertEqual(ZinRemoteLoadResultsView.detail(for: row, command: command(detailItems: named), template: template), "Ann")
    }

    // MARK: - Location stamps (#14, #15, #48, #49, #176)

    /// `Location.convert(FORMAT_DEGREES)`: '-' then at most five decimals,
    /// half-even, trailing zeros dropped, in the device's locale.
    func testTheStampIsFormattedAsLocationConvert() {
        let sep = Locale.current.decimalSeparator ?? "."
        func c(_ lat: Double, _ lon: Double) -> String? {
            ZinGeoStamp.format(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
        XCTAssertEqual(c(-36.8484597, 174.7633315), "-36\(sep)84846, 174\(sep)76333")
        XCTAssertEqual(c(12.000004, 0.5), "12, 0\(sep)5")
        XCTAssertEqual(c(1.123465, -1234.5 / 10), "1\(sep)12346, -123\(sep)45")
        XCTAssertEqual(c(-0.000001, 0), "-0, 0", "the sign comes from the value, the digits from its absolute")
        XCTAssertNil(c(.nan, 0), "convert throws, and the stamp writes unavailable")
        XCTAssertNil(c(0, 181))
        XCTAssertEqual(ZinGeoStamp.unavailable, "unavailable")
    }

    /// A stamp is a STRING at the target whatever holds it — a text field,
    /// metadata, an id nothing owns — and raises no value change: no JS runs
    /// now, and none when the view reports the write.
    func testAStampWritesAStringAnywhereAndRunsNoJS() throws {
        let template = try yellowCard(js: logJS) { pb, _ in
            pb.action.append(self.action("onValue", event: .valueChange, dataIds: [Self.textId, Self.phoneMetaId, 9993]))
        }
        ZinGeoStamp.put("-36.8, 174.7", at: Int(Self.textId), in: template, zinData: nil)
        XCTAssertEqual(try text(template).stringValue, "-36.8, 174.7")
        template.onJSvalue(dataId: Int(Self.textId))
        XCTAssertNil(log(template), "no JS for the stamp, nor for the view reporting it")

        ZinGeoStamp.put("unavailable", at: Int(Self.phoneMetaId), in: template, zinData: nil)
        XCTAssertEqual(template.metaWithId(Int(Self.phoneMetaId))?.messageItem().type, .STRING)
        XCTAssertEqual(template.metaWithId(Int(Self.phoneMetaId))?.stringValue, "unavailable")

        ZinGeoStamp.put("1, 2", at: 9993, in: template, zinData: nil)
        XCTAssertEqual(value(9993, in: saved(template))?.stringValue, "1, 2", "an undeclared target keeps it")
        XCTAssertEqual(value(9993, in: saved(template))?.type, .STRING)
        XCTAssertNil(log(template))
    }

    /// A listen ends on a fix made since it began, as Android's listener
    /// fires only for a new one: not the cached position iOS hands it first,
    /// nor an invalid one.
    func testAListenEndsOnlyOnANewFix() {
        let began = Date()
        func fix(_ offset: TimeInterval, accuracy: Double = 5) -> CLLocation {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: 1, longitude: 2), altitude: 0,
                       horizontalAccuracy: accuracy, verticalAccuracy: 5, timestamp: began.addingTimeInterval(offset))
        }
        XCTAssertFalse(LocationManager.isNewFix(fix(-3600), since: began), "the cache")
        XCTAssertTrue(LocationManager.isNewFix(fix(1), since: began))
        XCTAssertFalse(LocationManager.isNewFix(fix(1, accuracy: -1), since: began), "invalid")
        XCTAssertTrue(LocationManager.isNewFix(fix(-3600), since: nil))
    }

    // MARK: - The message's own position (#205, #175)

    /// Only a template that captures location sends one, and then latitude,
    /// longitude and altitude.
    func testAMessageCarriesItsPositionOnlyWhenItsTemplateAsks() throws {
        let fix = CLLocation(coordinate: CLLocationCoordinate2D(latitude: -36.85, longitude: 174.76), altitude: 42,
                             horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: Date())
        let capturing = try yellowCard()
        XCTAssertTrue(capturing.settings.captureLocation)
        let quiet = try yellowCard { pb, _ in pb.settings.captureLocation = false }
        XCTAssertTrue(ZinMessageSend.messageLocation(root: capturing, fix: fix) === fix)
        XCTAssertNil(ZinMessageSend.messageLocation(root: quiet, fix: fix))

        let message = ZinMessage(externalId: "m", numericTemplateId: 1, token: "t", status: .newMessage)
        let pb = TranssendSwiftProtoIO.message(forMessage: message, withAttachments: nil, withLocation: fix,
                                               inS3Region: "r", inS3Bucket: "b")
        XCTAssertEqual(pb.latitude, -36.85)
        XCTAssertEqual(pb.longitude, 174.76)
        XCTAssertEqual(pb.altitude, 42)
        XCTAssertFalse(TranssendSwiftProtoIO.message(forMessage: message, withAttachments: nil, withLocation: nil,
                                                     inS3Region: "r", inS3Bucket: "b").hasLatitude)
    }

    /// The send itself: the queued request has the position only for a
    /// template that captures it.
    func testTheQueuedSendIsStampedOnlyWhenTheTemplateAsks() throws {
        let fix = CLLocation(coordinate: CLLocationCoordinate2D(latitude: 1.5, longitude: 2.5), altitude: 3,
                             horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: Date())
        for capture in [true, false] {
            let (zinData, context, id) = try store(parent: { pb in pb.settings.captureLocation = capture })
            let (form, message) = try open([], zinData: zinData, context: context, templateId: id)
            XCTAssertEqual(ZinMessageSend.sendFull(root: form, message: message, location: fix, zinData: zinData), .sent)
            let posted = try Ams_Protos_PostMessageRequest(serializedBytes: XCTUnwrap(message.pendingRequest)).message
            XCTAssertEqual(posted.hasLatitude, capture)
            XCTAssertEqual(posted.hasAltitude, capture)
            if capture { XCTAssertEqual(posted.altitude, 3) }
        }
    }

    /// Only a form that reads the position asks for a fix when it opens.
    func testOnlyAFormThatReadsThePositionAsksForIt() throws {
        func card(_ edit: @escaping (inout Ams_Protos_Template, Int) -> Void) throws -> AMSTemplate {
            try yellowCard { pb, root in
                pb.settings.captureLocation = false
                edit(&pb, root)
            }
        }
        XCTAssertFalse(try card { _, _ in }.usesLocation)
        XCTAssertTrue(try yellowCard().usesLocation, "captureLocation")
        XCTAssertTrue(try card { pb, root in
            var loc = Ams_Protos_Template.LocationCommand()
            loc.label = "Here"
            loc.targetMetaDataID = Self.textId
            pb.formCards[root].locationCommands.append(loc)
        }.usesLocation)
        XCTAssertTrue(try card { pb, _ in
            var a = Ams_Protos_Template.Action()
            a.type = .geoStamp
            a.targetDataID = Self.textId
            var e = Ams_Protos_Template.Event()
            e.type = .named
            e.sourceEventName = "stamp"
            a.event = e
            pb.action.append(a)
        }.usesLocation)
    }

    // MARK: - The call command (#57)

    /// A call reads only a STRING there: a text, a STRING list id, STRING
    /// metadata, a STRING kept at an id nothing owns. A date, an INT
    /// metadata value, an absent value are no number.
    func testACallDialsOnlyAString() throws {
        let (zinData, _, _) = try store()
        let template = try yellowCard()
        func number(_ id: Int32) -> String? {
            ZinTemplateDetailView.callNumber(at: Int(id), in: template, zinData: zinData)
        }
        XCTAssertNil(number(Self.textId), "no value")
        try text(template).stringValue = "0400 123 456"
        XCTAssertEqual(number(Self.textId), "0400 123 456")

        let date = try XCTUnwrap(template.fieldWithDataId(Int(Self.dateId)) as? AMSDateField)
        date.longValue = 1_600_000_000_000
        XCTAssertNil(number(Self.dateId), "a DATE's digits are no number")

        let code = try XCTUnwrap(template.fieldWithDataId(Int(Self.listFieldId)) as? AMSListField)
        code.assign(ListIdentity(value: "021555", intValue: nil), zinData: zinData)
        XCTAssertEqual(number(Self.listFieldId), "021555", "the codes list has STRING ids")
        code.assign(ListIdentity(value: "42", intValue: 42), zinData: nil)
        XCTAssertNil(number(Self.listFieldId), "an INT id is no string")

        let phone = try XCTUnwrap(template.metaWithId(Int(Self.phoneMetaId)))
        phone.set(from: item(Self.phoneMetaId, .INT, int: 21555))
        XCTAssertNil(number(Self.phoneMetaId), "INT metadata")
        phone.set(from: item(Self.phoneMetaId, .STRING, string: "021 555"))
        XCTAssertEqual(number(Self.phoneMetaId), "021 555")

        template.setExtraItem(item(9994, .STRING, string: "09 123"))
        XCTAssertEqual(number(9994), "09 123")
        XCTAssertNil(number(9995), "nothing there")
        XCTAssertNil(ZinPhone.dialURL(from: number(9995)), "Call Failed / No number defined")
    }
}
