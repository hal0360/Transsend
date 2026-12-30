//
//  JSBridgeTests.swift
//  TranssendTests
//
//  The JavaScript bridge as Android's AMSJsAPI runs it: what `toJava` takes
//  from a result by each item's type, where Rhino throws and loses the rest
//  of the result, what `toJS` passes in (only what the data map holds), one
//  scope per dispatch, the scope built from the true root, and the value
//  changes `performDone` raises.
//

import XCTest
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class JSBridgeTests: XCTestCase {

    // MARK: - Fixtures and builders

    private nonisolated static let textId: Int32 = 9701
    private nonisolated static let choiceId: Int32 = 9702
    private nonisolated static let multiId: Int32 = 9703
    private nonisolated static let rangeId: Int32 = 9704
    private nonisolated static let dateId: Int32 = 9705
    private nonisolated static let metaId: Int32 = 9706
    private nonisolated static let otherTextId: Int32 = 9707
    private nonisolated static let hiddenChoiceId: Int32 = 9708

    /// The Yellow Card with fields of every kind JS writes on its root card,
    /// a metadata entry, and `js` appended to its functions.
    private func yellowCard(js: String = "", _ edit: (inout Ams_Protos_Template, Int) -> Void = { _, _ in }) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        pb.formCards[root].textFields.append(textField(Self.textId, "JText"))
        pb.formCards[root].textFields.append(textField(Self.otherTextId, "JOther"))
        pb.formCards[root].choiceGroupFields.append(choiceGroup(Self.choiceId, "JChoice", type: .exclusive))
        pb.formCards[root].choiceGroupFields.append(choiceGroup(Self.multiId, "JMulti", type: .multiple))
        var range = Ams_Protos_Template.RangeField()
        range.label = "JRange"; range.externalLabel = "JRange"; range.externalID = Self.rangeId; range.dataID = Self.rangeId
        range.order = 1004; range.minValue = 0; range.maxValue = 10; range.initialValue = 1
        pb.formCards[root].rangeFields.append(range)
        var date = Ams_Protos_Template.DateField()
        date.label = "JDate"; date.externalLabel = "JDate"; date.externalID = Self.dateId; date.dataID = Self.dateId
        date.order = 1005; date.dateType = .dateTime
        pb.formCards[root].dateFields.append(date)
        var meta = Ams_Protos_MetaData()
        meta.dataID = Self.metaId
        meta.key = "JMeta"
        pb.metaData.append(meta)
        pb.jsFunctions += "\n" + js
        edit(&pb, root)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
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

    /// Choices A, B, C, with data values the web would use: never read here.
    private func choiceGroup(_ id: Int32, _ label: String, type: Ams_Protos_Template.ChoiceGroupField.TypeEnum) -> Ams_Protos_Template.ChoiceGroupField {
        var f = Ams_Protos_Template.ChoiceGroupField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.type = type
        f.choices = ["A", "B", "C"]
        f.dataValues = ["a1", "b1", "c1"]
        return f
    }

    private func action(_ type: Ams_Protos_Template.Action.TypeEnum?, fn: String? = nil, target: Int32? = nil,
                        event: Ams_Protos_Template.Event.TypeEnum, dataIds: [Int32] = [], name: String? = nil) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        if let type { a.type = type }
        if let fn { a.jsFunctionName = fn }
        if let target { a.targetDataID = target }
        var e = Ams_Protos_Template.Event()
        e.type = event
        e.sourceDataID = dataIds
        if let name { e.sourceEventName = name }
        a.event = e
        return a
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", strings: [String] = [], ints: [Int32] = []) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: strings, intValue: 0,
                    intArrayValue: ints, floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func saved(_ template: AMSTemplate) -> [MessageItem] {
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: 0, token: "", status: .newMessage)
        _ = message.saveItems(template: template)
        return message.items
    }

    private func sent(_ id: Int32, in items: [MessageItem]) -> MessageItem? {
        items.first { $0.id == id }
    }

    private func text(_ template: AMSTemplate, _ id: Int32 = textId) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? AMSTextField)
    }

    private func choice(_ template: AMSTemplate, _ id: Int32 = choiceId) throws -> AMSChoiceGroupField {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? AMSChoiceGroupField)
    }

    private func meta(_ template: AMSTemplate) throws -> AMSMetaData {
        try XCTUnwrap(template.metaWithId(Int(Self.metaId)))
    }

    // MARK: - toJava by type (#8, #87, #94)

    /// STRING takes a string only (AMSJsAPI.java:283-290):
    /// `data.Hours = 7.5` does nothing, and neither does a boolean or a Date.
    func testOnlyAStringReachesATextField() throws {
        let template = try yellowCard(js: """
            function num(m) { return { data: { JText: 7.5 } }; }
            function flag(m) { return { data: { JText: true } }; }
            function when(m) { return { data: { JText: new Date(5) } }; }
            function word(m) { return { data: { JText: 'x' } }; }
            function blank(m) { return { data: { JText: '' } }; }
            """)
        let field = try text(template)
        for fn in ["num", "flag", "when"] {
            XCTAssertEqual(ZinJSON(template: template).trigger(funcName: fn), [], "\(fn): nothing put, no dataId")
            XCTAssertFalse(field.hasValue, fn)
        }
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "word"), [Int(Self.textId)])
        XCTAssertEqual(field.stringValue, "x")
        ZinJSON(template: template).trigger(funcName: "blank")
        XCTAssertTrue(field.hasValue, "a JS \"\" is a value")
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["JText"] as? String, "")
        XCTAssertEqual(sent(Self.textId, in: saved(template))?.type, .STRING)
    }

    /// Metadata is a STRING data item (AMSMetaData.java:26-28): a number is
    /// not stored, "" is, and goes out as an empty STRING.
    func testMetadataTakesOnlyAStringFromJS() throws {
        let template = try yellowCard(js: """
            function num(m) { return { data: { JMeta: 5 } }; }
            function blank(m) { return { data: { JMeta: '' } }; }
            """)
        let jmeta = try meta(template)
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "num"), [])
        XCTAssertFalse(jmeta.hasValue)
        XCTAssertNil(sent(Self.metaId, in: saved(template)))

        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "blank"), [Int(Self.metaId)])
        XCTAssertTrue(jmeta.hasValue)
        XCTAssertEqual(jmeta.valueType, .STRING)
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["JMeta"] as? String, "")
        XCTAssertEqual(sent(Self.metaId, in: saved(template))?.type, .STRING)
        XCTAssertEqual(sent(Self.metaId, in: saved(template))?.stringValue, "")
    }

    /// INT_LIST takes an array only, matched against the template's labels
    /// (AMSJsAPI.java:311-338): a bare string changes nothing, a data value
    /// matches nothing, an empty array clears, an exclusive group takes the
    /// first match and a multiple one every match.
    func testAChoiceGroupTakesOnlyAnArrayOfItsLabels() throws {
        let template = try yellowCard(js: """
            function bare(m) { return { data: { JChoice: 'C' } }; }
            function dataValue(m) { return { data: { JChoice: ['c1'] } }; }
            function two(m) { return { data: { JChoice: ['C', 'A'], JMulti: ['C', 'A', 'Z'] } }; }
            function none(m) { return { data: { JChoice: [] } }; }
            function nulls(m) { return { data: { JChoice: [null, undefined, 'B'] } }; }
            """)
        let exclusive = try choice(template)
        let multiple = try choice(template, Self.multiId)
        exclusive.singleValue = 1

        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "bare"), [])
        XCTAssertEqual(exclusive.singleValue, 1, "a non-array is ignored, not a selection or a clear")

        ZinJSON(template: template).trigger(funcName: "dataValue")
        XCTAssertEqual(exclusive.singleValue, -1, "only labels match; a data value matches nothing")

        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "two"), [Int(Self.choiceId), Int(Self.multiId)])
        XCTAssertEqual(exclusive.singleValue, 2, "the first match")
        XCTAssertEqual(multiple.boolArrayVal, [true, false, true])

        ZinJSON(template: template).trigger(funcName: "nulls")
        XCTAssertEqual(exclusive.singleValue, 1, "null and undefined elements read as Java nulls")

        ZinJSON(template: template).trigger(funcName: "none")
        XCTAssertFalse(exclusive.hasSelection)
        XCTAssertTrue(exclusive.hasDataEntry, "an empty INT_LIST is still an entry")
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["JChoice"] as? [String], [])
        XCTAssertEqual(sent(Self.choiceId, in: saved(template))?.type, .INTARRAY)
        XCTAssertEqual(sent(Self.choiceId, in: saved(template))?.intArrayValue, [])
    }

    /// `(String) na.get(i)` throws for a number, and runScript's catch loses
    /// the whole result: every field, the delete and `valid`
    /// (AMSJsAPI.java:316-323, 139).
    func testANonStringChoiceElementLosesTheWholeResult() throws {
        let template = try yellowCard(js: """
            function bad(m) { return { data: { JText: 'kept?', JChoice: ['A', 1] }, delete: ['JMeta'] }; }
            """) { pb, _ in
            pb.jsValidationFunction = "function performValidation(m) { return { valid: true, data: { JChoice: [2] } }; }"
        }
        try meta(template).set(fromJS: "stays")
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "bad"), [])
        XCTAssertFalse(try text(template).hasValue)
        XCTAssertFalse(try choice(template).hasSelection)
        XCTAssertEqual(try meta(template).stringValue, "stays", "the delete went with it")
        XCTAssertFalse(ZinJSON(template: template).validate().0, "and so does valid: true")

        let passing = try yellowCard { pb, _ in
            pb.jsValidationFunction = "function performValidation(m) { return { valid: true, data: { JChoice: ['A', null] } }; }"
        }
        XCTAssertTrue(ZinJSON(template: passing).validate().0, "a null element is a Java null, which casts")
    }

    /// A range takes only an integer — Android only a passed-through Integer,
    /// which JavaScriptCore can't tell from a computed one — and a date only
    /// a Date (AMSJsAPI.java:291-309).
    func testARangeTakesAnIntegerAndADateOnlyADate() throws {
        let template = try yellowCard(js: """
            function whole(m) { return { data: { JRange: 4 } }; }
            function fraction(m) { return { data: { JRange: 4.5 } }; }
            function numeral(m) { return { data: { JRange: '5' } }; }
            function millis(m) { return { data: { JDate: 1700000000000 } }; }
            function iso(m) { return { data: { JDate: '2024-01-01T00:00:00Z' } }; }
            function date(m) { return { data: { JDate: new Date(1700000000000) } }; }
            """)
        let range = try XCTUnwrap(template.fieldWithDataId(Int(Self.rangeId)) as? AMSRangeField)
        let dateField = try XCTUnwrap(template.fieldWithDataId(Int(Self.dateId)) as? AMSDateField)
        ZinJSON(template: template).trigger(funcName: "whole")
        XCTAssertEqual(range.setValue, 4)
        ZinJSON(template: template).trigger(funcName: "fraction")
        ZinJSON(template: template).trigger(funcName: "numeral")
        XCTAssertEqual(range.setValue, 4)
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "millis"), [])
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "iso"), [])
        XCTAssertEqual(dateField.longValue, 0, "a number or a string is no Date")
        ZinJSON(template: template).trigger(funcName: "date")
        XCTAssertEqual(dateField.longValue, 1_700_000_000_000)
    }

    // MARK: - data / merge / delete (#22, #23)

    func testDataMergeAndDeleteAreReadAsRunScriptReadsThem() throws {
        let template = try yellowCard(js: """
            function mergeOnly(m) { return { merge: { JText: 'm' } }; }
            function nullData(m) { return { data: null, merge: { JText: 'merged' } }; }
            function numberData(m) { return { data: 5, merge: { JText: 'n' }, delete: ['JMeta'] }; }
            function undefinedData(m) { return { data: undefined, delete: ['JMeta'] }; }
            function arrayMerge(m) { return { data: null, merge: [1], delete: ['JMeta'] }; }
            function badDelete(m) { return { data: { JOther: 'd' }, delete: 'JMeta' }; }
            function mixedDelete(m) { return { data: { JOther: 'e' }, delete: ['JMeta', 5] }; }
            function deleteOnly(m) { return { delete: ['JMeta'] }; }
            function ids(m) { return { data: { JMeta: 'x', JText: 'y', Nope: 1 }, delete: ['JText', 'Nope', 'JText'] }; }
            function notAnObject(m) { return [ { data: { JText: 'q' } } ]; }
            """)
        let field = try text(template)
        let other = try text(template, Self.otherTextId)
        let jmeta = try meta(template)
        jmeta.set(fromJS: "stays")

        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "mergeOnly"), [], "no data key: merge is never read")
        XCTAssertFalse(field.hasValue)
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "notAnObject"), [])
        XCTAssertFalse(field.hasValue, "an array isn't a NativeObject")

        ZinJSON(template: template).trigger(funcName: "nullData")
        XCTAssertEqual(field.stringValue, "merged", "data null falls back to merge")

        for fn in ["numberData", "undefinedData", "arrayMerge"] {
            XCTAssertEqual(ZinJSON(template: template).trigger(funcName: fn), [], fn)
            XCTAssertEqual(jmeta.stringValue, "stays", "\(fn): the conversion throws, and the delete goes with it")
        }
        XCTAssertEqual(field.stringValue, "merged")

        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "badDelete"), [Int(Self.otherTextId)])
        XCTAssertEqual(other.stringValue, "d", "the data was taken before the delete threw")
        ZinJSON(template: template).trigger(funcName: "mixedDelete")
        XCTAssertEqual(other.stringValue, "e")
        XCTAssertTrue(jmeta.hasValue, "neither delete ran")

        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "deleteOnly"), [Int(Self.metaId)])
        XCTAssertFalse(jmeta.hasValue)
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["JMeta"], "deleted metadata is gone from msgData")
        XCTAssertNil(sent(Self.metaId, in: saved(template)), "and from the message")

        // Merged, in the object's order, then removed, not deduplicated.
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "ids"),
                       [Int(Self.metaId), Int(Self.textId), Int(Self.textId), Int(Self.textId)])
        XCTAssertFalse(field.hasValue)
    }

    /// A list card's label deletes all its entries (dataItemForKey takes
    /// list cards, AMSTemplate.java:626-660).
    func testDeletingAListCardLabelEmptiesIt() throws {
        var pb = try fixture("3. Daily Timesheet_proto.txt")
        pb.jsFunctions += "\nfunction wipe(m) { return { data: {}, delete: ['Timesheet'] }; }"
        let parent = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        let card = try XCTUnwrap(parent.getAllListCards().first)
        let entry = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: fixture("Timesheet Hour Entry_proto.txt").serializedData()))
        entry.parentTemplate = parent
        card.replaceEntries(with: [entry])

        XCTAssertEqual(ZinJSON(template: parent).trigger(funcName: "wipe"), [card.dataId])
        XCTAssertTrue(card.templates.isEmpty)
        XCTAssertNil(sent(Int32(card.dataId), in: saved(parent)))
    }

    // MARK: - Choice groups: labels only, never data values (#95, #235)

    func testDataValuesAreNeverReadOrSent() throws {
        let template = try yellowCard()
        let group = try choice(template)
        group.singleValue = 1
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["JChoice"] as? [String], ["B"])
        XCTAssertEqual(sent(Self.choiceId, in: saved(template))?.intArrayValue, [1])
        XCTAssertEqual(ZinSetUp.stringValue(of: group, temp: template), "B")
    }

    /// A string at a group that isn't dynamic is no selection: Android puts
    /// it as it is and reads it as an empty INT_LIST (AMSModel.kt:78-95) —
    /// only once a view reads it; until then it stays as it came.
    func testAStringGivesANonDynamicGroupNoSelection() throws {
        let template = try yellowCard()
        let group = try choice(template)
        group.singleValue = 0
        AMSTemplate.applyValue("B", to: group, attachments: [:])
        XCTAssertFalse(group.hasSelection)
        AMSTemplate.applyValue(["C"], to: group, attachments: [:])
        XCTAssertFalse(group.hasSelection)
        AMSTemplate.applyValue([1], to: group, attachments: [:])
        XCTAssertEqual(group.singleValue, 1)

        template.repopulate(mssItems: [item(Self.choiceId, .STRINGARRAY, strings: ["B"])])
        XCTAssertFalse(group.hasSelection, "a stored STRING_LIST selects nothing either")
        XCTAssertFalse(group.hasDataEntry, "held as it came until the card is built")
        XCTAssertEqual(sent(Self.choiceId, in: saved(template))?.stringArrayValue, ["B"])
        group.markDataEntry()
        XCTAssertTrue(group.hasDataEntry)
        XCTAssertEqual(sent(Self.choiceId, in: saved(template))?.type, .INTARRAY)
        template.repopulate(mssItems: [item(Self.choiceId, .INTARRAY, ints: [2])])
        XCTAssertEqual(group.singleValue, 2)
    }

    // MARK: - msgData holds only what the data map does (#6, #63, #97)

    func testMsgDataHoldsOnlyWhatTheDataMapHolds() throws {
        let template = try yellowCard()
        template.repopulate(mssItems: [])
        template.popolateMeta(mssItems: [])
        var data = ZinJSON.msgData(for: template, zinData: nil)
        XCTAssertNil(data["JText"], "a text field with no value is absent, not \"\"")
        XCTAssertNil(data["JMeta"], "metadata nothing set is absent")
        XCTAssertNil(data["JChoice"], "a group no card has built has no entry")
        XCTAssertNil(sent(Self.choiceId, in: saved(template)))

        template.popolateMeta(mssItems: [item(Self.metaId, .STRING, string: "")])
        data = ZinJSON.msgData(for: template, zinData: nil)
        XCTAssertEqual(data["JMeta"] as? String, "", "a server-sent \"\" is there")

        // Building the card reads every editable group's selections.
        template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: true, zinData: nil)
        data = ZinJSON.msgData(for: template, zinData: nil)
        XCTAssertEqual(data["JChoice"] as? [String], [])
        XCTAssertEqual(data["JMulti"] as? [String], [])
        XCTAssertEqual(sent(Self.choiceId, in: saved(template))?.type, .INTARRAY, "an empty INT_ARRAY is sent")

        // Android `data.remove`: no entry again.
        template.clearValue(of: try choice(template))
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["JChoice"])
        XCTAssertNil(sent(Self.choiceId, in: saved(template)))

        // The next message starts with none.
        template.repopulate(mssItems: [])
        XCTAssertFalse(try choice(template, Self.multiId).hasDataEntry)
    }

    /// A hidden group gets an entry only from an editable control; a visible
    /// one gets one from its display default either way (AMSUI.kt:270-274).
    func testOnlyAnEditableOrVisibleGroupGetsAnEntryWhenBuilt() throws {
        func build(editable: Bool) throws -> AMSChoiceGroupField {
            let template = try yellowCard { pb, root in
                var hidden = self.choiceGroup(Self.hiddenChoiceId, "JHidden", type: .exclusive)
                var rule = Ams_Protos_Template.VisibilityConfig.Rule()
                rule.type = .value
                rule.comparison = .is
                rule.dataID = 128
                rule.valueType = .string
                rule.stringValue = "never"
                var vis = Ams_Protos_Template.VisibilityConfig()
                vis.action = .show
                vis.grouping = .and
                vis.rule = [rule]
                hidden.visibility = vis
                pb.formCards[root].choiceGroupFields.append(hidden)
            }
            template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: editable, zinData: nil)
            XCTAssertTrue(try choice(template).hasDataEntry, "visible: an entry whether or not it's editable")
            return try choice(template, Self.hiddenChoiceId)
        }
        XCTAssertTrue(try build(editable: true).hasDataEntry)
        XCTAssertFalse(try build(editable: false).hasDataEntry)
    }

    // MARK: - One scope per dispatch (#28)

    /// Two merged keys, one listener: it runs twice, in one scope whose
    /// globals carry from the first run to the second. Separate events get
    /// separate scopes.
    func testAFunctionOnTwoChangedKeysRunsTwiceInOneScope() throws {
        let template = try yellowCard(js: """
            var runs = 0;
            function count(m) { runs++; return { data: { JMeta: String(runs) } }; }
            """) { pb, _ in
            pb.action.append(self.action(.jsFunction, fn: "count", event: .valueChange, dataIds: [Self.textId, Self.otherTextId]))
        }
        template.dispatchValueChanges([Int(Self.textId), Int(Self.otherTextId)])
        XCTAssertEqual(try meta(template).stringValue, "2")

        template.onJSvalue(dataId: Int(Self.textId))
        XCTAssertEqual(try meta(template).stringValue, "1", "a new event, a new scope")
    }

    func testAFunctionRegisteredTwiceRunsTwice() throws {
        let template = try yellowCard(js: """
            function append(m) { return { data: { JMeta: (m.JMeta || '') + 'x' } }; }
            """) { pb, _ in
            pb.action.append(self.action(.jsFunction, fn: "append", event: .named, name: "go"))
            pb.action.append(self.action(.jsFunction, fn: "append", event: .named, name: "go"))
        }
        template.onJSnamed(eventName: "go")
        XCTAssertEqual(try meta(template).stringValue, "xx")
    }

    // MARK: - Action parsing (#27, #31, #237)

    func testAnUntypedActionIsIgnoredAndFunctionNamesAreTrimmed() throws {
        let template = try yellowCard(js: """
            function put(m) { return { data: { JMeta: 'ran' } }; }
            """) { pb, _ in
            pb.action.append(self.action(nil, target: Self.textId, event: .named, name: "untyped"))
            pb.action.append(self.action(.jsFunction, fn: "  put \n", event: .named, name: "go"))
        }
        XCTAssertFalse(template.actions?.contains { $0.targetDataId == Int(Self.textId) } ?? false,
                       "no GEO_STAMP from the getter's default")
        template.onJSnamed(eventName: "go")
        XCTAssertEqual(try meta(template).stringValue, "ran")
    }

    // MARK: - No script, no actions (#32)

    func testABlankScopeRunsNoActionAtAll() throws {
        func restoring(js: String) throws -> AMSTextField {
            let template = try yellowCard { pb, _ in
                pb.jsFunctions = js
                var data = Ams_Protos_Data()
                var def = Ams_Protos_Data.Item()
                def.id = Self.textId
                var value = Ams_Protos_Data.Value()
                value.type = .string
                value.stringValue = "default"
                def.value = value
                data.items = [def]
                pb.messageDefaultData = data
                pb.action.append(self.action(.restoreDefault, target: Self.textId, event: .named, name: "restore"))
            }
            let field = try text(template)
            field.stringValue = "typed"
            template.onJSnamed(eventName: "restore")
            return field
        }
        XCTAssertEqual(try restoring(js: "  ").stringValue, "typed", "no AMSJsAPI, no RESTORE_DEFAULT")
        XCTAssertEqual(try restoring(js: "function unrelated() {}").stringValue, "default")
    }

    // MARK: - performDone's changes (#3)

    /// What performDone writes raises its value change before validation,
    /// and the view reporting the write afterwards doesn't run it again.
    func testDoneChangesRaiseTheirValueChanges() throws {
        let template = try yellowCard(js: """
            function onText(m) { return { data: { JMeta: 'saw ' + m.JText } }; }
            """) { pb, _ in
            pb.jsDoneFunction = "function performDone(m) { return { data: { JText: 'done' }, delete: ['JOther'] }; }"
            pb.action.append(self.action(.jsFunction, fn: "onText", event: .valueChange, dataIds: [Self.textId]))
        }
        let changed = ZinJSON(template: template).done()
        XCTAssertEqual(changed, [Int(Self.textId), Int(Self.otherTextId)])
        XCTAssertEqual(try meta(template).stringValue, "", "done alone raises nothing")

        template.dispatchValueChanges(changed)
        XCTAssertEqual(try meta(template).stringValue, "saw done")

        try meta(template).set(fromJS: "later")
        template.onJSvalue(dataId: Int(Self.textId))
        XCTAssertEqual(try meta(template).stringValue, "later", "the write's mark keeps the view's report silent")
    }

    // MARK: - The scope is the true root's, built recursively (#26)

    private func fixture(_ name: String) throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        return pb
    }

    private var containers: [ModelContainer] = []

    func testAGrandchildEntrysScopeHoldsTheRootsFunctions() throws {
        let root = try fixture("3. Daily Timesheet_proto.txt")
        var child = try fixture("Timesheet Hour Entry_proto.txt")
        var grandchild = child
        grandchild.externalNumericID = 777_000_001
        grandchild.externalID = "grandchild"
        grandchild.jsFunctions = "function grandOnly(m) { return {}; }"
        // The root's own card, every required field set, re-aimed.
        func card(_ label: String, dataId: Int32, cardId: Int32, to target: Int64) throws -> Ams_Protos_Template.ListCard {
            var card = try XCTUnwrap(root.listCards.first)
            card.name = label
            card.externalLabel = label
            card.dataID = dataId
            card.externalID = cardId
            card.childTemplateNumericID = target
            card.childTemplateID = "\(target)"
            return card
        }
        // A card back up to the root: taken once, not recursed into forever.
        grandchild.listCards = [try card("Loop", dataId: 9802, cardId: 92, to: root.externalNumericID)]
        child.listCards.append(try card("Grand", dataId: 9801, cardId: 91, to: grandchild.externalNumericID))

        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        for pb in [root, child, grandchild] {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context

        let message = try XCTUnwrap(zinData.templateFor(numericId: root.externalNumericID))
        let entry = try XCTUnwrap(zinData.templateFor(numericId: child.externalNumericID))
        entry.parentTemplate = message
        let nested = try XCTUnwrap(zinData.templateFor(numericId: grandchild.externalNumericID))
        nested.parentTemplate = entry

        let scope = nested.combinedJS(zinData: zinData)
        XCTAssertTrue(scope.contains("function calculateTotalHours"), "the true root's functions")
        XCTAssertTrue(scope.contains("function grandOnly"))
        XCTAssertEqual(scope.components(separatedBy: "function calculateTotalHours").count, 2, "the root once")
        XCTAssertEqual(scope, message.combinedJS(zinData: zinData), "every template in the tree runs in the root's scope")
        XCTAssertEqual(scope, entry.combinedJS(zinData: zinData))

        // The same script without the store, through the entries themselves.
        let offline = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: root.serializedData()))
        let offlineEntry = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: child.serializedData()))
        let offlineNested = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: grandchild.serializedData()))
        offlineEntry.parentTemplate = offline
        offlineNested.parentTemplate = offlineEntry
        try XCTUnwrap(offline.getAllListCards().first).replaceEntries(with: [offlineEntry])
        try XCTUnwrap(offlineEntry.listCard(withExternalLabel: "Grand")).replaceEntries(with: [offlineNested])
        XCTAssertTrue(offlineNested.combinedJS(zinData: nil).contains("function calculateTotalHours"))
        XCTAssertTrue(offline.combinedJS(zinData: nil).contains("function grandOnly"))
    }

    // MARK: - Review follow-ups

    /// Only an ordinary object is a `NativeObject` (checked on Rhino 1.9.1):
    /// an Error as the result or as `data` fails the cast and loses the whole
    /// result, while `Object.create(null)` and a script's own constructor's
    /// instance are plain objects. `containsKey` sees own properties only.
    func testOnlyAnOrdinaryObjectIsAResult() throws {
        let template = try yellowCard(js: """
            function errData(m) { return { data: new Error('x'), delete: ['JMeta'] }; }
            function errResult(m) { var e = new Error('x'); e.data = { JText: 'e' }; return e; }
            function nullProto(m) { var d = Object.create(null); d.JText = 'np'; return { data: d }; }
            function ctor(m) { function D() { this.JOther = 'ctor'; } return { data: new D() }; }
            function inherited(m) { function R() {} R.prototype.data = { JText: 'inh' }; return new R(); }
            """) { pb, _ in
            pb.jsValidationFunction = """
                function performValidation(m) { function V() {} V.prototype.valid = true; return new V(); }
                """
        }
        let field = try text(template)
        try meta(template).set(fromJS: "stays")

        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "errData"), [])
        XCTAssertEqual(try meta(template).stringValue, "stays", "an Error isn't a NativeObject: the delete goes too")
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "errResult"), [])
        XCTAssertFalse(field.hasValue)
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "inherited"), [], "an inherited `data` isn't the result's")
        XCTAssertFalse(field.hasValue)
        XCTAssertFalse(ZinJSON(template: template).validate().0, "nor is an inherited `valid`")

        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "nullProto"), [Int(Self.textId)])
        XCTAssertEqual(field.stringValue, "np")
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "ctor"), [Int(Self.otherTextId)])
        XCTAssertEqual(try text(template, Self.otherTextId).stringValue, "ctor")
    }

    /// `callJS` returns `dataToMerge.keys()` — a map's keys, so two labels
    /// reaching one dataId raise it once — then a dataId per deleted label,
    /// repeats included (EditMessageUtils.kt:589-606).
    func testMergedDataIdsAreAMapsKeysAndDeletedOnesArent() throws {
        let template = try yellowCard(js: """
            function alias(m) { return { data: { JText: 'a', JAlias: 'b' }, delete: ['JOther', 'JOther'] }; }
            """) { pb, _ in
            var aliased = Ams_Protos_MetaData()
            aliased.dataID = Self.textId
            aliased.key = "JAlias"
            pb.metaData.append(aliased)
        }
        XCTAssertEqual(ZinJSON(template: template).trigger(funcName: "alias"),
                       [Int(Self.textId), Int(Self.otherTextId), Int(Self.otherTextId)])
    }

    /// `readActionEvent` adds an action to a dataId's list once per listing
    /// (AMSTemplate.java:302-322): an event naming the id twice runs it twice.
    func testAnEventListingADataIdTwiceRunsItsActionTwice() throws {
        let template = try yellowCard(js: """
            var runs = 0;
            function count(m) { runs++; return { data: { JMeta: String(runs) } }; }
            """) { pb, _ in
            pb.action.append(self.action(.jsFunction, fn: "count", event: .valueChange, dataIds: [Self.textId, Self.textId]))
        }
        template.onJSvalue(dataId: Int(Self.textId))
        XCTAssertEqual(try meta(template).stringValue, "2")
    }

    /// `fromProtoData` reads no DOUBLE, BOOLEAN or empty array
    /// (AMSIO.java:1357-1406), and the last item at an id is the one a map
    /// put keeps.
    func testMetadataTheDataMapCantHoldIsNoValue() throws {
        let template = try yellowCard()
        let jmeta = try meta(template)
        template.popolateMeta(mssItems: [item(Self.metaId, .DOUBLE)])
        XCTAssertFalse(jmeta.hasValue)
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["JMeta"])
        XCTAssertNil(sent(Self.metaId, in: saved(template)))

        template.popolateMeta(mssItems: [item(Self.metaId, .STRING, string: "a"), item(Self.metaId, .STRING, string: "b")])
        XCTAssertEqual(jmeta.stringValue, "b")
    }

    /// A rule reads the data map: metadata with no value and a group with no
    /// entry are missing, not "" or [] — `IS ''` is false for them
    /// (ValueVisibilityRule.java:61-69).
    func testARuleReadsAbsentMetadataAndGroupsAsMissing() throws {
        let template = try yellowCard(js: "function blank(m) { return { data: { JMeta: '' } }; }")
        template.repopulate(mssItems: [])
        template.popolateMeta(mssItems: [])
        guard case .missing = ZinSetUp.ruleValue(at: Int(Self.metaId), temp: template) else {
            return XCTFail("metadata nothing set is missing")
        }
        guard case .missing = ZinSetUp.ruleValue(at: Int(Self.choiceId), temp: template) else {
            return XCTFail("a group no card built is missing")
        }
        ZinJSON(template: template).trigger(funcName: "blank")
        guard case .string("") = ZinSetUp.ruleValue(at: Int(Self.metaId), temp: template) else {
            return XCTFail("a JS \"\" is there")
        }
        template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: true, zinData: nil)
        guard case .list([]) = ZinSetUp.ruleValue(at: Int(Self.choiceId), temp: template) else {
            return XCTFail("a built group has an empty entry")
        }
    }

    /// A dynamic group's entry sits in the metadata slot it shares: an empty
    /// INT_LIST under the metadata's label once built (AMSModel.kt:85-95,
    /// AMSJsAPI.java:432-448), sent as an empty STRING_LIST
    /// (MessageSenderExtensions.kt:185-196, AMSIO.java:1703-1708), and gone
    /// again with the value.
    func testADynamicGroupsEntrySitsInItsSharedSlot() throws {
        let dynamicId: Int32 = 9709
        let template = try yellowCard { pb, root in
            var group = self.choiceGroup(dynamicId, "JDyn", type: .multiple)
            group.isDynamic = true
            group.valueDataID = Self.metaId
            group.choicesDataID = Self.otherTextId
            pb.formCards[root].choiceGroupFields.append(group)
        }
        let group = try choice(template, dynamicId)
        template.repopulate(mssItems: [])
        template.popolateMeta(mssItems: [])
        try text(template, Self.otherTextId).stringValue = "A,B"
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["JMeta"])
        XCTAssertNil(sent(Self.metaId, in: saved(template)))

        template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: true, zinData: nil)
        XCTAssertTrue(group.hasDataEntry)
        XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["JMeta"] as? [Int], [])
        XCTAssertEqual(sent(Self.metaId, in: saved(template))?.type, .STRINGARRAY)
        XCTAssertEqual(sent(Self.metaId, in: saved(template))?.stringArrayValue, [])

        template.clearValue(of: group)
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["JMeta"])
        XCTAssertNil(sent(Self.metaId, in: saved(template)))
    }

    /// Every date Done and every list pick raises its value change, the same
    /// value again included (EditMessageUtils.kt:279-322, EditMessage.java:
    /// 561-566). A changed value is the form's onChange's to raise, so no JS
    /// runs for it here and it runs once.
    func testReconfirmingTheSameDateOrRowRaisesItsValueChange() throws {
        let listId: Int32 = 9710
        // Counted in the data, as each event has a scope of its own.
        let template = try yellowCard(js: """
            function count(m) { return { data: { JMeta: String((Number(m.JMeta) || 0) + 1) } }; }
            """) { pb, root in
            var list = Ams_Protos_Template.ListField()
            list.label = "JList"; list.externalLabel = "JList"; list.externalID = listId; list.dataID = listId
            list.order = 1000 + listId; list.numericListID = 424242
            pb.formCards[root].listFields.append(list)
            pb.action.append(self.action(.jsFunction, fn: "count", event: .valueChange, dataIds: [Self.dateId, listId]))
        }
        let date = try XCTUnwrap(template.fieldWithDataId(Int(Self.dateId)) as? AMSDateField)
        date.longValue = 1_700_000_000_000
        date.confirm(1_700_000_000_000, zinData: nil)
        XCTAssertEqual(try meta(template).stringValue, "1", "Done on the value already there")
        date.confirm(1_700_000_060_000, zinData: nil)
        XCTAssertEqual(date.longValue, 1_700_000_060_000)
        XCTAssertEqual(try meta(template).stringValue, "1", "a new value is onChange's to raise")

        let list = try XCTUnwrap(template.fieldWithDataId(Int(listId)) as? AMSListField)
        var row = ListItem()
        row.items = [MessageItem(id: 1, key: "Code", type: .STRING, stringValue: "A", stringArrayValue: [], intValue: 0,
                                 intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])]
        list.confirmPick(row, in: nil, zinData: nil)
        XCTAssertEqual(try meta(template).stringValue, "1", "a new row is onChange's to raise")
        list.confirmPick(row, in: nil, zinData: nil)
        XCTAssertEqual(try meta(template).stringValue, "2", "the same row again")
    }

    /// An embedded list-card field is a data item ahead of the list cards
    /// (AMSEmbeddedListCard.java:14-17): deleting its label removes what the
    /// map holds at its dataId — the card's entries when they share it.
    func testDeletingAnEmbeddedFieldsLabelRemovesWhatIsAtItsDataId() throws {
        func timesheet(embeddedDataId: (Ams_Protos_Template.ListCard) -> Int32) throws -> (AMSTemplate, AMSListCard) {
            var pb = try fixture("3. Daily Timesheet_proto.txt")
            pb.jsFunctions += "\nfunction wipe(m) { return { data: {}, delete: ['TimesheetEmbed'] }; }"
            let listCard = try XCTUnwrap(pb.listCards.first)
            let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
            var embedded = Ams_Protos_Template.EmbeddedListCardField()
            embedded.label = "Timesheet"
            embedded.externalLabel = "TimesheetEmbed"
            embedded.externalID = 9810
            embedded.dataID = embeddedDataId(listCard)
            embedded.listCardID = listCard.externalID
            embedded.order = 9810
            pb.formCards[root].embeddedListCardFields.append(embedded)
            let parent = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
            let card = try XCTUnwrap(parent.getAllListCards().first)
            let entry = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: fixture("Timesheet Hour Entry_proto.txt").serializedData()))
            entry.parentTemplate = parent
            card.replaceEntries(with: [entry])
            return (parent, card)
        }
        let (shared, sharedCard) = try timesheet { $0.dataID }
        XCTAssertEqual(ZinJSON(template: shared).trigger(funcName: "wipe"), [sharedCard.dataId])
        XCTAssertTrue(sharedCard.templates.isEmpty)

        let (apart, apartCard) = try timesheet { _ in 9811 }
        XCTAssertEqual(ZinJSON(template: apart).trigger(funcName: "wipe"), [9811])
        XCTAssertEqual(apartCard.templates.count, 1, "nothing at the field's own dataId, nothing removed")
    }
}
