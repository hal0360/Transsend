//
//  ZinText.swift
//  Transsend iOS
//
//  Created on 11/07/24.
//

import Foundation

class ZinText{
    
    static func getAstrix(required: Bool) -> String{
        if required {
            return " *"
        }else{
            return ""
        }
    }
    
    static func icon(text: String) -> String{
        switch text {
        case "flight":
            return "airplane"
        case "user":
            return "person"
        case "group":
            return "person.3"
        case "phone":
            return "phone"
        case "email":
            return "envelope"
        case "badge":
            return "list.clipboard"
        case "company":
            return "building.2"
        case "fingerprint":
            return "touchid"
        case "truck":
            return "truck.box"
        case "boat":
            return "sailboat"
        case "train":
            return "train.side.front.car"
        case "warehouse":
            return "wonsign.bank.building"
        case "box":
            return "cube.box"
        case "location":
            return "location"
        case "map":
            return "map"
        case "clock":
            return "clock"
        case "calendar":
            return "calendar"
        case "money":
            return "dollarsign"
        default:
            return "questionmark.circle.dashed"
        }
    }
    
    static func getPartStr(item: MessageItem?) -> String{
        if let itm = item{
            if itm.type == .INT{
                return String(itm.intValue)
            }else if itm.type == .FLOAT{
                return String(itm.floatValue)
            }else if itm.type == .DOUBLE{
                return String(itm.doubleValue)
            }else if itm.type == .LONG{
                return String(itm.longValue)
            }else{
                return itm.stringValue
            }
        }else{
            return ""
        }
    }
    
    /// Built once and reused: a `DateFormatter` is expensive to create and this
    /// runs for every visible row.
    private static let rowTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "hh:mma"
        formatter.amSymbol = "am"
        formatter.pmSymbol = "pm"
        return formatter
    }()

    private static let rowDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM/yy"
        return formatter
    }()

    /// The stamp shown on a task row: time alone for today, time and date for
    /// anything older. The day is only worth the width once it stops being
    /// obvious, and most of a working list is today.
    static func rowDateTime(_ date: Date) -> String {
        let time = rowTimeFormatter.string(from: date)
        if Calendar.current.isDateInToday(date) {
            return time
        }
        return time + " " + rowDateFormatter.string(from: date)
    }

    /*
    static func getSummPartText(parts: [SummaryPart], items: [MessageItem]) -> String{
        var empStr = ""
        for part in parts{
            if part.type == PartType.STRING{
                empStr = empStr + part.stringPart
            }else if part.type == PartType.DATA{
                let itm = items.first(where: {$0.id == part.dataId})
                empStr = empStr + (itm?.stringValue ?? "ERROR ITEM NOT FOUND")
            }else{
                empStr = empStr + "UNDER CONSTRUCTION"
            }
        }
        return empStr
    }
     */
    
    
    /// STRING rule against a STRING value — Android `ValueVisibilityRule
    /// .isTrueForMessage`: IS/IS_NOT exact, unit for unit as Java's
    /// `equals`; CONTAINS / STARTS_WITH / ENDS_WITH ignore case and need a
    /// non-blank value, and an empty rule value is found in any
    /// (`StringUtils.containsIgnoreCase`); HAS_VALUE is non-blank;
    /// MATCHES_REGEX is a whole-string match (`String.matches`) and false for
    /// a blank pattern. Blank is `StringUtils.isBlank`, Java's whitespace.
    static func compareString(text: String, subText: String, type: ComparisonType) -> Bool {
        let blank = AMSTextField.stripped(text).isEmpty
        let contained = !blank && (subText.isEmpty || text.range(of: subText, options: .caseInsensitive) != nil)
        switch type {
        case .is:
            return text.utf16.elementsEqual(subText.utf16)
        case .isNot:
            return !text.utf16.elementsEqual(subText.utf16)
        case .contains:
            return contained
        case .doesNotContain:
            return !contained
        case .has:
            return !blank
        case .doesNotHave:
            return blank
        case .startsWith:
            return !blank && text.lowercased().hasPrefix(subText.lowercased())
        case .endsWith:
            return !blank && text.lowercased().hasSuffix(subText.lowercased())
        case .matchesRegex:
            guard !AMSTextField.stripped(subText).isEmpty else { return false }
            do {
                let regex = try Regex(subText)
                return text.wholeMatch(of: regex) != nil
            } catch {
                return false
            }
        }
    }

    /// INT_LIST rule against an INT_LIST value (a choice group's selected
    /// indices): IS/IS_NOT compare the whole list in order, as Trove's
    /// `TIntArrayList.equals` does; CONTAINS is "any rule value selected";
    /// HAS_VALUE is non-empty; the string comparisons are false.
    static func compareList(list: [Int32], subList: [Int32], type: ComparisonType) -> Bool {
        switch type {
        case .is:
            return list == subList
        case .isNot:
            return list != subList
        case .contains:
            return subList.contains { list.contains($0) }
        case .doesNotContain:
            return !subList.contains { list.contains($0) }
        case .has:
            return !list.isEmpty
        case .doesNotHave:
            return list.isEmpty
        case .startsWith, .endsWith, .matchesRegex:
            return false
        }
    }
    
}
