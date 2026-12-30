//
//  ValueSlotsTests.swift
//  TranssendTests
//
//  Values as they sit in Android's one data map: fields sharing a slot are
//  one entry of it (F3); a choice group keeps a value that isn't an INT_LIST
//  until its card is built (F16) and an INT_LIST exactly as it came, order,
//  repeats and range (F19, #201); a list card's slot can hold something that
//  is no list (F18) and reads as a value no rule compares (F20); and an
//  empty id is an id on a list with STRING ids (S7, #92).
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ValueSlotsTests: XCTestCase {

    // MARK: - Builders

    private func yellowCard(_ edit: (inout Ams_Protos_Template, Int) -> Void) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        edit(&pb, root)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private func textField(_ id: Int32, _ label: String, dynamic: Bool = false, valueId: Int32? = nil,
                           editableId: Int32? = nil) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.type = .singleLine
        if dynamic { f.isDynamic = true }
        if let valueId { f.valueDataID = valueId }
        if let editableId { f.editableDataID = editableId }
        return f
    }

    private func choiceGroup(_ id: Int32, _ label: String, type: Ams_Protos_Template.ChoiceGroupField.TypeEnum,
                             choices: [String] = ["A", "B", "C"], dynamic: Bool = false,
                             valueId: Int32? = nil) -> Ams_Protos_Template.ChoiceGroupField {
        var f = Ams_Protos_Template.ChoiceGroupField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.type = type
        f.choices = choices
        if dynamic { f.isDynamic = true }
        if let valueId { f.valueDataID = valueId }
        return f
    }

    private func meta(_ id: Int32, _ key: String) -> Ams_Protos_MetaData {
        var m = Ams_Protos_MetaData()
        m.dataID = id
        m.key = key
        return m
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", strings: [String] = [],
                      ints: [Int32] = [], rows: [MapArray] = []) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: strings, intValue: 0,
                    intArrayValue: ints, floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: rows)
    }

    /// The load the form runs for a message (`AMSTemplate.load`), without a
    /// card render.
    private func open(_ template: AMSTemplate, items: [MessageItem], zinData: ZinData? = nil) {
        template.adoptStatus(of: nil)
        template.repopulate(mssItems: items, zinData: zinData)
        template.popolateMeta(mssItems: items)
        template.resolveDynamicChoiceSelections()
    }

    private func saved(_ template: AMSTemplate, zinData: ZinData? = nil) -> [MessageItem] {
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: template.templateId, token: "", status: .newMessage)
        _ = message.saveItems(template: template, zinData: zinData)
        return message.items
    }

    private func sent(_ id: Int32, in items: [MessageItem]) -> [MessageItem] {
        items.filter { $0.id == id }
    }

    private func type(_ text: String, into field: AMSTextField) {
        let old = field.editText
        field.editText = text
        field.controlTextChanged(from: old, to: text)
    }

    private func field<T: AMSField>(_ template: AMSTemplate, _ id: Int32, as _: T.Type) throws -> T {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? T)
    }

    private func holds(_ template: AMSTemplate, _ dataId: Int, _ comparison: ComparisonType, list: [Int32]) -> Bool {
        ZinSetUp.getItemBool(valRule: ValueVisibilityRule(comparisonType: comparison, valueType: .list, value: list, dataId: dataId),
                             temp: template)
    }

    private func holds(_ template: AMSTemplate, _ dataId: Int, _ comparison: ComparisonType, _ value: String) -> Bool {
        ZinSetUp.getItemBool(valRule: ValueVisibilityRule(comparisonType: comparison, valueType: .string, value: value, dataId: dataId),
                             temp: template)
    }

    // MARK: - F3: fields sharing one slot

    /// Dynamic text fields with no valueDataId all keep their value at -1
    /// (Field.java:47), one entry of the data map: each shows it, a write to
    /// one is what the others hold, it is sent once, and a clear clears it
    /// for all. The other field's view stays silent about the copy.
    func testDynamicTextFieldsWithNoValueDataIdShareOneSlot() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9801, "DynA", dynamic: true))
            pb.formCards[root].textFields.append(textField(9802, "DynB", dynamic: true))
        }
        let a = try field(template, 9801, as: AMSTextField.self)
        let b = try field(template, 9802, as: AMSTextField.self)
        XCTAssertEqual(template.slotSharers(of: a).count, 2)

        open(template, items: [item(-1, .STRING, string: "loaded")])
        XCTAssertEqual(a.stringValue, "loaded", "the load fills every field at the slot")
        XCTAssertEqual(b.stringValue, "loaded")
        XCTAssertEqual(sent(-1, in: saved(template)).map(\.stringValue), ["loaded"], "one item, not one per field")

        type("typed", into: b)
        XCTAssertEqual(a.stringValue, "typed", "a write to one is the slot's")
        XCTAssertEqual(a.editText, "typed", "and shows in the other")
        XCTAssertTrue(a.consumeMirroredReport(), "the copy is no change of the other field's own")
        XCTAssertFalse(b.consumeMirroredReport())
        XCTAssertEqual(sent(-1, in: saved(template)).map(\.stringValue), ["typed"])
        XCTAssertEqual(ZinSetUp.ruleValue(at: -1, temp: template), .string("typed"))

        template.clearValue(of: a)
        XCTAssertNil(b.storedValue, "data.remove(-1) removes it for both")
        XCTAssertTrue(sent(-1, in: saved(template)).isEmpty)
        XCTAssertEqual(ZinSetUp.ruleValue(at: -1, temp: template), .missing)
    }

    /// Two dynamic fields showing one metadata entry's slot: the metadata
    /// follows whichever wrote last, JS writing the metadata's label reaches
    /// both, and the slot goes out once, under the metadata's key.
    func testDynamicFieldsSharingAMetadataSlotFollowTheLastWrite() throws {
        let template = try yellowCard { pb, root in
            pb.metaData.append(self.meta(9810, "Shared"))
            pb.formCards[root].textFields.append(textField(9811, "ViewOne", dynamic: true, valueId: 9810))
            pb.formCards[root].textFields.append(textField(9812, "ViewTwo", dynamic: true, valueId: 9810))
            pb.jsFunctions += "\nfunction put(m) { return { data: { Shared: 'from js' } }; }"
        }
        let one = try field(template, 9811, as: AMSTextField.self)
        let two = try field(template, 9812, as: AMSTextField.self)
        let shared = try XCTUnwrap(template.metaWithId(9810))

        open(template, items: [item(9810, .STRING, string: "m")])
        XCTAssertEqual(one.stringValue, "m")
        XCTAssertEqual(two.stringValue, "m")

        type("second", into: two)
        XCTAssertEqual(one.stringValue, "second")
        XCTAssertEqual(shared.stringValue, "second", "the metadata is the slot, and follows the last write")
        let out = sent(9810, in: saved(template))
        XCTAssertEqual(out.map(\.stringValue), ["second"])
        XCTAssertEqual(out.first?.key, "Shared")

        ZinJSON(template: template).trigger(funcName: "put")
        XCTAssertEqual(one.stringValue, "from js")
        XCTAssertEqual(two.stringValue, "from js")
        XCTAssertEqual(sent(9810, in: saved(template)).map(\.stringValue), ["from js"])
    }

    /// Fields sharing a slot on different cards: each card's load fills its
    /// own, and a write on one card reaches the other.
    func testASlotIsSharedAcrossCards() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9815, "RootDyn", dynamic: true))
            let other = pb.formCards.firstIndex { !$0.root }!
            pb.formCards[other].textFields.append(textField(9816, "OtherDyn", dynamic: true))
        }
        let first = try field(template, 9815, as: AMSTextField.self)
        let second = try field(template, 9816, as: AMSTextField.self)
        XCTAssertFalse(first.rootCard === second.rootCard)
        open(template, items: [item(-1, .STRING, string: "x")])
        XCTAssertEqual(second.stringValue, "x")
        first.stringValue = "y"
        XCTAssertEqual(second.stringValue, "y")
        XCTAssertEqual(sent(-1, in: saved(template)).count, 1)
    }

    /// Dynamic choice groups at -1: one INT_LIST slot, which each shows and
    /// whose labels go out once, from the group that last wrote it.
    func testDynamicChoiceGroupsSharingASlotSendItOnce() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9821, "Pop", type: .popup, dynamic: true))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9822, "Multi", type: .multiple, dynamic: true))
        }
        let popup = try field(template, 9821, as: AMSChoiceGroupField.self)
        let multi = try field(template, 9822, as: AMSChoiceGroupField.self)
        open(template, items: [])

        popup.singleValue = 1
        XCTAssertEqual(multi.boolArrayVal, [false, true, false])
        XCTAssertTrue(multi.consumeMirroredReport())
        XCTAssertEqual(sent(-1, in: saved(template)).map(\.stringArrayValue), [["B"]])

        multi.boolArrayVal = [false, true, true]
        XCTAssertEqual(popup.singleValue, 1, "a popup shows the first of what the slot holds")
        XCTAssertEqual(ZinSetUp.selectedIndices(of: popup), [1, 2])
        XCTAssertEqual(sent(-1, in: saved(template)).map(\.stringArrayValue), [["B", "C"]], "sent by the group that wrote it")
    }

    /// A text field and a dynamic group at one slot. The text is the slot's
    /// value and the group shows it as its choice; Android's sender turns a
    /// STRING at a dynamic group's slot into a STRING_LIST
    /// (MessageSenderExtensions.kt:185-222). The group's read of the slot
    /// doesn't turn the text into an INT_LIST, as Android's would.
    func testATextAndADynamicGroupAtOneSlot() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9831, "Typed", dynamic: true))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9832, "Picked", type: .popup, dynamic: true))
        }
        let text = try field(template, 9831, as: AMSTextField.self)
        let group = try field(template, 9832, as: AMSChoiceGroupField.self)

        open(template, items: [item(-1, .STRING, string: "hello")])
        XCTAssertEqual(text.stringValue, "hello", "the group reading the slot leaves the text alone")
        XCTAssertEqual(sent(-1, in: saved(template)).map(\.stringArrayValue), [["hello"]])

        type("B", into: text)
        XCTAssertEqual(group.singleValue, 1, "the group converts the STRING as it reads it")
        XCTAssertEqual(text.stringValue, "B")
        XCTAssertEqual(ZinSetUp.ruleValue(at: -1, temp: template), .string("B"), "the text holds the slot")
        let out = sent(-1, in: saved(template))
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out.first?.type, .STRINGARRAY)
        XCTAssertEqual(out.first?.stringArrayValue, ["B"])

        group.singleValue = 2
        XCTAssertEqual(text.passthroughItem?.type, .INTARRAY, "the text holds what the slot holds now")
        XCTAssertEqual(text.editText, "", "which an input shows as nothing")
        XCTAssertEqual(sent(-1, in: saved(template)).map(\.stringArrayValue), [["C"]])
    }

    /// The metadata a text and a dynamic group share is the holder's value:
    /// the group's read of a STRING that isn't one of its choices leaves it
    /// be, so JS, rules and the wire all see the text.
    func testASharedMetadataSlotIsTheHoldersValue() throws {
        let template = try yellowCard { pb, root in
            pb.metaData.append(self.meta(9880, "Both"))
            pb.formCards[root].textFields.append(textField(9881, "Said", dynamic: true, valueId: 9880))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9882, "Chose", type: .popup, dynamic: true, valueId: 9880))
        }
        let text = try field(template, 9881, as: AMSTextField.self)
        open(template, items: [item(9880, .STRING, string: "hello")])
        XCTAssertTrue(template.slotHolder(at: 9880) === text)
        XCTAssertEqual(template.metaWithId(9880)?.stringValue, "hello")
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["Both"] as? String, "hello")
        XCTAssertTrue(holds(template, 9880, .is, "hello"))
        XCTAssertEqual(sent(9880, in: saved(template)).map(\.stringArrayValue), [["hello"]])
    }

    /// A group converting a value it can't read as indices is a read too:
    /// the first field at the slot still holds it.
    func testAGroupsReadDoesNotTakeTheSlot() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9883, "Typed", dynamic: true))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9884, "Picked", type: .popup, dynamic: true))
        }
        let text = try field(template, 9883, as: AMSTextField.self)
        var long = item(-1, .LONG)
        long.longValue = 42
        open(template, items: [long])
        XCTAssertTrue(template.slotHolder(at: -1) === text)
        XCTAssertEqual(sent(-1, in: saved(template)).map(\.longValue), [42])
    }

    /// A copy an earlier write left on a field whose view never reported it
    /// is used up by the field's own next write, so a later change of its
    /// own to that same value still raises its change.
    func testAFieldsOwnWriteClearsAStaleCopy() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9885, "Here", type: .exclusive))
            let other = pb.formCards.firstIndex { !$0.root }!
            var there = self.choiceGroup(9885, "There", type: .exclusive)
            there.externalID = 9886
            pb.formCards[other].choiceGroupFields.append(there)
        }
        let here = try XCTUnwrap(template.getAllFields().first { $0.fieldId == 9885 } as? AMSChoiceGroupField)
        let there = try XCTUnwrap(template.getAllFields().first { $0.fieldId == 9886 } as? AMSChoiceGroupField)
        open(template, items: [])
        here.singleValue = 1
        XCTAssertEqual(there.singleValue, 1)
        XCTAssertEqual(there.mirroredReport, "1", "its view, not showing, never reported the copy")
        there.singleValue = 2
        there.singleValue = 1
        XCTAssertFalse(there.consumeMirroredReport(), "its own pick, which raises its change")
        XCTAssertEqual(here.singleValue, 1)
    }

    // MARK: - F16: a non-dynamic group keeps what isn't an INT_LIST

    /// Until its card is built the group holds the STRING as it came: JS
    /// gets it, rules compare it and it is sent back. Building the card
    /// reads it as an empty INT_LIST, which replaces it (AMSModel.kt:78-95).
    func testANonDynamicGroupKeepsAStringUntilItsCardIsBuilt() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9841, "Pick", type: .exclusive))
        }
        let group = try field(template, 9841, as: AMSChoiceGroupField.self)
        open(template, items: [item(9841, .STRING, string: "text")])
        XCTAssertFalse(group.hasDataEntry)
        XCTAssertFalse(group.hasSelection)
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["Pick"] as? String, "text")
        XCTAssertTrue(holds(template, 9841, .is, "text"))
        XCTAssertTrue(group.hasValidValue(), "a non-blank STRING is a valid value")
        XCTAssertEqual(sent(9841, in: saved(template)).map(\.stringValue), ["text"])

        let root = try XCTUnwrap(template.rootCard())
        template.onCardRendered(root, editable: true, zinData: nil)
        XCTAssertTrue(group.hasDataEntry)
        XCTAssertNil(group.passthroughItem)
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["Pick"] as? [String], [])
        XCTAssertEqual(sent(9841, in: saved(template)).first?.type, .INTARRAY)

        // A STRING_LIST isn't passed to JS (toJS has no case for it) and
        // goes back as it came.
        open(template, items: [item(9841, .STRINGARRAY, strings: ["B", "A"])])
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["Pick"])
        XCTAssertEqual(sent(9841, in: saved(template)).first?.stringArrayValue, ["B", "A"])

        // A set-value's STRING the same way.
        template.putString("set", atDataId: 9841)
        XCTAssertEqual(sent(9841, in: saved(template)).map(\.stringValue), ["set"])
    }

    // MARK: - F19, #201: an INT_LIST as it came

    /// Order, repeats and indices past the choices all stand until the
    /// group is written: rules compare in order, the wire has it unchanged,
    /// JS gets the labels it has in that order.
    func testALoadedIntListKeepsItsOrderRepeatsAndRange() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9851, "Multi", type: .multiple))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9852, "Excl", type: .exclusive))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9853, "Twice", type: .multiple))
        }
        let multi = try field(template, 9851, as: AMSChoiceGroupField.self)
        let excl = try field(template, 9852, as: AMSChoiceGroupField.self)
        open(template, items: [item(9851, .INTARRAY, ints: [2, 0]), item(9852, .INTARRAY, ints: [5]),
                               item(9853, .INTARRAY, ints: [0, 0])])

        XCTAssertEqual(multi.boolArrayVal, [true, false, true], "the control shows what it can")
        XCTAssertTrue(holds(template, 9851, .is, list: [2, 0]))
        XCTAssertFalse(holds(template, 9851, .is, list: [0, 2]), "Trove's ordered equality")
        XCTAssertTrue(holds(template, 9852, .has, list: []), "an index past the choices is still a value")
        XCTAssertTrue(excl.hasValidValue())

        let out = saved(template)
        XCTAssertEqual(sent(9851, in: out).first?.intArrayValue, [2, 0])
        XCTAssertEqual(sent(9852, in: out).first?.intArrayValue, [5])
        XCTAssertEqual(sent(9853, in: out).first?.intArrayValue, [0, 0])

        let js = ZinJSON.msgData(for: template, zinData: nil)
        XCTAssertEqual(js["Multi"] as? [String], ["C", "A"])
        XCTAssertEqual(js["Excl"] as? [String], [], "only the labels the choices have (AMSJsAPI.java:437-441)")
        XCTAssertEqual(js["Twice"] as? [String], ["A", "A"])

        multi.boolArrayVal = [true, true, true]
        XCTAssertEqual(ZinSetUp.selectedIndices(of: multi), [0, 1, 2], "a pick replaces it")
        XCTAssertEqual(sent(9851, in: saved(template)).first?.intArrayValue, [0, 1, 2])
    }

    /// #201's case: JS ["B", "A"] on an exclusive group is [1, 0] on
    /// Android (AMSJsAPI.java:311-333), which a rule IS [1, 0] matches.
    func testJSListsKeepTheirOrderOnAnExclusiveGroup() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9855, "Radio", type: .exclusive))
            pb.jsFunctions += "\nfunction pick(m) { return { data: { Radio: ['B', 'A'] } }; }"
        }
        let radio = try field(template, 9855, as: AMSChoiceGroupField.self)
        open(template, items: [])
        ZinJSON(template: template).trigger(funcName: "pick")
        XCTAssertEqual(radio.singleValue, 1)
        XCTAssertTrue(holds(template, 9855, .is, list: [1, 0]))
        XCTAssertEqual(sent(9855, in: saved(template)).first?.intArrayValue, [1, 0])
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["Radio"] as? [String], ["B", "A"])

        radio.singleValue = 2
        XCTAssertTrue(holds(template, 9855, .is, list: [2]))
    }

    /// What each control shows of a list with several indices: a radio group
    /// the last button it checks in turn (radioView, AMSUIChoiceGroup.kt:
    /// 149-157), a popup the first element, and a multiple group, whose
    /// choices grow, every index it now has.
    func testEachControlShowsWhatItCanOfTheList() throws {
        let template = try yellowCard { pb, root in
            pb.metaData.append(self.meta(9858, "Offered"))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9856, "Radio", type: .exclusive))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9857, "Pop", type: .popup))
            var grows = self.choiceGroup(9859, "Grows", type: .multiple, dynamic: true, valueId: 9859)
            grows.choicesDataID = 9858
            pb.formCards[root].choiceGroupFields.append(grows)
        }
        let radio = try field(template, 9856, as: AMSChoiceGroupField.self)
        let popup = try field(template, 9857, as: AMSChoiceGroupField.self)
        let grows = try field(template, 9859, as: AMSChoiceGroupField.self)
        open(template, items: [item(9856, .INTARRAY, ints: [0, 2, 7]), item(9857, .INTARRAY, ints: [2, 0]),
                               item(9858, .STRING, string: "A,B,C"), item(9859, .INTARRAY, ints: [3, 1])])
        XCTAssertEqual(radio.singleValue, 2)
        XCTAssertEqual(ZinSetUp.selectedIndices(of: radio), [0, 2, 7], "the value is still the list")
        XCTAssertEqual(popup.singleValue, 2)
        XCTAssertEqual(grows.boolArrayVal, [false, true, false])

        template.metaWithId(9858)?.stringValue = "A,B,C,D"
        grows.fitSelections(toChoiceCount: grows.currentChoices(in: template).count)
        XCTAssertEqual(grows.boolArrayVal, [false, true, false, true])
        XCTAssertEqual(ZinSetUp.selectedIndices(of: grows), [3, 1])
    }

    // MARK: - F18, F20: a list card's slot

    private var containers: [ModelContainer] = []

    private func timesheet(_ edit: (inout Ams_Protos_Template) -> Void) throws -> Ams_Protos_Template {
        try fixture("3. Daily Timesheet_proto.txt", edit)
    }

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

    /// The Daily Timesheet and its entry template, stored; the parent
    /// decoded for this test alone.
    private func timesheetStore(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> (ZinData, AMSTemplate) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        let parent = try timesheet(edit)
        for pb in [parent, try fixture("Timesheet Hour Entry_proto.txt")] {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        return (zinData, try XCTUnwrap(zinData.templateFor(numericId: parent.externalNumericID)))
    }

    /// Something at the card's dataId that is no list: the card shows no
    /// entries, JS gets it by its type, rules judge it so, validation leaves
    /// it, and it goes back as it came — until an entry is added.
    func testAValueAtAListCardsSlotThatIsNoListIsHeldAndSent() throws {
        let (zinData, template) = try timesheetStore()
        let card = try XCTUnwrap(template.getAllListCards().first)
        XCTAssertEqual(card.dataId, 41)
        open(template, items: [], zinData: zinData)

        let record = TranssendDictionary()
        record[41] = "no list"
        template.mergeRemoteData(record, zinData: zinData)
        XCTAssertTrue(card.templates.isEmpty)
        XCTAssertEqual(card.passthroughItem?.stringValue, "no list")
        XCTAssertEqual(sent(41, in: saved(template, zinData: zinData)).map(\.stringValue), ["no list"])
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: zinData)["Timesheet"] as? String, "no list")
        XCTAssertEqual(ZinSetUp.ruleValue(at: 41, temp: template), .string("no list"))
        XCTAssertFalse(template.listCardContainsInvalidData(card, zinData: zinData), "only a MAP_LIST is checked")
        XCTAssertEqual(template.storedString(atDataId: 41), "no list")

        card.showListInData()
        XCTAssertNotNil(card.passthroughItem, "showing the card keeps it")

        // A stored message's likewise.
        open(template, items: [item(41, .STRING, string: "stored")], zinData: zinData)
        XCTAssertEqual(sent(41, in: saved(template, zinData: zinData)).map(\.stringValue), ["stored"])

        guard case .added = card.addEntry(zinData: zinData) else { return XCTFail("the entry is added") }
        XCTAssertNil(card.passthroughItem, "a list put there replaces it")
        XCTAssertEqual(sent(41, in: saved(template, zinData: zinData)).first?.type, .MAPARRAY)
    }

    /// The card's own dataId holds a MAP_LIST, which no rule compares: HAS
    /// is false, and an editableDataId naming it locks the field
    /// (AMSUI.kt:191-196). Nothing there is no value.
    func testAListCardsDataIdIsAValueNoRuleCompares() throws {
        let (zinData, template) = try timesheetStore { pb in
            let root = pb.formCards.firstIndex { $0.root }!
            pb.formCards[root].textFields.append(self.textField(9861, "Locked", dynamic: true, valueId: 9862, editableId: 41))
        }
        let locked = try field(template, 9861, as: AMSTextField.self)
        let card = try XCTUnwrap(template.getAllListCards().first)
        open(template, items: [], zinData: zinData)
        XCTAssertEqual(ZinSetUp.ruleValue(at: 41, temp: template), .missing)
        XCTAssertTrue(locked.isEditable(in: template))

        guard case .added = card.addEntry(zinData: zinData) else { return XCTFail("the entry is added") }
        XCTAssertEqual(ZinSetUp.ruleValue(at: 41, temp: template), .other)
        XCTAssertFalse(locked.isEditable(in: template))
        XCTAssertFalse(holds(template, 41, .has, list: []))
        XCTAssertTrue(holds(template, 41, .doesNotHave, list: []))

        card.removeAllEntries()
        card.showListInData()
        XCTAssertEqual(ZinSetUp.ruleValue(at: 41, temp: template), .other, "an empty list is still there")
    }

    /// An embedded card's placeholder at the card's dataId holds nothing
    /// itself: rules read the card's list there, and a value that is no list
    /// reaches JS under the placeholder's label, the first data item with
    /// that dataId (AMSTemplate.java:627-641).
    func testAnEmbeddedCardsPlaceholderLeavesTheSlotToTheCard() throws {
        let (zinData, template) = try timesheetStore { pb in
            let root = pb.formCards.firstIndex { $0.root }!
            pb.listCards[0].embedable = true
            var embedded = Ams_Protos_Template.EmbeddedListCardField()
            embedded.label = "Hours"
            embedded.externalLabel = "HoursHere"
            embedded.externalID = 9865
            embedded.dataID = 41
            embedded.order = -1
            embedded.listCardID = pb.listCards[0].externalID
            pb.formCards[root].embeddedListCardFields.append(embedded)
            pb.formCards[root].textFields.append(self.textField(9866, "Gated", dynamic: true, valueId: 9867, editableId: 41))
        }
        let gated = try field(template, 9866, as: AMSTextField.self)
        let card = try XCTUnwrap(template.getAllListCards().first)
        XCTAssertTrue(template.fieldWithValueId(41) is AMSEmbeddedListCardField)
        open(template, items: [], zinData: zinData)
        XCTAssertEqual(ZinSetUp.ruleValue(at: 41, temp: template), .missing)
        XCTAssertTrue(gated.isEditable(in: template))
        guard case .added = card.addEntry(zinData: zinData) else { return XCTFail("the entry is added") }
        XCTAssertEqual(ZinSetUp.ruleValue(at: 41, temp: template), .other)
        XCTAssertFalse(gated.isEditable(in: template))

        let record = TranssendDictionary()
        record[41] = "no list"
        template.mergeRemoteData(record, zinData: zinData)
        let js = ZinJSON.msgData(for: template, zinData: zinData)
        XCTAssertEqual(js["HoursHere"] as? String, "no list")
        XCTAssertNil(js["Timesheet"])
        XCTAssertEqual(ZinSetUp.ruleValue(at: 41, temp: template), .string("no list"))
        XCTAssertFalse(gated.isEditable(in: template), "a STRING other than \"true\" locks it")
    }

    /// A field holding a value answers for its slot before a separator or
    /// button sitting at the same id (both are always at 0).
    func testAValueFieldAnswersBeforeASeparatorAtItsId() throws {
        let template = try yellowCard { pb, root in
            var separator = Ams_Protos_Template.SeparatorField()
            separator.label = "Line"
            separator.externalID = 9890
            separator.order = -2
            pb.formCards[root].separatorFields.append(separator)
            var zero = self.textField(9891, "AtZero")
            zero.dataID = 0
            zero.order = -1
            pb.formCards[root].textFields.append(zero)
        }
        open(template, items: [item(0, .STRING, string: "v")])
        XCTAssertTrue(template.fieldWithValueId(0) is AMSTextField)
        XCTAssertEqual(ZinSetUp.ruleValue(at: 0, temp: template), .string("v"))
        XCTAssertEqual(template.storedString(atDataId: 0), "v")
    }

    // MARK: - S7, #92: an empty id

    private func listStore() throws -> ZinData {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        func column(_ key: String, _ value: String) -> MessageItem {
            MessageItem(id: 1, key: key, type: .STRING, stringValue: value, stringArrayValue: [], intValue: 0,
                        intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        }
        let zones = ZinList(externalId: "zones", externalNumericId: 81, name: "Zones", noSelectionMessage: "",
                            template: nil, identityClassType: .STRING, identityFieldId: 1, identityField: "Code",
                            serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        var row = ListItem()
        row.items = [column("Code", "Z-1")]
        zones.listItems = [row]
        let jobs = ZinList(externalId: "jobs", externalNumericId: 82, name: "Jobs", noSelectionMessage: "",
                           template: nil, identityClassType: .INT, identityFieldId: 1, identityField: "JobID",
                           serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        context.insert(zones)
        context.insert(jobs)
        try context.save()
        let zinData = ZinData()
        zinData.modelContext = context
        return zinData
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

    /// Android stores the STRING "" that a default, a remote value or a
    /// stored message puts at a list field, whatever its list's ids: no row
    /// has it, so it shows 'Item Missing From List.', and it is posted. A
    /// new message's default drops it on an INT-id list, which types its
    /// defaults (CardManagerExtensions.kt:113-139).
    func testAnEmptyIdIsHeldShownMissingAndSent() throws {
        let zinData = try listStore()
        func stringDefault(_ id: Int32) -> Ams_Protos_Data.Item {
            var item = Ams_Protos_Data.Item()
            item.id = id
            item.key = "k\(id)"
            var value = Ams_Protos_Data.Value()
            value.type = .string
            value.stringValue = ""
            item.value = value
            return item
        }
        let template = try yellowCard { pb, root in
            pb.formCards[root].listFields.append(self.listField(9871, "Zone", list: 81))
            pb.formCards[root].listFields.append(self.listField(9872, "Job", list: 82))
            var data = Ams_Protos_Data()
            data.items = [stringDefault(9871), stringDefault(9872)]
            pb.messageDefaultData = data
        }
        let zone = try field(template, 9871, as: AMSListField.self)
        let job = try field(template, 9872, as: AMSListField.self)

        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: template.templateId, token: "", status: .newMessage)
        template.creation = .compose
        _ = template.load(message, zinData: zinData)
        XCTAssertEqual(zone.rawIdentity, ListIdentity(value: "", intValue: nil))
        XCTAssertTrue(zone.showsItemMissing)
        XCTAssertFalse(job.hasListValue, "an INT-id list's default must be an int")
        XCTAssertEqual(template.storedString(atDataId: 9871), "", "a STRING all the same")
        XCTAssertEqual(ZinSetUp.ruleValue(at: 9871, temp: template), .string(""))
        XCTAssertFalse(zone.hasValidValue(), "a blank STRING is no valid value")
        let posted = sent(9871, in: saved(template, zinData: zinData))
        XCTAssertEqual(posted.first?.type, .STRING)
        XCTAssertEqual(posted.first?.stringValue, "")

        // A remote value "" on either list: `putAll` doesn't type it.
        let record = TranssendDictionary()
        record[9872] = ""
        template.mergeRemoteData(record, zinData: zinData)
        XCTAssertEqual(job.rawIdentity, ListIdentity(value: "", intValue: nil))
        XCTAssertEqual(sent(9872, in: saved(template, zinData: zinData)).first?.type, .STRING)

        // A stored "" reopens as it was saved.
        open(template, items: [item(9871, .STRING, string: "")], zinData: zinData)
        XCTAssertTrue(zone.showsItemMissing)
        XCTAssertEqual(sent(9871, in: saved(template, zinData: zinData)).map(\.stringValue), [""])
    }
}
