//
//  TranssendTests.swift
//  TranssendTests
//
//  Created on 9/10/25.
//

import XCTest
import SwiftProtobuf
@testable import Transsend

final class TranssendTests: XCTestCase {

    // MARK: - List identity typing

    /// A list field must carry the list's own identity *type* onto the wire.
    ///
    /// The server joins a submitted value back to the list row with a typed
    /// comparison, so an integer-keyed list sent as STRING "11769" resolves to
    /// nothing even though the digits are right. Android types it from
    /// `AMSList.getIdClass()`; these cover the same rule here.

    private func makeList(identityClassType: IdentityClassType,
                          identityField: String = "Code") -> ZinList {
        return ZinList(externalId: "list-1",
                       externalNumericId: 1,
                       name: "Test List",
                       noSelectionMessage: "",
                       template: nil,
                       identityClassType: identityClassType,
                       identityFieldId: 0,
                       identityField: identityField,
                       serverFilterFieldId: 0,
                       sourceSummaryTemplate: "",
                       sourceItemLabelTemplate: "",
                       indexFieldID: 0)
    }

    private func row(key: String, value: String) -> [MessageItem] {
        return [MessageItem(id: 1, key: key, type: .STRING, stringValue: value,
                            stringArrayValue: [], intValue: 0, intArrayValue: [],
                            floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])]
    }

    /// PlantCode / JobNo / JobSchedule: integer-keyed, must go out as INT.
    func testIntegerKeyedListYieldsIntIdentity() {
        let list = makeList(identityClassType: .INT)
        let typed = list.typedIdentity(items: row(key: "Code", value: "11769"))

        XCTAssertEqual(typed.value, "11769")
        XCTAssertEqual(typed.intValue, 11769,
                       "An integer-keyed list must supply an Int32 so the item is sent as INT")
    }

    /// JobZone: genuinely string-keyed, must stay a STRING even though the
    /// value happens to be all digits. This is the case that proves the client
    /// reads the list definition rather than guessing from the characters.
    func testStringKeyedListStaysStringEvenWhenNumeric() {
        let list = makeList(identityClassType: .STRING)
        let typed = list.typedIdentity(items: row(key: "Code", value: "1196"))

        XCTAssertEqual(typed.value, "1196")
        XCTAssertNil(typed.intValue,
                     "A string-keyed list must stay STRING even when its value looks numeric")
    }

    /// An integer-keyed list whose value can't be an Int32 falls back to a
    /// string rather than being dropped — the wire's intValue is 32-bit, as is
    /// Android's Integer.
    func testIntegerKeyedListFallsBackWhenValueDoesNotFit() {
        let list = makeList(identityClassType: .INT)

        let tooBig = list.typedIdentity(items: row(key: "Code", value: "99999999999"))
        XCTAssertEqual(tooBig.value, "99999999999")
        XCTAssertNil(tooBig.intValue, "A value beyond Int32 must fall back to STRING, not be dropped")

        let notNumeric = list.typedIdentity(items: row(key: "Code", value: "ABC123"))
        XCTAssertEqual(notNumeric.value, "ABC123")
        XCTAssertNil(notNumeric.intValue, "A non-numeric value must fall back to STRING")
    }

    /// An unknown identity class behaves as a string, which is the safe default
    /// for a list the server hasn't classified.
    func testUnknownIdentityClassIsTreatedAsString() {
        let list = makeList(identityClassType: .UNKNOWN)
        XCTAssertNil(list.typedIdentity(items: row(key: "Code", value: "11769")).intValue)
    }

    /// The identity is resolved by the list's identity field, not by taking the
    /// first column — and the typing must follow that same resolved value.
    func testIdentityIsResolvedByIdentityFieldBeforeTyping() {
        let list = makeList(identityClassType: .INT, identityField: "PlantCode")
        let items = [
            MessageItem(id: 1, key: "Description", type: .STRING, stringValue: "Excavator",
                        stringArrayValue: [], intValue: 0, intArrayValue: [],
                        floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: []),
            MessageItem(id: 2, key: "PlantCode", type: .STRING, stringValue: "11769",
                        stringArrayValue: [], intValue: 0, intArrayValue: [],
                        floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        ]

        let typed = list.typedIdentity(items: items)
        XCTAssertEqual(typed.value, "11769", "Identity must come from the identity field, not the first column")
        XCTAssertEqual(typed.intValue, 11769)
    }
}

// MARK: - Clear / reset on hide

/// Drives the real "1.1 Pre Start Check- Yellow Card" template (the text-format
/// dump in TranssendTests/Fixtures) through the JS → metadata → visibility
/// chain, the way Android's `handleVisibilityChange` behaves.
@MainActor
final class ClearValueOnHideTests: XCTestCase {

    private func loadYellowCard() throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        let pb = try Ams_Protos_Template(textFormatString: text, options: opts)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    /// The Yellow Card has no popup or switch groups, so graft two onto its
    /// root card, both shown only while SelectedPlantItemModel is "Bucket".
    private func loadYellowCardWithChoiceGroups() throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: text, options: opts)

        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value
        rule.comparison = .is
        rule.dataID = 128
        rule.valueType = .string
        rule.stringValue = "Bucket"
        var vis = Ams_Protos_Template.VisibilityConfig()
        vis.action = .show
        vis.grouping = .or
        vis.rule = [rule]

        var popup = Ams_Protos_Template.ChoiceGroupField()
        popup.label = "Popup"; popup.externalLabel = "TestPopup"
        popup.externalID = 9001; popup.dataID = 9001; popup.order = 900
        popup.type = .popup
        popup.choices = ["First", "Second"]
        popup.visibility = vis

        var toggle = Ams_Protos_Template.ChoiceGroupField()
        toggle.label = "Switch"; toggle.externalLabel = "TestSwitch"
        toggle.externalID = 9002; toggle.dataID = 9002; toggle.order = 901
        toggle.type = .exclusive
        toggle.showAsSwitch = true
        toggle.choices = ["Yes", "No"]
        toggle.visibility = vis

        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        pb.formCards[root].choiceGroupFields.append(popup)
        pb.formCards[root].choiceGroupFields.append(toggle)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private func row(_ columns: [(Int32, String, String)]) -> ListItem {
        var item = ListItem()
        item.items = columns.map { (id, key, value) in
            MessageItem(id: id, key: key, type: .STRING, stringValue: value,
                        stringArrayValue: [], intValue: 0, intArrayValue: [],
                        floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        }
        return item
    }

    /// Meter reading (13) hides for a bucket and has clearValueOnHide, so the
    /// typed value must go, not just the field.
    func testMeterReadingClearsWhenPlantModelHidesIt() throws {
        let template = try loadYellowCard()
        template.primeVisibilityState()
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        let plant = try XCTUnwrap(template.fieldWithDataId(28) as? AMSListField)

        XCTAssertTrue(meter.getVisibility())
        meter.stringValue = "1234"

        plant.listItm = row([(6, "Model", "Bucket")])
        template.onJSvalue(dataId: 28)

        XCTAssertEqual(template.metaWithId(128)?.stringValue, "Bucket", "JS should have set SelectedPlantItemModel")
        XCTAssertFalse(meter.getVisibility())
        XCTAssertEqual(meter.stringValue, "", "hidden field with clearValueOnHide must drop its value")
    }

    /// Job Schedule (206) shows only while ViewJobSchedule is "Y" and clears on
    /// hide; switching to a job without schedules must not ship the old one.
    func testJobScheduleClearsWhenJobStopsShowingSchedules() throws {
        let template = try loadYellowCard()
        template.primeVisibilityState()
        let job = try XCTUnwrap(template.fieldWithDataId(3) as? AMSListField)
        let schedule = try XCTUnwrap(template.fieldWithDataId(206) as? AMSListField)

        job.listItm = row([(2, "JobNumber", "17014"), (10, "ViewJobSchedules", "Y"), (9, "ViewJobZones", "N")])
        template.onJSvalue(dataId: 3)
        XCTAssertTrue(schedule.getVisibility())
        schedule.listItm = row([(5, "Combo", "CF CUT TO FILL")])

        job.listItm = row([(2, "JobNumber", "20021"), (10, "ViewJobSchedules", "N"), (9, "ViewJobZones", "N")])
        template.onJSvalue(dataId: 3)

        XCTAssertFalse(schedule.getVisibility())
        XCTAssertNil(schedule.listItm, "stale schedule from the previous job must be cleared")
    }

    /// Only a *transition* to hidden clears. A field that is already hidden
    /// when the message loads keeps its value (Android primes the same way).
    func testAlreadyHiddenValueSurvivesPriming() throws {
        let template = try loadYellowCard()
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        template.metaWithId(128)?.stringValue = "Bucket"
        meter.stringValue = "1234"
        template.primeVisibilityState()

        template.reconcileVisibility()

        XCTAssertEqual(meter.stringValue, "1234")
    }

    /// Job Zone (98) has clearValueOnHide false, so hiding it leaves the value
    /// in place, exactly as Android does.
    func testFieldWithoutClearFlagKeepsValueWhenHidden() throws {
        let template = try loadYellowCard()
        template.primeVisibilityState()
        let job = try XCTUnwrap(template.fieldWithDataId(3) as? AMSListField)
        let zone = try XCTUnwrap(template.fieldWithDataId(98) as? AMSListField)

        job.listItm = row([(2, "JobNumber", "17014"), (9, "ViewJobZones", "Y"), (10, "ViewJobSchedules", "N")])
        template.onJSvalue(dataId: 3)
        XCTAssertTrue(zone.getVisibility())
        zone.listItm = row([(3, "ProjectZone", "404")])

        job.listItm = nil
        template.onJSvalue(dataId: 3)

        XCTAssertFalse(zone.getVisibility())
        XCTAssertNotNil(zone.listItm)
    }

    // MARK: default on visible (Android setDefaultValueOnVisible)

    /// A popup takes its first choice and a switch its "off" side the moment
    /// they come into view — here by the plant model changing to Bucket.
    func testPopupAndSwitchTakeDefaultsWhenTheyBecomeVisible() throws {
        let template = try loadYellowCardWithChoiceGroups()
        template.primeVisibilityState()
        let popup = try XCTUnwrap(template.fieldWithDataId(9001) as? AMSChoiceGroupField)
        let toggle = try XCTUnwrap(template.fieldWithDataId(9002) as? AMSChoiceGroupField)
        let plant = try XCTUnwrap(template.fieldWithDataId(28) as? AMSListField)

        XCTAssertFalse(popup.getVisibility())
        XCTAssertEqual(popup.singleValue, -1, "hidden popup must not be defaulted")
        XCTAssertEqual(toggle.singleValue, -1)

        plant.listItm = row([(6, "Model", "Bucket")])
        template.onJSvalue(dataId: 28)

        XCTAssertTrue(popup.getVisibility())
        XCTAssertEqual(popup.singleValue, 0, "popup defaults to first choice on show")
        XCTAssertEqual(toggle.singleValue, 1, "switch defaults to the second (off) choice on show")
    }

    /// The same defaults apply when the card is built with the field already
    /// visible, and a selection the user already made is left alone.
    /// Priming alone only records visibility.
    func testVisibleChoiceGroupsDefaultOnRenderButKeepExistingSelection() throws {
        let template = try loadYellowCardWithChoiceGroups()
        let popup = try XCTUnwrap(template.fieldWithDataId(9001) as? AMSChoiceGroupField)
        let toggle = try XCTUnwrap(template.fieldWithDataId(9002) as? AMSChoiceGroupField)
        template.metaWithId(128)?.stringValue = "Bucket"
        toggle.singleValue = 0

        template.primeVisibilityState()
        XCTAssertEqual(popup.singleValue, -1, "priming puts nothing")

        template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: true, zinData: nil)
        XCTAssertEqual(popup.singleValue, 0)
        XCTAssertEqual(toggle.singleValue, 0, "an existing selection is not overwritten")
    }

    /// Hide then show again: the popup was not cleared on hide (no flag), so it
    /// keeps its value; the switch likewise. Neither is reset to a default.
    func testReshowDoesNotOverrideRetainedSelection() throws {
        let template = try loadYellowCardWithChoiceGroups()
        template.primeVisibilityState()
        let popup = try XCTUnwrap(template.fieldWithDataId(9001) as? AMSChoiceGroupField)
        let plant = try XCTUnwrap(template.fieldWithDataId(28) as? AMSListField)

        plant.listItm = row([(6, "Model", "Bucket")])
        template.onJSvalue(dataId: 28)
        popup.singleValue = 1

        plant.listItm = row([(6, "Model", "Excav20")])
        template.onJSvalue(dataId: 28)
        XCTAssertFalse(popup.getVisibility())

        plant.listItm = row([(6, "Model", "Bucket")])
        template.onJSvalue(dataId: 28)
        XCTAssertTrue(popup.getVisibility())
        XCTAssertEqual(popup.singleValue, 1)
    }

    // MARK: JS re-entry (Android never feeds "js result change" back into JS)

    /// Graft a script that appends "!" to the meter reading every time the
    /// meter reading changes. Android runs it once per user edit; without a
    /// guard iOS would run it again for its own write, and so on.
    func testJSWriteToListenedFieldDoesNotRetrigger() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: text, options: opts)
        pb.jsFunctions += "\nfunction meterEcho(msgData) { var d = {}; d['MeterStart'] = (msgData.MeterStart || '') + '!'; return { data: d }; }"
        var action = Ams_Protos_Template.Action()
        action.type = .jsFunction
        action.jsFunctionName = "meterEcho"
        var event = Ams_Protos_Template.Event()
        event.type = .valueChange
        event.sourceDataID = [13]
        action.event = event
        pb.action.append(action)
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.primeVisibilityState()
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)

        // User types "7"; the view reports it.
        meter.stringValue = "7"
        template.onJSvalue(dataId: 13)
        XCTAssertEqual(meter.stringValue, "7!")

        // The view now reports the JS write itself. That must not run JS again.
        template.onJSvalue(dataId: 13)
        XCTAssertEqual(meter.stringValue, "7!", "JS-originated change was fed back into JS")

        // A later genuine edit runs it once more.
        meter.stringValue = "8"
        template.onJSvalue(dataId: 13)
        XCTAssertEqual(meter.stringValue, "8!")
    }

    // MARK: JS parity with Android AMSJsAPI

    /// Decode the fixture, letting a test add script and actions before the
    /// domain template is built.
    private func yellowCard(mutating: (inout Ams_Protos_Template) -> Void) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: text, options: opts)
        mutating(&pb)
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.primeVisibilityState()
        return template
    }

    private func action(_ type: Ams_Protos_Template.Action.TypeEnum, fn: String? = nil, target: Int32? = nil,
                        event: Ams_Protos_Template.Event.TypeEnum, dataIds: [Int32] = [], cardIds: [Int32] = [],
                        name: String? = nil) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = type
        if let fn { a.jsFunctionName = fn }
        if let target { a.targetDataID = target }
        var e = Ams_Protos_Template.Event()
        e.type = event
        e.sourceDataID = dataIds
        e.sourceCardID = cardIds
        if let name { e.sourceEventName = name }
        a.event = e
        return a
    }

    /// Android passes a date as a JS `Date` (`cxt.newObject(scope, "Date", ms)`)
    /// and converts a returned Date with `jsToJava(Date.class)`.
    func testDatesCrossTheBridgeAsJSDateObjects() throws {
        let template = try yellowCard { pb in
            pb.jsFunctions += "\nfunction dateProbe(m) { var d = {}; d['MeterStart'] = (m.U_Date instanceof Date) ? String(m.U_Date.getUTCFullYear()) : 'nodate'; d['HubboReading'] = m.U_Date ? 'set' : 'unset'; return { data: d }; }"
            pb.jsFunctions += "\nfunction dateWrite(m) { return { data: { U_Date: new Date(Date.UTC(2020, 0, 2)) } }; }"
            pb.action.append(action(.jsFunction, fn: "dateProbe", event: .valueChange, dataIds: [1]))
            pb.action.append(action(.jsFunction, fn: "dateWrite", event: .named, name: "writeDate"))
        }
        let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        let hubbo = try XCTUnwrap(template.fieldWithExLabel(exLabel: "HubboReading") as? AMSTextField)

        // Unset date is absent from msgData, so it reads falsy.
        date.clearStoredValue()
        template.onJSvalue(dataId: 1)
        XCTAssertEqual(meter.stringValue, "nodate")
        XCTAssertEqual(hubbo.stringValue, "unset")

        date.longValue = 1_709_600_000_000   // 2024-03-05 UTC
        template.onJSvalue(dataId: 1)
        XCTAssertEqual(meter.stringValue, "2024")
        XCTAssertEqual(hubbo.stringValue, "set")

        template.onJSnamed(eventName: "writeDate")
        XCTAssertEqual(date.longValue, 1_577_923_200_000)
    }

    /// `merge` is honoured when `data` is null; `delete` removes the value.
    func testMergeFallbackAndDeleteRemoveValue() throws {
        let template = try yellowCard { pb in
            pb.jsFunctions += "\nfunction mergeIt(m) { return { data: null, merge: { MeterStart: 'merged' } }; }"
            pb.jsFunctions += "\nfunction dropIt(m) { return { delete: ['MeterStart'] }; }"
            pb.action.append(action(.jsFunction, fn: "mergeIt", event: .named, name: "merge"))
            pb.action.append(action(.jsFunction, fn: "dropIt", event: .named, name: "drop"))
        }
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        template.onJSnamed(eventName: "merge")
        XCTAssertEqual(meter.stringValue, "merged")
        template.onJSnamed(eventName: "drop")
        XCTAssertEqual(meter.stringValue, "")
    }

    /// Android `JsResult.valid` defaults to false: a validation script that
    /// returns no boolean `valid` fails, and `errorMessage` is read only then.
    func testValidationDefaultsToInvalidLikeAndroid() throws {
        let failing = try yellowCard { pb in
            pb.jsValidationFunction = "function performValidation(m) { return { errorMessage: 'ignored when valid absent?' }; }"
        }
        let (valid, message) = ZinJSON(template: failing).validate()
        XCTAssertFalse(valid)
        XCTAssertEqual(message, "ignored when valid absent?")

        let passing = try yellowCard { pb in
            pb.jsValidationFunction = "function performValidation(m) { return { valid: true, errorMessage: 'never shown' }; }"
        }
        XCTAssertEqual(ZinJSON(template: passing).validate().0, true)
        XCTAssertEqual(ZinJSON(template: passing).validate().1, "")
    }

    /// A button field with Action.EVENT raises its named event (AMSUIButtonField.kt:38).
    func testButtonFieldEventNameIsParsedAndRunsNamedJS() throws {
        let template = try yellowCard { pb in
            var button = Ams_Protos_Template.ButtonField()
            button.label = "Ping"; button.externalID = 9100; button.order = 950
            button.action = .event; button.eventName = " ping "
            let root = pb.formCards.firstIndex(where: { $0.root })!
            pb.formCards[root].buttonFields.append(button)
            pb.jsFunctions += "\nfunction onPing(m) { return { data: { MeterStart: 'pinged' } }; }"
            pb.action.append(action(.jsFunction, fn: "onPing", event: .named, name: "ping"))
        }
        let button = try XCTUnwrap(template.getAllFields().first { $0.fieldId == 9100 } as? AMSButtonField)
        XCTAssertEqual(button.firesNamedEvent, "ping", "event name is trimmed like Android")
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        template.onJSnamed(eventName: try XCTUnwrap(button.firesNamedEvent))
        XCTAssertEqual(meter.stringValue, "pinged")
    }

    /// Android keys actions on (event type, source): a REMOTE_LOAD listener
    /// must not fire on a plain value change, and NAVIGATION registers as
    /// LINK per dataId and TAB per cardId.
    func testEventTypeFilteringMatchesAndroidRegistration() throws {
        let template = try yellowCard { pb in
            pb.jsFunctions += "\nfunction onRemote(m) { return { data: { MeterStart: 'remote' } }; }"
            pb.jsFunctions += "\nfunction onTab(m) { return { data: { MeterStart: 'tab' } }; }"
            pb.jsFunctions += "\nfunction onLink(m) { return { data: { MeterStart: 'link' } }; }"
            pb.jsFunctions += "\nfunction onCreate(m) { return { data: { MeterStart: 'created' } }; }"
            pb.action.append(action(.jsFunction, fn: "onRemote", event: .remoteLoad, dataIds: [13]))
            pb.action.append(action(.jsFunction, fn: "onTab", event: .navigation, cardIds: [1]))
            pb.action.append(action(.jsFunction, fn: "onLink", event: .navigation, dataIds: [13]))
            pb.action.append(action(.jsFunction, fn: "onCreate", event: .createMessage))
        }
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)

        meter.stringValue = "typed"
        template.onJSvalue(dataId: 13)
        XCTAssertEqual(meter.stringValue, "typed", "remote-load listener fired on a value change")

        template.onJSremoteLoad(dataId: 13)
        XCTAssertEqual(meter.stringValue, "remote")

        template.onJScard(cardId: 1)
        XCTAssertEqual(meter.stringValue, "tab")

        template.onJSlink(dataId: 13)
        XCTAssertEqual(meter.stringValue, "link")

        template.onJSlink(dataId: 99)
        XCTAssertEqual(meter.stringValue, "link", "a link on another dataId must not fire it")

        template.onJSevent(.create)
        XCTAssertEqual(meter.stringValue, "created")
    }

    /// RESTORE_DEFAULT puts the template default back and raises a value
    /// change for the target (Android ResetDefaultDataResult).
    func testRestoreDefaultActionRestoresAndNotifies() throws {
        let template = try yellowCard { pb in
            // Both clients read defaults from messageDefaultData (Android
            // AMSTemplate.java:176); the text dump doesn't carry it, so add
            // the "0" the fixture's defaultData block declares for 44.
            var item = Ams_Protos_Data.Item()
            item.id = 44
            item.key = "TransmissionOilAdded"
            var value = Ams_Protos_Data.Value()
            value.type = .string
            value.stringValue = "0"
            item.value = value
            var data = Ams_Protos_Data()
            data.items = [item]
            pb.messageDefaultData = data
            pb.action.append(action(.restoreDefault, target: 44, event: .named, name: "reset"))
            pb.jsFunctions += "\nfunction onTrans(m) { return { data: { MeterStart: 'trans=' + m.TransmissionOilAdded } }; }"
            pb.action.append(action(.jsFunction, fn: "onTrans", event: .valueChange, dataIds: [44]))
        }
        let trans = try XCTUnwrap(template.fieldWithDataId(44) as? AMSTextField)
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        template.applyDefaultData()
        XCTAssertEqual(trans.stringValue, "0")

        trans.stringValue = "5"
        template.onJSnamed(eventName: "reset")
        XCTAssertEqual(trans.stringValue, "0")
        XCTAssertEqual(meter.stringValue, "trans=0", "value change for the restored field must run its JS")
    }

    /// Android keeps metadata typed in its data map: an INT metadata item is a
    /// number in msgData and goes back out as INT. iOS used to flatten it to a
    /// string and lost INT-typed items on download entirely. JS, though,
    /// writes metadata only as a string (AMSMetaData.java:26-28): a number
    /// it returns there is not stored.
    func testMetadataKeepsItsWireType() throws {
        let template = try yellowCard { pb in
            pb.jsFunctions += "\nfunction metaProbe(m) { return { data: { MeterStart: typeof m.JobNo1 + ':' + (m.JobNo1 + 1), Source: 7 } }; }"
            pb.action.append(action(.jsFunction, fn: "metaProbe", event: .named, name: "probe"))
        }
        let jobNo1 = MessageItem(id: 202, key: "JobNo1", type: .INT, stringValue: "", stringArrayValue: [],
                                 intValue: 41, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        template.popolateMeta(mssItems: [jobNo1])
        XCTAssertEqual(template.metaWithId(202)?.stringValue, "41")

        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        template.onJSnamed(eventName: "probe")
        XCTAssertEqual(meter.stringValue, "number:42")

        let source = try XCTUnwrap(template.metaWithId(122))
        XCTAssertFalse(source.hasValue, "a JS number isn't a string: nothing stored")
        XCTAssertEqual(source.stringValue, "")
        XCTAssertEqual(template.metaWithId(202)?.messageItem().type, .INT)
    }

    // MARK: Visibility rule semantics (Android ValueVisibilityRule / StatusVisibilityRule)

    private func show(_ rule: VisibilityConfigRule) -> VisibilityConfig {
        VisibilityConfig(action: .show, grouping: .or, rules: [rule], clearValueOnHide: false)
    }

    func testStringRulesFollowAndroidCaseAndMatchSemantics() throws {
        let template = try yellowCard { _ in }
        template.metaWithId(128)?.stringValue = "Bucket"
        func rule(_ c: ComparisonType, _ v: String, dataId: Int = 128) -> VisibilityConfig {
            show(ValueVisibilityRule(comparisonType: c, valueType: .string, value: v, dataId: dataId))
        }
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: rule(.contains, "buck"), temp: template), "CONTAINS ignores case")
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: rule(.startsWith, "BU"), temp: template))
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: rule(.endsWith, "KET"), temp: template))
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: rule(.is, "bucket"), temp: template), "IS is exact")
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: rule(.matchesRegex, "Buck"), temp: template), "regex is a whole-string match")
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: rule(.matchesRegex, "Buck.*"), temp: template))
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: rule(.matchesRegex, ""), temp: template), "blank pattern never matches")

        // No such dataId: negatives are true, positives false.
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: rule(.isNot, "x", dataId: 99999), temp: template))
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: rule(.doesNotContain, "x", dataId: 99999), temp: template))
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: rule(.doesNotHave, "", dataId: 99999), temp: template))
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: rule(.is, "x", dataId: 99999), temp: template))
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: rule(.has, "", dataId: 99999), temp: template))

        // Blank value: CONTAINS false, DOES_NOT_CONTAIN true, HAS false.
        template.metaWithId(128)?.stringValue = "  "
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: rule(.contains, ""), temp: template))
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: rule(.doesNotContain, "x"), temp: template))
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: rule(.has, ""), temp: template))
    }

    func testStatusRulesUseAndroidStatuses() throws {
        let template = try yellowCard { _ in }
        let newRule = show(StatusVisibilityRule(statusType: .new))
        let sentRule = show(StatusVisibilityRule(statusType: .sent))

        let fresh = ZinMessage(externalId: "a", numericTemplateId: 1, token: "", status: .newMessage)
        template.adoptStatus(of: fresh)
        XCTAssertEqual(template.androidStatus, .new)
        XCTAssertTrue(template.messageEditable)
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: newRule, temp: template))
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: sentRule, temp: template))

        // What a download stores: the gateway clears the wire status, so it
        // reads NEW, and `incoming` is what says it was received.
        let incoming = ZinMessage(externalId: "b", numericTemplateId: 1, token: "t", status: .newMessage)
        incoming.incoming = true
        template.adoptStatus(of: incoming)
        XCTAssertEqual(template.androidStatus, .in)
        XCTAssertFalse(template.messageEditable, "a received message is read-only until Reply")
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: newRule, temp: template))

        let sent = ZinMessage(externalId: "c", numericTemplateId: 1, token: "t", status: .deliveredToDevice)
        sent.fullySent = true; sent.sendState = .sent
        template.adoptStatus(of: sent)
        XCTAssertEqual(template.androidStatus, .sent)
        XCTAssertFalse(template.messageEditable)
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: sentRule, temp: template))

        let queued = ZinMessage(externalId: "d", numericTemplateId: 1, token: "", status: .newMessage)
        queued.sendState = .queued
        template.adoptStatus(of: queued)
        XCTAssertEqual(template.androidStatus, .outbox)
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: sentRule, temp: template), "OUTBOX is not SENT")
    }

    // MARK: Validation (Android isDataValidForForm / invalidErrorMsg)

    func testValidationReportMatchesAndroidFormat() throws {
        let template = try yellowCard { _ in }
        template.applyDefaultData()
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)

        let report = template.validationErrors()
        XCTAssertTrue(report.hasPrefix("Machine/Operator Details:\n\nPlease enter values for "), report)
        XCTAssertTrue(report.contains(" and "), "several required fields are joined Android-style")
        XCTAssertTrue(report.contains("Plant"))
        XCTAssertTrue(report.contains(meter.label), "an empty required numeric field is reported as required, not invalid")

        // Numeric constraint: a decimal in a NUMERIC field is invalid with the stock message.
        meter.stringValue = "12.5"
        let invalid = template.validationErrors()
        XCTAssertTrue(invalid.contains("Invalid value for \(meter.label)."), invalid)
        meter.stringValue = "12"
        XCTAssertFalse(template.validationErrors().contains("Invalid value for \(meter.label)."))

        // Hidden IF_VISIBLE required field is not checked at all.
        meter.stringValue = "12.5"
        template.metaWithId(128)?.stringValue = "Bucket"
        XCTAssertFalse(template.validationErrors().contains(meter.label))
    }

    func testRangeAndRegexTextValidation() throws {
        let template = try yellowCard { pb in
            let root = pb.formCards.firstIndex(where: { $0.root })!
            var ranged = Ams_Protos_Template.TextField()
            ranged.label = "Ranged"; ranged.externalLabel = "Ranged"; ranged.externalID = 9201; ranged.dataID = 9201
            ranged.constraint = .decimal; ranged.validationMethod = .range; ranged.minValue = 1.5; ranged.maxValue = 2.5
            ranged.errorMessage = "Ranged must be between 1.5 and 2.5"
            var rx = Ams_Protos_Template.TextField()
            rx.label = "Code"; rx.externalLabel = "Code"; rx.externalID = 9202; rx.dataID = 9202
            rx.validationMethod = .regex; rx.regexValidation = "[A-Z]{3}"
            pb.formCards[root].textFields.append(ranged)
            pb.formCards[root].textFields.append(rx)
        }
        let ranged = try XCTUnwrap(template.fieldWithDataId(9201) as? AMSTextField)
        let code = try XCTUnwrap(template.fieldWithDataId(9202) as? AMSTextField)

        ranged.stringValue = "3"
        XCTAssertTrue(template.validationErrors().contains("Ranged must be between 1.5 and 2.5"))
        ranged.stringValue = "2"
        XCTAssertFalse(template.validationErrors().contains("Ranged must be"))

        // A regex field with no error message fails silently in the report:
        // Android appends only the line's end (AMSUI.kt:626-634).
        code.stringValue = "ABCD"
        XCTAssertFalse(code.extraIsValid(), "regex is a whole-string match")
        XCTAssertFalse(template.validationErrors().contains("Code"), "no invented message")
        code.stringValue = "ABC"
        XCTAssertTrue(code.extraIsValid())
    }

    func testDynamicLabelRequiredAndEditable() throws {
        let template = try yellowCard { pb in
            let root = pb.formCards.firstIndex(where: { $0.root })!
            var f = Ams_Protos_Template.TextField()
            f.label = "Static"; f.externalLabel = "Dyn"; f.externalID = 9301; f.dataID = 9301
            f.isDynamic = true
            f.labelDataID = 122      // Source
            f.requiredDataID = 127   // metaData10
            f.editableDataID = 202   // JobNo1
            pb.formCards[root].textFields.append(f)
        }
        let field = try XCTUnwrap(template.fieldWithDataId(9301) as? AMSTextField)
        template.adoptStatus(of: nil)

        XCTAssertEqual(field.displayLabel(in: template), "Static")
        XCTAssertFalse(field.isRequired(in: template))
        XCTAssertTrue(field.isEditable(in: template))

        template.metaWithId(122)?.stringValue = "Renamed"
        template.metaWithId(127)?.stringValue = "TRUE"
        template.metaWithId(202)?.stringValue = "false"
        XCTAssertEqual(field.displayLabel(in: template), "Renamed")
        XCTAssertTrue(field.isRequired(in: template), "requiredDataId 'true' is case-insensitive")
        XCTAssertFalse(field.isEditable(in: template))
        XCTAssertTrue(template.validationErrors().contains("Renamed"), "the dynamic label is what the report names")
    }
}

/// "3. Daily Timesheet" and its "Timesheet Hour Entry" child, as the server
/// sends them. The child registers `calculateHours` on Start/Break/Finish but
/// carries no JS of its own — the function lives on the parent. In 2.03 that
/// handed nil to JSContext.evaluateScript, which segfaults, so Insert New
/// killed the app the moment the entry's time pickers wrote their first value.
@MainActor
final class DailyTimesheetTests: XCTestCase {

    /// The fixtures are server-side dumps. A device gets them through the
    /// gateway (`TemplateActions` + `GatewayUtils.convertTemplateForMobileUse`),
    /// which turns STANDARD `defaultData` into `messageDefaultData` — a choice
    /// group's value as INT_ARRAY indices, anything else as STRING — and
    /// strips `apiOptions`. Load them as a device would see them.
    private func load(_ fixture: String) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(fixture)")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: text, options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    static func convertForMobile(_ pb: inout Ams_Protos_Template) {
        let choiceGroups = pb.formCards.flatMap(\.choiceGroupFields)
        var data = Ams_Protos_Data()
        for dd in pb.defaultData where dd.hasValue && dd.type == .standard {
            var item = Ams_Protos_Data.Item()
            item.id = dd.dataID
            var value = Ams_Protos_Data.Value()
            if let cg = choiceGroups.first(where: { $0.dataID == dd.dataID }) {
                value.type = .intArray
                value.intArrayValue = dd.value.split(separator: ",")
                    .compactMap { cg.choices.firstIndex(of: $0.trimmingCharacters(in: .whitespaces)) }
                    .map(Int32.init)
                if value.intArrayValue.isEmpty { continue }
            } else {
                value.type = .string
                value.stringValue = dd.value
            }
            item.value = value
            data.items.append(item)
        }
        pb.defaultData = []
        pb.messageDefaultData = data
        pb.clearApiOptions()
    }

    private func today(hour: Int, minute: Int) -> Int64 {
        let d = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
        return Int64(d.timeIntervalSince1970) * 1000
    }

    /// Mirrors ZinListCardView's Insert New: fresh child, parented, primed.
    private func insertEntry(into parent: AMSTemplate) throws -> AMSTemplate {
        let card = try XCTUnwrap(parent.getAllListCards().first)
        let entry = try load("Timesheet Hour Entry_proto.txt")
        entry.parentTemplate = card.rootTemp
        entry.primeVisibilityState()
        card.templates.append(entry)
        return entry
    }

    func testChildOwnsNoJSButListensForCalculateHours() throws {
        let entry = try load("Timesheet Hour Entry_proto.txt")
        XCTAssertNil(entry.jsFunctions)
        XCTAssertTrue(entry.actions?.contains { $0.jsFunctionName == "calculateHours" } ?? false)
    }

    /// The exact moment 2.03 crashed: the Start picker's first write fires
    /// calculateHours on an entry. It must survive even with no parent to
    /// supply the function.
    func testValueChangeOnOrphanEntryDoesNotCrash() throws {
        let entry = try load("Timesheet Hour Entry_proto.txt")
        let start = try XCTUnwrap(entry.fieldWithDataId(5) as? AMSDateField)
        start.longValue = today(hour: 7, minute: 0)
        entry.onJSvalue(dataId: 5)
        XCTAssertEqual((entry.fieldWithDataId(12) as? AMSTextField)?.stringValue, "")
    }

    func testInsertedEntryCalculatesHoursFromParentJS() throws {
        let parent = try load("3. Daily Timesheet_proto.txt")
        let entry = try insertEntry(into: parent)

        (entry.fieldWithDataId(5) as? AMSDateField)?.longValue = today(hour: 7, minute: 0)
        entry.onJSvalue(dataId: 5)
        (entry.fieldWithDataId(6) as? AMSDateField)?.longValue = today(hour: 15, minute: 30)
        entry.onJSvalue(dataId: 6)
        let brk = try XCTUnwrap(entry.fieldWithDataId(19) as? AMSChoiceGroupField)
        brk.singleValue = try XCTUnwrap(brk.choices.firstIndex(of: "1/2"))
        entry.onJSvalue(dataId: 19)

        XCTAssertEqual((entry.fieldWithDataId(12) as? AMSTextField)?.stringValue, "8.00")
    }

    /// The parent's "Hrs Total" link runs calculateTotalHours over the entries.
    func testHrsTotalSumsEntries() throws {
        let parent = try load("3. Daily Timesheet_proto.txt")
        for (start, finish) in [((7, 0), (12, 0)), ((12, 30), (16, 0))] {
            let entry = try insertEntry(into: parent)
            (entry.fieldWithDataId(5) as? AMSDateField)?.longValue = today(hour: start.0, minute: start.1)
            (entry.fieldWithDataId(6) as? AMSDateField)?.longValue = today(hour: finish.0, minute: finish.1)
            entry.onJSvalue(dataId: 6)
        }
        parent.onJSlink(dataId: 91)
        XCTAssertEqual((parent.fieldWithDataId(45) as? AMSTextField)?.stringValue, "8.50")
    }

    /// The server-side workaround for 2.03: give the child its own copy of
    /// calculateHours. Here the parent's copy is loaded too, so the function
    /// is defined twice in one scope; the result must be unchanged.
    func testChildCarryingItsOwnCalculateHoursStillWorks() throws {
        let parent = try load("3. Daily Timesheet_proto.txt")
        let card = try XCTUnwrap(parent.getAllListCards().first)
        let parentJS = try XCTUnwrap(parent.jsFunctions)
        let calc = String(parentJS[..<parentJS.range(of: "function calculateTotalHours")!.lowerBound])

        var pb = try childPB()
        pb.jsFunctions = calc

        for (start, finish) in [((7, 0), (12, 0)), ((12, 30), (16, 0))] {
            let entry = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
            entry.parentTemplate = card.rootTemp
            entry.primeVisibilityState()
            card.templates.append(entry)
            (entry.fieldWithDataId(5) as? AMSDateField)?.longValue = today(hour: start.0, minute: start.1)
            (entry.fieldWithDataId(6) as? AMSDateField)?.longValue = today(hour: finish.0, minute: finish.1)
            entry.onJSvalue(dataId: 6)
        }
        XCTAssertEqual((card.templates[0].fieldWithDataId(12) as? AMSTextField)?.stringValue, "5.00")
        parent.onJSlink(dataId: 91)
        XCTAssertEqual((parent.fieldWithDataId(45) as? AMSTextField)?.stringValue, "8.50")
    }

    private func childPB() throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Timesheet Hour Entry_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        return pb
    }

    /// A function that throws, or a name bound to something that isn't a
    /// function, is a no-op — Android catches both.
    func testThrowingOrNonFunctionActionIsANoOp() throws {
        var pb = try childPB()
        pb.jsFunctions = "var calculateHours = 42;"
        let notAFunction = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        (notAFunction.fieldWithDataId(5) as? AMSDateField)?.longValue = today(hour: 7, minute: 0)
        notAFunction.onJSvalue(dataId: 5)
        XCTAssertEqual((notAFunction.fieldWithDataId(12) as? AMSTextField)?.stringValue, "")

        pb.jsFunctions = "function calculateHours(m) { throw new Error('boom'); }"
        let throwing = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        (throwing.fieldWithDataId(5) as? AMSDateField)?.longValue = today(hour: 7, minute: 0)
        throwing.onJSvalue(dataId: 5)
        XCTAssertEqual((throwing.fieldWithDataId(12) as? AMSTextField)?.stringValue, "")
    }

    /// Android builds an entry's scope from the root's getJS(): root plus every
    /// list-card child. An entry primed before it's appended still gets its own.
    func testEntryScopeIsRootPlusChildrenWithoutDuplicates() throws {
        let parent = try load("3. Daily Timesheet_proto.txt")
        var pb = try childPB()
        pb.jsFunctions = "function childOnly(m) { return {}; }"
        let entry = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        entry.parentTemplate = parent

        let before = entry.combinedJS(zinData: nil)
        XCTAssertTrue(before.contains("function calculateTotalHours"))
        XCTAssertTrue(before.contains("function childOnly"))

        try XCTUnwrap(parent.getAllListCards().first).templates.append(entry)
        let after = entry.combinedJS(zinData: nil)
        XCTAssertEqual(after.components(separatedBy: "function childOnly").count, 2, "child JS once, not twice")
        XCTAssertEqual(after, parent.combinedJS(zinData: nil), "an entry runs in its root's scope")
    }

    /// Blank validation script: Android skips validation. Present but without
    /// performValidation: invalid.
    func testValidationScriptBlankOrMissingFunction() throws {
        var pb = try childPB()
        pb.jsValidationFunction = "   "
        let blank = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        XCTAssertTrue(ZinJSON(template: blank).validate().0)

        pb.jsValidationFunction = "function somethingElse(m) { return {valid: true}; }"
        let missing = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        XCTAssertFalse(ZinJSON(template: missing).validate().0)
    }

    // MARK: - Insert New starts an entry the way Android's addSubFormEntry does

    func testInsertNewAppliesDefaultsAndLeavesUnsetTimesEmpty() throws {
        let parent = try load("3. Daily Timesheet_proto.txt")
        let card = try XCTUnwrap(parent.getAllListCards().first)
        let entry = try load("Timesheet Hour Entry_proto.txt")
        entry.prepareAsNewEntry(of: card.rootTemp, zinData: nil)
        card.templates.append(entry)
        XCTAssertEqual((entry.fieldWithDataId(19) as? AMSChoiceGroupField)?.singleValue, -1,
                       "display defaults are the row's build's to put")
        // The Timesheet card is a table, reloaded with its new row.
        AMSTemplate.renderTableRows(card.templates, editable: true, zinData: nil)

        // Start/Finish have defaultToCurrentTime: false and no defaultDateTime:
        // empty until picked, so nothing fires calculateHours on insert. No
        // value at all: a longValue of 0 would be 1970, a date like any other.
        XCTAssertEqual((entry.fieldWithDataId(5) as? AMSDateField)?.hasValue, false)
        XCTAssertEqual((entry.fieldWithDataId(6) as? AMSDateField)?.hasValue, false)
        // Break is a popup, so on show it takes its first choice ("0") and
        // fires calculateHours (Android setDefaultValueOnVisible) — with no
        // Start/Finish that yields 0, not a crash.
        XCTAssertEqual((entry.fieldWithDataId(19) as? AMSChoiceGroupField)?.singleValue, 0)
        XCTAssertEqual((entry.fieldWithDataId(12) as? AMSTextField)?.stringValue, "0")

        // The child's defaultData: Remedials / Out Division "No", and the
        // {Parent.*} placeholders the gateway resolves.
        let remedials = try XCTUnwrap(entry.fieldWithDataId(28) as? AMSChoiceGroupField)
        XCTAssertEqual(remedials.choices[safe: remedials.singleValue], "No")
        let outDivision = try XCTUnwrap(entry.fieldWithDataId(30) as? AMSChoiceGroupField)
        XCTAssertEqual(outDivision.choices[safe: outDivision.singleValue], "No")
        XCTAssertFalse(try XCTUnwrap(entry.fieldWithDataId(29)).getVisibility(), "Division shows only for Out Division = Yes")
        XCTAssertEqual(entry.metaWithId(13)?.stringValue, "{Parent.Employee}")

        // Required and empty: validation must say so rather than pass on "now".
        entry.errorMessage = ""
        (entry.fieldWithDataId(5) as? AMSDateField)?.getValidate()
        XCTAssertTrue(entry.errorMessage.contains("Start:"))
    }

    // MARK: - Date field defaults (Android AMSDateField)

    private func dateField(_ edit: (inout Ams_Protos_Template.DateField) -> Void) throws -> AMSDateField {
        var pb = try childPB()
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        let i = try XCTUnwrap(pb.formCards[root].dateFields.firstIndex(where: { $0.dataID == 5 }))
        edit(&pb.formCards[root].dateFields[i])
        let t = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        return try XCTUnwrap(t.fieldWithDataId(5) as? AMSDateField)
    }

    private func at(_ h: Int, _ m: Int) -> Date {
        Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date())!
    }

    func testCurrentTimeDefaultRoundsToTheMinuteInterval() throws {
        let f = try dateField { $0.defaultToCurrentTime = true }   // interval 15
        XCTAssertEqual(f.defaultValue(now: at(7, 7)), at(7, 0))
        XCTAssertEqual(f.defaultValue(now: at(7, 8)), at(7, 15))
        XCTAssertEqual(f.defaultValue(now: at(7, 53)), at(8, 0))
        let one = try dateField { $0.defaultToCurrentTime = true; $0.minuteInterval = 1 }
        XCTAssertEqual(one.defaultValue(now: at(7, 8)), at(7, 8))
    }

    func testDefaultDateTimeAndNoDefault() throws {
        let fixed = try dateField { $0.defaultDateTime = "2026-03-05 14:30" }
        let expected = DateComponents(calendar: .current, year: 2026, month: 3, day: 5, hour: 14, minute: 30).date
        XCTAssertEqual(fixed.defaultValue(), expected)
        XCTAssertNil(try dateField { _ in }.defaultValue(), "defaultToCurrentTime false, no defaultDateTime")
        // Picker still opens somewhere sensible: now, on the interval.
        XCTAssertEqual(try dateField { _ in }.pickerSeed(now: at(9, 52)), at(9, 45))
    }

    func testMinuteIntervalOutsideOneToFiftyNineIsIgnored() throws {
        XCTAssertEqual(try dateField { $0.minuteInterval = 0 }.minuteInterval, 1)
        XCTAssertEqual(try dateField { $0.minuteInterval = 60 }.minuteInterval, 1)
        XCTAssertEqual(try dateField { $0.minuteInterval = 30 }.minuteInterval, 30)
    }

    func testDisplayFormatsFollowAndroid() throws {
        let date = DateComponents(calendar: .current, year: 2026, month: 9, day: 4, hour: 15, minute: 5).date!
        let plain = try dateField { _ in }
        XCTAssertEqual(plain.formattedDate(date), "04/09/26")
        XCTAssertTrue(plain.formattedTime(date).hasPrefix("03:05"))
        XCTAssertEqual(try dateField { $0.display24Hrs = true }.formattedTime(date), "15:05")
        XCTAssertEqual(try dateField { $0.defaultDateFormat = "yyyy-MM-dd" }.formattedDate(date), "2026-09-04")
        XCTAssertEqual(try dateField { $0.style = .wheel }.displayStyle, .wheel)
    }

    func testApplyDateDefaultsFillsOnlyEmptyFieldsWithADefault() throws {
        var pb = try childPB()
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        pb.formCards[root].dateFields[0].defaultToCurrentTime = true   // Start
        let t = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        let start = try XCTUnwrap(t.fieldWithDataId(5) as? AMSDateField)
        let finish = try XCTUnwrap(t.fieldWithDataId(6) as? AMSDateField)
        t.applyDateDefaults(now: at(7, 8))
        XCTAssertEqual(start.longValue, Int64(at(7, 15).timeIntervalSince1970) * 1000)
        XCTAssertNil(finish.value, "no default, no date")
        start.longValue = 42
        t.applyDateDefaults()
        XCTAssertEqual(start.longValue, 42, "a value already there is kept")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

