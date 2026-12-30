//
//  OpenRenderLifecycleTests.swift
//  TranssendTests
//
//  A message's open and its cards' builds as Android runs them: defaults
//  only for a message being made, CREATE_MSG / REPLY_TO_MSG before any card
//  is built, each card's own defaults and value changes when it renders,
//  and visibility transitions only on the card showing, by the field's own
//  rule.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class OpenRenderLifecycleTests: XCTestCase {

    // MARK: - Fixtures and builders

    /// Metadata every script here appends a letter to, so the order the
    /// functions ran in can be read back.
    private static let tallyId: Int32 = 9990

    private func yellowCard(_ edit: (inout Ams_Protos_Template, Int) -> Void = { _, _ in }) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        var tally = Ams_Protos_MetaData()
        tally.dataID = Self.tallyId
        tally.key = "Tally"
        pb.metaData.append(tally)
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        edit(&pb, root)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    /// `letter` appended to the tally whenever `event` fires for `dataIds`.
    private func tally(_ pb: inout Ams_Protos_Template, _ letter: String,
                       on event: Ams_Protos_Template.Event.TypeEnum = .valueChange, dataIds: [Int32] = []) {
        let name = "tally\(letter)\(dataIds.map(String.init).joined())\(event.rawValue)"
        pb.jsFunctions += "\nfunction \(name)(m) { return { data: { Tally: (m.Tally || '') + '\(letter)' } }; }"
        var action = Ams_Protos_Template.Action()
        action.type = .jsFunction
        action.jsFunctionName = name
        var e = Ams_Protos_Template.Event()
        e.type = event
        e.sourceDataID = dataIds
        action.event = e
        pb.action.append(action)
    }

    private func textField(_ id: Int32, _ label: String, type: Ams_Protos_Template.TextField.TypeEnum = .singleLine,
                           defaultText: String? = nil, order: Int32? = nil) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = order ?? (1000 + id)
        f.type = type
        if let defaultText { f.defaultText = defaultText }
        return f
    }

    private func choiceGroup(_ id: Int32, _ label: String, type: Ams_Protos_Template.ChoiceGroupField.TypeEnum,
                             choices: [String] = ["A", "B"], asSwitch: Bool = false, order: Int32) -> Ams_Protos_Template.ChoiceGroupField {
        var f = Ams_Protos_Template.ChoiceGroupField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = order
        f.type = type
        f.choices = choices
        f.showAsSwitch = asSwitch
        return f
    }

    private func mediaField(_ id: Int32, _ label: String, type: Ams_Protos_Template.MediaField.TypeEnum, order: Int32) -> Ams_Protos_Template.MediaField {
        var f = Ams_Protos_Template.MediaField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = order
        f.type = type
        return f
    }

    private func rangeField(_ id: Int32, _ label: String, initial: Int32 = 3, order: Int32) -> Ams_Protos_Template.RangeField {
        var f = Ams_Protos_Template.RangeField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = order
        f.minValue = 0
        f.maxValue = 10
        f.initialValue = initial
        return f
    }

    /// Shown while SelectedPlantItemModel (128) is `value`.
    private func shownWhilePlant(is value: String, clear: Bool = false, reset: Bool = false) -> Ams_Protos_Template.VisibilityConfig {
        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value
        rule.comparison = .is
        rule.dataID = 128
        rule.valueType = .string
        rule.stringValue = value
        var vis = Ams_Protos_Template.VisibilityConfig()
        vis.action = .show
        vis.grouping = .and
        vis.rule = [rule]
        vis.clearValueOnHide_p = clear
        vis.resetValueOnHide = reset
        return vis
    }

    private func defaultData(_ values: [(Int32, String)]) -> Ams_Protos_Data {
        var data = Ams_Protos_Data()
        data.items = values.map { id, text in
            var item = Ams_Protos_Data.Item()
            item.id = id
            item.key = "k\(id)"
            var value = Ams_Protos_Data.Value()
            value.type = .string
            value.stringValue = text
            item.value = value
            return item
        }
        return data
    }

    private func item(_ id: Int32, _ text: String) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: .STRING, stringValue: text, stringArrayValue: [], intValue: 0,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func newMessage(_ items: [MessageItem] = []) -> ZinMessage {
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: 0, token: "t", status: .newMessage)
        message.items = items
        return message
    }

    private func saved(_ template: AMSTemplate) -> [MessageItem] {
        let message = newMessage()
        _ = message.saveItems(template: template)
        return message.items
    }

    private func sent(_ id: Int32, _ items: [MessageItem]) -> MessageItem? {
        items.first { $0.id == id }
    }

    private func tallyOf(_ template: AMSTemplate) -> String {
        template.metaWithId(Int(Self.tallyId))?.stringValue ?? ""
    }

    private func render(_ template: AMSTemplate, cardId: Int? = nil) throws {
        let card = try XCTUnwrap(cardId.map { template.cardWithId($0) } ?? template.rootCard())
        template.onCardRendered(card, editable: template.messageEditable, zinData: nil)
    }

    private var containers: [ModelContainer] = []

    private func storedContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        return container.mainContext
    }

    /// The Yellow Card with a STRING notice, an input and a display-only
    /// STRING that all carry default text, and default data for MeterStart.
    private func withDefaults() throws -> AMSTemplate {
        try yellowCard { pb, root in
            pb.formCards[root].textFields += [
                textField(9101, "Notice", type: .string, defaultText: "Hello"),
                textField(9102, "Typed", defaultText: "Ignored"),
            ]
            var shownOnly = textField(9103, "ShownOnly", type: .string, defaultText: "Shown only")
            shownOnly.displayOnly = true
            pb.formCards[root].textFields.append(shownOnly)
            pb.messageDefaultData = defaultData([(13, "100")])
            tally(&pb, "C", on: .createMessage)
            tally(&pb, "R", on: .replyToMessage)
        }
    }

    // MARK: - Creation-only defaults (#7, #61, #177, #208, #179)

    func testANewMessageTakesStringDefaultsAndDefaultData() throws {
        let template = try withDefaults()
        let notice = try XCTUnwrap(template.fieldWithDataId(9101) as? AMSTextField)
        let typed = try XCTUnwrap(template.fieldWithDataId(9102) as? AMSTextField)
        let shownOnly = try XCTUnwrap(template.fieldWithDataId(9103) as? AMSTextField)
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        XCTAssertNil(typed.defaultText, "only a STRING field keeps default text (AMSIO.java:560-562)")
        XCTAssertFalse(notice.hasValue, "decoding puts nothing in the data")

        template.creation = .compose
        XCTAssertEqual(template.load(newMessage(), zinData: nil), .show)

        XCTAssertEqual(notice.storedValue, "Hello")
        XCTAssertEqual(meter.storedValue, "100")
        XCTAssertFalse(typed.hasValue)
        XCTAssertFalse(shownOnly.hasValue, "a display-only default is shown, never stored")
        XCTAssertEqual(shownOnly.displayText, "Shown only")
        XCTAssertEqual(tallyOf(template), "C")

        let out = saved(template)
        XCTAssertEqual(sent(9101, out)?.stringValue, "Hello")
        XCTAssertEqual(sent(13, out)?.stringValue, "100")
        XCTAssertNil(sent(9102, out))
        XCTAssertNil(sent(9103, out))
        XCTAssertNotEqual(ZinJSON(template: template).msgData()["ShownOnly"] as? String, "Shown only")
    }

    /// A draft opens on what it holds: a default the user cleared stays
    /// cleared, default data isn't put back, and CREATE_MSG doesn't run again.
    func testAStoredDraftGetsNoDefaultsAndNoCreate() throws {
        let context = try storedContext()
        let template = try withDefaults()
        let notice = try XCTUnwrap(template.fieldWithDataId(9101) as? AMSTextField)
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        let draft = newMessage([item(28, "x")])
        context.insert(draft)
        // Made by compose, then auto-saved: stored is made already.
        template.creation = .compose

        _ = template.load(draft, zinData: nil)

        XCTAssertFalse(notice.hasValue)
        XCTAssertEqual(notice.displayText, "Hello", "shown while there is no value")
        XCTAssertFalse(meter.hasValue)
        XCTAssertEqual(tallyOf(template), "")
        XCTAssertNil(sent(9101, saved(template)))
        XCTAssertNil(sent(13, saved(template)))
    }

    /// Android's reply: defaults first, the original's data over them, then
    /// REPLY_TO_MSG.
    func testAReplyPutsTheOriginalOverTheDefaultsAndRaisesReply() throws {
        let template = try withDefaults()
        let notice = try XCTUnwrap(template.fieldWithDataId(9101) as? AMSTextField)
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        let reply = newMessage([item(9101, "Original")])
        reply.replyToId = "original"
        template.creation = .reply

        _ = template.load(reply, zinData: nil)

        XCTAssertEqual(notice.storedValue, "Original")
        XCTAssertEqual(meter.storedValue, "100")
        XCTAssertEqual(tallyOf(template), "R")
    }

    /// A resend is the original's data as it is, and raises CREATE_MSG even
    /// though it keeps the reply link (EditMessageUtils.kt:1321-1325).
    func testAResentReplyRaisesCreateAndTakesNoDefaults() throws {
        let template = try withDefaults()
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        let duplicate = newMessage([item(9101, "Sent")])
        duplicate.replyToId = "original"
        duplicate.wasResent = true
        template.creation = .resend

        _ = template.load(duplicate, zinData: nil)

        XCTAssertEqual(tallyOf(template), "C")
        XCTAssertFalse(meter.hasValue)
    }

    // MARK: - Message-open events (#33, #11, #197, #12)

    /// CREATE_MSG sees the message before any card is built: no date default
    /// yet, which the root card's render then puts in, silently.
    func testCreateRunsBeforeTheCardsDateDefault() throws {
        let template = try yellowCard { pb, _ in
            pb.jsFunctions += "\nfunction sawDate(m) { return { data: { Tally: m.U_Date ? 'dated' : 'undated' } }; }"
            var action = Ams_Protos_Template.Action()
            action.type = .jsFunction
            action.jsFunctionName = "sawDate"
            var e = Ams_Protos_Template.Event()
            e.type = .createMessage
            action.event = e
            pb.action.append(action)
        }
        let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)
        template.creation = .compose

        _ = template.load(newMessage(), zinData: nil)
        XCTAssertEqual(tallyOf(template), "undated")
        XCTAssertFalse(date.hasValue)

        try render(template)
        XCTAssertTrue(date.hasValue)
        XCTAssertEqual(tallyOf(template), "undated", "a date default raises nothing")
    }

    /// autoReply alone sends an incoming message straight to its reply;
    /// replyAllowed only governs the Reply menu item.
    func testAutoReplyNeedsOnlyAutoReply() throws {
        let template = try yellowCard { pb, _ in
            pb.settings.autoReply = true
            pb.settings.replyAllowed = false
        }
        let received = newMessage()
        received.incoming = true
        XCTAssertEqual(template.load(received, zinData: nil), .autoReply)

        let draft = try yellowCard { pb, _ in pb.settings.autoReply = true }
        XCTAssertEqual(draft.load(newMessage(), zinData: nil), .show, "only an incoming message")
    }

    // MARK: - Card render (#99, #30, #186, #13, #100, #131, #82, #123)

    private func renderProbe() throws -> AMSTemplate {
        try yellowCard { pb, root in
            pb.formCards[root].choiceGroupFields += [
                choiceGroup(9201, "Popup", type: .popup, order: 901),
                choiceGroup(9202, "Multi", type: .multiple, order: 902),
                choiceGroup(9203, "Switch", type: .exclusive, choices: ["On", "Off"], asSwitch: true, order: 903),
                choiceGroup(9204, "Radio", type: .exclusive, choices: ["X", "Y", "Z"], asSwitch: true, order: 904),
            ]
            pb.formCards[root].mediaFields += [
                mediaField(9205, "Photo", type: .image, order: 905),
                mediaField(9206, "Logo", type: .display, order: 906),
            ]
            pb.formCards[root].rangeFields.append(rangeField(9207, "Gauge", order: 907))
            tally(&pb, "P", dataIds: [9201])
            tally(&pb, "M", dataIds: [9202])
            tally(&pb, "S", dataIds: [9203])
            tally(&pb, "X", dataIds: [9204])
            tally(&pb, "I", dataIds: [9205])
            tally(&pb, "D", dataIds: [9206])
            tally(&pb, "G", dataIds: [9207])
        }
    }

    /// An editable card raises, in field order: the popup twice (built, then
    /// defaulted as it shows), the multiple group, the switch, the capture
    /// media field and the range that took its initial value. A radio group
    /// and a display image raise nothing.
    func testRenderRaisesEachFieldsValueChangeInOrder() throws {
        let template = try renderProbe()
        template.creation = .compose
        _ = template.load(newMessage(), zinData: nil)
        try render(template)

        XCTAssertEqual(tallyOf(template), "PPMSIG")
        XCTAssertEqual((template.fieldWithDataId(9201) as? AMSChoiceGroupField)?.singleValue, 0)
        XCTAssertEqual((template.fieldWithDataId(9203) as? AMSChoiceGroupField)?.singleValue, 1)
        XCTAssertEqual((template.fieldWithDataId(9204) as? AMSChoiceGroupField)?.singleValue, -1,
                       "three choices is a radio group, not a switch: no default")
        XCTAssertEqual((template.fieldWithDataId(9207) as? AMSRangeField)?.hasValue, true)

        // Every render does it again, as a card is built afresh each time.
        try render(template)
        XCTAssertEqual(tallyOf(template), "PPMSIG" + "PMSI", "nothing left to default the second time")
    }

    /// Read-only, only the display defaults of fields showing, the capture
    /// media field and the range raise anything.
    func testReadOnlyRenderRaisesOnlyDisplayDefaultsMediaAndRange() throws {
        let template = try renderProbe()
        let received = newMessage()
        received.incoming = true
        _ = template.load(received, zinData: nil)
        XCTAssertFalse(template.messageEditable)
        try render(template)
        XCTAssertEqual(tallyOf(template), "PSIG")
    }

    /// Without any script there is nothing to run: not even a non-JS action
    /// registered on the value change (EditMessageUtils.kt:756-760).
    func testNothingRunsWhenTheMessageHasNoScript() throws {
        func probe(script: String) throws -> AMSTextField {
            let template = try yellowCard { pb, root in
                pb.jsFunctions = script
                pb.formCards[root].choiceGroupFields.append(choiceGroup(9201, "Popup", type: .popup, order: 901))
                pb.messageDefaultData = defaultData([(13, "100")])
                var restore = Ams_Protos_Template.Action()
                restore.type = .restoreDefault
                restore.targetDataID = 13
                var e = Ams_Protos_Template.Event()
                e.type = .valueChange
                e.sourceDataID = [9201]
                restore.event = e
                pb.action.append(restore)
            }
            let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
            meter.stringValue = "typed"
            try render(template)
            return meter
        }
        XCTAssertEqual(try probe(script: "").stringValue, "typed")
        XCTAssertEqual(try probe(script: "function noop(m) { return {}; }").stringValue, "100")
    }

    /// A popup or switch on a card nobody opened is never defaulted, so it
    /// isn't sent; a date there takes no default either.
    func testFieldsOnACardNeverShownGetNoDefaults() throws {
        let template = try yellowCard { pb, _ in
            let other = try! XCTUnwrap(pb.formCards.firstIndex(where: { !$0.root }))
            pb.formCards[other].choiceGroupFields.append(choiceGroup(9301, "Elsewhere", type: .popup, order: 901))
            var date = Ams_Protos_Template.DateField()
            date.label = "When"; date.externalLabel = "When"
            date.externalID = 9302; date.dataID = 9302; date.order = 902
            date.dateType = .date
            date.defaultToCurrentTime = true
            pb.formCards[other].dateFields.append(date)
        }
        template.creation = .compose
        _ = template.load(newMessage(), zinData: nil)
        try render(template)
        XCTAssertNil(sent(9301, saved(template)))
        XCTAssertNil(sent(9302, saved(template)))

        let otherCard = try XCTUnwrap(template.fieldWithDataId(9301)?.rootCard)
        try render(template, cardId: otherCard.cardId)
        XCTAssertEqual(sent(9301, saved(template))?.intArrayValue, [0])
        XCTAssertEqual(sent(9302, saved(template))?.type, .DATE)
    }

    /// Hidden or not, an editable switch is set to its "off" side when its
    /// card is built; a hidden popup waits until it shows.
    func testAHiddenSwitchIsDefaultedAtBuildAndAHiddenPopupIsNot() throws {
        let template = try yellowCard { pb, root in
            var popup = choiceGroup(9401, "HiddenPopup", type: .popup, order: 901)
            popup.visibility = shownWhilePlant(is: "Bucket")
            var toggle = choiceGroup(9402, "HiddenSwitch", type: .exclusive, choices: ["On", "Off"], asSwitch: true, order: 902)
            toggle.visibility = shownWhilePlant(is: "Bucket")
            pb.formCards[root].choiceGroupFields += [popup, toggle]
        }
        let popup = try XCTUnwrap(template.fieldWithDataId(9401) as? AMSChoiceGroupField)
        let toggle = try XCTUnwrap(template.fieldWithDataId(9402) as? AMSChoiceGroupField)
        try render(template)
        XCTAssertEqual(popup.singleValue, -1)
        XCTAssertEqual(toggle.singleValue, 1)

        template.metaWithId(128)?.stringValue = "Bucket"
        template.reconcileVisibility()
        XCTAssertEqual(popup.singleValue, 0, "shown now: its display default")
    }

    /// A range holds nothing until its card renders it: not sent, not in
    /// msgData, missing to rules. A clear takes it back to nothing.
    func testAnUnsetRangeIsNotSent() throws {
        let template = try yellowCard { pb, root in
            pb.formCards[root].rangeFields.append(rangeField(9501, "Fuel", order: 901))
        }
        let range = try XCTUnwrap(template.fieldWithDataId(9501) as? AMSRangeField)
        template.creation = .compose
        _ = template.load(newMessage(), zinData: nil)

        XCTAssertNil(sent(9501, saved(template)))
        XCTAssertNil(ZinJSON(template: template).msgData()["Fuel"])
        guard case .missing = ZinSetUp.ruleValue(at: 9501, temp: template) else { return XCTFail("an unset range is missing") }
        XCTAssertFalse(range.hasValidValue())

        try render(template)
        XCTAssertEqual(sent(9501, saved(template))?.intValue, 3)

        template.clearValue(of: range)
        XCTAssertNil(sent(9501, saved(template)))
        template.onJSvalue(dataId: 9501)
        XCTAssertFalse(range.hasValue)
    }

    /// Android's default parser reads the leading "yyyy-MM-dd HH:mm" and
    /// ignores the rest; iOS's formatter needs the whole string.
    func testADefaultDateTimeWithTrailingTextStillParses() throws {
        func date(_ text: String) throws -> Date? {
            let template = try yellowCard { pb, root in
                var date = Ams_Protos_Template.DateField()
                date.label = "When"; date.externalLabel = "When"
                date.externalID = 9601; date.dataID = 9601; date.order = 901
                date.dateType = .dateTime
                date.defaultToCurrentTime = false
                date.defaultDateTime = text
                pb.formCards[root].dateFields.append(date)
            }
            return try XCTUnwrap(template.fieldWithDataId(9601) as? AMSDateField).defaultValue()
        }
        let expected = DateComponents(calendar: .current, year: 2026, month: 5, day: 12, hour: 8, minute: 30).date
        XCTAssertEqual(try date("2026-05-12 08:30"), expected)
        XCTAssertEqual(try date("2026-05-12 08:30:00"), expected)
        XCTAssertEqual(try date("2026-05-12 08:30 AEST"), expected)
        XCTAssertEqual(try date("2026-5-12 8:30"), expected)
        XCTAssertNil(try date("12/05/2026 08:30"))
        XCTAssertNil(try date("2026-05-12"))
    }

    /// The form's own wiring: a new message pushed onto the stack is loaded
    /// (CREATE_MSG, seeing no date yet), then its root card is built.
    func testTheFormLoadsANewMessageThenBuildsItsRootCard() throws {
        let template = try yellowCard { pb, _ in
            pb.jsFunctions += "\nfunction sawDate(m) { return { data: { Tally: m.U_Date ? 'dated' : 'undated' } }; }"
            var action = Ams_Protos_Template.Action()
            action.type = .jsFunction
            action.jsFunctionName = "sawDate"
            var e = Ams_Protos_Template.Event()
            e.type = .createMessage
            action.event = e
            pb.action.append(action)
        }
        let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)
        let zinData = ZinData()
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: FormHost(zinData: zinData).modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }

        template.creation = .compose
        zinData.path.append(Route.templatesDetail(template, newMessage()))
        RunLoop.main.run(until: Date().addingTimeInterval(1))

        XCTAssertEqual(tallyOf(template), "undated")
        XCTAssertTrue(date.hasValue, "the root card's build put its date default")
        XCTAssertTrue(template.isLive(cardId: try XCTUnwrap(template.rootCard()).cardId))
    }

    // MARK: - Visibility transitions (#160, #185, #184, #213)

    /// A field set hiding hides its fields but clears none of them; a field
    /// hiding by its own rule still clears.
    func testHidingAFieldSetClearsNothing() throws {
        let template = try yellowCard { pb, root in
            var set = Ams_Protos_Template.FieldSet()
            set.externalID = 77
            set.title = "Bucket only"
            set.visibility = shownWhilePlant(is: "Bucket")
            pb.formCards[root].fieldSet.append(set)
            var inSet = textField(9701, "InSet")
            inSet.fieldSetID = 77
            var rule = shownWhilePlant(is: "Nothing", clear: true)
            rule.action = .hide
            inSet.visibility = rule
            var own = textField(9702, "Own")
            own.visibility = shownWhilePlant(is: "Bucket", clear: true)
            pb.formCards[root].textFields += [inSet, own]
        }
        let inSet = try XCTUnwrap(template.fieldWithDataId(9701) as? AMSTextField)
        let own = try XCTUnwrap(template.fieldWithDataId(9702) as? AMSTextField)
        template.metaWithId(128)?.stringValue = "Bucket"
        try render(template)
        inSet.stringValue = "keep"
        own.stringValue = "drop"

        template.metaWithId(128)?.stringValue = "Excav"
        template.reconcileVisibility()

        XCTAssertFalse(inSet.getVisibility(), "its set hides it")
        XCTAssertEqual(inSet.storedValue, "keep")
        XCTAssertFalse(own.hasValue)
    }

    /// resetValueOnHide puts nothing back — every Android caller passes a
    /// null default — but still raises the value change.
    func testResetOnHideRestoresNothingButRaisesTheChange() throws {
        let template = try yellowCard { pb, root in
            var field = textField(9801, "Resettable")
            field.visibility = shownWhilePlant(is: "Bucket", reset: true)
            pb.formCards[root].textFields.append(field)
            pb.messageDefaultData = defaultData([(9801, "dflt")])
            tally(&pb, "Z", dataIds: [9801])
        }
        let field = try XCTUnwrap(template.fieldWithDataId(9801) as? AMSTextField)
        template.metaWithId(128)?.stringValue = "Bucket"
        try render(template)
        field.stringValue = "mine"

        template.metaWithId(128)?.stringValue = "Excav"
        template.reconcileVisibility()

        XCTAssertEqual(field.storedValue, "mine")
        XCTAssertEqual(tallyOf(template), "Z")
    }

    /// Only the card showing has observers: a field on another card that
    /// hides meanwhile keeps its value, and building that card later only
    /// records what it finds.
    func testATransitionOffTheShownCardDoesNothing() throws {
        let template = try yellowCard { pb, _ in
            let other = try! XCTUnwrap(pb.formCards.firstIndex(where: { !$0.root }))
            var field = textField(9901, "Offscreen")
            field.visibility = shownWhilePlant(is: "Bucket", clear: true)
            pb.formCards[other].textFields.append(field)
        }
        let field = try XCTUnwrap(template.fieldWithDataId(9901) as? AMSTextField)
        template.metaWithId(128)?.stringValue = "Bucket"
        try render(template)
        field.stringValue = "keep"

        template.metaWithId(128)?.stringValue = "Excav"
        template.reconcileVisibility()
        XCTAssertEqual(field.storedValue, "keep")

        let otherCard = try XCTUnwrap(field.rootCard)
        template.retireLiveCards()
        try render(template, cardId: otherCard.cardId)
        XCTAssertEqual(field.storedValue, "keep")
        XCTAssertFalse(template.isLive(cardId: try XCTUnwrap(template.rootCard()).cardId))
    }

    // MARK: - Inline entries (#168, #248)

    /// A bound inline row: on an editable message a popup takes its first
    /// choice and a switch its "off" side whether or not they show, and
    /// every capture media field raises its value change, hidden or not.
    func testAnInlineRowDefaultsHiddenChoicesAndRaisesMedia() throws {
        func entry() throws -> AMSTemplate {
            try yellowCard { pb, root in
                var popup = choiceGroup(9951, "HiddenPopup", type: .popup, order: 901)
                popup.visibility = shownWhilePlant(is: "Bucket")
                var toggle = choiceGroup(9952, "HiddenSwitch", type: .exclusive, choices: ["On", "Off"], asSwitch: true, order: 902)
                toggle.visibility = shownWhilePlant(is: "Bucket")
                pb.formCards[root].choiceGroupFields += [popup, toggle]
                var photo = mediaField(9953, "HiddenPhoto", type: .image, order: 903)
                photo.visibility = shownWhilePlant(is: "Bucket")
                pb.formCards[root].mediaFields.append(photo)
                tally(&pb, "P", dataIds: [9951])
                tally(&pb, "S", dataIds: [9952])
                tally(&pb, "I", dataIds: [9953])
            }
        }
        let editable = try entry()
        editable.onInlineEntryBound(editable: true, zinData: nil)
        XCTAssertEqual((editable.fieldWithDataId(9951) as? AMSChoiceGroupField)?.singleValue, 0)
        XCTAssertEqual((editable.fieldWithDataId(9952) as? AMSChoiceGroupField)?.singleValue, 1)
        XCTAssertEqual(tallyOf(editable), "PI", "the switch default is silent inline")

        // Scrolled back: bound again, and the media field raises again.
        editable.onInlineEntryBound(editable: true, zinData: nil)
        XCTAssertEqual(tallyOf(editable), "PII")

        let readOnly = try entry()
        readOnly.onInlineEntryBound(editable: false, zinData: nil)
        XCTAssertEqual((readOnly.fieldWithDataId(9951) as? AMSChoiceGroupField)?.singleValue, -1)
        XCTAssertEqual(tallyOf(readOnly), "I")
    }

    // MARK: - Embedded entries and table rows

    /// The Daily Timesheet and its Timesheet Hour Entry child, both stored so
    /// entries can be made, each with a Tally metadata entry. The parent's
    /// Timesheet card is embedded on its root card when `embedded` is set.
    private func timesheet(embedded: Bool = true, asTable: Bool = false,
                           parent editParent: (inout Ams_Protos_Template, Int) -> Void = { _, _ in },
                           child editChild: (inout Ams_Protos_Template) -> Void = { _ in })
        throws -> (zinData: ZinData, template: AMSTemplate, container: ModelContainer) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        func fixture(_ name: String, _ edit: (inout Ams_Protos_Template) -> Void) throws -> Ams_Protos_Template {
            let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)")
            var opts = TextFormatDecodingOptions()
            opts.ignoreUnknownFields = true
            var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
            DailyTimesheetTests.convertForMobile(&pb)
            var tally = Ams_Protos_MetaData()
            tally.dataID = Self.tallyId
            tally.key = "Tally"
            pb.metaData.append(tally)
            edit(&pb)
            return pb
        }
        let parent = try fixture("3. Daily Timesheet_proto.txt") { pb in
            let root = pb.formCards.firstIndex(where: { $0.root })!
            pb.listCards[0].embedable = embedded
            pb.listCards[0].displayAsTable = asTable
            if embedded {
                var field = Ams_Protos_Template.EmbeddedListCardField()
                field.label = "Entries"
                field.externalID = 9971
                field.dataID = 9971
                field.order = 999
                field.listCardID = pb.listCards[0].externalID
                pb.formCards[root].embeddedListCardFields.append(field)
            }
            editParent(&pb, root)
        }
        let child = try fixture("Timesheet Hour Entry_proto.txt", editChild)
        for pb in [parent, child] {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        return (zinData, try XCTUnwrap(zinData.templateFor(numericId: parent.externalNumericID)), container)
    }

    /// A message holding `count` Timesheet rows.
    private func timesheetMessage(rows count: Int) -> ZinMessage {
        var rows = MessageItem(id: 41, key: "Timesheet", type: .MAPARRAY, stringValue: "", stringArrayValue: [], intValue: 0,
                               intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        rows.mapArrayValue = (0..<count).map { _ in MapArray(items: [item(12, "1.00")]) }
        return newMessage([rows])
    }

    /// An embedded card's entries are built with the card that embeds them,
    /// each as a form of its own.
    func testEmbeddedEntriesAreBuiltWithTheirCard() throws {
        let (zinData, template, _) = try timesheet()
        _ = template.load(timesheetMessage(rows: 1), zinData: zinData)
        let entry = try XCTUnwrap(template.getAllListCards().first?.templates.first)
        let breakGroup = try XCTUnwrap(entry.fieldWithDataId(19) as? AMSChoiceGroupField)
        XCTAssertEqual(breakGroup.singleValue, -1, "loaded as stored")

        template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: true, zinData: zinData)
        XCTAssertEqual(breakGroup.singleValue, 0, "built with its card: the popup's display default")
        XCTAssertTrue(entry.isLive(cardId: try XCTUnwrap(entry.rootCard()).cardId))
    }

    /// Android builds every view of the card, embedded entries' included,
    /// before any value change it raised runs: a field above the embedded
    /// card sees the entries' defaults already in place.
    func testEmbeddedEntriesAreBuiltBeforeTheCardsValueChangesRun() throws {
        let (zinData, template, _) = try timesheet(parent: { pb, root in
            pb.formCards[root].choiceGroupFields.append(choiceGroup(9401, "Shift", type: .popup, order: 1))
            pb.jsFunctions += """

                function sawBreak(m) {
                    var t = m.Timesheet;
                    return { data: { Tally: (t && t[0] && t[0].TSBreak && t[0].TSBreak.length) ? 'defaulted' : 'empty' } };
                }
                """
            var action = Ams_Protos_Template.Action()
            action.type = .jsFunction
            action.jsFunctionName = "sawBreak"
            var e = Ams_Protos_Template.Event()
            e.type = .valueChange
            e.sourceDataID = [9401]
            action.event = e
            pb.action.append(action)
        })
        _ = template.load(timesheetMessage(rows: 1), zinData: zinData)
        template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: true, zinData: zinData)
        XCTAssertEqual(tallyOf(template), "defaulted")
    }

    /// An embedded table on the card being shown rebuilds its rows when a JS
    /// result replaces its list; flat entries, or a card not showing, don't.
    func testAJSListOnAShownEmbeddedTableBuildsItsRows() throws {
        func filled(asTable: Bool, live: Bool) throws -> Int {
            let (zinData, template, _) = try timesheet(asTable: asTable, parent: { pb, _ in
                pb.jsFunctions += "\nfunction fill(m) { return { data: { Timesheet: [ { Hours: '2' } ] } }; }"
                var action = Ams_Protos_Template.Action()
                action.type = .jsFunction
                action.jsFunctionName = "fill"
                var e = Ams_Protos_Template.Event()
                e.type = .named
                e.sourceEventName = "fill"
                action.event = e
                pb.action.append(action)
            })
            _ = template.load(timesheetMessage(rows: 0), zinData: zinData)
            template.onCardRendered(try XCTUnwrap(template.rootCard()), editable: true, zinData: zinData)
            if !live { template.retireLiveCards() }
            template.onJSnamed(eventName: "fill", zinData: zinData)
            let entry = try XCTUnwrap(template.getAllListCards().first?.templates.first)
            return try XCTUnwrap(entry.fieldWithDataId(19) as? AMSChoiceGroupField).singleValue
        }
        XCTAssertEqual(try filled(asTable: true, live: true), 0, "the table's new row is built")
        XCTAssertEqual(try filled(asTable: false, live: true), -1, "flat entries are built once, with the card")
        XCTAssertEqual(try filled(asTable: true, live: false), -1, "no table is showing")
    }

    /// A table row's cells are every field of the entry, whatever card it
    /// sits on (AMSUITable.kt:59), and each row raises its own changes.
    func testATableRowIsBuiltFromEveryCardOfTheEntry() throws {
        let (zinData, template, _) = try timesheet(embedded: false, asTable: true, child: { pb in
            var second = Ams_Protos_Template.FormCard()
            second.name = "More"
            second.externalID = 77
            second.root = false
            var date = Ams_Protos_Template.DateField()
            date.label = "Logged"; date.externalLabel = "Logged"
            date.externalID = 9981; date.dataID = 9981; date.order = 0
            date.dateType = .dateTime
            date.defaultToCurrentTime = true
            second.dateFields.append(date)
            pb.formCards.append(second)
            pb.formCards[0].mediaFields.append(mediaField(9982, "Snap", type: .image, order: 99))
            tally(&pb, "I", dataIds: [9982])
        })
        _ = template.load(timesheetMessage(rows: 2), zinData: zinData)
        let entries = try XCTUnwrap(template.getAllListCards().first?.templates)
        XCTAssertEqual(entries.count, 2)

        AMSTemplate.renderTableRows(entries, editable: true, zinData: zinData)

        for entry in entries {
            XCTAssertEqual((entry.fieldWithDataId(9981) as? AMSDateField)?.hasValue, true, "a cell on the entry's second card")
            XCTAssertTrue(entry.isLive(cardId: 77))
            XCTAssertEqual(tallyOf(entry), "I", "each row raises its own media change once")
        }
    }

    /// Back from a screen pushed over the card, a RecyclerView binds only
    /// the entry a list was picked for; the other rows kept their views.
    func testAnInlineRowIsBoundAgainAfterAPushOnlyForAPickInIt() throws {
        let (zinData, template, container) = try timesheet(embedded: false, child: { pb in
            pb.formCards[0].mediaFields.append(mediaField(9982, "Snap", type: .image, order: -1))
            tally(&pb, "I", dataIds: [9982])
        })
        _ = template.load(timesheetMessage(rows: 2), zinData: zinData)
        let listCard = try XCTUnwrap(template.getAllListCards().first)
        XCTAssertTrue(listCard.allowEdit)
        let (first, second) = (listCard.templates[0], listCard.templates[1])

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // Inline entries are drawn open, each taller than the screen: a
        // window tall enough for both keeps both in view.
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 4000)
        window.rootViewController = UIHostingController(rootView: ListCardHost(zinData: zinData, listCard: listCard)
            .modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(1)) }
        settle()
        XCTAssertEqual(tallyOf(first), "I", "bound as it came into view")
        XCTAssertEqual(tallyOf(second), "I")

        zinData.path.append(Route.settings)
        settle()
        zinData.path.removeLast()
        settle()
        XCTAssertEqual(tallyOf(first), "I", "nothing picked: not bound again")
        XCTAssertEqual(tallyOf(second), "I")

        zinData.path.append(Route.settings)
        settle()
        let jobField = try XCTUnwrap(first.fieldWithDataId(7) as? AMSListField)
        jobField.listItm = ListItem(items: [item(1, "J1")])
        zinData.path.removeLast()
        settle()
        XCTAssertEqual(tallyOf(first), "II", "a list picked for it: bound again")
        XCTAssertEqual(tallyOf(second), "I")
    }
}

/// A list card on a navigation stack, as the form shows it.
private struct ListCardHost: View {
    @Bindable var zinData: ZinData
    let listCard: AMSListCard

    var body: some View {
        NavigationStack(path: $zinData.path) {
            ZinListCardView(listCard: listCard)
                .navigationDestination(for: Route.self) { _ in Text("sub-screen") }
        }
    }
}

/// The app's navigation in miniature, resolving the detail route to the real
/// screen.
private struct FormHost: View {
    @Bindable var zinData: ZinData

    var body: some View {
        NavigationStack(path: $zinData.path) {
            Text("root")
                .navigationDestination(for: Route.self) { route in
                    if case .templatesDetail(let template, let message) = route {
                        ZinTemplateDetailView(template: template, message: message)
                    } else {
                        Text("sub-screen")
                    }
                }
        }
    }
}
