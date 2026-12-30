//
//  DynamicFieldsTests.swift
//  TranssendTests
//
//  Dynamic text fields and choice groups as Android holds them: the value
//  lives at `valueDataId` (Field.getRealDataId), is loaded, saved, sent and
//  compared there, and shares that slot with any metadata entry at the same
//  id; a dynamic group's choices are the comma-split STRING at its
//  `choicesDataId`, and it goes out as the labels picked.
//

import XCTest
import SwiftUI
import SwiftProtobuf
@testable import Transsend

@MainActor
final class DynamicFieldsTests: XCTestCase {

    // MARK: - Fixtures and builders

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

    private func textField(_ id: Int32, _ label: String, valueId: Int32? = nil, dynamic: Bool = false) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.type = .singleLine
        if dynamic { f.isDynamic = true }
        if let valueId { f.valueDataID = valueId }
        return f
    }

    private func choiceGroup(_ id: Int32, _ label: String, type: Ams_Protos_Template.ChoiceGroupField.TypeEnum = .popup,
                             choices: [String] = ["S1", "S2", "S3"], valueId: Int32? = nil,
                             choicesId: Int32? = nil) -> Ams_Protos_Template.ChoiceGroupField {
        var f = Ams_Protos_Template.ChoiceGroupField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.type = type
        f.choices = choices
        f.isDynamic = true
        if let valueId { f.valueDataID = valueId }
        if let choicesId { f.choicesDataID = choicesId }
        return f
    }

    private func rule(_ dataId: Int32, is value: String) -> Ams_Protos_Template.VisibilityConfig {
        var r = Ams_Protos_Template.VisibilityConfig.Rule()
        r.type = .value
        r.comparison = .is
        r.dataID = dataId
        r.valueType = .string
        r.stringValue = value
        var vis = Ams_Protos_Template.VisibilityConfig()
        vis.action = .show
        vis.grouping = .and
        vis.rule = [r]
        return vis
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", strings: [String] = [],
                      ints: [Int32] = []) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: strings, intValue: 0,
                    intArrayValue: ints, floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    /// The load ZinTemplateDetailView runs when a new message opens
    /// (`AMSTemplate.load`), then its root card's render, where the display
    /// defaults go in.
    private func open(_ template: AMSTemplate, items: [MessageItem]) {
        template.adoptStatus(of: nil)
        template.repopulate(mssItems: items)
        template.popolateMeta(mssItems: items)
        template.applyCreationDefaults(missingFrom: items)
        template.resolveDynamicChoiceSelections()
        if let root = template.rootCard() {
            template.onCardRendered(root, editable: template.messageEditable, zinData: nil)
        }
    }

    private func saved(_ template: AMSTemplate) -> [MessageItem] {
        let message = ZinMessage(externalId: "m", numericTemplateId: template.templateId, token: "", status: .newMessage)
        _ = message.saveItems(template: template)
        return message.items
    }

    private func items(_ id: Int32, in items: [MessageItem]) -> [MessageItem] {
        items.filter { $0.id == id }
    }

    private func type(_ text: String, into field: AMSTextField) {
        let old = field.editText
        field.editText = text
        field.controlTextChanged(from: old, to: text)
    }

    private func jsAction(_ fn: String, onValueOf dataId: Int32) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = .jsFunction
        a.jsFunctionName = fn
        var e = Ams_Protos_Template.Event()
        e.type = .valueChange
        e.sourceDataID = [dataId]
        a.event = e
        return a
    }

    // MARK: - Dynamic text: the value lives at valueDataId

    func testDynamicTextLoadsAndSavesAtValueDataId() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9601, "Dyn", valueId: 9602, dynamic: true))
        }
        let dyn = try XCTUnwrap(template.fieldWithDataId(9601) as? AMSTextField)
        XCTAssertEqual(dyn.realDataId, 9602)
        XCTAssertEqual(dyn.valueChangeDataId, 9601, "text raises its change on its own dataId (AMSUITextField.kt:473)")
        XCTAssertTrue(template.fieldWithValueId(9602) === dyn)

        open(template, items: [item(9602, .STRING, string: "stored"), item(9601, .STRING, string: "own slot")])
        XCTAssertEqual(dyn.stringValue, "stored", "read from valueDataId (AMSModel.kt:34-38)")

        type("typed", into: dyn)
        let out = saved(template)
        XCTAssertEqual(items(9602, in: out).map(\.stringValue), ["typed"], "sent at valueDataId")
        XCTAssertEqual(items(9601, in: out).map(\.stringValue), ["own slot"],
                       "the item at the field's own dataId is nobody's value and goes back as it came")
    }

    func testDynamicTextWithNoValueDataIdLivesAtMinusOne() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9603, "NoSlot", dynamic: true))
        }
        let dyn = try XCTUnwrap(template.fieldWithDataId(9603) as? AMSTextField)
        XCTAssertEqual(dyn.realDataId, -1, "Android's valueDataId default (Field.java:47)")
        dyn.stringValue = "x"
        let out = saved(template)
        XCTAssertEqual(items(-1, in: out).map(\.stringValue), ["x"])
        XCTAssertTrue(items(9603, in: out).isEmpty)
    }

    func testNonDynamicFieldIgnoresValueDataId() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9604, "Plain", valueId: 9605))
        }
        let plain = try XCTUnwrap(template.fieldWithDataId(9604))
        XCTAssertEqual(plain.realDataId, 9604)
        XCTAssertFalse(plain.valueLivesElsewhere)
    }

    // MARK: - Shared slot with metadata

    /// SelectedPlantItemModel (128) is metadata on the fixture; the field
    /// that names it as its valueDataId owns the slot.
    func testDynamicTextSharesItsSlotWithMetadata() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9606, "Model", valueId: 128, dynamic: true))
        }
        let dyn = try XCTUnwrap(template.fieldWithDataId(9606) as? AMSTextField)
        let meta = try XCTUnwrap(template.metaWithId(128))
        XCTAssertTrue(template.dynamicOwner(ofMetaDataId: 128) === dyn)

        open(template, items: [item(128, .STRING, string: "Bucket")])
        XCTAssertEqual(dyn.stringValue, "Bucket")
        XCTAssertEqual(meta.stringValue, "Bucket")

        type("Tray", into: dyn)
        XCTAssertEqual(meta.stringValue, "Tray", "the metadata follows the field's writes")

        let out = saved(template)
        XCTAssertEqual(items(128, in: out).map(\.stringValue), ["Tray"], "one item for the shared id, not two")

        let msgData = ZinJSON.msgData(for: template, zinData: nil)
        XCTAssertEqual(msgData["SelectedPlantItemModel"] as? String, "Tray", "JS sees it under the slot's owner item")
        XCTAssertNil(msgData["Model"], "and not under the dynamic field's own label (AMSJsAPI.java:389-395)")
        XCTAssertEqual(template.remoteLoadPayload()[128] as? String, "Tray")
    }

    func testJSWritesToTheSharedMetadataReachTheField() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9607, "Model", valueId: 128, dynamic: true))
            pb.jsFunctions += "\nfunction setModel(m) { return { data: { SelectedPlantItemModel: 'Forklift' } }; }"
            pb.jsFunctions += "\nfunction dropModel(m) { return { data: {}, delete: ['SelectedPlantItemModel'] }; }"
        }
        let dyn = try XCTUnwrap(template.fieldWithDataId(9607) as? AMSTextField)
        open(template, items: [])

        ZinJSON(template: template).trigger(funcName: "setModel")
        XCTAssertEqual(dyn.stringValue, "Forklift", "data[valueDataId] is what the field shows")
        XCTAssertEqual(items(128, in: saved(template)).map(\.stringValue), ["Forklift"])

        ZinJSON(template: template).trigger(funcName: "dropModel")
        XCTAssertFalse(dyn.hasValue)
        XCTAssertTrue(items(128, in: saved(template)).isEmpty)
    }

    /// The key names a metadata entry, which `toJava` types STRING
    /// (AMSMetaData.java:26-28): only a string reaches the slot, and a
    /// dynamic group sharing it reads that string as one of its labels.
    func testOnlyAStringReachesASharedSlotThroughItsMetadata() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9631, "Model", valueId: 128, dynamic: true))
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9632, "Pick", type: .multiple, valueId: 127, choicesId: 9633))
            pb.formCards[root].textFields.append(textField(9633, "Options"))
            pb.jsFunctions += "\nfunction numbers(m) { return { data: { SelectedPlantItemModel: 42, metaData10: ['B'] } }; }"
            pb.jsFunctions += "\nfunction strings(m) { return { data: { SelectedPlantItemModel: 'Forklift', metaData10: 'B' } }; }"
        }
        let dyn = try XCTUnwrap(template.fieldWithDataId(9631) as? AMSTextField)
        let pick = try XCTUnwrap(template.fieldWithDataId(9632) as? AMSChoiceGroupField)
        open(template, items: [item(128, .STRING, string: "Bucket"), item(9633, .STRING, string: "A,B")])

        ZinJSON(template: template).trigger(funcName: "numbers")
        XCTAssertEqual(dyn.stringValue, "Bucket", "a number isn't a String: nothing stored")
        XCTAssertFalse(pick.boolArrayVal.contains(true), "nor is an array")

        ZinJSON(template: template).trigger(funcName: "strings")
        XCTAssertEqual(dyn.stringValue, "Forklift")
        XCTAssertEqual(pick.boolArrayVal, [false, true], "the string is a label of the dynamic choices")
        XCTAssertEqual(items(127, in: saved(template)).first?.stringArrayValue, ["B"])
    }

    /// A conditional link reads the data map at its dataId: a STRING JS put
    /// at a dynamic field's own dataId compares there.
    func testALinkConditionReadsAStringJSPutAtADynamicFieldsOwnDataId() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9634, "Dyn", valueId: 9635, dynamic: true))
            pb.jsFunctions += "\nfunction writeDyn(m) { return { data: { Dyn: 'Yes' } }; }"
        }
        open(template, items: [])
        let isYes = AMSLinkCommandConditional(type: .card, operation: .equal, targetCardId: 2, targetTemplateId: nil,
                                              targetDataId: nil, dataId: 9634, value: "Yes")
        XCTAssertFalse(ZinSetUp.linkConditionMet(isYes, temp: template, currentCard: template.rootCard()))
        ZinJSON(template: template).trigger(funcName: "writeDyn")
        XCTAssertTrue(ZinSetUp.linkConditionMet(isYes, temp: template, currentCard: template.rootCard()))
    }

    // MARK: - JS keys on the field's own dataId

    func testJSWriteToADynamicFieldsLabelLandsAtItsOwnDataId() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9608, "Dyn", valueId: 9609, dynamic: true))
            pb.jsFunctions += "\nfunction writeDyn(m) { return { data: { Dyn: 'from js' } }; }"
            pb.jsFunctions += "\nfunction echo(m) { return { data: { Dyn: 'seen:' + m.Dyn } }; }"
            pb.jsFunctions += "\nfunction dropDyn(m) { return { data: {}, delete: ['Dyn'] }; }"
        }
        let dyn = try XCTUnwrap(template.fieldWithDataId(9608) as? AMSTextField)
        open(template, items: [])
        dyn.stringValue = "typed"
        XCTAssertNil(ZinJSON.msgData(for: template, zinData: nil)["Dyn"],
                     "nothing sits at the field's own dataId, and its value is under no item")

        ZinJSON(template: template).trigger(funcName: "writeDyn")
        XCTAssertEqual(dyn.stringValue, "typed", "a JS write to the label doesn't change the value shown")
        var out = saved(template)
        XCTAssertEqual(items(9608, in: out).map(\.stringValue), ["from js"], "it is kept at getDataId() and sent")
        XCTAssertEqual(items(9609, in: out).map(\.stringValue), ["typed"])

        ZinJSON(template: template).trigger(funcName: "echo")
        XCTAssertEqual(items(9608, in: saved(template)).map(\.stringValue), ["seen:from js"],
                       "msgData shows what is at the field's own dataId under its label")

        ZinJSON(template: template).trigger(funcName: "dropDyn")
        out = saved(template)
        XCTAssertTrue(items(9608, in: out).isEmpty, "delete removes data[dataId]")
        XCTAssertEqual(items(9609, in: out).map(\.stringValue), ["typed"], "and leaves the value alone")
    }

    /// A dynamic field whose own dataId is a metadata entry's (metaData10,
    /// 127): Android's `data.put(getDataId())` is that metadata's slot.
    func testJSWriteToADynamicLabelWhoseOwnIdIsMetadataWritesTheMetadata() throws {
        let template = try yellowCard { pb, root in
            var dyn = textField(9629, "Dyn", valueId: 9630, dynamic: true)
            dyn.dataID = 127
            pb.formCards[root].textFields.append(dyn)
            pb.jsFunctions += "\nfunction writeDyn(m) { return { data: { Dyn: 'from js' } }; }"
        }
        open(template, items: [])
        ZinJSON(template: template).trigger(funcName: "writeDyn")
        XCTAssertEqual(template.metaWithId(127)?.stringValue, "from js")
        let out = saved(template)
        XCTAssertEqual(items(127, in: out).map(\.stringValue), ["from js"], "one item at the id")
        XCTAssertEqual(items(127, in: out).first?.key, "metaData10")
    }

    // MARK: - Rules and events

    func testAVisibilityRuleOnValueDataIdSeesTheDynamicValue() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].textFields.append(textField(9610, "Dyn", valueId: 9611, dynamic: true))
            var onValue = textField(9612, "OnValue")
            onValue.visibility = rule(9611, is: "show")
            var onOwnId = textField(9613, "OnOwnId")
            onOwnId.visibility = rule(9610, is: "show")
            pb.formCards[root].textFields.append(onValue)
            pb.formCards[root].textFields.append(onOwnId)
        }
        let dyn = try XCTUnwrap(template.fieldWithDataId(9610) as? AMSTextField)
        let onValue = try XCTUnwrap(template.fieldWithDataId(9612))
        let onOwnId = try XCTUnwrap(template.fieldWithDataId(9613))
        open(template, items: [])
        XCTAssertFalse(onValue.getVisibility())

        type("show", into: dyn)
        XCTAssertTrue(onValue.getVisibility(), "data[9611] is the dynamic field's value")
        XCTAssertFalse(onOwnId.getVisibility(), "data[9610] holds nothing")
    }

    func testChoiceGroupRaisesOnValueDataIdAndHideClearRaisesThereToo() throws {
        let template = try yellowCard { pb, root in
            var gate = textField(9614, "Gate")
            gate.order = 1
            pb.formCards[root].textFields.append(gate)
            var dyn = textField(9615, "Dyn", valueId: 9616, dynamic: true)
            dyn.visibility = rule(9614, is: "open")
            dyn.visibility.clearValueOnHide_p = true
            pb.formCards[root].textFields.append(dyn)
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9617, "Pick", valueId: 9618))
            pb.formCards[root].textFields.append(textField(9619, "Runs"))
            pb.jsFunctions += "\nfunction countRuns(m) { return { data: { Runs: String(Number(m.Runs || 0) + 1) } }; }"
            pb.action.append(jsAction("countRuns", onValueOf: 9616))
        }
        let pick = try XCTUnwrap(template.fieldWithDataId(9617) as? AMSChoiceGroupField)
        XCTAssertEqual(pick.valueChangeDataId, 9618, "a choice group raises on realDataId (AMSUIChoiceGroup.kt:284)")

        let gate = try XCTUnwrap(template.fieldWithDataId(9614) as? AMSTextField)
        let dyn = try XCTUnwrap(template.fieldWithDataId(9615) as? AMSTextField)
        let runs = try XCTUnwrap(template.fieldWithDataId(9619) as? AMSTextField)
        open(template, items: [])
        type("open", into: gate)
        template.onJSuserEdit(dataId: 9614)
        type("value", into: dyn)
        template.onJSuserEdit(dataId: dyn.valueChangeDataId)
        XCTAssertFalse(runs.hasValue, "typing raises on the dataId, which nothing listens on here")

        type("shut", into: gate)
        template.onJSuserEdit(dataId: 9614)
        XCTAssertFalse(dyn.hasValue, "cleared on hide")
        XCTAssertEqual(runs.stringValue, "1", "the hide's change is raised on realDataId (AMSUI.kt:337-351)")
        // What the dynamic field's view then reports is code's own write.
        template.onJSvalue(dataId: dyn.valueChangeDataId)
        XCTAssertEqual(runs.stringValue, "1")
    }

    // MARK: - Dynamic choices

    /// Choices from the STRING at choicesDataId: a text field on the card.
    private func dynamicChoices(type: Ams_Protos_Template.ChoiceGroupField.TypeEnum = .popup) throws -> (AMSTemplate, AMSChoiceGroupField, AMSTextField) {
        let template = try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9620, "Pick", type: type, valueId: 9621, choicesId: 9622))
            pb.formCards[root].textFields.append(textField(9622, "Options"))
        }
        let pick = try XCTUnwrap(template.fieldWithDataId(9620) as? AMSChoiceGroupField)
        let options = try XCTUnwrap(template.fieldWithDataId(9622) as? AMSTextField)
        return (template, pick, options)
    }

    func testDynamicChoicesAreTheSplitStringDroppingEmptyTokensWithoutTrimming() throws {
        let (template, pick, options) = try dynamicChoices()
        options.stringValue = "A,,B"
        XCTAssertEqual(pick.currentChoices(in: template), ["A", "B"])
        options.stringValue = ",A, B ,"
        XCTAssertEqual(pick.currentChoices(in: template), ["A", " B "], "StringUtils.split doesn't trim")
        options.clearStoredValue()
        XCTAssertEqual(pick.currentChoices(in: template), [], "nothing at choicesDataId: no choices")
        XCTAssertEqual(pick.choices, ["S1", "S2", "S3"], "the template's own stay for JS and links")
    }

    func testDynamicChoicesFromMetadataAndOfTheWrongType() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9623, "Pick", valueId: 9624, choicesId: 122))
        }
        let pick = try XCTUnwrap(template.fieldWithDataId(9623) as? AMSChoiceGroupField)
        open(template, items: [item(122, .STRING, string: "Red,Green")])
        XCTAssertEqual(pick.currentChoices(in: template), ["Red", "Green"])

        open(template, items: [item(122, .INTARRAY, ints: [1, 2])])
        XCTAssertEqual(pick.currentChoices(in: template), [], "not a STRING: EMPTY_CHOICES (AMSChoiceGroup.java:63-64)")
    }

    func testADynamicGroupSendsTheLabelsPickedAsAStringArray() throws {
        let (template, pick, options) = try dynamicChoices(type: .multiple)
        open(template, items: [])
        options.stringValue = "A,,B"
        pick.select([0, 1], choiceCount: 2)

        let out = saved(template)
        XCTAssertEqual(items(9621, in: out).map(\.type), [.STRINGARRAY])
        XCTAssertEqual(items(9621, in: out).first?.stringArrayValue, ["A", "B"],
                       "every label picked, from the choices shown (Android sends only S1, the template's first)")
        XCTAssertTrue(items(9620, in: out).isEmpty)

        pick.select([], choiceCount: 2)
        XCTAssertEqual(items(9621, in: saved(template)).map(\.stringArrayValue), [[]],
                       "nothing picked is still an entry: an empty STRING_LIST (AMSIO.java:1703-1708)")
        template.clearValue(of: pick)
        XCTAssertTrue(items(9621, in: saved(template)).isEmpty, "no entry, nothing sent")
    }

    func testADynamicGroupLoadsLabelsAgainstChoicesLoadedAfterIt() throws {
        // The choice group precedes its choices' field in card order, so its
        // item is read before the choices exist.
        let (template, pick, _) = try dynamicChoices()
        open(template, items: [item(9621, .STRINGARRAY, strings: ["B"]), item(9622, .STRING, string: "A,B,C")])
        XCTAssertEqual(pick.singleValue, 1, "STRING_LIST → index of the dynamic list (AMSModel.kt:58-68)")
        XCTAssertEqual(items(9621, in: saved(template)).first?.stringArrayValue, ["B"])

        open(template, items: [item(9621, .STRING, string: "C"), item(9622, .STRING, string: "A,B,C")])
        XCTAssertEqual(pick.singleValue, 2, "a STRING is one label (AMSModel.kt:69-77)")

        open(template, items: [item(9621, .INTARRAY, ints: [0]), item(9622, .STRING, string: "A,B,C")])
        XCTAssertEqual(pick.singleValue, 0, "an INT_LIST is already indices")

        open(template, items: [item(9621, .STRING, string: "Z"), item(9622, .STRING, string: "A,B,C")])
        XCTAssertEqual(pick.singleValue, 0, "a label not offered selects nothing, and the popup then takes its first choice")
    }

    func testAnUnresolvedDynamicValueGoesBackAsAndroidSendsIt() throws {
        let (template, _, _) = try dynamicChoices()
        template.repopulate(mssItems: [item(9621, .STRING, string: "B")])
        XCTAssertEqual(items(9621, in: saved(template)).first?.stringArrayValue, ["B"], "a STRING goes as a one-item list")
        template.repopulate(mssItems: [item(9621, .INTARRAY, ints: [1, 0]), item(9622, .STRING, string: "A,B,C")])
        XCTAssertEqual(items(9621, in: saved(template)).first?.stringArrayValue, ["B"],
                       "an INT_LIST as the label it indexes, one for a popup")
    }

    func testARemoteLoadResolvesLabelsAgainstChoicesInTheSameRecord() throws {
        let (template, pick, _) = try dynamicChoices(type: .multiple)
        open(template, items: [])
        let record = TranssendDictionary()
        record[9621] = ["Y", "X"]
        record[9622] = "X,Y"
        template.mergeRemoteData(record)
        XCTAssertEqual(pick.boolArrayVal, [true, true])
        // In the record's order, as Android's conversion adds each label's
        // index (AMSModel.kt:58-68), and sent back so.
        XCTAssertEqual(ZinSetUp.selectedIndices(of: pick), [1, 0])
        XCTAssertEqual(pick.currentLabels(for: ZinSetUp.selectedIndices(of: pick).map { Int($0) }, in: template), ["Y", "X"])
        XCTAssertEqual(items(9621, in: saved(template)).first?.stringArrayValue, ["Y", "X"])
    }

    func testAVisibilityRuleOnADynamicGroupsValueDataIdSeesItsSelection() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9625, "Pick", valueId: 9626, choicesId: 9627))
            pb.formCards[root].textFields.append(textField(9627, "Options"))
            var shown = textField(9628, "Shown")
            var r = Ams_Protos_Template.VisibilityConfig.Rule()
            r.type = .value; r.comparison = .contains; r.dataID = 9626
            r.valueType = .intList; r.intListValue = [1]
            shown.visibility.action = .show
            shown.visibility.grouping = .and
            shown.visibility.rule = [r]
            pb.formCards[root].textFields.append(shown)
        }
        let pick = try XCTUnwrap(template.fieldWithDataId(9625) as? AMSChoiceGroupField)
        let shown = try XCTUnwrap(template.fieldWithDataId(9628))
        open(template, items: [item(9627, .STRING, string: "A,B")])
        XCTAssertFalse(shown.getVisibility())
        pick.singleValue = 1
        XCTAssertTrue(shown.getVisibility())
    }

    /// Android adds index 0 to a popup with nothing selected whatever it
    /// offers (AMSUIChoiceGroup.kt:33-36), so choices that arrive later —
    /// JS filling them on create — show with the first one picked.
    func testADynamicPopupTakesItsFirstChoiceEvenBeforeItHasAny() throws {
        let (template, pick, options) = try dynamicChoices()
        open(template, items: [])
        XCTAssertEqual(pick.singleValue, 0)
        XCTAssertEqual(items(9621, in: saved(template)).map(\.stringArrayValue), [[]],
                       "an index past the choices offered sends no label, in the list its entry still makes")

        options.stringValue = "A,B"
        XCTAssertEqual(items(9621, in: saved(template)).first?.stringArrayValue, ["A"])
    }

    /// `showAsSwitch()` is the template's own two choices
    /// (AMSChoiceGroup.java:94-96): three of them is a radio group with no
    /// default, static or dynamic; a dynamic list of one — where Android's
    /// switch crashes indexing choices[1] — takes none either.
    func testTheSwitchDefaultCountsTheTemplatesOwnChoices() throws {
        let template = try yellowCard { pb, root in
            var two = choiceGroup(9640, "Two", type: .exclusive, choices: ["On", "Off"], valueId: 9641, choicesId: 9642)
            two.showAsSwitch = true
            var three = choiceGroup(9643, "Three", type: .exclusive, choices: ["A", "B", "C"], valueId: 9644, choicesId: 9642)
            three.showAsSwitch = true
            var lone = choiceGroup(9645, "Lone", type: .exclusive, choices: ["On", "Off"], valueId: 9646, choicesId: 9647)
            lone.showAsSwitch = true
            var staticThree = choiceGroup(9648, "StaticThree", type: .exclusive, choices: ["A", "B", "C"])
            staticThree.isDynamic = false
            staticThree.showAsSwitch = true
            var staticTwo = choiceGroup(9649, "StaticTwo", type: .exclusive, choices: ["Yes", "No"])
            staticTwo.isDynamic = false
            staticTwo.showAsSwitch = true
            pb.formCards[root].choiceGroupFields += [two, three, lone, staticThree, staticTwo]
            pb.formCards[root].textFields.append(textField(9642, "Options"))
            pb.formCards[root].textFields.append(textField(9647, "LoneOptions"))
        }
        func group(_ id: Int) throws -> AMSChoiceGroupField { try XCTUnwrap(template.fieldWithDataId(id) as? AMSChoiceGroupField) }
        open(template, items: [item(9642, .STRING, string: "X,Y,Z"), item(9647, .STRING, string: "Only")])
        XCTAssertEqual(try group(9640).singleValue, 1, "two template choices: a switch, defaulted off")
        XCTAssertEqual(try group(9643).singleValue, -1, "three template choices: no switch")
        XCTAssertEqual(try group(9645).singleValue, -1, "one dynamic choice: no second to default to")
        XCTAssertEqual(try group(9648).singleValue, -1)
        XCTAssertEqual(try group(9649).singleValue, 1)
    }

    func testMultipleSlotsFollowTheDynamicChoiceCount() throws {
        let (template, pick, options) = try dynamicChoices(type: .multiple)
        open(template, items: [])
        options.stringValue = "A,B,C"
        XCTAssertTrue(pick.fitSelections(toChoiceCount: pick.currentChoices(in: template).count))
        XCTAssertEqual(pick.boolArrayVal.count, 3)
        pick.boolArrayVal = [false, false, true]
        options.stringValue = "A"
        pick.fitSelections(toChoiceCount: pick.currentChoices(in: template).count)
        XCTAssertEqual(pick.boolArrayVal, [false])
        XCTAssertFalse(pick.hasValidValue(), "a choice no longer offered is no longer picked")
    }

    // MARK: - No choices (#111)

    func testAGroupWithNoChoicesRenders() throws {
        let (template, pick, _) = try dynamicChoices(type: .exclusive)
        open(template, items: [])
        XCTAssertTrue(pick.currentChoices(in: template).isEmpty)
        XCTAssertEqual(SystemEnums.DefaultStrings.NoChoicesAvailable, "No choices available.")

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Form { ZinChoiceGroupFieldView(choiceGroup: pick) }
            .environment(ZinData()))
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        window.isHidden = true
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }
}
