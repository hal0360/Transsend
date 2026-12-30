//
//  SummaryRenderingTests.swift
//  TranssendTests
//
//  Android's ParserUtils.summaryForMessage (ParserUtils.java:37-155) is the
//  one renderer for every summary template: message rows, list chooser
//  rows, list-field selection text, the initial filter, remote-load results
//  and notifications. A date shows only at a date field, a choice group's
//  indices as its labels, a list field as its row's summary, anything else
//  as Java's toString prints it; a DATA_ARRAY is a path through maps and
//  list rows.
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class SummaryRenderingTests: XCTestCase {

    // MARK: - Fixtures and builders

    private static let jobListId: Int64 = -3169211966950044382   // the Yellow Card's JobNo list; INT ids
    private static let codeListId: Int64 = 7201                   // STRING ids, no templates of its own
    private static let blankListId: Int64 = 7202                  // item label and summary that render blank

    // The message template's fields.
    private static let noteId = 10, dateId = 11, dateTimeId = 12, timeId = 13
    private static let choiceId = 14, dynamicId = 15, dynamicChoicesId = 16
    private static let jobId = 17, codeId = 18

    private var containers: [ModelContainer] = []

    private func text(_ id: Int32, _ label: String) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label; f.externalLabel = label
        f.externalID = id; f.dataID = id; f.order = 1000 + id
        f.type = .singleLine
        return f
    }

    private func date(_ id: Int32, _ label: String, _ type: Ams_Protos_Template.DateField.TypeEnum) -> Ams_Protos_Template.DateField {
        var f = Ams_Protos_Template.DateField()
        f.label = label; f.externalLabel = label
        f.externalID = id; f.dataID = id; f.order = 1000 + id
        f.dateType = type
        return f
    }

    private func listField(_ id: Int32, _ label: String, list: Int64) -> Ams_Protos_Template.ListField {
        var f = Ams_Protos_Template.ListField()
        f.label = label; f.externalLabel = label
        f.externalID = id; f.dataID = id; f.order = 1000 + id
        f.numericListID = list
        return f
    }

    /// Summary template parts: a String is a STRING part, an Int32 a DATA
    /// part and an [Int32] a DATA_ARRAY.
    private func parts(_ pieces: Any...) -> Ams_Protos_Template.SummaryTemplate {
        var template = Ams_Protos_Template.SummaryTemplate()
        template.part = pieces.enumerated().map { index, piece in
            var p = Ams_Protos_Template.SummaryTemplate.Part()
            p.order = Int32(index)
            switch piece {
            case let id as Int32:
                p.type = .data
                p.dataID = id
            case let ids as [Int32]:
                p.type = .dataArray
                p.dataIds = ids
            default:
                p.type = .string
                p.stringPart = "\(piece)"
            }
            return p
        }
        return template
    }

    private func templateProto(_ name: String, id: Int64, card: Ams_Protos_Template.FormCard,
                               summary: Ams_Protos_Template.SummaryTemplate? = nil) -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = name
        pb.externalID = name
        pb.externalNumericID = id
        pb.root = true
        var root = card
        root.name = name
        root.externalID = 1
        root.root = true
        pb.formCards = [root]
        if let summary { pb.summaryTemplate = summary }
        return pb
    }

    /// A form with a text, a date, a date-and-time and a time field, a
    /// static and a dynamic choice group, and a job and a code list field.
    private func messageTemplate(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> AMSTemplate {
        var card = Ams_Protos_Template.FormCard()
        card.textFields = [text(Int32(Self.noteId), "Note")]
        card.dateFields = [date(Int32(Self.dateId), "Day", .date), date(Int32(Self.dateTimeId), "At", .dateTime),
                           date(Int32(Self.timeId), "Time", .time)]
        var choice = Ams_Protos_Template.ChoiceGroupField()
        choice.label = "Pick"; choice.externalLabel = "Pick"
        choice.externalID = Int32(Self.choiceId); choice.dataID = Int32(Self.choiceId); choice.order = 1014
        choice.type = .multiple
        choice.choices = ["A", "B", "C"]
        var dynamic = Ams_Protos_Template.ChoiceGroupField()
        dynamic.label = "Dyn"; dynamic.externalLabel = "Dyn"
        dynamic.externalID = Int32(Self.dynamicId); dynamic.dataID = Int32(Self.dynamicId); dynamic.order = 1015
        dynamic.type = .multiple
        dynamic.choices = ["S1", "S2"]
        dynamic.isDynamic = true
        dynamic.valueDataID = Int32(Self.dynamicId)
        dynamic.choicesDataID = Int32(Self.dynamicChoicesId)
        card.choiceGroupFields = [choice, dynamic]
        card.listFields = [listField(Int32(Self.jobId), "Job", list: Self.jobListId),
                           listField(Int32(Self.codeId), "Code", list: Self.codeListId)]
        var pb = templateProto("Form", id: 7100, card: card)
        edit(&pb)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private func wire(_ id: Int32, _ fill: (inout Ams_Protos_Data.Value) -> Void) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        var value = Ams_Protos_Data.Value()
        fill(&value)
        item.value = value
        return item
    }

    private func row(_ items: Ams_Protos_Data.Item...) -> Ams_Protos_Data {
        var data = Ams_Protos_Data()
        data.items = items
        return data
    }

    private static let dueMillis: Int64 = {
        var c = DateComponents()
        c.year = 2026; c.month = 3; c.day = 5; c.hour = 7; c.minute = 4
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return Int64(calendar.date(from: c)!.timeIntervalSince1970 * 1000)
    }()

    /// A ZinData on its own in-memory store, its lists stored the way a list
    /// sync stores them:
    /// - Jobs (INT ids at 1): number, description, a due date and a "parent
    ///   job" list field on itself; summary "Job {description}", item label
    ///   "{description} ({number})", its template's summary "{number}".
    /// - Codes (STRING ids at 1): no item label or summary template; its
    ///   template's summary is "{name}". One row has no id.
    /// - Blank: an item label and a summary template that render nothing.
    private func store() throws -> ZinData {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let zinData = ZinData()
        zinData.modelContext = container.mainContext
        XCTAssertNil(zinData.storeLists(listResponse()))
        return zinData
    }

    /// The lists `store()` syncs; `pit` names job 24029, and `moreJobs` go
    /// after the two jobs.
    private func listResponse(pit: String = "Pit crusher", moreJobs: [Ams_Protos_Data] = []) -> Ams_Protos_ListDownloadResponse {
        var jobCard = Ams_Protos_Template.FormCard()
        jobCard.textFields = [text(1, "JobNumber"), text(3, "JobDescription")]
        jobCard.dateFields = [date(4, "Due", .date)]
        jobCard.listFields = [listField(5, "ParentJob", list: Self.jobListId)]
        var jobs = Ams_Protos_List()
        jobs.name = "Jobs"; jobs.externalID = "jobs"; jobs.externalNumericID = Self.jobListId
        jobs.identityClassType = .integer; jobs.identityFieldID = 1
        jobs.template = [templateProto("JobRow", id: 7300, card: jobCard, summary: parts(Int32(1)))]
        jobs.summaryTemplate = parts("Job ", Int32(3))
        jobs.itemLabelTemplate = parts(Int32(3), " (", Int32(1), ")")

        var codeCard = Ams_Protos_Template.FormCard()
        codeCard.textFields = [text(1, "Code"), text(2, "Name")]
        var codes = Ams_Protos_List()
        codes.name = "Codes"; codes.externalID = "codes"; codes.externalNumericID = Self.codeListId
        codes.identityClassType = .string; codes.identityFieldID = 1
        codes.template = [templateProto("CodeRow", id: 7301, card: codeCard, summary: parts(Int32(2)))]

        var blank = Ams_Protos_List()
        blank.name = "Blank"; blank.externalID = "blank"; blank.externalNumericID = Self.blankListId
        blank.identityClassType = .string; blank.identityFieldID = 1
        blank.template = [templateProto("BlankRow", id: 7302, card: codeCard, summary: parts(Int32(2)))]
        blank.itemLabelTemplate = parts(Int32(9))
        blank.summaryTemplate = parts(Int32(9))

        var res = Ams_Protos_ListDownloadResponse()
        res.lists = [jobs, codes, blank]
        var jobItems = Ams_Protos_ListItems()
        jobItems.listID = "jobs"
        jobItems.items = [
            row(wire(1) { $0.type = .int; $0.intValue = 24029 },
                wire(3) { $0.type = .string; $0.stringValue = pit },
                wire(4) { $0.type = .date; $0.longValue = Self.dueMillis }),
            row(wire(1) { $0.type = .int; $0.intValue = 24030 },
                wire(3) { $0.type = .string; $0.stringValue = "Haul road" },
                wire(5) { $0.type = .int; $0.intValue = 24029 }),
        ] + moreJobs
        var codeItems = Ams_Protos_ListItems()
        codeItems.listID = "codes"
        codeItems.items = [
            row(wire(1) { $0.type = .string; $0.stringValue = "Z-1" }, wire(2) { $0.type = .string; $0.stringValue = "North" }),
            row(wire(2) { $0.type = .string; $0.stringValue = "Orphan" }),
        ]
        var blankItems = Ams_Protos_ListItems()
        blankItems.listID = "blank"
        blankItems.items = [row(wire(1) { $0.type = .string; $0.stringValue = "B-1" }, wire(2) { $0.type = .string; $0.stringValue = "Bee" })]
        res.items = [jobItems, codeItems, blankItems]
        return res
    }

    private func item(_ id: Int, _ type: MessageItemType, string: String = "", strings: [String] = [], int: Int32 = 0,
                      ints: [Int32] = [], long: Int64 = 0, float: Float = 0, rows: [MapArray] = []) -> MessageItem {
        MessageItem(id: Int32(id), key: "k\(id)", type: type, stringValue: string, stringArrayValue: strings, intValue: int,
                    intArrayValue: ints, floatValue: float, doubleValue: 0, longValue: long, mapArrayValue: rows)
    }

    private func render(_ pieces: [AMSSummaryTemplateItem], _ template: AMSTemplate?, _ items: [MessageItem],
                        zinData: ZinData? = nil) -> String {
        ZinSummary.render(pieces, template: template, data: ZinSummaryData(items: items), zinData: zinData)
    }

    private func data(_ id: Int) -> AMSSummaryTemplateItem { AMSDataSummaryTemplateItem(dataId: id) }
    private func path(_ ids: Int...) -> AMSSummaryTemplateItem { AMSDataArraySummaryTemplateItem(dataIds: ids) }
    private func literal(_ s: String) -> AMSSummaryTemplateItem { AMSStringSummaryTemplateItem(part: s) }

    // MARK: - DATA parts

    /// ParserUtils.java:52-73: unpadded d/M/yyyy, and H:m for a date-and-
    /// time field only; a date anywhere but a date field renders nothing.
    func testADateShowsOnlyAtADateField() throws {
        let form = try messageTemplate()
        let due = [Self.noteId, Self.dateId, Self.dateTimeId, Self.timeId, 99].map { item($0, .DATE, long: Self.dueMillis) }
        XCTAssertEqual(render([data(Self.dateId)], form, due), "5/3/2026")
        XCTAssertEqual(render([data(Self.dateTimeId)], form, due), "5/3/2026 7:4")
        XCTAssertEqual(render([data(Self.timeId)], form, due), "5/3/2026", "a time field shows the date alone")
        XCTAssertEqual(render([data(Self.noteId)], form, due), "", "a date at a text field")
        XCTAssertEqual(render([data(99)], form, due), "", "a date where there is no field")
        XCTAssertEqual(render([literal("On "), data(Self.dateId), literal("!")], form, due), "On 5/3/2026!")
    }

    /// ParserUtils.java:74-90: the labels of the selected indices, in the
    /// order they were stored, joined with ", "; the dynamic choices are the
    /// STRING at choicesDataId in the data rendered. An index past the end
    /// is skipped where Android would crash.
    func testAChoiceGroupShowsItsLabels() throws {
        let form = try messageTemplate()
        XCTAssertEqual(render([data(Self.choiceId)], form, [item(Self.choiceId, .INTARRAY, ints: [0, 2])]), "A, C")
        XCTAssertEqual(render([data(Self.choiceId)], form, [item(Self.choiceId, .INTARRAY, ints: [2, 7, 0])]), "C, A")
        XCTAssertEqual(render([data(Self.noteId)], form, [item(Self.noteId, .INTARRAY, ints: [0])]), "",
                       "an INT_LIST at anything but a choice group")

        let dynamic = item(Self.dynamicId, .INTARRAY, ints: [1, 0])
        XCTAssertEqual(render([data(Self.dynamicId)], form,
                              [dynamic, item(Self.dynamicChoicesId, .STRING, string: "X,,Y")]), "Y, X",
                       "StringUtils.split: no empty tokens")
        XCTAssertEqual(render([data(Self.dynamicId)], form, [dynamic]), "", "no dynamic choices, no labels")
        XCTAssertEqual(render([data(Self.dynamicId)], form, [dynamic, item(Self.dynamicChoicesId, .INT, int: 3)]), "")
    }

    /// Everything else as `toString` prints it: a STRING_LIST as "[OK]",
    /// numbers as digits. What Android's data map can't hold — a FLOAT, a
    /// DOUBLE, a BOOLEAN, an empty array — renders nothing, and so does a MAP.
    func testOtherValuesPrintAsJavaDoes() throws {
        let form = try messageTemplate()
        func one(_ value: MessageItem) -> String { render([data(Self.noteId)], form, [value]) }
        XCTAssertEqual(one(item(Self.noteId, .STRING, string: "hello")), "hello")
        XCTAssertEqual(one(item(Self.noteId, .STRINGARRAY, strings: ["OK"])), "[OK]")
        XCTAssertEqual(one(item(Self.noteId, .STRINGARRAY, strings: ["a", "b"])), "[a, b]")
        XCTAssertEqual(one(item(Self.noteId, .INT, int: 5)), "5")
        XCTAssertEqual(one(item(Self.noteId, .LONG, long: 9_000_000_000)), "9000000000")
        XCTAssertEqual(one(item(Self.noteId, .FLOAT, float: 2.5)), "")
        XCTAssertEqual(one(item(Self.noteId, .BOOLEAN)), "")
        XCTAssertEqual(one(item(Self.noteId, .STRINGARRAY)), "", "an empty array is no value")
        XCTAssertEqual(one(item(Self.noteId, .MAP, rows: [MapArray(items: [item(1, .STRING, string: "x")])])), "")
        XCTAssertEqual(render([data(Self.noteId)], form, [item(Self.noteId, .STRING, string: "old"),
                                                         item(Self.noteId, .STRING, string: "new")]), "new",
                       "a repeated id keeps its last value, as a map put does")
    }

    /// The real downloaded Yellow Card: its summary names the Plant list
    /// field, which renders nothing with no Plant list on the device; the
    /// Engine Oil STRING_LIST prints as "[OK]" and U_Date as a date.
    func testTheDownloadedYellowCardRendersAsAndroidDoes() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: dir.appendingPathComponent("1.1 Pre Start Check- Yellow Card_proto.txt"),
                                                                  encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        let card = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        let message = try Ams_Protos_Message(textFormatString: String(contentsOf: dir.appendingPathComponent("Message_4494164_15092026_205117.txt"),
                                                                      encoding: .utf8), options: opts)
        let items = MessageItem.items(fromWire: message.data)

        XCTAssertEqual(MainPageView.rowSummary(template: card, items: items, zinData: nil), "Inspection Template ")
        XCTAssertEqual(render([data(137)], card, items), "[OK]")
        let day = try XCTUnwrap(items.first { $0.id == 1 })
        XCTAssertEqual(render([data(1)], card, items), ZinSummary.dateText(day.longValue, withTime: false))
    }

    // MARK: - List fields

    /// ParserUtils.java:91-106: the row's summary — the list's own summary
    /// template when it has one and the template rendering isn't the list's,
    /// else the list template's summary. The row is found by its typed id;
    /// a STRING at an integer-keyed list, an id with no row, or no list,
    /// renders nothing.
    func testAListFieldShowsItsRowSummary() throws {
        let zinData = try store()
        let form = try messageTemplate()
        let job = item(Self.jobId, .INT, int: 24029)
        XCTAssertEqual(render([data(Self.jobId)], form, [job], zinData: zinData), "Job Pit crusher")
        XCTAssertEqual(render([data(Self.jobId)], form, [job]), "", "no lists to look in")
        XCTAssertEqual(render([data(Self.jobId)], form, [item(Self.jobId, .STRING, string: "24029")], zinData: zinData), "",
                       "dataForListWithItemId compares the id typed")
        XCTAssertEqual(render([data(Self.jobId)], form, [item(Self.jobId, .INT, int: 1)], zinData: zinData), "")
        XCTAssertEqual(render([data(Self.codeId)], form, [item(Self.codeId, .STRING, string: "Z-1")], zinData: zinData), "North",
                       "a list with no summary template of its own uses its template's")

        // Inside the Jobs template itself, its own summary template is not
        // used: a job's parent job shows as the template summary, {number}.
        let jobs = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.jobListId)))
        let jobTemplate = zinData.listTemplate(of: jobs)
        XCTAssertTrue(jobTemplate === zinData.listTemplate(of: jobs), "one template per list")
        let haulRoad = try XCTUnwrap(jobs.listItems.last).items
        XCTAssertEqual(render([data(5)], jobTemplate, haulRoad, zinData: zinData), "24029")
    }

    /// Rows render from one copy of each list per list sync
    /// (`ZinData.listFormat`, `formatRow`), not from the store for every
    /// row: a sync is
    /// what replaces it, and a reset leaves no lists to read. A repeated id
    /// finds its first row, as `listItem` does.
    func testTheRendererReadsEachListSyncOnce() throws {
        let zinData = try store()
        let form = try messageTemplate()
        let job = [item(Self.jobId, .INT, int: 24029)]
        let jobs = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.jobListId)))
        let before = try XCTUnwrap(zinData.listTemplate(of: jobs))
        XCTAssertEqual(render([data(Self.jobId)], form, job, zinData: zinData), "Job Pit crusher")

        let repeated = row(wire(1) { $0.type = .int; $0.intValue = 24029 }, wire(3) { $0.type = .string; $0.stringValue = "Second" })
        XCTAssertNil(zinData.storeLists(listResponse(pit: "Pit crusher, relined", moreJobs: [repeated])))
        XCTAssertEqual(render([data(Self.jobId)], form, job, zinData: zinData), "Job Pit crusher, relined")
        XCTAssertEqual(render([path(Self.jobId, 3)], form, job, zinData: zinData), "Pit crusher, relined")
        let synced = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.jobListId)))
        XCTAssertFalse(zinData.listTemplate(of: synced) === before, "a sync decodes the list's template again")

        XCTAssertNil(zinData.resetLocalData())
        XCTAssertEqual(render([data(Self.jobId)], form, job, zinData: zinData), "", "no lists after a reset")
    }

    // MARK: - DATA_ARRAY paths

    /// ParserUtils.java:114-148: a MAP steps into the map, a list field into
    /// its row with the list's template, anything else is printed raw, and
    /// the first id with no value ends the path.
    func testADataArrayWalksMapsAndListRows() throws {
        let zinData = try store()
        let form = try messageTemplate()
        let job = item(Self.jobId, .INT, int: 24029)
        let note = item(Self.noteId, .STRING, string: "n")
        XCTAssertEqual(render([path(Self.jobId, 3)], form, [job], zinData: zinData), "Pit crusher")
        XCTAssertEqual(render([path(Self.jobId)], form, [job], zinData: zinData), "", "a row is stepped into, not printed")
        XCTAssertEqual(render([path(Self.jobId, 3)], form, [item(Self.jobId, .INT, int: 1), note], zinData: zinData), "",
                       "no row, nothing after it")
        XCTAssertEqual(render([path(Self.jobId, 3)], form, [job, item(3, .STRING, string: "top")]), "top",
                       "no list: the path goes on in the same data")
        XCTAssertEqual(render([path(Self.noteId, Self.noteId)], form, [note]), "nn")
        XCTAssertEqual(render([path(99, Self.noteId)], form, [note]), "", "the first missing id ends the path")
        XCTAssertEqual(render([path(Self.noteId, 99, Self.noteId)], form, [note]), "n")
        XCTAssertEqual(render([path(Self.noteId)], nil, [note]), "", "no template, no walk (ParserUtils.java:123)")

        let map = item(20, .MAP, rows: [MapArray(items: [item(1, .STRING, string: "inner"),
                                                         item(2, .MAP, rows: [MapArray(items: [item(1, .INT, int: 7)])])])])
        XCTAssertEqual(render([path(20, 1)], form, [map]), "inner")
        XCTAssertEqual(render([path(20, 2, 1)], form, [map]), "7")
        XCTAssertEqual(render([path(20)], form, [map]), "")

        // Raw leaves, as toString prints them.
        XCTAssertEqual(render([path(21)], form, [item(21, .INTARRAY, ints: [1, 2])]), "{1, 2}")
        XCTAssertEqual(render([path(22)], form, [item(22, .STRINGARRAY, strings: ["a", "b"])]), "[a, b]")
        let due = render([path(Self.jobId, 4)], form, [job], zinData: zinData)
        XCTAssertNotNil(due.wholeMatch(of: /[A-Z][a-z]{2} [A-Z][a-z]{2} \d{2} \d{2}:\d{2}:\d{2} \S+ \d{4}/), due)
        XCTAssertTrue(due.hasPrefix("Thu Mar 05 07:04:00"), due)
    }

    // MARK: - Parts

    /// AMSIO.java:100-118: a STRING part with no stringPart, a DATA part with
    /// no dataId and a DATA_ARRAY with no ids aren't parts, in the decoded
    /// template or the stored one; an unknown stored part prints nothing.
    func testPartsAndroidDropsAreDropped() throws {
        var summary = Ams_Protos_Template.SummaryTemplate()
        var noString = Ams_Protos_Template.SummaryTemplate.Part(); noString.type = .string
        var noId = Ams_Protos_Template.SummaryTemplate.Part(); noId.type = .data
        var noIds = Ams_Protos_Template.SummaryTemplate.Part(); noIds.type = .dataArray
        var kept = Ams_Protos_Template.SummaryTemplate.Part(); kept.type = .string; kept.stringPart = "x"
        var value = Ams_Protos_Template.SummaryTemplate.Part(); value.type = .data; value.dataID = Int32(Self.noteId)
        summary.part = [noString, noId, kept, noIds, value]
        for index in summary.part.indices { summary.part[index].order = Int32(index) }
        let form = try messageTemplate { $0.summaryTemplate = summary; $0.titleTemplate = summary }
        XCTAssertEqual(form.summaryItems.count, 2)
        XCTAssertEqual(form.titleItems?.count, 2)
        XCTAssertEqual(MainPageView.rowSummary(template: form, items: [item(0, .STRING, string: "zero"),
                                                                       item(Self.noteId, .STRING, string: "!")], zinData: nil), "x!",
                       "a DATA part with no id isn't dataId 0")

        let zinData = try store()
        var res = Ams_Protos_TemplateDownloadResponse()
        var pb = templateProto("Stored", id: 7400, card: Ams_Protos_Template.FormCard(), summary: summary)
        pb.titleTemplate = summary
        res.templates = [pb]
        XCTAssertNil(zinData.storeTemplates(res))
        let stored = try XCTUnwrap(try zinData.modelContext?.fetch(FetchDescriptor<ZinTemplate>()).first)
        XCTAssertEqual(stored.summaryParts.map(\.type), [.STRING, .DATA])
        XCTAssertEqual(stored.titleParts.map(\.type), [.STRING, .DATA])

        let unknown = SummaryPart(order: 0, dataId: 0, dataIds: [], stringPart: "?", type: .UNKNOWN)
        XCTAssertEqual(ZinSummary.render([unknown], template: nil, data: ZinSummaryData(items: []), zinData: nil), "",
                       "an unknown part isn't printed as UNKNOWN")
    }

    // MARK: - Message rows

    /// MessageViewHolder.java:49-58, AMSMessage.java:352-354: a template
    /// with title items shows its rendered title, blank included; one with
    /// none shows its name; no template shows "Error Template Missing" over
    /// "Template Missing".
    func testAMessageRowKeepsABlankTitle() throws {
        let titled = try messageTemplate { $0.titleTemplate = self.parts(Int32(Self.noteId)) }
        XCTAssertEqual(MainPageView.rowTitle(template: titled, items: [], zinData: nil), "", "rendered blank, shown blank")
        XCTAssertEqual(MainPageView.rowTitle(template: titled, items: [item(Self.noteId, .STRING, string: "Hi")], zinData: nil), "Hi")
        let untitled = try messageTemplate()
        XCTAssertEqual(MainPageView.rowTitle(template: untitled, items: [], zinData: nil), "Form")
        XCTAssertEqual(MainPageView.rowTitle(template: nil, items: [], zinData: nil), "Error Template Missing")
        XCTAssertEqual(MainPageView.rowSummary(template: nil, items: [], zinData: nil), "Template Missing")
    }

    /// "Sort by summary" is SQLite's BINARY order: byte by byte, upper case
    /// before lower, empty first.
    func testSortBySummaryIsBytewise() {
        let sorted = ["apple", "Zebra", "", " b", "Ápple", "apple pie"].sorted(by: MainPageView.summaryPrecedes)
        XCTAssertEqual(sorted, ["", " b", "Zebra", "apple", "apple pie", "Ápple"])
    }

    // MARK: - List chooser rows and list-field text

    /// ListItemsAdaptor.java:63-93: the item label template when the list
    /// has one, blank or not, else the identity value; the list's summary
    /// template when it has one, else its template's. A row with no
    /// identity value is "Error".
    func testAListChooserRowPicksItsTemplatesByPresence() throws {
        let zinData = try store()
        let jobs = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.jobListId)))
        let codes = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.codeListId)))
        let blank = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.blankListId)))
        XCTAssertTrue(jobs.hasItemLabelTemplate && jobs.hasSummaryTemplate)
        XCTAssertFalse(codes.hasItemLabelTemplate || codes.hasSummaryTemplate)

        let pit = jobs.listItems[0].items
        XCTAssertEqual(ZinListIndexView.rowLabel(list: jobs, items: pit, zinData: zinData), "Pit crusher (24029)")
        XCTAssertEqual(ZinListIndexView.rowSummary(list: jobs, items: pit, zinData: zinData), "Job Pit crusher")

        let z1 = codes.listItems[0].items
        XCTAssertEqual(ZinListIndexView.rowLabel(list: codes, items: z1, zinData: zinData), "Z-1", "the identity value")
        XCTAssertEqual(ZinListIndexView.rowSummary(list: codes, items: z1, zinData: zinData), "North")
        let orphan = codes.listItems[1].items
        XCTAssertEqual(ZinListIndexView.rowLabel(list: codes, items: orphan, zinData: zinData), "Error")
        XCTAssertEqual(ZinListIndexView.rowSummary(list: codes, items: orphan, zinData: zinData), "")

        let bee = blank.listItems[0].items
        XCTAssertEqual(ZinListIndexView.rowLabel(list: blank, items: bee, zinData: zinData), "", "no fallback on blank")
        XCTAssertEqual(ZinListIndexView.rowSummary(list: blank, items: bee, zinData: zinData), "")
    }

    /// AMSUIListField.kt:29-45: the field's display template, else the
    /// list's summary template, else its template's — by presence, once.
    func testAListFieldsSelectionTextPicksByPresence() throws {
        let zinData = try store()
        let jobs = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.jobListId)))
        let codes = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.codeListId)))
        let blank = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.blankListId)))
        let pit = jobs.listItems[0].items
        XCTAssertEqual(ZinListDetailView.selectionText(list: jobs, row: pit, displayItems: nil, zinData: zinData), "Job Pit crusher")
        XCTAssertEqual(ZinListDetailView.selectionText(list: jobs, row: pit, displayItems: [data(9)], zinData: zinData), "",
                       "a display template that renders blank shows blank")
        XCTAssertEqual(ZinListDetailView.selectionText(list: jobs, row: pit, displayItems: [data(1), literal(" due "), data(4)],
                                                       zinData: zinData), "24029 due 5/3/2026")
        XCTAssertEqual(ZinListDetailView.selectionText(list: codes, row: codes.listItems[0].items, displayItems: nil, zinData: zinData),
                       "North")
        XCTAssertEqual(ZinListDetailView.selectionText(list: blank, row: blank.listItems[0].items, displayItems: nil, zinData: zinData),
                       "", "no filter-column or all-columns fallback")
    }

    // MARK: - Initial filter

    /// AMSUIListField.kt:196-201: the Yellow Card's Job Zone filter is
    /// {JobNo.JobDescription}, a DATA_ARRAY [3, 3] — the job field, then the
    /// description column of the job picked, read with the job list's template.
    func testTheInitialFilterWalksThePickedJob() throws {
        let zinData = try store()
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        let card = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        let jobField = try XCTUnwrap(card.fieldWithDataId(3) as? AMSListField)
        let zoneField = try XCTUnwrap(card.fieldWithDataId(98) as? AMSListField)
        let plantField = try XCTUnwrap(card.fieldWithDataId(28) as? AMSListField)

        XCTAssertEqual(ZinListIndexView.initialFilter(for: zoneField, zinData: zinData), "", "no job picked yet")
        jobField.assign(ListIdentity(value: "24029", intValue: 24029), zinData: zinData)
        XCTAssertNotNil(jobField.listItm)
        XCTAssertEqual(ZinListIndexView.initialFilter(for: zoneField, zinData: zinData), "Pit crusher")
        XCTAssertNil(ZinListIndexView.initialFilter(for: plantField, zinData: zinData), "no initial filter template, no filter")
    }

    // MARK: - Remote-load results

    /// RemoteLoadItemsAdaptor.java:51-64 renders through ParserUtils too: a
    /// record's date at a date field as d/M/yyyy, its string list as "[a, b]",
    /// its list field as the row's summary.
    func testRemoteLoadResultsRenderThroughParserUtils() throws {
        let zinData = try store()
        let form = try messageTemplate()
        let record = TranssendDictionary()
        record[Self.dateId] = Date(timeIntervalSince1970: Double(Self.dueMillis) / 1000)
        record[Self.noteId] = ["a", "b"]
        record[Self.jobId] = 24029
        let command = AMSRemoteLoadCommand(label: "Find", order: 0, showAsButton: true, visibilityConfig: nil,
                                           dataId: 90, loadingMessage: nil, requiredDataIds: nil,
                                           resultsTitleItems: [data(Self.dateId), literal(" "), data(Self.noteId)],
                                           resultsDetailItems: [data(Self.jobId)])
        XCTAssertEqual(ZinRemoteLoadResultsView.title(for: record, command: command, template: form, zinData: zinData), "5/3/2026 [a, b]")
        XCTAssertEqual(ZinRemoteLoadResultsView.detail(for: record, command: command, template: form, zinData: zinData), "Job Pit crusher")

        // An item with no type is a STRING, as `getType()` reads it.
        var untyped = Ams_Protos_Data.Item()
        untyped.id = 5
        untyped.value.stringValue = "plain"
        var wireData = Ams_Protos_Data()
        wireData.items = [untyped]
        XCTAssertEqual(TranssendSwiftProtoIO.dictionaryFromProtoData(wireData)[5] as? String, "plain")
    }

    // MARK: - Notifications

    /// DownloadMessagesAction.java:185-197: the notification renders through
    /// ParserUtils, list rows from the device's lists included.
    func testANotificationRendersListRows() throws {
        let zinData = try store()
        let form = try messageTemplate { pb in
            pb.notification.titleTemplate = self.parts("Job ", Int32(Self.jobId))
        }
        let text = form.notificationText(for: [item(Self.jobId, .INT, int: 24029)], zinData: zinData)
        XCTAssertEqual(text.title, "Job Job Pit crusher")
        XCTAssertEqual(form.notificationText(for: [item(Self.jobId, .INT, int: 24029)]).title, "Job ", "no lists, no row")
    }
}
