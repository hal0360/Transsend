//
//  ZinSetUp.swift
//  Transsend iOS
//
//  Created on 30/08/24.
//

import Foundation

class ZinSetUp{
    
    static func tempInit(temp: AMSTemplate, mss: ZinMessage){
        
        for card in temp.cards {
            
            if card is AMSFormCard{
                let formCard = card as! AMSFormCard
                for item in mss.items {
                    let field = formCard.fields.first(where: {$0.dataId == item.id})
                    if field != nil{
                        //field!.item = item
                        
                        if field is AMSTextField{
                           // ZinTextFieldView(textField: field as! AMSTextField)

                        }else if field is AMSDateField{
                           //  ZinDateFieldView(dateField: field as! AMSDateField)
                  
                        }else if field is AMSSeparatorField{
                           // Text(field.label).font(.title)
                           // Divider()
                        }else if field is AMSChoiceGroupField{
                            // ZinChoiceGroupFieldView(choiceGroup: field as! AMSChoiceGroupField)
                        
                        }else if field is AMSListField{
                           // let listField: AMSListField = field as! AMSListField
                            // ZinListFieldView(listField: listField, item: item)
                        }
                        
                    }
                }
            }
            
        }
        
    }
    
    /// Android `StatusVisibilityRule`: true when the message's status *is* the
    /// rule's status. Only NEW and SENT are parsed (AMSIO.java:1042-1049), and
    /// they mean exactly those Android statuses — a saved draft is DRAFT, not
    /// NEW; a queued send is OUTBOX, not SENT. See `AMSTemplate.androidStatus`.
    static func getStatBool(statBool: StatusVisibilityRule, temp: AMSTemplate) -> Bool {
        switch statBool.statusType {
        case .new:  return temp.androidStatus == .new
        case .sent: return temp.androidStatus == .sent
        }
    }

    /// Evaluate one branch of a conditional link command against the form's
    /// data: Android's `AMSLinkCommandConditional.eval`
    /// (AMSLinkCommandConditional.java:46-96), which reads the data map at
    /// the branch's dataId as `ruleValue` does.
    ///
    /// - No card showing, or nothing held there: false for both operators.
    /// - A STRING — text as stored (typing keeps it stripped, a blank one
    ///   none), a list field's STRING id, STRING metadata, a STRING at an id
    ///   nothing owns — is compared exactly.
    /// - An INT_LIST only through a choice group on the card showing, found
    ///   by its dataId (`fieldWithDataId`): the first selected index its
    ///   template choices have (`getChoices(null)`) is compared by label; no
    ///   such selection, or no such group there, is false.
    /// - Anything else — a date, a range, an INT id, a row, an attachment
    ///   captured here — is neither equal nor not equal.
    ///
    /// The first branch that holds wins (`processLinkCommand`), so a false
    /// here never navigates anywhere arbitrary.
    static func linkConditionMet(_ cond: AMSLinkCommandConditional, temp: AMSTemplate, currentCard: AMSCard?) -> Bool {
        guard currentCard != nil else { return false }
        let matched: Bool
        switch ruleValue(at: cond.dataId, temp: temp) {
        case .string(let value):
            matched = value == cond.value
        case .list(let selected):
            guard let formCard = currentCard as? AMSFormCard,
                  let group = formCard.fields.first(where: { $0.dataId == cond.dataId }) as? AMSChoiceGroupField,
                  let first = selected.map({ Int($0) }).first(where: { $0 >= 0 && $0 < group.choices.count }) else { return false }
            matched = group.choices[first] == cond.value
        case .other, .missing:
            return false
        }
        return cond.operation == .equal ? matched : !matched
    }

    /// What a rule sees at a dataId: Android's data map holds a STRING, an
    /// INT_LIST (choice group), a value of a type no rule compares, or
    /// nothing at all (ValueVisibilityRule.java:59-161).
    enum RuleValue: Equatable {
        case string(String)
        case list([Int32])
        /// Present, but neither a STRING nor an INT_LIST: a date, a range's
        /// INT, a photo or signature captured here, a list field's INT id or
        /// a dynamic list's row, typed metadata. No comparison matches it —
        /// IS, CONTAINS, HAS_VALUE and the rest are false and their negatives
        /// true — which is how `missing` reads too. So a "has value" rule on
        /// a date or a photo never passes, on Android and here alike.
        case other
        case missing
    }

    static func ruleValue(at dataId: Int, temp: AMSTemplate) -> RuleValue {
        // Rules read `data[rule.dataId]`, so a dynamic field answers for its
        // valueDataId, not its own dataId. Separators, buttons and embedded
        // cards' placeholders hold nothing there themselves: whatever else
        // does — a list card sharing the id, what the message carried —
        // answers.
        if let field = temp.fieldWithValueId(dataId), !isValueless(field) {
            // A held value of another type is judged by its own type, as the
            // data map's value is: only a STRING or an INT_LIST compares.
            if let held = field.passthroughItem {
                return ruleValue(of: held)
            }
            switch field {
            case let text as AMSTextField:
                // Nothing stored is absent from the map; "" stored is a value.
                return text.hasValue ? .string(text.stringValue) : .missing
            case let choice as AMSChoiceGroupField:
                // No entry in the data map yet — no card built it, nothing
                // wrote it, or it was cleared — is no value, not an empty
                // list: `IS []` is false for it (ValueVisibilityRule.java:
                // 61-69). A value still waiting to be resolved is one.
                if !choice.hasDataEntry, choice.pendingItem == nil { return .missing }
                return .list(ZinSetUp.selectedIndices(of: choice))
            case let list as AMSListField:
                // The selected row's id, typed by its list (CardManager.java:
                // 199-208), whether or not the device has the row. A dynamic
                // list's row is a MAP, which no rule compares.
                if list.rowValue != nil { return .other }
                guard let id = list.identity else { return .missing }
                return id.intValue == nil ? .string(id.value) : .other
            case let date as AMSDateField:
                // An AMSDateDataValue, never a STRING.
                return date.hasValue ? .other : .missing
            case let range as AMSRangeField:
                // An AMSIntDataValue.
                return range.hasValue ? .other : .missing
            case let media as AMSMediaField:
                return ruleValue(of: media)
            default:
                return .missing
            }
        }
        if let meta = temp.metaWithId(dataId) {
            // Nothing in the data map there — never set, missing from the
            // message, deleted by JS — is no value, not "" (`IS ''` is false).
            guard meta.hasValue else { return .missing }
            // Typed as it is held and sent: an INT_LIST compares as a list,
            // a STRING as text, and an INT, a DATE, a STRING_LIST or a map is
            // neither of the two types a rule reads.
            return ruleValue(of: meta.messageItem())
        }
        if let listCard = temp.getAllListCards().first(where: { $0.dataId == dataId }) {
            // The card's MAP_LIST — entries, none left, or rows its child
            // template isn't here to make — is neither type a rule reads, so
            // HAS is false and an editableDataId naming it locks the field
            // (AMSUI.kt:191-196). A value there that is no list is judged by
            // its own type.
            if let held = listCard.passthroughItem { return ruleValue(of: held) }
            return listCard.hasDataInSlot ? .other : .missing
        }
        // An id nothing on the form owns still holds whatever the message,
        // or a JS write to a dynamic field's own dataId, put there.
        if let extra = temp.extraItems.first(where: { $0.id == Int32(dataId) }) {
            return ruleValue(of: extra)
        }
        return .missing
    }

    /// A field that holds no value of its own in the data map.
    private static func isValueless(_ field: AMSField) -> Bool {
        field is AMSSeparatorField || field is AMSButtonField || field is AMSEmbeddedListCardField
    }

    /// A value as the data map holds it, judged by its wire type.
    private static func ruleValue(of item: MessageItem) -> RuleValue {
        switch item.type {
        case .STRING:   return .string(item.stringValue)
        case .INTARRAY: return .list(item.intArrayValue)
        default:        return .other
        }
    }

    /// A media field's value: an AMSAttachmentDataValue for anything
    /// captured, restored or remote-loaded here, which no rule compares. A
    /// uuid with no bytes behind it that the server sent — a received
    /// message's photo, a reply's copy of one, a remote load's row's — is
    /// the plain STRING Android's data map holds (DownloadMessagesAction
    /// .java:268-291 matches only signatures to their bytes), so it has a
    /// value; see `AMSTemplate.MessageAttachments.uuidsAreStrings`.
    private static func ruleValue(of media: AMSMediaField) -> RuleValue {
        guard media.hasMediaValue else { return .missing }
        if let uuid = media.uploadedString {
            return .string(uuid)
        }
        return .other
    }

    /// Android `ValueVisibilityRule.isTrueForMessage`, including its type
    /// checks: a STRING rule only ever matches a STRING value and an INT_LIST
    /// rule an INT_LIST value; a mismatch reads as "not equal / not contained",
    /// while HAS_VALUE / DOES_NOT_HAVE_VALUE look at whichever value is there.
    /// No value at all: the positive comparisons are false, the negative ones true.
    static func getItemBool(valRule: ValueVisibilityRule, temp: AMSTemplate) -> Bool{

        let current = ruleValue(at: valRule.dataId, temp: temp)

        switch current {
        case .missing, .other:
            switch valRule.comparisonType {
            case .isNot, .doesNotContain, .doesNotHave: return true
            default: return false
            }
        case .string(let text):
            if valRule.comparisonType == .has || valRule.comparisonType == .doesNotHave {
                return ZinText.compareString(text: text, subText: "", type: valRule.comparisonType)
            }
            guard valRule.valueType == .string, let subText = valRule.value as? String else {
                return valRule.comparisonType == .isNot || valRule.comparisonType == .doesNotContain
            }
            return ZinText.compareString(text: text, subText: subText, type: valRule.comparisonType)
        case .list(let selected):
            if valRule.comparisonType == .has || valRule.comparisonType == .doesNotHave {
                return ZinText.compareList(list: selected, subList: [], type: valRule.comparisonType)
            }
            guard valRule.valueType == .list, let subList = valRule.value as? [Int32] else {
                return valRule.comparisonType == .isNot || valRule.comparisonType == .doesNotContain
            }
            return ZinText.compareList(list: selected, subList: subList, type: valRule.comparisonType)
        }
    }

    /// The current value of a field as a string, matching what
    /// `ZinMessage.saveItems` puts on the wire for it. Returns nil for field
    /// types that carry no comparable value (separators, buttons, embedded
    /// cards), so the caller can fall back to metadata.
    static func stringValue(of field: AMSField, temp: AMSTemplate) -> String? {

        switch field {
        case let f as AMSTextField:
            return f.stringValue
        case let f as AMSDateField:
            // Unset reads as empty, so it is no value rather than 1970; a
            // date set to the epoch is "0".
            return f.hasValue ? String(f.longValue) : ""
        case let f as AMSRangeField:
            return f.hasValue ? String(f.setValue) : ""
        case let f as AMSListField:
            // The id it holds — what the save sends — typed or not; rules and
            // links read its type through `ruleValue` / `linkConditionMet`.
            // A dynamic list's row has no id: its columns stand for it, so a
            // row reads as a value and picking another reads as a change.
            if let row = f.rowValue {
                return row.items.map { ZinText.getPartStr(item: $0) }.joined(separator: " ")
            }
            return f.identity?.value ?? ""
        case let f as AMSMediaField:
            return f.hasMediaValue ? "1" : ""
        case let f as AMSChoiceGroupField:
            let selected = ZinSetUp.selectedIndices(of: f).map { Int($0) }
            // A dynamic group's labels are the ones it offers and sends.
            if f.isDynamic {
                return f.currentLabels(for: selected, in: temp).joined(separator: ", ")
            }
            return f.stringForSelections(selected)
        default:
            return nil
        }
    }

    /// The group's selections as the data map holds them: an INT_LIST as it
    /// came, in its order, while nothing has replaced it, else what the
    /// control holds (`AMSChoiceGroupField.selections`).
    static func selectedIndices(of field: AMSChoiceGroupField) -> [Int32] {
        field.selections
    }

    //static func getVisibility(vConfig: VisibilityConfig?, temp: AMSTemplate, mss: ZinMessage) -> Bool{
    static func getVisibility(vConfig: VisibilityConfig?, temp: AMSTemplate) -> Bool{

        guard let vConfig else { return true }

        // An `and` group with no rules is vacuously true; an `or` group with no
        // rules has nothing to satisfy it. Seeding from the grouping matters
        // because a config whose rules all failed to parse would otherwise
        // evaluate false and permanently hide a `show` target.
        var rulesPass = vConfig.grouping == .and

        for rule in vConfig.rules {

            let ruleBool: Bool
            if let valRule = rule as? ValueVisibilityRule {
                ruleBool = ZinSetUp.getItemBool(valRule: valRule, temp: temp)
            } else if let statRule = rule as? StatusVisibilityRule {
                ruleBool = ZinSetUp.getStatBool(statBool: statRule, temp: temp)
            } else {
                ruleBool = false
            }

            if vConfig.grouping == .and {
                if !ruleBool {
                    rulesPass = false
                    break
                }
            } else {
                if ruleBool {
                    rulesPass = true
                    break
                }
            }
        }

        return vConfig.action == .show ? rulesPass : !rulesPass

    }
    
}
