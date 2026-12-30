//
//  FieldViewsTests.swift
//  TranssendTests
//
//  How single fields present themselves, against Android's field views:
//  choice groups (AMSUIChoiceGroup.kt — switch, popup, radio, checkbox,
//  horizontal, read-only text), the date pickers (Alerts.java:92-118 and the
//  pickers it opens), the range row (AMSUIRangeField.kt), text fields'
//  leading icons and hints (AMSUITextField.kt) and button fields
//  (AMSUIButtonField.kt).
//

import XCTest
import SwiftUI
import SwiftProtobuf
import CoreText
@testable import Transsend

@MainActor
final class FieldViewsTests: XCTestCase {

    // MARK: - Builders

    private func text(_ id: Int32, _ label: String, type: Ams_Protos_Template.TextField.TypeEnum = .singleLine,
                      showLabel: Bool = true, icon: String? = nil) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = type
        f.showLabel = showLabel
        if let icon { f.leadingIcon = icon }
        return f
    }

    private func choice(_ id: Int32, _ label: String, _ type: Ams_Protos_Template.ChoiceGroupField.TypeEnum,
                        _ choices: [String], horizontal: Bool = false, asSwitch: Bool = false,
                        required: Bool = false) -> Ams_Protos_Template.ChoiceGroupField {
        var f = Ams_Protos_Template.ChoiceGroupField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = type
        f.choices = choices
        f.showLabel = true
        f.isRequired = required
        if horizontal { f.displayHorizontal = true }
        if asSwitch { f.showAsSwitch = true }
        return f
    }

    private func date(_ id: Int32, _ label: String, _ type: Ams_Protos_Template.DateField.TypeEnum,
                      interval: Int32? = nil, wheel: Bool = false) -> Ams_Protos_Template.DateField {
        var f = Ams_Protos_Template.DateField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.dateType = type
        f.showLabel = true
        f.defaultToCurrentTime = false
        if let interval { f.minuteInterval = interval }
        if wheel { f.style = .wheel }
        return f
    }

    private func range(_ id: Int32, _ label: String, min: Int32 = 0, max: Int32 = 10, initial: Int32 = 3) -> Ams_Protos_Template.RangeField {
        var f = Ams_Protos_Template.RangeField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.minValue = min
        f.maxValue = max
        f.initialValue = initial
        f.showLabel = true
        return f
    }

    private func button(_ id: Int32, _ label: String) -> Ams_Protos_Template.ButtonField {
        var f = Ams_Protos_Template.ButtonField()
        f.label = label
        f.externalID = id
        f.order = id
        f.showLabel = true
        return f
    }

    private func template(_ build: (inout Ams_Protos_Template.FormCard) -> Void) throws -> AMSTemplate {
        var pb = Ams_Protos_Template()
        pb.name = "Fields"
        pb.externalID = "fv-1"
        pb.externalNumericID = 7401
        pb.root = true
        var c = Ams_Protos_Template.FormCard()
        c.name = "Fields"
        c.root = true
        c.externalID = 1
        c.order = 1
        build(&c)
        pb.formCards = [c]
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.adoptStatus(of: nil)
        return template
    }

    private func field<F: AMSField>(_ template: AMSTemplate, _ id: Int, as type: F.Type = F.self) throws -> F {
        try XCTUnwrap(template.getAllFields().first { $0.fieldId == id } as? F)
    }

    private func render<V: View>(_ view: V) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view.environment(ZinData()))
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        window.isHidden = true
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    /// The window's UITextFields, in layout order.
    private func textFields(in view: UIView) -> [UITextField] {
        ((view as? UITextField).map { [$0] } ?? []) + view.subviews.flatMap { textFields(in: $0) }
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func utcDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int = 0, _ ns: Int = 0) -> Date {
        utc.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s, nanosecond: ns))!
    }

    // MARK: - Forms to draw

    private func choicesTemplate(editable: Bool) throws -> AMSTemplate {
        let t = try template { c in
            c.choiceGroupFields = [
                choice(1, "Popup", .popup, ["Yes", "No", "N/A"], required: true),
                choice(2, "Radio", .exclusive, ["Alpha", "Bravo", "Charlie"]),
                choice(3, "Radio across", .exclusive, ["Left", "Right", "Middle", "Somewhere else", "Nowhere"], horizontal: true),
                choice(4, "Switch", .exclusive, ["On", "Off"], asSwitch: true, required: true),
                choice(5, "Checks", .multiple, ["X-ray", "Yankee", "Zulu"]),
                choice(6, "Checks across", .multiple, ["One", "Two", "Three", "Four", "Five", "Six"], horizontal: true),
                choice(7, "Popup across", .popup, ["Short", "A much longer choice"], horizontal: true),
            ]
        }
        let multi = try field(t, 5, as: AMSChoiceGroupField.self)
        multi.boolArrayVal = [true, false, true]
        try field(t, 2, as: AMSChoiceGroupField.self).singleValue = 1
        if !editable {
            t.messageEditable = false
            try field(t, 1, as: AMSChoiceGroupField.self).singleValue = 2
            try field(t, 4, as: AMSChoiceGroupField.self).singleValue = 0
        }
        t.onCardRendered(try XCTUnwrap(t.rootCard()), editable: editable, zinData: nil)
        return t
    }

    private func miscTemplate(editable: Bool) throws -> AMSTemplate {
        let t = try template { c in
            c.textFields = [
                text(10, "(reason for Fault)", showLabel: false),
                text(11, "Truck", icon: "truck"),
                text(12, "Clock", icon: "clock"),
                text(13, "Unknown icon", icon: "no-such-icon"),
                text(14, "Notes unlabelled", type: .multiline, showLabel: false),
            ]
            c.dateFields = [date(20, "Date", .date), date(21, "Date and time", .dateTime), date(22, "Time", .time)]
            c.rangeFields = [range(30, "Gauge")]
            c.buttonFields = [button(40, "Calculate")]
        }
        let ms = Int64(Date(timeIntervalSince1970: 1_790_000_000).timeIntervalSince1970) * 1000
        for id in [20, 21, 22] { try field(t, id, as: AMSDateField.self).longValue = ms }
        if !editable { t.messageEditable = false }
        t.onCardRendered(try XCTUnwrap(t.rootCard()), editable: editable, zinData: nil)
        return t
    }

    private func form(_ t: AMSTemplate) throws -> some View {
        let card = try XCTUnwrap(t.rootCard() as? AMSFormCard)
        return Form { ZinFormCardView(formCard: card) }
    }

    // MARK: - Choice groups (#98, #220, #102, #112, #113)

    /// Android `isHorizontal()` is displayHorizontal or showAsSwitch
    /// (AMSUIChoiceGroup.kt:27); a group is drawn as a switch only when it
    /// is exclusive, shown as one (exactly two template choices) and offers
    /// two choices to set on and off.
    func testHorizontalAndSwitchRules() throws {
        let t = try template { c in
            c.choiceGroupFields = [
                choice(1, "Switch", .exclusive, ["On", "Off"], asSwitch: true),
                choice(2, "Three", .exclusive, ["A", "B", "C"], asSwitch: true),
                choice(3, "Popup", .popup, ["A", "B"], asSwitch: true),
                choice(4, "Across", .multiple, ["A", "B"], horizontal: true),
                choice(5, "Plain", .exclusive, ["A", "B"]),
            ]
        }
        let toggle = try field(t, 1, as: AMSChoiceGroupField.self)
        XCTAssertTrue(toggle.showAsSwitch)
        XCTAssertTrue(toggle.isHorizontal)
        XCTAssertTrue(toggle.drawsSwitch(choiceCount: 2))
        XCTAssertFalse(toggle.drawsSwitch(choiceCount: 1), "one dynamic choice has no off side; Android crashes")
        let three = try field(t, 2, as: AMSChoiceGroupField.self)
        XCTAssertFalse(three.showAsSwitch, "showAsSwitch needs exactly two choices (AMSChoiceGroup.java:94-96)")
        XCTAssertFalse(three.isHorizontal)
        XCTAssertFalse(three.drawsSwitch(choiceCount: 3))
        let popup = try field(t, 3, as: AMSChoiceGroupField.self)
        XCTAssertTrue(popup.isHorizontal, "a popup flagged as a switch is only as wide as it needs")
        XCTAssertFalse(popup.drawsSwitch(choiceCount: 2))
        let across = try field(t, 4, as: AMSChoiceGroupField.self)
        XCTAssertTrue(across.isHorizontal)
        let plain = try field(t, 5, as: AMSChoiceGroupField.self)
        XCTAssertFalse(plain.isHorizontal)
        XCTAssertFalse(plain.drawsSwitch(choiceCount: 2))
    }

    /// A switch's label goes on its row, beside it, on a form or an
    /// embedded entry while the container takes input (AMSUI.kt:197-229),
    /// always in the inline editor (ListCardRecyclerFragment.kt:418-428), and
    /// never in a table cell; only while the switch itself is drawn.
    func testASwitchIsLabelledOnItsOwnRow() throws {
        let t = try template { c in
            c.choiceGroupFields = [choice(1, "Switch", .exclusive, ["On", "Off"], asSwitch: true),
                                   choice(2, "Radio", .exclusive, ["On", "Off"])]
        }
        let toggle = try field(t, 1, as: AMSChoiceGroupField.self)
        for context in [ZinEntryContext.form] {
            XCTAssertTrue(context.labelsBesideSwitch(toggle, editable: true, containerEditable: true))
            XCTAssertFalse(context.labelsBesideSwitch(toggle, editable: true, containerEditable: false),
                           "an editableDataId switch on a read-only form stays under its label")
            XCTAssertFalse(context.labelsBesideSwitch(toggle, editable: false, containerEditable: true),
                           "read-only shows the selection under the label")
        }
        XCTAssertTrue(ZinEntryContext.inlineListCard.labelsBesideSwitch(toggle, editable: true, containerEditable: false))
        XCTAssertFalse(ZinEntryContext.table.labelsBesideSwitch(toggle, editable: true, containerEditable: true))
        XCTAssertFalse(ZinEntryContext.form.labelsBesideSwitch(try field(t, 2), editable: true, containerEditable: true))
        // Where the switch sits on that row: right after its label in the
        // inline editor's wrap-content row (ListCardRecyclerFragment.kt:
        // 418-428, 1366), at the row's end elsewhere, a table cell included
        // (MATCH_PARENT, outside the centring row: AMSUIChoiceGroup.kt:
        // 99-102, 187-188).
        XCTAssertTrue(ZinEntryContext.inlineListCard.switchFollowsLabel)
        for context in [ZinEntryContext.form, .table] {
            XCTAssertFalse(context.switchFollowsLabel)
        }
    }

    /// A switch group whose dynamic choices are fewer than two draws radio
    /// buttons, so it keeps its label over it.
    func testADynamicSwitchWithOneChoiceKeepsItsLabelOver() throws {
        let t = try template { c in
            c.textFields = [text(60, "Source")]
            var dynamic = choice(1, "Switch", .exclusive, ["On", "Off"], asSwitch: true)
            dynamic.isDynamic = true
            dynamic.choicesDataID = 60
            dynamic.valueDataID = 61
            c.choiceGroupFields = [dynamic]
        }
        let toggle = try field(t, 1, as: AMSChoiceGroupField.self)
        try field(t, 60, as: AMSTextField.self).stringValue = "Only"
        XCTAssertFalse(ZinEntryContext.form.labelsBesideSwitch(toggle, editable: true, containerEditable: true))
        try field(t, 60, as: AMSTextField.self).stringValue = "Yes,No"
        XCTAssertTrue(ZinEntryContext.form.labelsBesideSwitch(toggle, editable: true, containerEditable: true))
    }

    /// The inline editor's row is horizontal for any group whose
    /// `showAsSwitch()` holds — displayAsSwitch and two template choices —
    /// whatever its type or editability, so the label is followed by the
    /// switch, the popup, the checkboxes or the selection as text
    /// (ListCardRecyclerFragment.kt:417-428, 1305-1567). Elsewhere only a
    /// switch drawn for input is labelled on its row.
    func testTheInlineEditorLabelsEverySwitchFlaggedGroupOnItsRow() throws {
        let t = try template { c in
            c.choiceGroupFields = [choice(1, "Switch", .exclusive, ["On", "Off"], asSwitch: true),
                                   choice(2, "Popup", .popup, ["A", "B"], asSwitch: true),
                                   choice(3, "Checks", .multiple, ["X", "Y"], asSwitch: true),
                                   choice(4, "Three", .exclusive, ["A", "B", "C"], asSwitch: true),
                                   choice(5, "Radio", .exclusive, ["On", "Off"])]
        }
        for id in [1, 2, 3] {
            let group = try field(t, id, as: AMSChoiceGroupField.self)
            for (editable, container) in [(true, true), (false, true), (true, false), (false, false)] {
                XCTAssertTrue(ZinEntryContext.inlineListCard.labelsBesideSwitch(group, editable: editable,
                                                                                 containerEditable: container),
                              "group \(id), editable \(editable), container \(container)")
            }
        }
        for id in [4, 5] {
            XCTAssertFalse(ZinEntryContext.inlineListCard.labelsBesideSwitch(try field(t, id), editable: true,
                                                                              containerEditable: true),
                           "group \(id): showAsSwitch() doesn't hold")
        }
        for context in [ZinEntryContext.form, .table] {
            XCTAssertFalse(context.labelsBesideSwitch(try field(t, 2), editable: true, containerEditable: true))
            XCTAssertFalse(context.labelsBesideSwitch(try field(t, 3), editable: true, containerEditable: true))
            XCTAssertFalse(context.labelsBesideSwitch(try field(t, 1), editable: false, containerEditable: true))
        }

        // Drawn in the inline editor, taking input and not.
        for editable in [true, false] {
            let drawn = try template { c in
                c.choiceGroupFields = [choice(1, "Switch", .exclusive, ["On", "Off"], asSwitch: true),
                                       choice(2, "Popup", .popup, ["A", "B"], asSwitch: true),
                                       choice(3, "Checks", .multiple, ["X", "Y"], asSwitch: true)]
            }
            if !editable { drawn.messageEditable = false }
            drawn.onCardRendered(try XCTUnwrap(drawn.rootCard()), editable: editable, zinData: nil)
            try render(try form(drawn).environment(\.zinEntryContext, .inlineListCard))
            withExtendedLifetime(drawn) {}
        }
    }

    /// Read-only, a group shows its selection as text (AMSUIChoiceGroup.kt:
    /// 192-196): every selected label in index order, joined with ", " —
    /// Android stops after the first (AMSChoiceGroup.java:103-123) — and
    /// nothing with nothing selected.
    func testReadOnlySelectionText() throws {
        let t = try template { c in
            c.choiceGroupFields = [choice(1, "Checks", .multiple, ["X", "Y", "Z"]),
                                   choice(2, "Radio", .exclusive, ["A", "B"]),
                                   choice(3, "Popup", .popup, ["P", "Q"])]
        }
        let checks = try field(t, 1, as: AMSChoiceGroupField.self)
        XCTAssertEqual(checks.selectionText(in: t), "")
        checks.boolArrayVal = [false, true, true]
        XCTAssertEqual(checks.selectionText(in: t), "Y, Z")
        checks.boolArrayVal = [true, false, true]
        XCTAssertEqual(checks.selectionText(in: t), "X, Z")
        let radio = try field(t, 2, as: AMSChoiceGroupField.self)
        XCTAssertEqual(radio.selectionText(in: t), "")
        radio.singleValue = 1
        XCTAssertEqual(radio.selectionText(in: t), "B")
        let popup = try field(t, 3, as: AMSChoiceGroupField.self)
        popup.singleValue = 5
        XCTAssertEqual(popup.selectionText(in: t), "", "an index past the end shows nothing")
    }

    /// A dynamic group's read-only text is its label among the choices the
    /// user picked from, as it is sent.
    func testReadOnlySelectionTextOfADynamicGroup() throws {
        let t = try template { c in
            c.textFields = [text(60, "Source")]
            var dynamic = choice(1, "Colour", .exclusive, ["Template A", "Template B"])
            dynamic.isDynamic = true
            dynamic.choicesDataID = 60
            dynamic.valueDataID = 61
            c.choiceGroupFields = [dynamic]
        }
        try field(t, 60, as: AMSTextField.self).stringValue = "Red,Green,Blue"
        let colour = try field(t, 1, as: AMSChoiceGroupField.self)
        colour.singleValue = 1
        XCTAssertEqual(colour.selectionText(in: t), "Green")
    }

    /// A popup offers only its choices: the blank row is there only while
    /// it holds none (or one past the end), and picking it writes nothing,
    /// so a value once chosen can't be unchosen and fail required.
    func testAPopupCannotBePickedBlank() {
        XCTAssertEqual(ZinChoiceGroupFieldView.popupRow(for: -1, choiceCount: 3), -1)
        XCTAssertEqual(ZinChoiceGroupFieldView.popupRow(for: 1, choiceCount: 3), 1)
        XCTAssertEqual(ZinChoiceGroupFieldView.popupRow(for: 3, choiceCount: 3), -1, "shrunk dynamic choices")
        XCTAssertEqual(ZinChoiceGroupFieldView.popupWrite(row: 2, over: 0), 2)
        XCTAssertNil(ZinChoiceGroupFieldView.popupWrite(row: -1, over: 0), "the blank is no choice")
        XCTAssertNil(ZinChoiceGroupFieldView.popupWrite(row: -1, over: -1))
        XCTAssertNil(ZinChoiceGroupFieldView.popupWrite(row: 1, over: 1), "the same choice again changes nothing")
    }

    /// Every presentation draws: editable groups of each kind, horizontal
    /// and not, and all of them read-only.
    func testEveryChoiceGroupPresentationRenders() throws {
        for editable in [true, false] {
            let t = try choicesTemplate(editable: editable)
            try render(try form(t))
            withExtendedLifetime(t) {}
        }
    }

    // MARK: - Dates (#126, #137, #138, #140)

    /// A time field picks its day too, on a Date page; its Date page is on
    /// wheels whenever its time is. WHEEL style or an interval zeroes the
    /// seconds when the time moves; UIDatePicker can't step by an interval
    /// that doesn't divide the hour.
    func testDatePickerRules() throws {
        let t = try template { c in
            c.dateFields = [date(1, "Time", .time), date(2, "Time 15", .time, interval: 15),
                            date(3, "Time wheel", .time, wheel: true), date(4, "Date", .date),
                            date(5, "Date wheel", .date, wheel: true), date(6, "When 7", .dateTime, interval: 7),
                            date(7, "When 30", .dateTime, interval: 30)]
        }
        let time = try field(t, 1, as: AMSDateField.self)
        XCTAssertTrue(time.picksDateWithTime)
        XCTAssertFalse(time.picksDateOnWheels, "DateTimeComboPickerFragment's calendar")
        XCTAssertFalse(time.timeWheelZeroesSeconds, "the standard picker keeps them")
        XCTAssertFalse(time.needsIntervalWheel)
        let time15 = try field(t, 2, as: AMSDateField.self)
        XCTAssertTrue(time15.picksDateOnWheels, "WheelComboPickerFragment")
        XCTAssertTrue(time15.timeWheelZeroesSeconds)
        XCTAssertFalse(time15.needsIntervalWheel, "15 divides the hour")
        XCTAssertTrue(try field(t, 3, as: AMSDateField.self).picksDateOnWheels)
        XCTAssertTrue(try field(t, 3, as: AMSDateField.self).timeWheelZeroesSeconds)
        let day = try field(t, 4, as: AMSDateField.self)
        XCTAssertFalse(day.picksDateWithTime)
        XCTAssertFalse(day.picksDateOnWheels)
        XCTAssertTrue(try field(t, 5, as: AMSDateField.self).picksDateOnWheels, "WheelDatePicker")
        let when7 = try field(t, 6, as: AMSDateField.self)
        XCTAssertFalse(when7.picksDateWithTime, "a date-time field's parts have their own pickers")
        XCTAssertFalse(when7.picksDateOnWheels, "its date part has only its style (Alerts.java:107-118)")
        XCTAssertTrue(when7.timeWheelZeroesSeconds)
        XCTAssertTrue(when7.needsIntervalWheel)
        XCTAssertFalse(try field(t, 7, as: AMSDateField.self).needsIntervalWheel)
    }

    /// Android's interval wheels: 0, n, 2n … under 60, two digits, hours
    /// 00-23 or 01-12 with AM/PM (IntervalTimePickerDialog.java:118-187,
    /// 256-266; the adapters' "%1$02d").
    func testIntervalWheelColumns() {
        let seven = ZinTimeWheel(interval: 7, display24Hrs: false)
        XCTAssertEqual(seven.minutes, [0, 7, 14, 21, 28, 35, 42, 49, 56])
        XCTAssertEqual(seven.hours, Array(1...12))
        XCTAssertEqual(seven.columns.count, 3)
        XCTAssertEqual(seven.columns[0].first, "01")
        XCTAssertEqual(seven.columns[1].prefix(3), ["00", "07", "14"])
        XCTAssertEqual(seven.columns[2], ["AM", "PM"])
        let quarter = ZinTimeWheel(interval: 25, display24Hrs: true)
        XCTAssertEqual(quarter.minutes, [0, 25, 50])
        XCTAssertEqual(quarter.hours, Array(0...23))
        XCTAssertEqual(quarter.columns.count, 2, "no AM/PM wheel on a 24-hour clock")
    }

    /// The rows showing a time, and the time rows set: seconds and
    /// milliseconds 0, the day kept (`setTime`). A minute off the interval
    /// shows 00, as Android's wheel does. Unlike Android, whose AM/PM wheel
    /// reads noon as AM, noon is 12 PM and midnight 12 AM.
    func testIntervalWheelRowsAndWrites() {
        let wheel12 = ZinTimeWheel(interval: 7, display24Hrs: false)
        XCTAssertEqual(wheel12.rows(for: utcDate(2026, 9, 28, 12, 14), calendar: utc), [11, 2, 1], "12:14 PM")
        XCTAssertEqual(wheel12.rows(for: utcDate(2026, 9, 28, 0, 0), calendar: utc), [11, 0, 0], "12:00 AM")
        XCTAssertEqual(wheel12.rows(for: utcDate(2026, 9, 28, 19, 49), calendar: utc), [6, 7, 1], "7:49 PM")
        XCTAssertEqual(wheel12.rows(for: utcDate(2026, 9, 28, 9, 10), calendar: utc)[1], 0, "10 isn't on the interval")

        let seed = utcDate(2026, 9, 28, 9, 10, 33, 500_000_000)
        XCTAssertEqual(wheel12.date(settingRows: [11, 2, 1], on: seed, calendar: utc), utcDate(2026, 9, 28, 12, 14))
        XCTAssertEqual(wheel12.date(settingRows: [11, 0, 0], on: seed, calendar: utc), utcDate(2026, 9, 28, 0, 0))
        XCTAssertEqual(wheel12.date(settingRows: [0, 8, 1], on: seed, calendar: utc), utcDate(2026, 9, 28, 13, 56))
        XCTAssertEqual(wheel12.date(settingRows: [8, 0, 0], on: seed, calendar: utc), utcDate(2026, 9, 28, 9, 0),
                       "moving a wheel over an off-interval minute writes the 00 it shows")

        let wheel24 = ZinTimeWheel(interval: 25, display24Hrs: true)
        XCTAssertEqual(wheel24.rows(for: utcDate(2026, 9, 28, 19, 50), calendar: utc), [19, 2])
        XCTAssertEqual(wheel24.date(settingRows: [23, 1], on: seed, calendar: utc), utcDate(2026, 9, 28, 23, 25))
        XCTAssertEqual(wheel24.date(settingRows: [30, 1], on: seed, calendar: utc), seed, "no such row writes nothing")
    }

    /// A picker page changes only its own part: the Date page the day, the
    /// Time page the hour and minute. The Time page keeps the seconds of the
    /// standard picker and zeroes them (and the milliseconds) on Android's
    /// wheels; picking a date never touches them.
    func testPickerPagesMergeIntoTheValue() {
        let current = utcDate(2026, 9, 28, 9, 10, 33, 250_000_000)
        let pickedDay = utcDate(2027, 1, 2, 17, 45, 5)
        XCTAssertEqual(ZinUIDatePicker.merged(pickedDay, into: current, mode: .date, zeroesSeconds: true, calendar: utc),
                       utcDate(2027, 1, 2, 9, 10, 33, 250_000_000))
        let pickedTime = utcDate(2020, 5, 5, 17, 45, 5)
        XCTAssertEqual(ZinUIDatePicker.merged(pickedTime, into: current, mode: .time, zeroesSeconds: false, calendar: utc),
                       utcDate(2026, 9, 28, 17, 45, 33, 250_000_000))
        XCTAssertEqual(ZinUIDatePicker.merged(pickedTime, into: current, mode: .time, zeroesSeconds: true, calendar: utc),
                       utcDate(2026, 9, 28, 17, 45, 0, 0))
    }

    /// Each picker sheet draws: a time field's pages, an interval wheel on
    /// either clock, and a date-time field's parts.
    func testPickerSheetsRender() throws {
        let t = try template { c in
            c.dateFields = [date(1, "Time", .time), date(2, "Break", .time, interval: 7),
                            date(3, "Arrive", .dateTime, interval: 25), date(4, "Day", .date, wheel: true)]
            c.dateFields[2].display24Hrs = true
        }
        try render(ZinDatePickerSheet(field: try field(t, 1), part: .time) { _ in })
        try render(ZinDatePickerSheet(field: try field(t, 2), part: .time) { _ in })
        try render(ZinDatePickerSheet(field: try field(t, 3), part: .time) { _ in })
        try render(ZinDatePickerSheet(field: try field(t, 3), part: .date) { _ in })
        try render(ZinDatePickerSheet(field: try field(t, 4), part: .date) { _ in })
        withExtendedLifetime(t) {}
    }

    // MARK: - Range (#83)

    /// The value beside the bar is a whole number ("3", not "3.0"), and
    /// blank once the value has gone (AMSUIRangeField.kt:48, 95-105).
    func testRangeShowsAWholeNumber() throws {
        let t = try template { c in c.rangeFields = [range(1, "Gauge", min: -5, max: 10, initial: 3)] }
        let gauge = try field(t, 1, as: AMSRangeField.self)
        t.onCardRendered(try XCTUnwrap(t.rootCard()), editable: true, zinData: nil)
        XCTAssertEqual(gauge.displayValue, "3")
        gauge.setValue = -4
        XCTAssertEqual(gauge.displayValue, "-4")
        gauge.clearStoredValue()
        XCTAssertEqual(gauge.displayValue, "")
        try render(ZinRangeFieldView(rangeField: gauge, editable: false))
        try render(ZinRangeFieldView(rangeField: gauge, editable: true))
    }

    // MARK: - Text fields (#74, #229, #70)

    /// Every alias Android knows maps to the ligature of the drawable it
    /// draws (AMSUITextField.kt:268-344); any other name has none.
    func testLeadingIconAliasesMapToAndroidsGlyphs() throws {
        let map = SystemEnums.UI.LeadingIconLigatures
        XCTAssertEqual(map.count, 60)
        XCTAssertEqual(map["user"], "person")
        XCTAssertEqual(map["truck"], "local_shipping")
        XCTAssertEqual(map["phone"], "phone_enabled")
        XCTAssertEqual(map["email"], "alternate_email")
        XCTAssertEqual(map["tag"], "sell")
        XCTAssertEqual(map["globe-pin"], "globe_location_pin")
        let t = try template { c in
            c.textFields = [text(1, "Known", icon: "truck"), text(2, "Unknown", icon: "local_shipping"),
                            text(3, "Case", icon: "Truck"), text(4, "Blank", icon: "  "), text(5, "None")]
        }
        XCTAssertEqual(try field(t, 1, as: AMSTextField.self).leadingIconLigature, "local_shipping")
        XCTAssertNil(try field(t, 2, as: AMSTextField.self).leadingIconLigature, "only Android's aliases")
        XCTAssertNil(try field(t, 3, as: AMSTextField.self).leadingIconLigature, "matched exactly, as `when` does")
        XCTAssertNil(try field(t, 4, as: AMSTextField.self).leadingIcon, "a blank name is dropped (AMSIO.java:686-690)")
        XCTAssertNil(try field(t, 5, as: AMSTextField.self).leadingIcon)
    }

    /// Each mapped ligature draws one glyph in the bundled font, not the
    /// name spelled out.
    func testEveryLeadingIconLigatureIsAGlyphOfTheFont() throws {
        let font = try XCTUnwrap(UIFont(name: "MaterialSymbolsOutlined-Regular", size: 24), "the font is registered")
        for (alias, ligature) in SystemEnums.UI.LeadingIconLigatures {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: ligature, attributes: [.font: font]))
            XCTAssertEqual(CTLineGetGlyphCount(line), 1, "\(alias) → \(ligature)")
        }
    }

    /// An input's label is always in its empty box (Android's hint); it
    /// floats above the text only where nothing over the field labels it.
    func testAnInputsLabelFloatsOnlyWhereNothingLabelsIt() throws {
        let t = try template { c in
            c.textFields = [text(1, "Labelled"), text(2, "(reason for Fault)", showLabel: false)]
        }
        let labelled = try field(t, 1, as: AMSTextField.self)
        let unlabelled = try field(t, 2, as: AMSTextField.self)
        for context in [ZinEntryContext.form] {
            XCTAssertFalse(context.floatsLabel(labelled, editable: true), "its header labels it")
            XCTAssertTrue(context.floatsLabel(unlabelled, editable: true))
        }
        XCTAssertTrue(ZinEntryContext.inlineListCard.floatsLabel(labelled, editable: true))
        XCTAssertTrue(ZinEntryContext.table.floatsLabel(labelled, editable: true))
        XCTAssertEqual(ZinTextFieldView.floatingLabel(prompt: "(reason for Fault)", text: "flat tyre"), "(reason for Fault)")
        XCTAssertNil(ZinTextFieldView.floatingLabel(prompt: "(reason for Fault)", text: ""))
    }

    /// A text field shown as text — non-editable, or an input on a message
    /// or in entries that take no edits — is Android's plain TextView
    /// (AMSUITextField.kt:110-171), with no white box or outline behind its
    /// row; only an input is a TextInputLayout (:172-184). Other fields keep
    /// their rows.
    func testTextShownAsTextHasNoBoxBehindIt() throws {
        let t = try template { c in
            var outlined = text(2, "Rego")
            outlined.outlineMode = true
            c.textFields = [text(1, "Driver"), outlined, text(3, "Shown", type: .string)]
            c.choiceGroupFields = [choice(4, "Radio", .exclusive, ["A", "B"])]
        }
        let driver = try field(t, 1, as: AMSTextField.self)
        let rego = try field(t, 2, as: AMSTextField.self)
        let shown = try field(t, 3, as: AMSTextField.self)
        XCTAssertEqual(ZinFormCardView.rowBackground(of: driver, editable: true), .plain)
        XCTAssertEqual(ZinFormCardView.rowBackground(of: driver, editable: false), .clear)
        XCTAssertEqual(ZinFormCardView.rowBackground(of: rego, editable: true), .outline)
        XCTAssertEqual(ZinFormCardView.rowBackground(of: rego, editable: false), .clear, "no outline round text")
        XCTAssertEqual(ZinFormCardView.rowBackground(of: shown, editable: true), .clear)
        XCTAssertEqual(ZinFormCardView.rowBackground(of: shown, editable: false), .clear)
        XCTAssertEqual(ZinFormCardView.rowBackground(of: try field(t, 4), editable: false), .plain)
    }

    /// A TextInputLayout's hint floats the moment its input takes focus,
    /// empty or not, and the focused empty box is blank
    /// (AMSUITextField.kt:199-209, ListCardRecyclerFragment.kt:702-712).
    /// Where a label is drawn over the field nothing floats, focused or not.
    func testAnInputsLabelFloatsOnFocus() {
        XCTAssertEqual(ZinTextFieldView.floatingLabel(prompt: "Hours", text: "", focused: true), "Hours")
        XCTAssertNil(ZinTextFieldView.floatingLabel(prompt: "Hours", text: "", focused: false))
        XCTAssertEqual(ZinTextFieldView.floatingLabel(prompt: "Hours", text: "8", focused: false), "Hours")
        XCTAssertEqual(ZinTextFieldView.floatingLabel(prompt: "Hours", text: "8", focused: true), "Hours")
        XCTAssertNil(ZinTextFieldView.floatingLabel(prompt: "", text: "", focused: true), "its header labels it")
        XCTAssertEqual(ZinTextFieldView.boxPrompt("Hours", floated: false), "Hours")
        XCTAssertEqual(ZinTextFieldView.boxPrompt("Hours", floated: true), "", "floated: the box is blank")
    }

    /// Drawn: an empty input with no label over it loses its in-box label
    /// as it takes focus — tapped, or moved to by the screen's Next chain —
    /// and gets it back as it loses focus; one with a label over it keeps
    /// the label in its box while focused.
    func testFocusingAnEmptyUnlabelledInputFloatsItsLabel() throws {
        let t = try template { c in
            c.textFields = [text(1, "(reason for Fault)", showLabel: false), text(2, "Labelled")]
        }
        t.onCardRendered(try XCTUnwrap(t.rootCard()), editable: true, zinData: nil)
        let unlabelled = try field(t, 1, as: AMSTextField.self)
        let card = try XCTUnwrap(t.rootCard() as? AMSFormCard)
        let host = FocusChainHost(content: AnyView(Form { ZinFormCardView(formCard: card) }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: host.environment(\.displayedForm, t).environment(ZinData()))
        window.makeKeyAndVisible()
        defer {
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        func inputs() -> [UITextField] { textFields(in: window) }
        func placeholder(_ index: Int) -> String? {
            let fields = inputs()
            guard fields.indices.contains(index) else { return nil }
            return fields[index].attributedPlaceholder?.string ?? fields[index].placeholder ?? ""
        }
        XCTAssertEqual(inputs().count, 2)
        XCTAssertEqual(placeholder(0), "(reason for Fault)", "unfocused: the label is in the box")
        XCTAssertEqual(placeholder(1), "Labelled")

        XCTAssertTrue(try XCTUnwrap(inputs().first).becomeFirstResponder())
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(placeholder(0), "", "focused: the label has floated above")
        // The label going in above doesn't rebuild the input: it keeps the
        // keyboard, still the one input.
        XCTAssertEqual(inputs().count, 2)
        XCTAssertTrue(inputs().first?.isFirstResponder ?? false, "the floated label took no focus away")

        XCTAssertTrue(try XCTUnwrap(inputs().last).becomeFirstResponder())
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(placeholder(0), "(reason for Fault)", "unfocused again")
        XCTAssertEqual(placeholder(1), "Labelled", "labelled over: it stays in the box")

        // Next moves the chain's focus, which the field follows too.
        host.chain.focus(unlabelled)
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertTrue(inputs().first?.isFirstResponder ?? false)
        XCTAssertEqual(placeholder(0), "")
    }

    // MARK: - Buttons and separators (#81)

    /// Neither is ever required (AMSButtonField.java:9-11,
    /// AMSSeparatorField.java:17-19), so a button's label has no marker.
    func testButtonsAndSeparatorsAreNotRequired() throws {
        let t = try template { c in
            c.buttonFields = [button(1, "Calculate")]
            var separator = Ams_Protos_Template.SeparatorField()
            separator.label = "Part B"
            separator.externalID = 2
            separator.order = 2
            c.separatorFields = [separator]
        }
        let calculate = try field(t, 1, as: AMSButtonField.self)
        XCTAssertFalse(calculate.required)
        XCTAssertFalse(calculate.isRequired(in: t))
        XCTAssertFalse(try field(t, 2, as: AMSSeparatorField.self).required)
    }

    // MARK: - Rendering

    /// Text with and without an icon or a label, dates, a range and a
    /// button draw, editable and read-only.
    func testTheOtherFieldPresentationsRender() throws {
        for editable in [true, false] {
            let t = try miscTemplate(editable: editable)
            try render(try form(t))
            withExtendedLifetime(t) {}
        }
    }
}

/// A focus the test asks the screen's Next chain to move to, as Next does.
@MainActor
@Observable
private final class ChainFocusRequest {
    private(set) var key: ZinFocusKey?
    private(set) var requests = 0

    func focus(_ field: AMSTextField) {
        key = ZinFocusKey(field)
        requests += 1
    }
}

/// `content` under a screen's Next chain, as ZinTemplateDetailView puts
/// its fields.
private struct FocusChainHost: View {
    let content: AnyView
    let chain = ChainFocusRequest()
    @FocusState private var focus: ZinFocusKey?

    var body: some View {
        content
            .environment(\.screenFocus, ZinScreenFocus(focus: $focus, order: { [] }))
            .onChange(of: chain.requests) { focus = chain.key }
    }
}
