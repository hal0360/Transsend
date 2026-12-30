//
//  ZinDateField.swift
//  Transsend iOS
//
//  Created on 27/06/24.
//

import SwiftUI
import UIKit

/// A date / time / date-time field, laid out like Android's `dateFieldView`:
/// the value as text and a Set button per part (date, time). An unset field
/// shows no value and writes nothing until the user picks one — a SwiftUI
/// `DatePicker` can't be empty, which is why this used to write "now" into
/// every field it rendered (and fire that field's JS) on first appearance.
///
/// Set opens the picker in a sheet with Cancel / Done, as Android's dialog
/// does; Done is what commits the value. Clearing is the context menu on the
/// value, matching Android's long-press.
///
/// The row carries no label: the one over the field (a Section header, an
/// entry's label row) is the only one, as Android's row holds only the values
/// and Set buttons (AMSUIDateField.kt:52-189; its label is `viewForField`'s,
/// AMSUI.kt:210-224). In a table cell the row is centred, the value itself
/// opens the picker, and a part's Set goes once it has a value
/// (`ZinEntryContext.setsDateFromValue`).
struct ZinDateFieldView: View {

    @Bindable var dateField: AMSDateField
    @Environment(\.isEnabled) private var isEnabled
    @Environment(ZinData.self) private var zinData
    /// The form this screen shows, for the entry rule (`AMSTemplate.jsEventHandler`).
    @Environment(\.displayedForm) private var displayedForm
    /// Where the field is drawn: a table cell lays it out as Android's does.
    @Environment(\.zinEntryContext) private var context
    @State private var picking: ZinDatePart?

    var body: some View {
        HStack(spacing: getPartSpacing()) {
            if dateField.showsDate { part(.date) }
            if dateField.showsTime { part(.time) }
        }
        // The row's width, its parts from the start as Android's horizontal
        // LinearLayout lays them (a table cell centres them). Sized to its
        // parts alone, the row squeezed the Set buttons to "…".
        .frame(maxWidth: .infinity, alignment: context.centresValue ? .center : .leading)
        .sheet(item: $picking) { part in
            ZinDatePickerSheet(field: dateField, part: part) { picked in
                // Every Done raises the value change, the same value again
                // included (`AMSDateField.confirm`).
                dateField.confirm(Int64(picked.timeIntervalSince1970) * 1000, zinData: zinData, displayed: displayedForm)
            }
        }
    }

    @ViewBuilder
    private func part(_ part: ZinDatePart) -> some View {
        if dateField.hasValue {
            let date = Date(timeIntervalSince1970: TimeInterval(dateField.longValue) / 1000)
            let value = Text(part == .date ? dateField.formattedDate(date) : dateField.formattedTime(date))
                .monospacedDigit()
            Group {
                if Self.valueOpensPicker(setsDateFromValue: context.setsDateFromValue, enabled: isEnabled) {
                    // A plain button, so it still reads as the value.
                    Button {
                        picking = part
                    } label: {
                        value
                    }
                    .buttonStyle(.plain)
                } else {
                    value
                }
            }
            .contextMenu {
                if isEnabled {
                    Button("Clear", systemImage: "xmark.circle", role: .destructive) {
                        dateField.clearStoredValue()
                    }
                }
            }
        }
        // Android offers Set only while the field is editable, and in a
        // table only until the part has a value.
        if Self.offersSet(setsDateFromValue: context.setsDateFromValue, enabled: isEnabled, hasValue: dateField.hasValue) {
            Button {
                picking = part
            } label: {
                Label("Set", systemImage: part == .date ? "calendar" : "clock")
            }
            // Borderless-family style, so two buttons in one List row each
            // take their own tap instead of the whole row firing both.
            .buttonStyle(.bordered)
            .controlSize(getSetButtonSize())
        }
    }

    /// Whether a part's value opens the picker: in a table cell, while the
    /// field takes input (`isTable && isEditable`, AMSUIDateField.kt:63-67,
    /// 107-111).
    static func valueOpensPicker(setsDateFromValue: Bool, enabled: Bool) -> Bool {
        setsDateFromValue && enabled
    }

    /// Whether a part has its Set: while the field takes input, and in a
    /// table cell only until it has a value (AMSUIDateField.kt:91-111,
    /// 135-139, 180-184). Unlike Android, whose table leaves Set gone after
    /// a long-press clear until the row is built again, it comes back as
    /// soon as the value goes, so a cleared cell can be set again.
    static func offersSet(setsDateFromValue: Bool, enabled: Bool, hasValue: Bool) -> Bool {
        enabled && !(setsDateFromValue && hasValue)
    }

    /// Gap between each value and each Set button.
    private func getPartSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 6
        } else {
            return 8
        }
    }

    /// Size of the Set buttons. Small keeps a date row close to the height of
    /// a plain text row; regular made it noticeably taller.
    private func getSetButtonSize() -> ControlSize {
        if #available(iOS 26.0, *) {
            return .small
        } else {
            return .small
        }
    }
}

enum ZinDatePart: Identifiable {
    case date, time
    var id: Self { self }
}

/// The picker dialog. Opens on the value, else the default, else now rounded
/// to the interval (Android `dataValueWithDefault`). Picking one part keeps
/// the other: setting the time of a date-time field leaves its date alone.
///
/// A time field's has two pages over the one value, Date and Time, and
/// opens on Time (WheelComboPickerFragment / DateTimeComboPickerFragment,
/// Alerts.java:92-99); Done commits both. A date or date-time field's part
/// has its own single page (:100-118).
struct ZinDatePickerSheet: View {

    let field: AMSDateField
    let part: ZinDatePart
    let onDone: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    /// The page a time field's picker shows.
    @State private var page: ZinDatePart = .time

    init(field: AMSDateField, part: ZinDatePart, onDone: @escaping (Date) -> Void) {
        self.field = field
        self.part = part
        self.onDone = onDone
        _date = State(initialValue: field.pickerSeed())
    }

    var body: some View {
        NavigationStack {
            // Held at its natural height at the top; left to fill the sheet,
            // the calendar stretches its rows apart.
            VStack(spacing: getPageSpacing()) {
                if field.picksDateWithTime {
                    Picker(field.label, selection: $page) {
                        Text(SystemEnums.DefaultStrings.DatePickerDatePage).tag(ZinDatePart.date)
                        Text(SystemEnums.DefaultStrings.DatePickerTimePage).tag(ZinDatePart.time)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                picker(for: shownPart)
                Spacer(minLength: 0)
            }
            .padding(.horizontal)
            .navigationTitle(field.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDone(date)
                        dismiss()
                    }
                }
            }
        }
        // A calendar needs the whole height; wheels fit in half of it.
        .presentationDetents(shownPart == .date && !field.picksDateOnWheels ? [.large] : [.medium])
    }

    /// The part being picked: a time field's page, else the part's own.
    private var shownPart: ZinDatePart { field.picksDateWithTime ? page : part }

    @ViewBuilder
    private func picker(for part: ZinDatePart) -> some View {
        switch part {
        case .date:
            // Android: wheels for WHEEL style, and for a time field's Date
            // page whenever its time is on wheels; the calendar otherwise.
            ZinUIDatePicker(date: $date, mode: .date,
                            style: field.picksDateOnWheels ? .wheels : .inline,
                            minuteInterval: 1,
                            hourCycle: hourCycle,
                            zeroesSeconds: false)
        case .time:
            if field.needsIntervalWheel {
                ZinIntervalTimeWheel(date: $date, interval: field.minuteInterval,
                                     display24Hrs: field.display24Hrs)
            } else {
                ZinUIDatePicker(date: $date, mode: .time, style: .wheels,
                                minuteInterval: field.minuteInterval,
                                hourCycle: hourCycle,
                                zeroesSeconds: field.timeWheelZeroesSeconds)
            }
        }
    }

    private var hourCycle: ZinUIDatePicker.HourCycle { field.display24Hrs ? .twentyFour : .twelve }

    /// Gap between a time field's Date | Time control and its page.
    private func getPageSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }
}

/// `UIDatePicker`, for what SwiftUI's picker doesn't expose: the minute
/// interval, and forcing a 12- or 24-hour clock the way Android's
/// `display24Hrs` does regardless of the device setting.
struct ZinUIDatePicker: UIViewRepresentable {

    enum HourCycle { case twelve, twentyFour }

    @Binding var date: Date
    let mode: UIDatePicker.Mode
    let style: UIDatePickerStyle
    let minuteInterval: Int
    let hourCycle: HourCycle
    /// Whether moving the time zeroes the seconds (`AMSDateField
    /// .timeWheelZeroesSeconds`).
    let zeroesSeconds: Bool

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = mode
        picker.preferredDatePickerStyle = style
        picker.minuteInterval = minuteInterval
        if mode == .time {
            // The clock is chosen by locale; leave dates to the device's own.
            picker.locale = Locale(identifier: hourCycle == .twentyFour ? "en_GB" : "en_US")
        }
        picker.date = date
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.parent = self
        if picker.date != date { picker.date = date }
    }

    /// The picker's own height at the offered width, so the calendar isn't
    /// stretched to fill the sheet (its rows spread apart when it is).
    func sizeThatFits(_ proposal: ProposedViewSize, uiView picker: UIDatePicker, context: Context) -> CGSize? {
        let width = proposal.width ?? picker.intrinsicContentSize.width
        let fitted = picker.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                    withHorizontalFittingPriority: .required,
                                                    verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: fitted.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    /// What the value becomes when the picker shows `picked`: only the
    /// picker's own part of it — a date page the day, a time page the hour
    /// and minute — the rest kept from `current`. A time page keeps the
    /// seconds too, unless `zeroesSeconds`, when they and the
    /// milliseconds go to 0 as Android's wheels' `setTime` does.
    static func merged(_ picked: Date, into current: Date, mode: UIDatePicker.Mode, zeroesSeconds: Bool,
                       calendar: Calendar = .current) -> Date {
        let day: Set<Calendar.Component> = [.era, .year, .month, .day]
        let time: Set<Calendar.Component> = [.hour, .minute, .second, .nanosecond]
        var parts: DateComponents
        switch mode {
        case .date:
            parts = calendar.dateComponents(day, from: picked)
            let kept = calendar.dateComponents(time, from: current)
            parts.hour = kept.hour; parts.minute = kept.minute
            parts.second = kept.second; parts.nanosecond = kept.nanosecond
        case .time:
            parts = calendar.dateComponents(day, from: current)
            let chosen = calendar.dateComponents([.hour, .minute], from: picked)
            let kept = calendar.dateComponents([.second, .nanosecond], from: current)
            parts.hour = chosen.hour; parts.minute = chosen.minute
            parts.second = zeroesSeconds ? 0 : kept.second
            parts.nanosecond = zeroesSeconds ? 0 : kept.nanosecond
        default:
            return picked
        }
        return calendar.date(from: parts) ?? picked
    }

    final class Coordinator: NSObject {
        var parent: ZinUIDatePicker
        init(parent: ZinUIDatePicker) { self.parent = parent }
        @objc func changed(_ picker: UIDatePicker) {
            parent.date = ZinUIDatePicker.merged(picker.date, into: parent.date, mode: parent.mode,
                                                 zeroesSeconds: parent.zeroesSeconds)
        }
    }
}

/// Android's interval time wheels (IntervalTimePickerDialog, and the Time
/// page of WheelComboPickerFragment), for an interval UIDatePicker can't step
/// by: hours 00-23, or 01-12 with an AM/PM wheel, and minutes 00, n, 2n …
/// under 60. Moving any wheel sets the hour and minute it shows, seconds 0.
struct ZinIntervalTimeWheel: UIViewRepresentable {

    @Binding var date: Date
    let interval: Int
    let display24Hrs: Bool

    private var wheel: ZinTimeWheel { ZinTimeWheel(interval: interval, display24Hrs: display24Hrs) }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        select(wheel.rows(for: date), in: picker)
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        context.coordinator.parent = self
        // A change from the Date page, say: show what the value holds.
        let rows = wheel.rows(for: date)
        if rows != context.coordinator.shownRows(of: picker) { select(rows, in: picker) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView picker: UIPickerView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? picker.intrinsicContentSize.width, height: picker.intrinsicContentSize.height)
    }

    private func select(_ rows: [Int], in picker: UIPickerView) {
        for (component, row) in rows.enumerated() where component < picker.numberOfComponents {
            picker.selectRow(row, inComponent: component, animated: false)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var parent: ZinIntervalTimeWheel
        init(parent: ZinIntervalTimeWheel) { self.parent = parent }

        func shownRows(of picker: UIPickerView) -> [Int] {
            (0..<picker.numberOfComponents).map { picker.selectedRow(inComponent: $0) }
        }

        func numberOfComponents(in pickerView: UIPickerView) -> Int {
            parent.wheel.columns.count
        }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            parent.wheel.columns[component].count
        }

        func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
            parent.wheel.columns[component][row]
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            parent.date = parent.wheel.date(settingRows: shownRows(of: pickerView), on: parent.date)
        }
    }
}

/// The interval time wheels' rows and what they set (IntervalTimePickerDialog
/// .java:118-215): Foundation-only, so the arithmetic can be checked apart
/// from the wheels.
struct ZinTimeWheel {
    let interval: Int
    let display24Hrs: Bool

    /// Hours shown: 0-23, or 1-12 on a 12-hour clock.
    var hours: [Int] { display24Hrs ? Array(0...23) : Array(1...12) }

    /// 0, n, 2n … while under 60 (`getMinutesFromInterval`, :256-266).
    var minutes: [Int] { Array(stride(from: 0, to: 60, by: max(interval, 1))) }

    /// Each wheel's labels, two digits as Android's adapters format them
    /// ("%1$02d"), then AM/PM on a 12-hour clock.
    var columns: [[String]] {
        var columns = [hours.map { String(format: "%02d", $0) }, minutes.map { String(format: "%02d", $0) }]
        if !display24Hrs {
            columns.append([SystemEnums.DefaultStrings.TimeWheelAM, SystemEnums.DefaultStrings.TimeWheelPM])
        }
        return columns
    }

    /// The rows showing `date`. A minute not on the interval shows the
    /// first, 00, as Android's wheel does when it finds no match
    /// (`getCurrentMinutesPosition`, :268-275), and is kept until a wheel
    /// moves. Unlike Android, whose AM/PM wheel reads noon as AM (`hour <
    /// 13`, :177) — so touching a wheel at 12:xx PM writes 00:xx — noon to
    /// 23:59 reads PM.
    func rows(for date: Date, calendar: Calendar = .current) -> [Int] {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let minuteRow = minutes.firstIndex(of: parts.minute ?? 0) ?? 0
        if display24Hrs { return [hour, minuteRow] }
        let twelve = hour % 12 == 0 ? 12 : hour % 12
        return [twelve - 1, minuteRow, hour >= 12 ? 1 : 0]
    }

    /// `date` at the hour and minute the rows show, its seconds and
    /// milliseconds 0 (`setTime`, :189-215); the day is kept.
    func date(settingRows rows: [Int], on date: Date, calendar: Calendar = .current) -> Date {
        guard rows.count >= 2, hours.indices.contains(rows[0]), minutes.indices.contains(rows[1]) else { return date }
        var hour = hours[rows[0]]
        if !display24Hrs {
            let pm = rows.count > 2 && rows[2] == 1
            hour = hour % 12 + (pm ? 12 : 0)
        }
        var parts = calendar.dateComponents([.era, .year, .month, .day], from: date)
        parts.hour = hour
        parts.minute = minutes[rows[1]]
        parts.second = 0
        parts.nanosecond = 0
        return calendar.date(from: parts) ?? date
    }
}
