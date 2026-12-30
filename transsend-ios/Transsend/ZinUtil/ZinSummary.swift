//
//  ZinSummary.swift
//  Transsend iOS
//
//  Android's ParserUtils.summaryForMessage (ParserUtils.java:37-155), the one
//  renderer every summary template goes through: a message row's title and
//  summary, a list chooser row, a list field's selection text, a list
//  field's initial filter, a remote-load result and a notification.
//

import Foundation

/// A data map as Android's `IntMapWrapper` holds it for rendering: one value
/// per id, the last one given winning as a `put` does, and only values that
/// map can hold at all (`AMSIO.fromProtoData`, AMSIO.java:1357-1408).
///
/// Messages downloaded before `MessageItem.fromWire` were stored item for
/// item, so a FLOAT, a DOUBLE, a BOOLEAN or an empty array can still be in
/// the store; Android never held one, so it renders as no value
/// (`isAndroidDataValue`).
struct ZinSummaryData {
    private var values: [Int32: MessageItem] = [:]

    /// A message's items, a list row's columns or an entry's record.
    init(items: [MessageItem]) {
        for item in items where item.isAndroidDataValue {
            values[item.id] = item
        }
    }

    /// A decoded data map — a remote-load result (`dictionaryFromProtoData`)
    /// — typed as it came.
    init(record: TranssendDictionary) {
        self.init(items: MessageItem.items(fromValues: record))
    }

    subscript(dataId: Int) -> MessageItem? {
        Int32(exactly: dataId).flatMap { values[$0] }
    }
}

/// One part of a summary template, whichever form it is kept in.
enum ZinSummaryPart {
    case string(String)
    case data(Int)
    case dataArray([Int])

    init?(_ item: AMSSummaryTemplateItem) {
        switch item {
        case let s as AMSStringSummaryTemplateItem:    self = .string(s.part)
        case let d as AMSDataSummaryTemplateItem:      self = .data(d.dataId)
        case let a as AMSDataArraySummaryTemplateItem: self = .dataArray(a.dataIds)
        default:                                       return nil
        }
    }

    /// A stored part. An UNKNOWN one — a type the build that stored it
    /// didn't know — is no part, as `readSummaryItemArray` reads only the
    /// three it knows (AMSIO.java:100-118); it used to print "UNKNOWN".
    init?(type: PartType, stringPart: String, dataId: Int32, dataIds: [Int32]) {
        switch type {
        case .STRING:    self = .string(stringPart)
        case .DATA:      self = .data(Int(dataId))
        case .DATAARRAY: self = .dataArray(dataIds.map { Int($0) })
        case .UNKNOWN:   return nil
        }
    }

    static func parts(_ items: [AMSSummaryTemplateItem]?) -> [ZinSummaryPart] {
        (items ?? []).compactMap(ZinSummaryPart.init)
    }

    static func parts(_ stored: [SummaryPart]) -> [ZinSummaryPart] {
        stored.compactMap { ZinSummaryPart(type: $0.type, stringPart: $0.stringPart, dataId: $0.dataId, dataIds: $0.dataIds) }
    }

    static func parts(_ stored: [TitlePart]) -> [ZinSummaryPart] {
        stored.compactMap { ZinSummaryPart(type: $0.type, stringPart: $0.stringPart, dataId: $0.dataId, dataIds: $0.dataIds) }
    }
}

@MainActor
enum ZinSummary {

    /// Render `items` against `data`, looking fields up in `template` — the
    /// template the data belongs to: a message's, a list's for its rows.
    /// `zinData` supplies the device's lists; without one a list field
    /// renders nothing, as with its list missing.
    static func render(_ items: [AMSSummaryTemplateItem]?, template: AMSTemplate?, data: ZinSummaryData, zinData: ZinData?) -> String {
        render(ZinSummaryPart.parts(items), template: template, data: data, zinData: zinData)
    }

    static func render(_ parts: [SummaryPart], template: AMSTemplate?, data: ZinSummaryData, zinData: ZinData?) -> String {
        render(ZinSummaryPart.parts(parts), template: template, data: data, zinData: zinData)
    }

    static func render(_ parts: [ZinSummaryPart], template: AMSTemplate?, data: ZinSummaryData, zinData: ZinData?) -> String {
        render(parts, template: template, data: data, zinData: zinData, depth: 0)
    }

    /// A message's summary: its template's summary template over the
    /// message's data, and "Template Missing" when the device hasn't the
    /// template (ParserUtils.java:32-35).
    static func messageSummary(template: AMSTemplate?, items: [MessageItem], zinData: ZinData?) -> String {
        guard let template else { return SystemEnums.DefaultStrings.TemplateMissingSummary }
        return render(template.summaryItems, template: template, data: ZinSummaryData(items: items), zinData: zinData)
    }

    /// A message's title: its template's title template rendered, blank
    /// too, and nil when the template has none (AMSMessage.java:352-354).
    static func messageTitle(template: AMSTemplate?, items: [MessageItem], zinData: ZinData?) -> String? {
        guard let template, let titleItems = template.titleItems, !titleItems.isEmpty else { return nil }
        return render(titleItems, template: template, data: ZinSummaryData(items: items), zinData: zinData)
    }

    /// How deep one list's summary may reach into another's. Android
    /// recurses without a limit, so two lists whose summaries name each
    /// other overflow its stack; here the chain just stops.
    private static let maxListDepth = 8

    private static func render(_ parts: [ZinSummaryPart], template: AMSTemplate?, data: ZinSummaryData,
                               zinData: ZinData?, depth: Int) -> String {
        var buffer = ""
        for part in parts {
            switch part {
            case .string(let text):
                buffer += text
            case .data(let dataId):
                buffer += dataText(dataId, template: template, data: data, zinData: zinData, depth: depth)
            case .dataArray(let dataIds):
                buffer += pathText(dataIds, template: template, data: data, zinData: zinData)
            }
        }
        return buffer
    }

    /// A DATA part (ParserUtils.java:49-112). A date shows only at a date
    /// field and a choice group's selection only at a choice group; at a
    /// list field the row's own summary shows; anything else as Java's
    /// `toString` prints it.
    private static func dataText(_ dataId: Int, template: AMSTemplate?, data: ZinSummaryData,
                                 zinData: ZinData?, depth: Int) -> String {
        guard let value = data[dataId] else { return "" }
        let field = template?.fieldWithDataId(dataId)
        switch value.type {
        case .DATE:
            guard let dateField = field as? AMSDateField else { return "" }
            return dateText(value.longValue, withTime: dateField.dateType == .dateTime)
        case .INTARRAY:
            guard let group = field as? AMSChoiceGroupField else { return "" }
            // Android indexes `choices[selection]` unguarded (:84) and
            // crashes on an index past the end; one here is skipped.
            let choices = choices(of: group, in: data)
            return value.intArrayValue
                .compactMap { $0 >= 0 && Int($0) < choices.count ? choices[Int($0)] : nil }
                .joined(separator: ", ")
        default:
            if let listField = field as? AMSListField {
                return listText(listField, value: value, template: template, zinData: zinData, depth: depth)
            }
            return javaString(value)
        }
    }

    /// A list field's value as its row's summary (ParserUtils.java:91-106):
    /// the list's own summary template when it has one and this isn't the
    /// list's template already, otherwise the list template's summary.
    /// Nothing when the list or the row isn't on the device.
    private static func listText(_ listField: AMSListField, value: MessageItem, template: AMSTemplate?,
                                 zinData: ZinData?, depth: Int) -> String {
        guard depth < maxListDepth, let zinData,
              let list = zinData.listFormat(numericId: Int64(listField.listId)),
              let row = rowData(in: list, for: value, zinData: zinData) else { return "" }
        // `listTemplate != template` is identity there: Android keeps one
        // template per loaded list, as `ZinData.listFormat` does.
        let parts = list.template !== template && !list.summaryParts.isEmpty ? list.summaryParts : list.tempSummaryParts
        return render(ZinSummaryPart.parts(parts), template: list.template, data: row, zinData: zinData, depth: depth + 1)
    }

    /// A DATA_ARRAY part: a path (ParserUtils.java:114-148). A MAP value
    /// steps into the map; a list field steps into its row, read with the
    /// list's template from there on (both kept as they were when the list
    /// isn't on the device); any other value is printed. The first id with
    /// no value ends the path, and once a row isn't found nothing more is.
    private static func pathText(_ dataIds: [Int], template: AMSTemplate?, data: ZinSummaryData,
                                 zinData: ZinData?) -> String {
        var buffer = ""
        var currentData: ZinSummaryData? = data
        var currentTemplate = template
        for dataId in dataIds {
            // Android walks only while it has both (ParserUtils.java:123).
            guard let current = currentData, let fields = currentTemplate else { continue }
            guard let value = current[dataId] else { break }
            let field = fields.fieldWithDataId(dataId)
            if value.type == .MAP {
                currentData = ZinSummaryData(items: value.mapArrayValue.first?.items ?? [])
            } else if let listField = field as? AMSListField {
                if let zinData, let list = zinData.listFormat(numericId: Int64(listField.listId)) {
                    currentTemplate = list.template
                    currentData = rowData(in: list, for: value, zinData: zinData)
                }
            } else {
                buffer += javaString(value)
            }
        }
        return buffer
    }

    /// The row a list field's value stands for: Android's
    /// `ListsManager.dataForListWithItemId` (ListsManager.java:96-175),
    /// which compares the id typed — an INT on an integer-keyed list, a
    /// STRING on a string-keyed one — so any other value finds nothing.
    ///
    /// A dynamic list's value is the row itself, a MAP
    /// (CardManager.java:206-209). Android hands that to the same typed
    /// lookup, which throws on it and renders nothing; here the row it holds
    /// is shown, as the field itself shows it (AMSUIListField.kt:154-155).
    private static func rowData(in list: ZinData.ListFormat, for value: MessageItem, zinData: ZinData) -> ZinSummaryData? {
        if list.isDynamic, value.type == .MAP {
            return value.mapArrayValue.first.map { ZinSummaryData(items: $0.items) }
        }
        let id: String
        switch (list.identityClassType, value.type) {
        case (.INT, .INT):       id = String(value.intValue)
        case (.STRING, .STRING): id = value.stringValue
        default:                 return nil
        }
        return zinData.formatRow(of: list, matchingId: id).map { ZinSummaryData(items: $0.items) }
    }

    /// Android `AMSChoiceGroup.getChoices(data)` (AMSChoiceGroup.java:57-68):
    /// a dynamic group offers the comma-separated STRING at its
    /// choicesDataId in the data being rendered — commons-lang3
    /// `StringUtils.split`, so no empty tokens and no trimming — and none
    /// when that isn't a STRING.
    private static func choices(of group: AMSChoiceGroupField, in data: ZinSummaryData) -> [String] {
        guard group.isDynamic, let choicesDataId = group.choicesDataId, choicesDataId >= 0 else { return group.choices }
        guard let value = data[choicesDataId], value.type == .STRING else { return [] }
        return value.stringValue.split(separator: ",").map(String.init)
    }

    /// A date field's value (ParserUtils.java:54-72): day/month/year with no
    /// padding, from the device's calendar and zone, and 24-hour hour:minute,
    /// unpadded too, only for a date-and-time field — a time field shows
    /// the date alone.
    static func dateText(_ milliseconds: Int64, withTime: Bool) -> String {
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        let c = gregorian.dateComponents([.day, .month, .year, .hour, .minute], from: date)
        var text = "\(c.day ?? 0)/\(c.month ?? 0)/\(c.year ?? 0)"
        if withTime {
            text += " \(c.hour ?? 0):\(c.minute ?? 0)"
        }
        return text
    }

    /// `Calendar.getInstance()`: Gregorian in the device's zone, whatever
    /// calendar the user shows dates in elsewhere.
    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// A value as `o.getValue().toString()` prints it (ParserUtils.java:
    /// 107-111, 140-145): a STRING as it is, an INT or LONG as its digits, a
    /// STRING_LIST as `List.toString` ("[OK]"), an INT_LIST as Trove's
    /// `TIntArrayList.toString` ("{1, 2}") and a DATE as `Date.toString`.
    /// A MAP or MAP_LIST prints nothing: Android prints the map's internal
    /// partition UUID there (IntMapWrapper.java:350-351), which is no value.
    static func javaString(_ value: MessageItem) -> String {
        switch value.type {
        case .STRING:      return value.stringValue
        case .INT:         return String(value.intValue)
        case .LONG:        return String(value.longValue)
        case .STRINGARRAY: return "[" + value.stringArrayValue.joined(separator: ", ") + "]"
        case .INTARRAY:    return "{" + value.intArrayValue.map { String($0) }.joined(separator: ", ") + "}"
        case .DATE:        return javaDateString(milliseconds: value.longValue)
        default:           return ""
        }
    }

    /// `java.util.Date.toString()`: "EEE MMM dd HH:mm:ss zzz yyyy" in
    /// English, in the device's zone — what a summary prints for a DATE, and
    /// what a text field holding one shows.
    ///
    /// The zone is Android's `TimeZone.getDisplayName(daylight, SHORT,
    /// Locale.US)`: ICU's short name for the zone in US English, which is
    /// the CLDR data `zzz` reads here too ("EST", "PDT", "GMT"), and where
    /// US English has none — New Zealand, Australia, most of Europe —
    /// `createGmtOffsetString`'s "GMT+12:00" where ICU writes "GMT+12".
    /// Desktop Java's "NZST" comes from its own table, which Android doesn't
    /// use. Nonisolated: it keeps no state, so a model type can print one.
    nonisolated static func javaDateString(milliseconds: Int64, in zone: TimeZone = .current) -> String {
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        func format(_ pattern: String) -> String {
            formatter.dateFormat = pattern
            return formatter.string(from: date)
        }
        // With no short name ICU falls back to its short GMT format ("O"),
        // so a match is that fallback, not a name.
        let short = format("zzz")
        let name = short == format("O") ? javaGmtOffset(seconds: zone.secondsFromGMT(for: date)) : short
        return format("EEE MMM dd HH:mm:ss") + " " + name + " " + format("yyyy")
    }

    /// Android `TimeZone.createGmtOffsetString(true, true, offset)`: "GMT",
    /// the sign, then two-digit hours and minutes — "GMT+05:30",
    /// "GMT-03:30", "GMT+00:00".
    private nonisolated static func javaGmtOffset(seconds: Int) -> String {
        let minutes = abs(seconds) / 60
        return "GMT" + (seconds < 0 ? "-" : "+") + String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}
