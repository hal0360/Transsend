//
//  ValueTypingTests.swift
//  TranssendTests
//
//  A value keeps its own type through default data, remote loads and the
//  wire, as in Android's untyped data map (CardManager.java:687-691,
//  782-802; AMSIO.fromProtoData): an INT at a text field stays an INT, a
//  STRING at a date stays a STRING, a LONG stays a LONG. Each view shows
//  what its type allows (AMSModel.kt:16-95) and the rest goes back as it
//  came. Also the range's Int32, the date's epoch and Java's Date.toString.
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ValueTypingTests: XCTestCase {

    // MARK: - Fixtures and builders

    private static let textId: Int32 = 9961
    private static let dateId: Int32 = 9962
    private static let rangeId: Int32 = 9963
    private static let listFieldId: Int32 = 9964
    private static let photoId: Int32 = 9965
    private static let pickId: Int32 = 9966
    private static let metaId: Int32 = 9967
    private static let unownedId: Int32 = 9990
    private static let otherUnownedId: Int32 = 9991
    private static let jobListId: Int64 = 96   // INT ids

    private var containers: [ModelContainer] = []

    private func wire(_ id: Int32, _ fill: (inout Ams_Protos_Data.Value) -> Void) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        var value = Ams_Protos_Data.Value()
        fill(&value)
        item.value = value
        return item
    }

    private func data(_ items: [Ams_Protos_Data.Item]) -> Ams_Protos_Data {
        var d = Ams_Protos_Data()
        d.items = items
        return d
    }

    /// The Yellow Card with a text field, a date that defaults to now, a
    /// 0...10 range, a list field on an INT-id list, a photo, an exclusive
    /// group of A, B, C and a metadata entry on its root card, and `defaults`
    /// as its default data.
    private func template(defaults: [Ams_Protos_Data.Item] = [],
                          _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))

        var text = Ams_Protos_Template.TextField()
        text.label = "VText"; text.externalLabel = "VText"; text.externalID = Self.textId; text.dataID = Self.textId
        text.order = 1961; text.type = .singleLine
        pb.formCards[root].textFields.append(text)

        var date = Ams_Protos_Template.DateField()
        date.label = "VDate"; date.externalLabel = "VDate"; date.externalID = Self.dateId; date.dataID = Self.dateId
        date.order = 1962; date.dateType = .date; date.defaultToCurrentTime = true
        pb.formCards[root].dateFields.append(date)

        var range = Ams_Protos_Template.RangeField()
        range.label = "VRange"; range.externalLabel = "VRange"; range.externalID = Self.rangeId; range.dataID = Self.rangeId
        range.order = 1963; range.minValue = 0; range.maxValue = 10; range.initialValue = 3
        pb.formCards[root].rangeFields.append(range)

        var list = Ams_Protos_Template.ListField()
        list.label = "VJob"; list.externalLabel = "VJob"; list.externalID = Self.listFieldId; list.dataID = Self.listFieldId
        list.order = 1964; list.numericListID = Self.jobListId
        pb.formCards[root].listFields.append(list)

        var photo = Ams_Protos_Template.MediaField()
        photo.label = "VPhoto"; photo.externalLabel = "VPhoto"; photo.externalID = Self.photoId; photo.dataID = Self.photoId
        photo.order = 1965; photo.type = .image
        pb.formCards[root].mediaFields.append(photo)

        var pick = Ams_Protos_Template.ChoiceGroupField()
        pick.label = "VPick"; pick.externalLabel = "VPick"; pick.externalID = Self.pickId; pick.dataID = Self.pickId
        pick.order = 1966; pick.type = .exclusive; pick.choices = ["A", "B", "C"]
        pb.formCards[root].choiceGroupFields.append(pick)

        var meta = Ams_Protos_MetaData()
        meta.dataID = Self.metaId
        meta.key = "VMeta"
        pb.metaData.append(meta)

        if !defaults.isEmpty { pb.messageDefaultData = data(defaults) }
        edit(&pb)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private func column(_ id: Int32, _ key: String, string: String? = nil, int: Int32? = nil) -> MessageItem {
        MessageItem(id: id, key: key, type: int == nil ? .STRING : .INT, stringValue: string ?? "", stringArrayValue: [],
                    intValue: int ?? 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    /// A ZinData on its own in-memory store with an INT-id job list: 123
    /// Alpha, 456 Beta.
    private func store() throws -> ZinData {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        let jobs = ZinList(externalId: "vjobs", externalNumericId: Self.jobListId, name: "Jobs", noSelectionMessage: "",
                           template: nil, identityClassType: .INT, identityFieldId: 1, identityField: "JobID",
                           serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        jobs.listItems = [(Int32(123), "Alpha"), (Int32(456), "Beta")].map { id, name in
            var row = ListItem()
            row.items = [column(1, "JobID", int: id), column(2, "Name", string: name)]
            return row
        }
        context.insert(jobs)
        try context.save()
        let zinData = ZinData()
        zinData.modelContext = context
        return zinData
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", int: Int32 = 0, long: Int64 = 0) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: [], intValue: int,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: long, mapArrayValue: [])
    }

    private func record(_ values: [Int32: Any]) -> TranssendDictionary {
        let d = TranssendDictionary()
        for (k, v) in values { d[Int(k)] = v }
        return d
    }

    private func saved(_ template: AMSTemplate, zinData: ZinData? = nil) -> [MessageItem] {
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: 0, token: "", status: .newMessage)
        _ = message.saveItems(template: template, zinData: zinData)
        return message.items
    }

    private func sent(_ id: Int32, in items: [MessageItem]) -> MessageItem? {
        items.last { $0.id == id }
    }

    private func field<F: AMSField>(_ template: AMSTemplate, _ id: Int32, as type: F.Type) throws -> F {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? F)
    }

    // MARK: - Decoding (AMSIO.fromProtoData)

    /// A LONG decodes as an Int64 whatever its size, an INT as an Int; an
    /// empty INT_ARRAY or STRING_ARRAY is no value, as Android's decoder
    /// requires a count (AMSIO.java:1375, 1400).
    func testDecodeKeepsALongALong() {
        let decoded = TranssendSwiftProtoIO.dictionaryFromProtoData(data([
            wire(1) { $0.type = .long; $0.longValue = 5 },
            wire(2) { $0.type = .int; $0.intValue = 5 },
            wire(3) { $0.type = .intArray },
            wire(4) { $0.type = .stringArray },
        ]))
        XCTAssertEqual(decoded[1] as? Int64, 5)
        XCTAssertNil(decoded[1] as? Int, "not an Int, which reads back as INT")
        XCTAssertEqual(decoded[2] as? Int, 5)
        XCTAssertNil(decoded[3])
        XCTAssertNil(decoded[4])

        XCTAssertEqual(MessageItem.fromValue(Int64(5), id: 1)?.type, .LONG)
        XCTAssertEqual(MessageItem.fromValue(5, id: 1)?.type, .INT)
        XCTAssertEqual(MessageItem.fromValue(5_000_000_000, id: 1)?.type, .LONG)

        // And back out: a data map with an Int64 posts a LONG.
        let out = TranssendSwiftProtoIO.protoData(fromDictionary: decoded)
        XCTAssertEqual(out.items.first { $0.id == 1 }?.value.type, .long)
        XCTAssertEqual(out.items.first { $0.id == 2 }?.value.type, .int)
        XCTAssertEqual(MessageItem.dictionary(of: [item(1, .LONG, long: 5)])[1] as? Int64, 5)
    }

    /// A small LONG in default data stays a LONG for metadata and for an id
    /// nothing owns (#47): Android keeps AMSLongDataValue there, and JS
    /// still gets a number.
    func testLongDefaultsStayLong() throws {
        let template = try template(defaults: [
            wire(Self.metaId) { $0.type = .long; $0.longValue = 5 },
            wire(Self.unownedId) { $0.type = .long; $0.longValue = 7 },
            wire(Self.otherUnownedId) { $0.type = .int; $0.intValue = 6 },
        ])
        template.applyDefaultData()
        let meta = try XCTUnwrap(template.metaWithId(Int(Self.metaId)))
        XCTAssertEqual(meta.messageItem().type, .LONG)
        XCTAssertEqual(meta.messageItem().longValue, 5)
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["VMeta"] as? Double, 5)

        let out = saved(template)
        XCTAssertEqual(sent(Self.metaId, in: out)?.type, .LONG)
        XCTAssertEqual(sent(Self.unownedId, in: out)?.type, .LONG)
        XCTAssertEqual(sent(Self.unownedId, in: out)?.longValue, 7)
        XCTAssertEqual(sent(Self.otherUnownedId, in: out)?.type, .INT)

        // What a remote load posts carries it the same way.
        let posted = ZinMessage.remoteLoadItems(of: template, zinData: nil)
        XCTAssertEqual(posted.first { $0.id == Self.metaId }?.type, .LONG)
    }

    /// A remote LONG, at metadata and at an id nothing owns, stays a LONG.
    func testRemoteLongStaysLong() throws {
        let template = try template()
        template.mergeRemoteData(record([Self.metaId: Int64(8), Self.unownedId: Int64(9)]))
        let out = saved(template)
        XCTAssertEqual(sent(Self.metaId, in: out)?.type, .LONG)
        XCTAssertEqual(sent(Self.metaId, in: out)?.longValue, 8)
        XCTAssertEqual(sent(Self.unownedId, in: out)?.type, .LONG)
    }

    // MARK: - Text fields (F1)

    /// An INT default at a text field is held as the INT: the input shows
    /// nothing, display text its digits, JS a number, and it is sent as INT
    /// (AMSModel.kt:34-53, AMSJsAPI.java:424-427).
    func testAnIntDefaultAtATextFieldStaysAnInt() throws {
        let template = try template(defaults: [wire(Self.textId) { $0.type = .int; $0.intValue = 5 }])
        template.applyDefaultData()
        let text = try field(template, Self.textId, as: AMSTextField.self)
        XCTAssertEqual(text.passthroughItem?.type, .INT)
        XCTAssertEqual(text.editText, "", "an input shows only a STRING")
        XCTAssertEqual(text.displayText, "5")
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["VText"] as? Int, 5)
        XCTAssertEqual(sent(Self.textId, in: saved(template))?.type, .INT)
        XCTAssertEqual(sent(Self.textId, in: saved(template))?.intValue, 5)

        // Typing replaces it with the STRING typed.
        text.stringValue = "6"
        XCTAssertEqual(sent(Self.textId, in: saved(template))?.type, .STRING)
    }

    /// The same from a remote load, and a LONG and a date at a text field.
    func testARemoteNumberOrDateAtATextFieldIsHeldAsItCame() throws {
        let template = try template()
        let text = try field(template, Self.textId, as: AMSTextField.self)
        text.stringValue = "old"

        template.mergeRemoteData(record([Self.textId: 5]))
        XCTAssertEqual(text.passthroughItem?.type, .INT)
        XCTAssertEqual(text.editText, "")
        XCTAssertEqual(sent(Self.textId, in: saved(template))?.intValue, 5)

        template.mergeRemoteData(record([Self.textId: Int64(5_000)]))
        XCTAssertEqual(text.displayText, "5000")
        XCTAssertEqual(sent(Self.textId, in: saved(template))?.type, .LONG)

        let when = Date(timeIntervalSince1970: 1_780_000_000)
        template.mergeRemoteData(record([Self.textId: when]))
        XCTAssertEqual(text.displayText, ZinSummary.javaDateString(milliseconds: 1_780_000_000_000))
        XCTAssertEqual(sent(Self.textId, in: saved(template))?.type, .DATE)

        template.mergeRemoteData(record([Self.textId: "text"]))
        XCTAssertNil(text.passthroughItem)
        XCTAssertEqual(text.editText, "text")
    }

    // MARK: - Date fields (F1)

    /// A STRING at a date — an ISO date included — is held, not parsed: the
    /// field shows no value, takes no default, and sends the STRING back
    /// (`as? AMSDateDataValue`, AMSModel.kt:22-26; AMSUIDateField.kt:45-50).
    func testAStringAtADateIsHeldNotParsed() throws {
        let template = try template(defaults: [wire(Self.dateId) { $0.type = .string; $0.stringValue = "1956-05-12T00:00:00Z" }])
        template.applyDefaultData()
        template.applyDateDefaults()
        let date = try field(template, Self.dateId, as: AMSDateField.self)
        XCTAssertFalse(date.hasValue, "no date, and no default over the STRING")
        XCTAssertEqual(date.passthroughItem?.stringValue, "1956-05-12T00:00:00Z")
        XCTAssertEqual(sent(Self.dateId, in: saved(template))?.type, .STRING)
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["VDate"] as? String, "1956-05-12T00:00:00Z")

        // A remote one likewise, over a date the field had.
        let remote = try self.template()
        let other = try field(remote, Self.dateId, as: AMSDateField.self)
        other.longValue = 1_600_000_000_000
        remote.mergeRemoteData(record([Self.dateId: "2020-01-02"]))
        XCTAssertFalse(other.hasValue)
        XCTAssertEqual(sent(Self.dateId, in: saved(remote))?.stringValue, "2020-01-02")

        // And an INT is no date either.
        remote.mergeRemoteData(record([Self.dateId: 1_600_000_000]))
        XCTAssertFalse(other.hasValue)
        XCTAssertEqual(sent(Self.dateId, in: saved(remote))?.type, .INT)
    }

    /// A DATE keeps its milliseconds, as `new Date(longValue)` does.
    func testADateDefaultKeepsItsMilliseconds() throws {
        let template = try template(defaults: [wire(Self.dateId) { $0.type = .date; $0.longValue = 1_700_000_000_123 }])
        template.applyDefaultData()
        let date = try field(template, Self.dateId, as: AMSDateField.self)
        XCTAssertEqual(date.value, 1_700_000_000_123)
        XCTAssertEqual(sent(Self.dateId, in: saved(template))?.longValue, 1_700_000_000_123)
    }

    // MARK: - Ranges, list fields and choice groups (F2)

    /// Only an INT is a range value; a LONG, however small, is held with no
    /// value and sent back as the LONG.
    func testALongAtARangeIsHeld() throws {
        let template = try template(defaults: [wire(Self.rangeId) { $0.type = .long; $0.longValue = 5 }])
        template.applyDefaultData()
        let range = try field(template, Self.rangeId, as: AMSRangeField.self)
        XCTAssertFalse(range.hasValue)
        XCTAssertEqual(range.passthroughItem?.type, .LONG)
        XCTAssertEqual(sent(Self.rangeId, in: saved(template))?.type, .LONG)

        template.mergeRemoteData(record([Self.rangeId: 5]))
        XCTAssertEqual(range.setValue, 5)
        XCTAssertNil(range.passthroughItem)
        XCTAssertEqual(sent(Self.rangeId, in: saved(template))?.type, .INT)
    }

    /// A LONG at a list field is an id by its digits where the device has
    /// the list, typed by it as every id is (listfield-identity). With no
    /// list it is kept as the LONG it came as, shown missing.
    func testALongAtAListField() throws {
        let zinData = try store()
        let template = try template(defaults: [wire(Self.listFieldId) { $0.type = .long; $0.longValue = 123 }])
        template.applyDefaultData(zinData: zinData)
        let job = try field(template, Self.listFieldId, as: AMSListField.self)
        XCTAssertEqual(job.listItm?.items.first { $0.key == "Name" }?.stringValue, "Alpha")
        XCTAssertEqual(sent(Self.listFieldId, in: saved(template, zinData: zinData))?.type, .INT)

        let offline = try self.template(defaults: [wire(Self.listFieldId) { $0.type = .long; $0.longValue = 123 }])
        offline.applyDefaultData()
        let held = try field(offline, Self.listFieldId, as: AMSListField.self)
        XCTAssertTrue(held.showsItemMissing)
        XCTAssertEqual(sent(Self.listFieldId, in: saved(offline))?.type, .LONG)
        XCTAssertEqual(sent(Self.listFieldId, in: saved(offline))?.longValue, 123)

        // A loaded message's LONG, with no list, likewise.
        let loaded = try self.template()
        loaded.repopulate(mssItems: [item(Self.listFieldId, .LONG, long: 456)])
        XCTAssertEqual(sent(Self.listFieldId, in: saved(loaded))?.type, .LONG)
    }

    /// Only an INT_LIST selects in a group that isn't dynamic: a lone INT or
    /// LONG is no INT_LIST, so the group reads an empty selection
    /// (`dv as? AMSIntListDataValue`, AMSModel.kt:78-95) — once a view reads
    /// it. Until then the value stays as it came and is sent so.
    func testOnlyAnIntListSelectsInAChoiceGroup() throws {
        let template = try template()
        let pick = try field(template, Self.pickId, as: AMSChoiceGroupField.self)
        AMSTemplate.applyValue([1], to: pick, attachments: [:])
        XCTAssertEqual(pick.singleValue, 1)
        AMSTemplate.applyValue(2, to: pick, attachments: [:])
        XCTAssertFalse(pick.hasSelection, "a lone INT is no index")
        AMSTemplate.applyValue([2], to: pick, attachments: [:])
        AMSTemplate.applyValue(Int64(1), to: pick, attachments: [:])
        XCTAssertFalse(pick.hasSelection)
        XCTAssertEqual(sent(Self.pickId, in: saved(template))?.type, .LONG, "held as it came")
        XCTAssertEqual(sent(Self.pickId, in: saved(template))?.longValue, 1)
        pick.markDataEntry()
        XCTAssertEqual(sent(Self.pickId, in: saved(template))?.type, .INTARRAY, "read: an entry with nothing selected")
        XCTAssertEqual(sent(Self.pickId, in: saved(template))?.intArrayValue, [])
    }

    // MARK: - Range Int32 (F9)

    /// An Int32 past 2^24 is held exactly, from JS or the wire, and sent so.
    func testARangeHoldsAnyInt32Exactly() throws {
        let template = try template { pb in
            pb.jsFunctions += "\nfunction big(m) { return { data: { VRange: 2147483647 } }; }"
            var a = Ams_Protos_Template.Action()
            a.type = .jsFunction
            a.jsFunctionName = "big"
            var e = Ams_Protos_Template.Event()
            e.type = .named
            e.sourceEventName = "big"
            a.event = e
            pb.action.append(a)
        }
        let range = try field(template, Self.rangeId, as: AMSRangeField.self)
        template.onJSnamed(eventName: "big")
        XCTAssertEqual(range.setValue, Int32.max)
        XCTAssertEqual(sent(Self.rangeId, in: saved(template))?.intValue, Int32.max, "not the initial value")

        template.repopulate(mssItems: [item(Self.rangeId, .INT, int: 16_777_217)])
        XCTAssertEqual(range.displayValue, "16777217")
        XCTAssertEqual(sent(Self.rangeId, in: saved(template))?.intValue, 16_777_217)
    }

    /// A drag puts the whole number the Slider is at, within the bounds.
    func testASliderPositionIsAWholeNumberInBounds() throws {
        let template = try template()
        let range = try field(template, Self.rangeId, as: AMSRangeField.self)
        XCTAssertEqual(range.value(fromSlider: 2.6), 3)
        XCTAssertEqual(range.value(fromSlider: 2.4), 2)
        XCTAssertEqual(range.value(fromSlider: -1), 0)
        XCTAssertEqual(range.value(fromSlider: 10.4), 10)
        range.setValue = 7
        XCTAssertEqual(range.value(fromSlider: .nan), 7)
    }

    // MARK: - Dates: the epoch and Java's Date.toString (F10)

    /// Android's `Date.toString()` zone: ICU's US-English short name where
    /// there is one, else `createGmtOffsetString` — "GMT+12:00" in New
    /// Zealand, not desktop Java's "NZST", nor ICU's "GMT+12".
    func testJavaDateStringMatchesAndroid() throws {
        func java(_ ms: Int64, _ zone: String) throws -> String {
            ZinSummary.javaDateString(milliseconds: ms, in: try XCTUnwrap(TimeZone(identifier: zone)))
        }
        let may: Int64 = 1_780_000_000_000, december: Int64 = 1_767_000_000_000
        XCTAssertEqual(try java(may, "Pacific/Auckland"), "Fri May 29 08:26:40 GMT+12:00 2026")
        XCTAssertEqual(try java(december, "Pacific/Auckland"), "Mon Dec 29 22:20:00 GMT+13:00 2025")
        XCTAssertEqual(try java(may, "America/New_York"), "Thu May 28 16:26:40 EDT 2026")
        XCTAssertEqual(try java(december, "Europe/London"), "Mon Dec 29 09:20:00 GMT 2025")
        XCTAssertEqual(try java(may, "Europe/London"), "Thu May 28 21:26:40 GMT+01:00 2026")
        XCTAssertEqual(try java(may, "Asia/Kolkata"), "Fri May 29 01:56:40 GMT+05:30 2026")
        XCTAssertEqual(try java(december, "Europe/Lisbon"), "Mon Dec 29 09:20:00 GMT+00:00 2025")
        XCTAssertEqual(try java(december, "America/St_Johns"), "Mon Dec 29 05:50:00 GMT-03:30 2025")

        // A text field holding a DATE shows the same, and so does a summary.
        let template = try template()
        let text = try field(template, Self.textId, as: AMSTextField.self)
        text.hold(item(Self.textId, .DATE, long: may))
        XCTAssertEqual(text.displayText, ZinSummary.javaDateString(milliseconds: may))
        XCTAssertEqual(ZinSummary.javaString(item(1, .DATE, long: may)), ZinSummary.javaDateString(milliseconds: may))
    }

    /// A DATE of 0 is 1970-01-01: a value, shown, sent, handed to JS, and
    /// cleared only by a clear.
    func testTheEpochIsADate() throws {
        let template = try template { pb in
            let root = pb.formCards.firstIndex(where: { $0.root })!
            let index = pb.formCards[root].dateFields.firstIndex { $0.dataID == Self.dateId }!
            pb.formCards[root].dateFields[index].isRequired = true
        }
        let date = try field(template, Self.dateId, as: AMSDateField.self)
        template.repopulate(mssItems: [item(Self.dateId, .DATE, long: 0)])
        template.applyDateDefaults()
        XCTAssertTrue(date.hasValue)
        XCTAssertEqual(date.value, 0, "no default over it")
        XCTAssertTrue(date.hasValidValue())
        template.errorMessage = ""
        date.getValidate()
        XCTAssertEqual(template.errorMessage, "", "a required date set to the epoch is set")
        XCTAssertEqual(ZinSetUp.stringValue(of: date, temp: template), "0")
        XCTAssertEqual(ZinSetUp.ruleValue(at: Int(Self.dateId), temp: template), .other)
        XCTAssertEqual((ZinJSON.msgData(for: template, zinData: nil)["VDate"] as? Date)?.timeIntervalSince1970, 0)
        XCTAssertEqual(sent(Self.dateId, in: saved(template))?.type, .DATE)
        XCTAssertEqual(sent(Self.dateId, in: saved(template))?.longValue, 0)

        date.clearStoredValue()
        XCTAssertNil(date.value)
        XCTAssertEqual(ZinSetUp.stringValue(of: date, temp: template), "")
        XCTAssertNil(sent(Self.dateId, in: saved(template)))

        // Done on the epoch, picked on an empty field, is a new value.
        date.confirm(0, zinData: nil)
        XCTAssertEqual(date.value, 0)
    }

    /// JS `new Date(0)` is the epoch; an Invalid Date still clears.
    func testJSEpochIsADateAndAnInvalidDateClears() throws {
        let template = try template { pb in
            pb.jsFunctions += "\nfunction epoch(m) { return { data: { VDate: new Date(0) } }; }"
            pb.jsFunctions += "\nfunction invalid(m) { return { data: { VDate: new Date(undefined) } }; }"
            for name in ["epoch", "invalid"] {
                var a = Ams_Protos_Template.Action()
                a.type = .jsFunction
                a.jsFunctionName = name
                var e = Ams_Protos_Template.Event()
                e.type = .named
                e.sourceEventName = name
                a.event = e
                pb.action.append(a)
            }
        }
        let date = try field(template, Self.dateId, as: AMSDateField.self)
        date.longValue = 1_600_000_000_000
        template.onJSnamed(eventName: "epoch")
        XCTAssertEqual(date.value, 0)
        template.onJSnamed(eventName: "invalid")
        XCTAssertNil(date.value, "crash-hardening: an Invalid Date clears rather than sending 1970")
    }

    // MARK: - Received media in JS (F17)

    /// A received photo's uuid with no bytes is the STRING Android's data
    /// map holds, which toJS passes (AMSJsAPI.java:419-423); an attachment,
    /// or a uuid that is one, it leaves out.
    func testAReceivedPhotoUuidReachesJS() throws {
        let template = try template()
        let photo = try field(template, Self.photoId, as: AMSMediaField.self)
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["VPhoto"])

        photo.holdUploaded("u-1", asString: true)
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["VPhoto"] as? String, "u-1")

        photo.holdUploaded("u-2", asString: false)
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["VPhoto"], "an attachment already sent from here")

        photo.holdUploaded("u-3", asString: true)
        photo.capture(image: UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { _ in })
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["VPhoto"], "a capture is an attachment")
    }
}
