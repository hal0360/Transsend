//
//  ItemRoundTripTests.swift
//  TranssendTests
//
//  A message's data as Android holds it: one untyped map, decoded by
//  AMSIO.fromProtoData and sent back whole by toProtoData. These drive the
//  iOS path that stands in for it — wire → MessageItem → repopulate →
//  saveItems → wire — against the real Yellow Card template and two messages
//  a handset sent for it.
//

import XCTest
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ItemRoundTripTests: XCTestCase {

    // MARK: - Fixtures and builders

    private func fixture(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private var textOptions: TextFormatDecodingOptions {
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        return opts
    }

    private func yellowCard(mutating edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> AMSTemplate {
        var pb = try Ams_Protos_Template(textFormatString: fixture("1.1 Pre Start Check- Yellow Card_proto.txt"),
                                         options: textOptions)
        edit(&pb)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private func message(_ name: String) throws -> Ams_Protos_Message {
        try Ams_Protos_Message(textFormatString: fixture(name), options: textOptions)
    }

    /// One wire item; `id` nil leaves it unset, as a key-only item has it.
    private func wire(_ id: Int32?, key: String = "", value: ((inout Ams_Protos_Data.Value) -> Void)? = nil) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        if let id { item.id = id }
        item.key = key
        if let value {
            var v = Ams_Protos_Data.Value()
            value(&v)
            item.value = v
        }
        return item
    }

    private func data(_ items: [Ams_Protos_Data.Item]) -> Ams_Protos_Data {
        var d = Ams_Protos_Data()
        d.items = items
        return d
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", strings: [String] = [],
                      int: Int32 = 0, ints: [Int32] = [], long: Int64 = 0, rows: [MapArray] = []) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: strings,
                    intValue: int, intArrayValue: ints, floatValue: 0, doubleValue: 0, longValue: long, mapArrayValue: rows)
    }

    /// Open `items` on `template` the way ZinTemplateDetailView does, then
    /// save it: what goes into the outgoing message.
    private func openAndSave(_ items: [MessageItem], on template: AMSTemplate) -> [MessageItem] {
        let message = ZinMessage(externalId: "m", numericTemplateId: template.templateId, token: "", status: .newMessage)
        message.items = items
        template.repopulate(mssItems: message.items)
        template.popolateMeta(mssItems: message.items)
        _ = message.saveItems(template: template)
        return message.items
    }

    private func sent(_ id: Int32, in items: [MessageItem]) -> MessageItem? {
        items.first { $0.id == id }
    }

    // MARK: - Download guards (AMSIO.fromProtoData)

    func testWireDecodeKeepsExactlyWhatAndroidKeeps() {
        // No id, or no value at all: nothing.
        XCTAssertNil(MessageItem.fromWire(wire(nil, key: "KeyOnly") { $0.type = .string; $0.stringValue = "x" }))
        XCTAssertNil(MessageItem.fromWire(wire(7)))

        // Each type needs its own slot.
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .string }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .int }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .intArray }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .date }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .long }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .map }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .mapArray }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .stringArray }))

        // No data value on Android at all, whatever they carry.
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .double; $0.doubleValue = 1.5 }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .float; $0.floatValue = 1.5 }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .boolean; $0.intValue = 1 }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .bytes; $0.intValue = 1 }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .timestamp; $0.longValue = 1 }))
        XCTAssertNil(MessageItem.fromWire(wire(1) { $0.type = .list; $0.stringValue = "x" }))

        // Kept, typed. An empty string is still a string; an unset type is
        // the getter's default, STRING.
        let empty = MessageItem.fromWire(wire(1) { $0.type = .string; $0.stringValue = "" })
        XCTAssertEqual(empty?.type, .STRING)
        XCTAssertEqual(empty?.stringValue, "")
        XCTAssertEqual(MessageItem.fromWire(wire(1) { $0.stringValue = "untyped" })?.type, .STRING)

        let int = MessageItem.fromWire(wire(2, key: "Count") { $0.type = .int; $0.intValue = 0 })
        XCTAssertEqual(int?.type, .INT)
        XCTAssertEqual(int?.intValue, 0)
        XCTAssertEqual(int?.key, "Count")
        XCTAssertEqual(MessageItem.fromWire(wire(3) { $0.type = .intArray; $0.intArrayValue = [1, 2] })?.intArrayValue, [1, 2])
        XCTAssertEqual(MessageItem.fromWire(wire(4) { $0.type = .date; $0.longValue = 1_789_500_474_000 })?.type, .DATE)
        let long = MessageItem.fromWire(wire(5) { $0.type = .long; $0.longValue = 5_000_000_000 })
        XCTAssertEqual(long?.type, .LONG)
        XCTAssertEqual(long?.longValue, 5_000_000_000)
        XCTAssertEqual(MessageItem.fromWire(wire(6) { $0.type = .stringArray; $0.stringArrayValue = ["OK"] })?.stringArrayValue, ["OK"])

        // An empty map is still a map: one row, no entries.
        let emptyMap = MessageItem.fromWire(wire(8) { $0.type = .map; $0.mapValue = Ams_Protos_Data() })
        XCTAssertEqual(emptyMap?.type, .MAP)
        XCTAssertEqual(emptyMap?.mapArrayValue.count, 1)
        XCTAssertEqual(emptyMap?.mapArrayValue.first?.items.count, 0)
    }

    /// A MAP (linked sub-form data, a dynamic-list row) keeps its entries,
    /// guarded the same way, and so does a MAP inside a MAP_ARRAY row.
    func testMapDecodesRecursivelyIncludingInsideMapArrayRows() throws {
        let inner = data([
            wire(1, key: "Name") { $0.type = .string; $0.stringValue = "a" },
            wire(nil, key: "KeyOnly") { $0.type = .string; $0.stringValue = "dropped" },
            wire(2, key: "Deep") { $0.type = .map; $0.mapValue = self.data([self.wire(3) { $0.type = .int; $0.intValue = 9 }]) },
        ])
        let map = try XCTUnwrap(MessageItem.fromWire(wire(50) { $0.type = .map; $0.mapValue = inner }))
        let entries = try XCTUnwrap(map.mapArrayValue.first?.items)
        XCTAssertEqual(entries.map(\.id), [1, 2], "the key-only entry is dropped inside a map too")
        XCTAssertEqual(entries[1].type, .MAP)
        XCTAssertEqual(entries[1].mapArrayValue.first?.items.first?.intValue, 9)

        let rows = try XCTUnwrap(MessageItem.fromWire(wire(60) { $0.type = .mapArray; $0.mapArrayValue = [inner] }))
        XCTAssertEqual(rows.type, .MAPARRAY)
        XCTAssertEqual(rows.mapArrayValue.first?.items[1].mapArrayValue.first?.items.first?.intValue, 9)
    }

    /// The two messages a handset sent for the Yellow Card. Every item carries
    /// an id and a value, so all 53 are kept, choice-group STRING_ARRAYs
    /// included; the INT list ids of the second stay INT. A key-only or
    /// value-less item added to either is dropped, not stored at id 0.
    func testDownloadedFixturesKeepStringArraysAndDropKeyOnlyItems() throws {
        for name in ["Message_4494164_15092026_205117.txt", "Message_4494306_15092026_205113.txt"] {
            var pb = try message(name)
            let items = MessageItem.items(fromWire: pb.data)
            XCTAssertEqual(items.count, 53, name)
            let engineOil = try XCTUnwrap(sent(137, in: items), name)
            XCTAssertEqual(engineOil.key, "EngineOilOK")
            XCTAssertEqual(engineOil.type, .STRINGARRAY)
            XCTAssertEqual(engineOil.stringArrayValue, ["OK"])
            XCTAssertEqual(sent(1, in: items)?.type, .DATE)

            pb.data.items.append(wire(nil, key: "KeyOnly") { $0.type = .string; $0.stringValue = "x" })
            pb.data.items.append(wire(990))
            let guarded = MessageItem.items(fromWire: pb.data)
            XCTAssertEqual(guarded.count, 53, name)
            XCTAssertNil(sent(0, in: guarded), "a key-only item must not become a value at id 0")
        }
        let second = MessageItem.items(fromWire: try message("Message_4494306_15092026_205113.txt").data)
        XCTAssertEqual(sent(28, in: second)?.type, .INT)
        XCTAssertEqual(sent(28, in: second)?.intValue, 11769)
    }

    // MARK: - MAP storage and send

    func testMapItemSurvivesDownloadRepopulateSaveAndSend() throws {
        let template = try yellowCard()
        let downloaded = MessageItem.items(fromWire: data([
            wire(9500, key: "SubForm") {
                $0.type = .map
                $0.mapValue = self.data([
                    self.wire(1, key: "Name") { $0.type = .string; $0.stringValue = "a" },
                    self.wire(2, key: "Qty") { $0.type = .int; $0.intValue = 7 },
                    self.wire(3, key: "Deep") { $0.type = .map; $0.mapValue = self.data([self.wire(4) { $0.type = .string; $0.stringValue = "deep" }]) },
                ])
            },
            wire(9501, key: "EmptySubForm") { $0.type = .map; $0.mapValue = Ams_Protos_Data() },
        ]))

        let saved = openAndSave(downloaded, on: template)
        XCTAssertEqual(sent(9500, in: saved)?.type, .MAP)

        let out = TranssendSwiftProtoIO.commonData(fromDictionary: saved)
        let map = try XCTUnwrap(out.items.first { $0.id == 9500 })
        XCTAssertEqual(map.value.type, .map)
        XCTAssertEqual(map.value.mapValue.items.map(\.id), [1, 2, 3])
        XCTAssertEqual(map.value.mapValue.items[0].value.stringValue, "a")
        XCTAssertEqual(map.value.mapValue.items[1].value.type, .int)
        XCTAssertEqual(map.value.mapValue.items[1].value.intValue, 7)
        XCTAssertEqual(map.value.mapValue.items[2].value.mapValue.items.first?.value.stringValue, "deep")

        // Android sends an empty map too (AMSIO.java:1588-1592, 1717).
        let empty = try XCTUnwrap(out.items.first { $0.id == 9501 })
        XCTAssertEqual(empty.value.type, .map)
        XCTAssertTrue(empty.value.hasMapValue)
        XCTAssertTrue(empty.value.mapValue.items.isEmpty)

        // What goes out decodes back to what came in.
        XCTAssertEqual(MessageItem.items(fromWire: out).first { $0.id == 9500 }?.mapArrayValue.first?.items.count, 3)
    }

    /// Android leaves an empty MAP_LIST untyped, so it isn't sent.
    func testEmptyMapArrayIsNotSent() {
        let out = TranssendSwiftProtoIO.commonData(fromDictionary: [item(40, .MAPARRAY), item(41, .MAPARRAY, rows: [MapArray(items: [])])])
        XCTAssertEqual(out.items.map(\.id), [41])
    }

    // MARK: - Unowned items

    func testUnownedItemsSurviveSaveAndDoNotLeakIntoTheNextMessage() throws {
        let template = try yellowCard()
        let first = [
            item(9600, .STRING, string: "keep me"),
            item(9601, .STRINGARRAY, strings: ["a", "b"]),
            item(9602, .LONG, long: 5_000_000_000),
            // Separators and buttons carry dataId 0 and write nothing.
            item(0, .STRING, string: "at zero"),
            item(13, .STRING, string: "1127"),
        ]
        let saved = openAndSave(first, on: template)
        XCTAssertEqual(sent(9600, in: saved)?.stringValue, "keep me")
        XCTAssertEqual(sent(9601, in: saved)?.stringArrayValue, ["a", "b"])
        XCTAssertEqual(sent(9602, in: saved)?.longValue, 5_000_000_000)
        XCTAssertEqual(sent(0, in: saved)?.stringValue, "at zero")
        XCTAssertEqual(saved.filter { $0.id == 13 }.count, 1, "an owned id is written by its field only")

        // Reply and resend hand the saved items to a fresh template.
        let reply = openAndSave(saved, on: try yellowCard())
        XCTAssertEqual(sent(9600, in: reply)?.stringValue, "keep me")

        // Same template instance, another message: nothing carried over.
        let next = openAndSave([item(13, .STRING, string: "5")], on: template)
        XCTAssertNil(sent(9600, in: next))
        XCTAssertNil(sent(0, in: next))
    }

    func testSetAndRemoveExtraItemUpsertById() throws {
        let template = try yellowCard()
        template.repopulate(mssItems: [item(9700, .STRING, string: "one"), item(9700, .STRING, string: "two")])
        XCTAssertEqual(template.extraItems.map(\.stringValue), ["two"], "a repeated id keeps its last value, as a map put does")
        template.setExtraItem(item(9700, .INT, int: 3))
        template.setExtraItem(item(9701, .STRING, string: "x"))
        XCTAssertEqual(template.extraItems.map(\.id), [9700, 9701])
        XCTAssertEqual(template.extraItems.first?.type, .INT)
        template.removeExtraItem(id: 9700)
        XCTAssertEqual(template.extraItems.map(\.id), [9701])
    }

    // MARK: - Type-mismatched values at owned ids

    func testIntAtTextDataIdShowsDigitsAndResendsAsInt() throws {
        let template = try yellowCard()
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        let saved = openAndSave([item(13, .INT, int: 5)], on: template)

        XCTAssertEqual(meter.stringValue, "5", "textForDataValue shows the value's toString()")
        XCTAssertEqual(meter.passthroughItem?.type, .INT)
        XCTAssertTrue(meter.hasValidValue())
        XCTAssertTrue(meter.extraIsValid())
        XCTAssertEqual(sent(13, in: saved)?.type, .INT)
        XCTAssertEqual(sent(13, in: saved)?.intValue, 5)
        XCTAssertEqual(ZinJSON(template: template).msgData()["MeterStart"] as? Int, 5, "JS gets a number")
        guard case .other = ZinSetUp.ruleValue(at: 13, temp: template) else {
            return XCTFail("an INT matches no positive rule on Android")
        }

        // Typing replaces it with text.
        meter.stringValue = "7"
        XCTAssertNil(meter.passthroughItem)
        let edited = ZinMessage(externalId: "e", numericTemplateId: 0, token: "", status: .newMessage)
        _ = edited.saveItems(template: template)
        XCTAssertEqual(sent(13, in: edited.items)?.type, .STRING)
        XCTAssertEqual(sent(13, in: edited.items)?.stringValue, "7")

        // A clear removes it outright.
        _ = openAndSave([item(13, .INT, int: 5)], on: template)
        template.clearValue(of: meter)
        let cleared = ZinMessage(externalId: "c", numericTemplateId: 0, token: "", status: .newMessage)
        _ = cleared.saveItems(template: template)
        XCTAssertNil(sent(13, in: cleared.items))

        // The next message's STRING is just text.
        _ = openAndSave([item(13, .STRING, string: "1127")], on: template)
        XCTAssertNil(meter.passthroughItem)
        XCTAssertEqual(meter.stringValue, "1127")
    }

    /// JS and a remote load write a field like any edit, replacing what it
    /// held — except where Android's conversion refuses the value: a string
    /// for a date throws in `jsToJava(Date.class)` and is skipped.
    func testCodeWritesReplaceAHeldValue() throws {
        let template = try yellowCard { pb in
            pb.jsFunctions += "\nfunction heldProbe(m) { return { data: { MeterStart: 'typeof:' + typeof m.MeterStart, U_Date: 'not a date' } }; }"
            var action = Ams_Protos_Template.Action()
            action.type = .jsFunction
            action.jsFunctionName = "heldProbe"
            var event = Ams_Protos_Template.Event()
            event.type = .named
            event.sourceEventName = "probe"
            action.event = event
            pb.action.append(action)
        }
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)

        _ = openAndSave([item(13, .INT, int: 5), item(1, .STRING, string: "tomorrow")], on: template)
        template.onJSnamed(eventName: "probe")
        XCTAssertEqual(meter.stringValue, "typeof:number", "JS read the held INT as a number")
        XCTAssertNil(meter.passthroughItem)
        XCTAssertEqual(date.passthroughItem?.stringValue, "tomorrow")

        _ = openAndSave([item(13, .INT, int: 5)], on: template)
        let remote = TranssendDictionary()
        remote[13] = "remote"
        template.mergeRemoteData(remote)
        XCTAssertNil(meter.passthroughItem)
        XCTAssertEqual(meter.stringValue, "remote")
    }

    func testJavaTextForOtherTypes() {
        XCTAssertEqual(AMSTextField.javaText(for: item(1, .LONG, long: 5_000_000_000)), "5000000000")
        XCTAssertEqual(AMSTextField.javaText(for: item(1, .INTARRAY, ints: [1, 2])), "{1, 2}")
        XCTAssertEqual(AMSTextField.javaText(for: item(1, .STRINGARRAY, strings: ["a", "b"])), "[a, b]")
        XCTAssertEqual(AMSTextField.javaText(for: item(1, .MAP, rows: [MapArray(items: [])])), "")
        XCTAssertFalse(AMSTextField.javaText(for: item(1, .DATE, long: 1_789_500_474_000)).isEmpty)
    }

    /// U_Date defaults to now. Holding a STRING, it shows nothing, takes no
    /// default and goes back as the STRING it was; a LONG is not a date either.
    func testNonDateAtDateFieldShowsNothingGetsNoDefaultAndResendsUnchanged() throws {
        let template = try yellowCard()
        let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)
        XCTAssertNotNil(date.defaultValue())

        var saved = openAndSave([item(1, .STRING, string: "tomorrow")], on: template)
        template.applyDateDefaults()
        XCTAssertFalse(date.hasValue)
        XCTAssertTrue(date.hasValidValue(), "the key is present, so required is satisfied")
        XCTAssertEqual(ZinJSON(template: template).msgData()["U_Date"] as? String, "tomorrow")
        guard case .string("tomorrow") = ZinSetUp.ruleValue(at: 1, temp: template) else {
            return XCTFail("a STRING compares as a STRING whatever field holds it")
        }
        let resent = ZinMessage(externalId: "r", numericTemplateId: 0, token: "", status: .newMessage)
        _ = resent.saveItems(template: template)
        XCTAssertEqual(sent(1, in: resent.items)?.type, .STRING)
        XCTAssertEqual(sent(1, in: resent.items)?.stringValue, "tomorrow")

        saved = openAndSave([item(1, .LONG, long: 1_789_500_474_000)], on: template)
        XCTAssertFalse(date.hasValue, "a LONG was shown as a date and re-sent as DATE")
        XCTAssertEqual(sent(1, in: saved)?.type, .LONG)

        // Picking a date replaces it.
        date.longValue = 1_789_500_474_000
        XCTAssertNil(date.passthroughItem)
        _ = resent.saveItems(template: template)
        XCTAssertEqual(sent(1, in: resent.items)?.type, .DATE)

        // A DATE loads as before.
        _ = openAndSave([item(1, .DATE, long: 1_789_500_474_000)], on: template)
        XCTAssertEqual(date.longValue, 1_789_500_474_000)
        XCTAssertNil(date.passthroughItem)
    }

    func testRangeTakesOnlyAnIntAndHoldsAnythingElseUntilItsCardRenders() throws {
        let template = try yellowCard { pb in
            var range = Ams_Protos_Template.RangeField()
            range.label = "Fuel"; range.externalLabel = "Fuel"
            range.externalID = 9800; range.dataID = 9800; range.order = 950
            range.minValue = 0; range.maxValue = 10; range.initialValue = 3
            let root = pb.formCards.firstIndex(where: { $0.root }) ?? 0
            pb.formCards[root].rangeFields.append(range)
        }
        let range = try XCTUnwrap(template.fieldWithDataId(9800) as? AMSRangeField)

        _ = openAndSave([item(9800, .INT, int: 8)], on: template)
        XCTAssertEqual(range.setValue, 8)
        XCTAssertNil(range.passthroughItem)

        for other in [item(9800, .STRING, string: "8"), item(9800, .LONG, long: 8)] {
            let saved = openAndSave([other], on: template)
            XCTAssertFalse(range.hasValue)
            XCTAssertEqual(sent(9800, in: saved)?.type, other.type, "held and sent back as it came until a render")

            // Android's view replaces it with the initial value when the card
            // is built (AMSUIRangeField.kt:38-46).
            template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: true, zinData: nil)
            XCTAssertEqual(range.setValue, 3, "\(other.type): Android replaces it with the initial value")
            XCTAssertNil(range.passthroughItem)
            let message = ZinMessage(externalId: "m", numericTemplateId: template.templateId, token: "", status: .newMessage)
            _ = message.saveItems(template: template)
            XCTAssertEqual(sent(9800, in: message.items)?.type, .INT)
            XCTAssertEqual(sent(9800, in: message.items)?.intValue, 3)
        }
    }

    // MARK: - Metadata round-trip

    func testArrayAndMapMetadataRoundTripUntilEdited() throws {
        let template = try yellowCard()
        let loaded = [
            item(124, .INTARRAY, ints: [3, 4]),
            item(125, .STRINGARRAY, strings: ["a", "b"]),
            item(127, .MAP, rows: [MapArray(items: [item(1, .STRING, string: "inner")])]),
            item(128, .STRING, string: ""),
        ]
        let saved = openAndSave(loaded, on: template)
        XCTAssertEqual(sent(124, in: saved)?.type, .INTARRAY)
        XCTAssertEqual(sent(124, in: saved)?.intArrayValue, [3, 4])
        XCTAssertEqual(sent(125, in: saved)?.stringArrayValue, ["a", "b"])
        XCTAssertEqual(sent(127, in: saved)?.mapArrayValue.first?.items.first?.stringValue, "inner")
        XCTAssertEqual(sent(128, in: saved)?.type, .STRING, "Android keeps and resends an empty string")

        let js = ZinJSON(template: template).msgData()
        XCTAssertEqual(js["GPSLat"] as? [Int], [3, 4], "a non-choice INT_LIST reaches JS as an int array")
        XCTAssertNil(js["GPSLong"], "toJS has no case for a STRING_LIST")

        // Any write replaces the loaded item. JS writes metadata only as a
        // string (AMSMetaData.java:26-28, AMSJsAPI.java:283-290).
        XCTAssertTrue(template.write("x", toDataId: 124))
        template.metaWithId(125)?.set(fromJS: "5")
        let edited = ZinMessage(externalId: "e", numericTemplateId: 0, token: "", status: .newMessage)
        _ = edited.saveItems(template: template)
        XCTAssertEqual(sent(124, in: edited.items)?.type, .STRING)
        XCTAssertEqual(sent(124, in: edited.items)?.stringValue, "x")
        XCTAssertEqual(sent(125, in: edited.items)?.type, .STRING)
        XCTAssertEqual(sent(125, in: edited.items)?.stringValue, "5")

        // The next message without them sends none of them.
        let next = openAndSave([], on: template)
        XCTAssertNil(sent(124, in: next))
        XCTAssertNil(sent(127, in: next))
    }

    // MARK: - Items an older build stored

    /// Before `fromWire`, a download stored every item as-is: a DOUBLE, a
    /// BOOLEAN, a MAP reduced to a shell with no row. Android never held any
    /// of those, and nothing used to send them, so carrying unowned items and
    /// held values through a save must not start sending them now.
    func testLegacyStoredItemsAndroidCannotHoldAreNotSent() throws {
        XCTAssertFalse(item(1, .DOUBLE).isAndroidDataValue)
        XCTAssertFalse(item(1, .BOOLEAN).isAndroidDataValue)
        XCTAssertFalse(item(1, .MAP).isAndroidDataValue, "a MAP with no row is a shell, not an empty map")
        XCTAssertFalse(item(1, .STRINGARRAY).isAndroidDataValue)
        XCTAssertTrue(item(1, .MAP, rows: [MapArray(items: [])]).isAndroidDataValue)
        XCTAssertTrue(item(1, .STRING).isAndroidDataValue)

        let template = try yellowCard()
        let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        let saved = openAndSave([
            item(9900, .DOUBLE),
            item(9901, .MAP),
            item(9902, .MAP, rows: [MapArray(items: [])]),
            item(13, .DOUBLE),
            item(1, .BOOLEAN, int: 1),
        ], on: template)
        XCTAssertNil(sent(9900, in: saved))
        XCTAssertNil(sent(9901, in: saved))
        XCTAssertEqual(sent(9902, in: saved)?.type, .MAP, "a real empty map is still carried")
        XCTAssertNil(meter.passthroughItem)
        XCTAssertNil(sent(13, in: saved), "a legacy DOUBLE at a text field reads as no value")
        XCTAssertNil(date.passthroughItem)
        template.applyDateDefaults()
        XCTAssertTrue(date.hasValue, "absent to Android, so the date takes its default")

        // A metadata shell goes out as nothing, not as an empty map.
        let out = TranssendSwiftProtoIO.commonData(fromDictionary: [item(127, .MAP), item(128, .MAP, rows: [MapArray(items: [])])])
        XCTAssertEqual(out.items.map(\.id), [128])
    }

    /// A rule on metadata that arrived as an INT_LIST compares it as a list,
    /// as Android's does against the data map's value.
    func testIntArrayMetadataIsARuleListUntilEdited() throws {
        let template = try yellowCard()
        _ = openAndSave([item(124, .INTARRAY, ints: [3, 4]), item(125, .STRINGARRAY, strings: ["a"])], on: template)
        guard case .list([3, 4]) = ZinSetUp.ruleValue(at: 124, temp: template) else {
            return XCTFail("an INT_LIST metadata value is a list to a rule")
        }
        guard case .other = ZinSetUp.ruleValue(at: 125, temp: template) else {
            return XCTFail("a STRING_LIST is neither type a rule reads")
        }
        XCTAssertTrue(template.write("x", toDataId: 124))
        guard case .string("x") = ZinSetUp.ruleValue(at: 124, temp: template) else {
            return XCTFail("once written it is text")
        }
    }

    /// A DATE at the epoch is a value to Android: shown as 01/01/1970,
    /// kept, resent, and no default over it. The field has its own presence
    /// flag, so 0 is that date, not "unset".
    func testEpochDateIsAValueNotUnset() throws {
        let template = try yellowCard()
        let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)
        let saved = openAndSave([item(1, .DATE, long: 0)], on: template)
        template.applyDateDefaults()
        XCTAssertTrue(date.hasValue, "the epoch is the field's own value")
        XCTAssertEqual(date.value, 0, "and no default over it")
        XCTAssertNil(date.passthroughItem)
        XCTAssertEqual(sent(1, in: saved)?.type, .DATE)
        XCTAssertEqual(sent(1, in: saved)?.longValue, 0)
        XCTAssertEqual((ZinJSON(template: template).msgData()["U_Date"] as? Date)?.timeIntervalSince1970, 0)
    }
}
