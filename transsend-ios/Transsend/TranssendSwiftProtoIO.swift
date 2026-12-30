//
//  AMSSwiftProtoIO.swift
//  AMS
//
//  Created by iOS Developer on 16/10/16.
//  Copyright © 2016 Kinross Group Ltd. All rights reserved.
//

import Foundation
import CoreLocation
import SwiftUI
import Strongbox

class TranssendSwiftProtoIO {
    
    static func template(fromData data: Data?) -> AMSTemplate? {
        guard let dataa = data else {
            return nil
        }
        if let pb = try? Ams_Protos_Template(serializedBytes: dataa) {
            return readTemplate(fromProto: pb)
        }
        return nil
    }
    
    static func fullTemplate(zinTmp: ZinTemplate) -> AMSTemplate? {
        if let amsTemp = TranssendSwiftProtoIO.template(fromData: zinTmp.fullTemplate){
            
            for tPart in zinTmp.titleParts{
                amsTemp.titleParts.append(tPart)
            }
            for part in zinTmp.summaryParts{
                amsTemp.summaryParts.append(part)
            }
            amsTemp.sourceTitleTemplate = zinTmp.sourceTitleTemplate
            return amsTemp
            
        }else{
            return nil
        }
      
    }

    fileprivate static func readTemplate(fromProto pb: Ams_Protos_Template) -> AMSTemplate {
        let settings = AMSTemplateSettings(
            advancedOptionsAllowed: pb.settings.advancedOptionsAllowed,
            replyAllowed: pb.settings.replyAllowed,
            autoDeleteReply: pb.settings.autoDeleteReply,
            // Android defaults it on and reads it only from a settings
            // block (AMSTemplate.java:64, 127-135); the proto's default,
            // false, applies only inside one.
            resendAllowed: pb.hasSettings ? pb.settings.resendAllowed : true,
            captureLocation: pb.settings.captureLocation,
            showCardsAsTabs: pb.settings.showCardsAsTabs,
            autoReply: pb.settings.autoReply
        )

        let titleItems: [AMSSummaryTemplateItem]? = pb.hasTitleTemplate ? summaryItems(fromProto: pb.titleTemplate) : nil
        let searchItems: [AMSSummaryTemplateItem]? = pb.hasSearchTemplate ? summaryItems(fromProto: pb.searchTemplate) : nil

        let metaData = pb.metaData.count > 0 ? metaData(fromProto: pb.metaData) : nil

        var cards: [AMSCard] = []

        if pb.formCards.count > 0 {
            let formCards: [AMSCard] = readFormCards(fromProto: pb.formCards)
            cards.append(contentsOf: formCards)
        }

        if pb.listCards.count > 0 {
            let listCards: [AMSCard] = readListCards(fromProto: pb.listCards)
            cards.append(contentsOf: listCards)
        }

        // Form cards then list cards, then `Collections.sort` by order
        // (AMSTemplate.java:154-174), which keeps ties in that order: the
        // order the tab bar lists them in.
        cards = stableSortedByOrder(cards) { $0.order }
        
        let styleSet = pb.hasStyleSet ? readUIStyleSet(fromProto: pb.styleSet) : nil
        
        // Default Data
        let defaultData: TranssendDictionary? = pb.hasMessageDefaultData ? dictionaryFromProtoData(pb.messageDefaultData) : nil
        
        let jsFunctions = pb.hasJsFunctions && pb.jsFunctions.isNotBlank() ? pb.jsFunctions : nil
        let jsValidationFunction = pb.hasJsValidationFunction && pb.jsValidationFunction.isNotBlank() ? pb.jsValidationFunction : nil
        let jsDoneFunction = pb.hasJsDoneFunction && pb.jsDoneFunction.isNotBlank() ? pb.jsDoneFunction : nil
        let actions: [AMSAction]? = pb.action.count > 0 ? readActions(fromProto: pb.action) : nil
        let completedDataId: Int? = pb.hasCompletedDataID ? Int(pb.completedDataID) : nil
        // apiOptions (useChoiceGroupDataValues) is web-only: the gateway
        // clears it for mobile (GatewayUtils.scala:147) and Android reads none
        // of it, nor a choice group's dataValues.

        let t = AMSTemplate(
            name: pb.name,
            longName: pb.longName,
            externalId: pb.externalID,
            numericExternalId: pb.externalNumericID,
            root: pb.root,
            settings: settings,
            summaryItems: summaryItems(fromProto: pb.summaryTemplate),
            titleItems: titleItems,
            searchItems: searchItems,
            metaData: metaData,
            cards: cards,
            defaultData: defaultData,
            jsFunctions: jsFunctions,
            jsValidationFunction: jsValidationFunction,
            jsDoneFunction: jsDoneFunction,
            actions: actions,
            styleSet: styleSet,
            completedDataId: completedDataId
        )

        // AMSTemplate.java:225-228: each part only when present, so a missing
        // one falls back rather than rendering as an empty string.
        if pb.hasNotification {
            let n = pb.notification
            t.notificationTitleItems = n.hasTitleTemplate ? summaryItems(fromProto: n.titleTemplate) : nil
            t.notificationContentItems = n.hasContentTemplate ? summaryItems(fromProto: n.contentTemplate) : nil
        }

        return t
    }

    fileprivate static func readUIStyleSet(fromProto pb: Ams_Protos_UIStyleSet) -> AMSUIStyleSet? {

        var valid = false
        var labelFont: AMSUIStyle?
        var fieldTextFont: AMSUIStyle?
        var fieldErrorTextFont: AMSUIStyle?
        var fieldNonEditableTextFont: AMSUIStyle?

        if pb.hasLabelFont {
            if let s = readUIStyle(fromProto: pb.labelFont) {
                labelFont = s
                valid = true
            }
        }
        
        if pb.hasFieldTextFont {
            if let s = readUIStyle(fromProto: pb.fieldTextFont) {
                fieldTextFont = s
                valid = true
            }
        }
        if pb.hasFieldErrorTextFont {
            if let s = readUIStyle(fromProto: pb.fieldErrorTextFont) {
                fieldErrorTextFont = s
                valid = true
            }
        }
        if pb.hasFieldNonEditableTextFont {
            if let s = readUIStyle(fromProto: pb.fieldNonEditableTextFont) {
                fieldNonEditableTextFont = s
                valid = true
            }
        }

        let styleset = AMSUIStyleSet(labelFont: labelFont,
                                     fieldTextFont: fieldTextFont,
                                     fieldErrorTextFont: fieldErrorTextFont,
                                     fieldNonEditableTextFont: fieldNonEditableTextFont)
        return valid ? styleset : nil
    }

    fileprivate static func readUIStyle(fromProto pb: Ams_Protos_UIStyle) -> AMSUIStyle? {
        if pb.hasColor {
            let color = pb.color
            let uiColor = UIUtil.hexStringToColor(color)
            return AMSUIStyle(color: color, uiColor: uiColor)
        }
        return nil
    }

    /// Android `UIStyle.fromProtoUiStyle` (UIStyle.java:32-89), every field
    /// as it reads it: the colour, alignment, family and stroke colour only
    /// when set, the text style NORMAL when unset, the first background
    /// colour, and the shadow and the sizes as their getters give them, 0
    /// and "" included.
    static func readTextStyle(fromProto pb: Ams_Protos_UIStyle) -> AMSTextStyle {
        let alignment: AMSTextStyle.Alignment? = !pb.hasAlignment ? nil : {
            switch pb.alignment {
            case .left:   return .left
            case .right:  return .right
            case .center: return .center
            }
        }()
        let textStyle: AMSTextStyle.TextStyle = !pb.hasStyle ? .normal : {
            switch pb.style {
            case .normal: return .normal
            case .bold:   return .bold
            case .italic: return .italic
            }
        }()
        return AMSTextStyle(color: pb.hasColor ? pb.color : nil,
                            alignment: alignment,
                            size: pb.hasSize ? pb.size : 0,
                            textStyle: textStyle,
                            family: pb.hasFamily ? pb.family : nil,
                            shadowColor: pb.shadowColor,
                            shadowRadius: pb.shadowRadius,
                            shadowDx: pb.shadowDx,
                            shadowDy: pb.shadowDy,
                            backgroundColor: pb.backgroundColor.first,
                            backgroundRadius: pb.backgroundRadius,
                            backgroundStrokeWidth: Int(pb.backgroundStrokeWidth),
                            backgroundStrokeColor: pb.hasBackgroundStrokeColor ? pb.backgroundStrokeColor : nil,
                            padding: pb.padding,
                            condition: pb.hasCondition ? readStyleCondition(fromProto: pb.condition) : nil)
    }

    /// Android `AMSKIO.conditionalsFromProto` (AMSKIO.kt:82-118): the
    /// grouping as it reads (unset is the proto default, OR), and only the
    /// rules it can evaluate — an IS, IS_NOT or HAS_VALUE comparison, set,
    /// on a data item with an id and a value that is a non-blank STRING or a
    /// non-empty INT_ARRAY. Any other rule is dropped, not failed.
    static func readStyleCondition(fromProto pb: Ams_Protos_Conditional) -> AMSStyleCondition {
        let rules: [AMSStyleCondition.Rule] = pb.rule.compactMap { r in
            guard r.hasDataItem, r.hasComparison, r.dataItem.hasID, r.dataItem.hasValue else { return nil }
            let comparison: AMSStyleCondition.Rule.Comparison
            switch r.comparison {
            case .is:       comparison = .is
            case .isNot:    comparison = .isNot
            case .hasValue: comparison = .hasValue
            default:        return nil
            }
            let v = r.dataItem.value
            let value: AMSStyleCondition.Rule.Value
            switch v.type {
            case .string:
                guard v.hasStringValue, v.stringValue.isNotBlank() else { return nil }
                value = .string(v.stringValue)
            case .intArray:
                guard !v.intArrayValue.isEmpty else { return nil }
                value = .list(v.intArrayValue)
            default:
                return nil
            }
            return AMSStyleCondition.Rule(comparison: comparison, dataId: Int(r.dataItem.id), value: value)
        }
        return AMSStyleCondition(grouping: pb.grouping == .and ? .and : .or, rules: rules)
    }

    fileprivate static func readActions(fromProto pb: [Ams_Protos_Template.Action]) -> [AMSAction] {
        var actions: [AMSAction] = []

        for a in pb {
            // Android registers an action only `if (a.hasType())`
            // (AMSTemplate.java:192-227); the getter's default is GEO_STAMP,
            // which made an untyped action a location stamp here.
            guard a.hasEvent, a.hasType else { continue }
            for event in readEvents(fromProto: a.event) {
                if a.type == .jsFunction, a.hasJsFunctionName {
                    // `StringUtils.stripToNull(functionName)` before the
                    // lookup (AMSJsAPI.java:78): " calculateHours " runs.
                    let name = AMSTextField.stripped(a.jsFunctionName)
                    actions.append(AMSAction(type: .js, event: event, jsFunctionName: name, targetDataId: nil))
                } else if a.type == .geoStamp, a.hasTargetDataID {
                    actions.append(AMSAction(type: .geostamp, event: event, jsFunctionName: nil, targetDataId: Int(a.targetDataID)))
                } else if a.type == .restoreDefault, a.hasTargetDataID {
                    actions.append(AMSAction(type: .restoreDefault, event: event, jsFunctionName: nil, targetDataId: Int(a.targetDataID)))
                }
            }
        }

        return actions
    }

    /// Android `readActionEvent` registers one NAVIGATION action twice: as
    /// LINK_NAVIGATION for each sourceDataId and as TAB_NAVIGATION for each
    /// sourceCardId. Every other type maps to a single event.
    fileprivate static func readEvents(fromProto event: Ams_Protos_Template.Event) -> [AMSEvent] {
        guard let first = readEvent(fromProto: event) else { return [] }
        guard event.type == .navigation else { return [first] }
        var events: [AMSEvent] = []
        if let dataIds = first.sourceDataIds, !dataIds.isEmpty {
            events.append(AMSEvent(type: .linkNavigation, sourceDataIds: dataIds, sourceCardIds: nil, sourceEventName: nil))
        }
        if let cardIds = first.sourceCardIds, !cardIds.isEmpty {
            events.append(AMSEvent(type: .tabNavigation, sourceDataIds: nil, sourceCardIds: cardIds, sourceEventName: nil))
        }
        return events
    }

    fileprivate static func readEvent(fromProto event: Ams_Protos_Template.Event) -> AMSEvent? {
        var eventType: EventType? = nil
        
        switch event.type {
        case .valueChange:
            eventType = .value
        case .navigation:
            eventType = .linkNavigation
        case .remoteLoad:
            eventType = .remoteLoad
        case .replyToMessage:
            eventType = .reply
        case .createMessage:
            eventType = .create
        case .saveMessage:
            eventType = .save
        case .addListCardEntry:
            eventType = .addEntry
        case .deleteListCardEntry:
            eventType = .deleteEntry
        case .editListCardEntry:
            eventType = .editEntry
        case .named:
            eventType = .named
        }
        
        let sourceDataIds = event.sourceDataID.count > 0 ? event.sourceDataID.map{ Int($0) } : nil
        let sourceCardIds = event.sourceCardID.count > 0 ? event.sourceCardID.map{ Int($0) } : nil
        let sourceEventName = event.hasSourceEventName ? event.sourceEventName : nil
        
        if let et = eventType {
            return AMSEvent(type: et, sourceDataIds: sourceDataIds, sourceCardIds: sourceCardIds, sourceEventName: sourceEventName)
        }
        
        return nil
    }

    /// Android `sortOptionsFromProtoList` (AMSKIO.kt:29-38): a FIELD option
    /// with its field and a JS one with its script, each as the proto
    /// gives it, "" when absent — the menu lists every one by label
    /// (ListCardFragment.kt:110-115). Dropping those with no field or
    /// script took them off the menu.
    fileprivate static func readSortOption(fromProto pb: Ams_Protos_SortOption) -> AMSSortOption? {
        switch pb.type {
        case .field:
            return AMSSortOption(type: .field, label: pb.label, field: pb.field, js: nil)
        case .js:
            return AMSSortOption(type: .js, label: pb.label, field: nil, js: pb.js)
        }
    }

    fileprivate static func readValidationRule(fromProto pb: Ams_Protos_Template.ValidationRule) -> AMSValidationRule? {
        
        var ruleType: ValidationRuleType = .uniqueValue
        var valid = false
        var uniqueDataId: Int? = nil
        var minEntries: Int? = nil
        let errorMsg: String? = pb.hasErrorMessage ? pb.errorMessage : nil

        if pb.hasRuleType {
            if pb.ruleType == .listUniqueValue {
                if pb.hasUniqueDataID {
                    ruleType = .uniqueValue
                    uniqueDataId = Int(pb.uniqueDataID)
                    valid = true
                }
            } else if pb.ruleType == .listMinEntries {
                if pb.hasMinEntries {
                    ruleType = .minEntries
                    minEntries = Int(pb.minEntries)
                    valid = true
                }
            }
        }
        
        let rule = AMSValidationRule(type: ruleType, errorMessage: errorMsg, uniqueDataId: uniqueDataId, minEntries: minEntries)
        return valid ? rule : nil
    }

    /// Android's `Collections.sort` of cards, fields and commands: a stable
    /// merge sort comparing `order` alone (Field.java:233-235,
    /// AMSCommand.java:70-72, AbstractCard.java:116-118), so items of equal
    /// order stay in the sequence they were read in. Swift's `sorted`
    /// promises no stability, so the read position breaks ties explicitly.
    static func stableSortedByOrder<T>(_ items: [T], order: (T) -> Int) -> [T] {
        items.enumerated()
            .sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }
            .map(\.element)
    }

    fileprivate static func readListCards(fromProto pb: [Ams_Protos_Template.ListCard]) -> [AMSListCard] {
        var cards: [AMSListCard] = []
        
        for lc in pb {
            // Android drops a list card with no child template or no dataId
            // at parse (AMSIO.java:389-391, 503-505): with neither there is
            // no entry to make and nowhere to put one, so it never appears.
            guard lc.hasChildTemplateNumericID && lc.hasDataID else { continue }
            let childTemplateId = lc.childTemplateNumericID
            let allowAdd = lc.allowAdd
            let allowDelete = lc.allowDelete
            let allowEdit = lc.allowEdit
            let showListSelection = lc.showListSelection
            let externalLabel = lc.hasExternalLabel ? lc.externalLabel : nil
            let dataId = Int(lc.dataID)
            
            var sortOptions: [AMSSortOption]? = nil
            let maxEntries = lc.hasMaxEntries ? Int(lc.maxEntries) : nil
            var validationRules: [AMSValidationRule]? = nil
            
            if lc.sortOption.count > 0 {
                sortOptions = lc.sortOption.compactMap{ readSortOption(fromProto: $0) }
            }
            
            if lc.validationRules.count > 0 {
                validationRules = lc.validationRules.compactMap{ readValidationRule(fromProto: $0) }
            }
            
            let visibilityConfig: VisibilityConfig? = lc.hasVisibility ? visibilityConfig(fromProto: lc.visibility) : nil
            let titleItems = lc.hasTitleTemplate ? summaryItems(fromProto: lc.titleTemplate) : nil
            
            let card = AMSListCard(
                name: lc.name, cardId: Int(lc.externalID), root: lc.root, order: Int(lc.order),
                visibilityConfig: visibilityConfig,
                commands: [],
                showSendCommand: lc.showSendCommand,
                showSaveDraftCommand: lc.showSaveDraftCommand,
                titleItems: titleItems,
                childTemplateId: childTemplateId,
                dataId: dataId,
                allowAdd: allowAdd,
                allowDelete: allowDelete,
                allowEdit: allowEdit,
                showListSelection: showListSelection,
                externalLabel: externalLabel,
                allowValidationIgnore: lc.allowValidationIgnore,
                emedable: lc.embedable,
                displayAsTable: lc.displayAsTable,
                sortOptions: sortOptions,
                maxEntries: maxEntries,
                validationRules: validationRules
            )

            cards.append(card)



            // Read in Android's order — call, location, remote load, set
            // value, link, action (AMSIO.java:427-479) — so commands of equal
            // order, which every command without one is, keep its sequence.
            var commands: [AMSCommand] = []

            if lc.callCommands.count > 0 {
                let cmds: [AMSCommand] = readCallCommands(fromProto: lc.callCommands)
                commands.append(contentsOf: cmds)
            }
            if lc.locationCommands.count > 0 {
                let cmds: [AMSCommand] = readLocationCommands(fromProto: lc.locationCommands)
                commands.append(contentsOf: cmds)
            }
            if lc.remoteLoadCommands.count > 0 {
                let cmds: [AMSCommand] = readRemoteLoadCommands(fromProto: lc.remoteLoadCommands)
                commands.append(contentsOf: cmds)
            }
            if lc.setValueCommands.count > 0 {
                let cmds: [AMSCommand] = readSetValueCommands(fromProto: lc.setValueCommands)
                commands.append(contentsOf: cmds)
            }
            if lc.linkCommands.count > 0 {
                let cmds: [AMSCommand] = readLinkCommands(fromProto: lc.linkCommands)
                commands.append(contentsOf: cmds)
            }
            if lc.actionCommands.count > 0 {
                let cmds: [AMSCommand] = readActionCommands(fromProto: lc.actionCommands)
                commands.append(contentsOf: cmds)
            }

            // The server declares the order buttons should appear in; without
            // this they'd come out grouped by command type, which is just the
            // order this parser happens to read them in. Android sorts here too
            // (`Collections.sort(commands)` in AMSIO, AMSCommand comparing on
            // `order` alone, AMSCommand.java:70-72).
            card.commands = stableSortedByOrder(commands) { $0.order }

        }

        return cards
    }

    fileprivate static func readFormCards(fromProto pb: [Ams_Protos_Template.FormCard]) -> [AMSFormCard] {
        var cards: [AMSFormCard] = []
        for fc in pb {
            let titleItems = fc.hasTitleTemplate ? summaryItems(fromProto: fc.titleTemplate) : nil
            let visibilityConfig: VisibilityConfig? = fc.hasVisibility ? visibilityConfig(fromProto: fc.visibility) : nil

            var fields: [AMSField] = []

            var fieldSets: [AMSFieldSet] = []
            
            if fc.fieldSet.count > 0 {
                for fs in fc.fieldSet {
                    let fieldSetId = Int(fs.externalID)
                    let title: String? = fs.hasTitle ? fs.title : nil
                    let vc: VisibilityConfig? = fs.hasVisibility ? TranssendSwiftProtoIO.visibilityConfig(fromProto: fs.visibility) : nil
                    
                    // False unless set (AMSIO.java:148-152).
                    let fieldSet = AMSFieldSet(fieldSetId: fieldSetId, title: title, visibilityConfig: vc,
                                               layoutHorizontal: fs.hasLayoutHorizontal && fs.layoutHorizontal)
                    fieldSets.append(fieldSet)
                }
            }

            // Read in Android's order — text, range, date, choice group,
            // list, separator, media, embedded card, button (AMSIO.java:
            // 162-313) — then sorted by order alone (Field.java:233-235), so
            // fields of equal order, which every field without one is, keep
            // that sequence.
            if fc.textFields.count > 0 {
                let textFields: [AMSField] = readTextFields(fromProto: fc.textFields)
                fields.append(contentsOf: textFields)
            }
            if fc.rangeFields.count > 0 {
                let rangeFields: [AMSField] = readRangeFields(fromProto: fc.rangeFields)
                fields.append(contentsOf: rangeFields)
            }
            if fc.dateFields.count > 0 {
                let dateFields: [AMSField] = readDateFields(fromProto: fc.dateFields)
                fields.append(contentsOf: dateFields)
            }
            if fc.choiceGroupFields.count > 0 {
                let cgFields: [AMSField] = readChoiceGroupFields(fromProto: fc.choiceGroupFields)
                fields.append(contentsOf: cgFields)
            }
            if fc.listFields.count > 0 {
                let listFields: [AMSField] = readListFields(fromProto: fc.listFields)
                fields.append(contentsOf: listFields)
            }
            if fc.separatorFields.count > 0 {
                let separatorFields: [AMSField] = readSeparatorFields(fromProto: fc.separatorFields)
                fields.append(contentsOf: separatorFields)
            }
            if fc.mediaFields.count > 0 {
                let mediaFields: [AMSField] = readMediaFields(fromProto: fc.mediaFields)
                fields.append(contentsOf: mediaFields)
            }
            if fc.embeddedListCardFields.count > 0 {
                let ebListFields: [AMSField] = readEmbeddedListFields(fromProto: fc.embeddedListCardFields)
                fields.append(contentsOf: ebListFields)
            }
            if fc.buttonFields.count > 0 {
                let buttFields: [AMSField] = readButtonFields(fromProto: fc.buttonFields)
                fields.append(contentsOf: buttFields)
            }

            fields = stableSortedByOrder(fields) { $0.order }

            // Call, location, remote load, set value, link, action
            // (AMSIO.java:320-374), for the same reason.
            var commands: [AMSCommand] = []

            if fc.callCommands.count > 0 {
                let cmds: [AMSCommand] = readCallCommands(fromProto: fc.callCommands)
                commands.append(contentsOf: cmds)
            }
            if fc.locationCommands.count > 0 {
                let cmds: [AMSCommand] = readLocationCommands(fromProto: fc.locationCommands)
                commands.append(contentsOf: cmds)
            }
            if fc.remoteLoadCommands.count > 0 {
                let cmds: [AMSCommand] = readRemoteLoadCommands(fromProto: fc.remoteLoadCommands)
                commands.append(contentsOf: cmds)
            }
            if fc.setValueCommands.count > 0 {
                let cmds: [AMSCommand] = readSetValueCommands(fromProto: fc.setValueCommands)
                commands.append(contentsOf: cmds)
            }
            if fc.linkCommands.count > 0 {
                let cmds: [AMSCommand] = readLinkCommands(fromProto: fc.linkCommands)
                commands.append(contentsOf: cmds)
            }
            if fc.actionCommands.count > 0 {
                let cmds: [AMSCommand] = readActionCommands(fromProto: fc.actionCommands)
                commands.append(contentsOf: cmds)
            }

            // Server-declared button order — see the matching sort in
            // readListCards.
            commands = stableSortedByOrder(commands) { $0.order }

            let card = AMSFormCard(
                name: fc.name, cardId: Int(fc.externalID), root: fc.root, order: Int(fc.order),
                visibilityConfig: visibilityConfig,
                commands: commands,
                showSendCommand: fc.showSendCommand,
                showSaveDraftCommand: fc.showSaveDraftCommand,
                titleItems: titleItems,
                fields: fields,
                fieldSets: !fieldSets.isEmpty ? fieldSets : nil
            )

            cards.append(card)
        }

        return cards
    }

    fileprivate static func readTextFields(fromProto pb: [Ams_Protos_Template.TextField]) -> [AMSTextField] {
        var fields: [AMSTextField] = []

        for tf in pb {
            let validationType: ValidationType = tf.hasValidationType ? (tf.validationType == .ifVisible ? .visible : .always) : .always
            let externalLabel = tf.hasExternalLabel ? tf.externalLabel : nil
            let isRequired = tf.hasIsRequired ? tf.isRequired : false
            let order = tf.hasOrder ? Int(tf.order) : 0
            // No has-check, as Android (AMSIO.java:540): absent is 0, which
            // AMSTextField.inputFilter reads as no limit.
            let maxSize = Int(tf.maxSize)
            let showLabel = tf.hasShowLabel ? tf.showLabel : true
            let isDisplayOnly = tf.hasDisplayOnly ? tf.displayOnly : false
            
            // An absent type is the proto default, SINGLE_LINE — an input,
            // as Android reads `tf.getType()` (AMSIO.java:508-519).
            let type: TextFieldType = {
                switch tf.type {
                case .singleLine:
                    return TextFieldType.singleLine
                case .multiline:
                    return TextFieldType.multiLine
                case .string:
                    return TextFieldType.nonEditable
                case .password:
                    return TextFieldType.secure
                }
            }()
            
            let constraint: TextFieldConstraint = !tf.hasConstraint ? TextFieldConstraint.any : {
                switch tf.constraint {
                case .none:
                    return TextFieldConstraint.any
                case .numeric:
                    return TextFieldConstraint.numeric
                case .decimal:
                    return TextFieldConstraint.decimal
                case .email:
                    return TextFieldConstraint.email
                case .phone:
                    return TextFieldConstraint.phone
                case .url:
                    return TextFieldConstraint.url
                default:
                    return TextFieldConstraint.any
                }
            }()
            
            let visibilityConfig: VisibilityConfig? = tf.hasVisibility ? visibilityConfig(fromProto: tf.visibility) : nil
            
            // Only a STRING field keeps one (AMSIO.java:560-562); an input
            // never shows or sends it.
            let defaultText: String? = type == .nonEditable && tf.hasDefaultText ? tf.defaultText : nil
            // Android keeps only a non-blank name (AMSIO.java:686-690); a
            // blank one has no icon and leaves no room for one.
            let leadingIcon: String? = tf.hasLeadingIcon && tf.leadingIcon.isNotBlank() ? tf.leadingIcon : nil
            
            let fieldSetId = tf.hasFieldSetID ? Int(tf.fieldSetID) : nil
            let isDynamic = tf.hasIsDynamic ? tf.isDynamic : false
            let isReadOnly = tf.hasIsReadOnly ? tf.isReadOnly : false
            let isScannable = tf.isScannable ? tf.isScannable : false
            let outlineMode = tf.outlineMode ? tf.outlineMode : false
            let overwriteOnScan = tf.hasOverwriteOnScan ? tf.overwriteOnScan : false
            
            let labelDataId = isDynamic && tf.hasLabelDataID ? Int(tf.labelDataID) : nil
            let valueDataId = isDynamic && tf.hasValueDataID ? Int(tf.valueDataID) : nil
            let requiredDataId = isDynamic && tf.hasRequiredDataID ? Int(tf.requiredDataID) : nil
            let editableDataId = isDynamic && tf.hasEditableDataID ? Int(tf.editableDataID) : nil
            
            let minSize = tf.hasMinSize ? Int(tf.minSize) : nil
            
            let pattern = tf.hasPattern ? tf.pattern : nil
            let minDecimalPlaces = tf.hasMinDecimalPoints ? Int(tf.minDecimalPoints) : nil
            // Only a decimal field has a decimal-places filter (AMSIO.java:653-655).
            let maxDecimalPlaces = constraint == .decimal && tf.hasMaxDecimalPoints ? Int(tf.maxDecimalPoints) : nil

            // AMSIO.java:564-586: a method is kept only with what it needs —
            // RANGE both bounds and min <= max, REGEX its pattern, JS its
            // function — and those, like the error message, are read only
            // for a method. Without them there is no method: a numeric or
            // decimal field falls back to the parse check, any other passes.
            var validationMethod = TextFieldValidationMethod.none
            var minValue: Double?
            var maxValue: Double?
            var regexValidation: String?
            var jsFunction: String?
            var errorMessage: String?
            if tf.hasValidationMethod {
                switch tf.validationMethod {
                case .range:
                    if tf.hasMinValue && tf.hasMaxValue && tf.minValue <= tf.maxValue {
                        validationMethod = .range
                        minValue = tf.minValue
                        maxValue = tf.maxValue
                    }
                case .regex:
                    if tf.hasRegexValidation {
                        validationMethod = .regex
                        regexValidation = tf.regexValidation
                    }
                case .js:
                    if tf.hasJsFunction {
                        validationMethod = .js
                        jsFunction = tf.jsFunction
                    }
                }
                if tf.hasErrorMessage { errorMessage = tf.errorMessage }
            }

            let alignment = !tf.hasAlignment ? TextFieldAlignment.none : {
                switch tf.alignment {
                case .left:
                    return TextFieldAlignment.left
                case .right:
                    return TextFieldAlignment.right
                case .center:
                    return TextFieldAlignment.center
                default:
                    return TextFieldAlignment.none
                }
            }()

            // AMSIO.java:630-651: NONE/false/false unless set; OFF is NONE.
            let capitalization: TextFieldCapitalization = !tf.hasCapitalization ? .none : {
                switch tf.capitalization {
                case .off:        return .none
                case .words:      return .words
                case .sentances:  return .sentences
                case .characters: return .characters
                }
            }()
            let autoCorrect = tf.hasAutoCorrect ? tf.autoCorrect : false
            let autoSuggest = tf.hasAutoSuggest ? tf.autoSuggest : false
            // AMSIO.java:670-684: strict defaults to true, the counter to off.
            let strict = tf.hasStrict ? tf.strict : true
            let showCharactersRemaining = tf.hasShowCharactersRemaining && tf.showCharactersRemaining
            // AMSIO.java:657-668: the base style when set, and every
            // conditional one, each with the condition it carries.
            let uiStyle: AMSTextStyle? = tf.hasUiStyle ? readTextStyle(fromProto: tf.uiStyle) : nil
            let conditionalUiStyles = tf.conditionalUiStyle.map { readTextStyle(fromProto: $0) }

            let field = AMSTextField(label: tf.label, fieldId: Int(tf.externalID), dataId: Int(tf.dataID), required: isRequired, order: order,
                                     validationType: validationType, visibilityConfig: visibilityConfig, fieldSetId: fieldSetId,
                                     externalLabel: externalLabel, showLabel: showLabel, type: type, constraint: constraint, maxSize: maxSize, minSize: minSize,
                                     defaultText: defaultText, leadingIcon: leadingIcon, isDynamic: isDynamic, isReadOnly: isReadOnly, isDisplayOnly: isDisplayOnly,
                                     isScannable: isScannable, outlineMode: outlineMode, overwriteOnScan: overwriteOnScan,
                                     labelDataId: labelDataId, valueDataId: valueDataId, requiredDataId: requiredDataId, editableDataId: editableDataId,
                                     errorMessage: errorMessage, minValue: minValue, maxValue: maxValue, regexValidation: regexValidation, pattern: pattern,
                                     jsFunction: jsFunction, validationMethod: validationMethod, maxDecimalPlaces: maxDecimalPlaces, minDecimalPlaces: minDecimalPlaces,
                                     alignment: alignment, capitalization: capitalization, autoCorrect: autoCorrect,
                                     autoSuggest: autoSuggest, strict: strict, showCharactersRemaining: showCharactersRemaining,
                                     uiStyle: uiStyle, conditionalUiStyles: conditionalUiStyles)

            fields.append(field)
        }

        return fields
    }

    fileprivate static func readRangeFields(fromProto pb: [Ams_Protos_Template.RangeField]) -> [AMSRangeField] {
        var fields: [AMSRangeField] = []

        for f in pb {
            let validationType: ValidationType = f.hasValidationType ? (f.validationType == .ifVisible ? .visible : .always) : .always
            let externalLabel = f.hasExternalLabel ? f.externalLabel : nil
            let isRequired = f.hasIsRequired ? f.isRequired : false
            let order = f.hasOrder ? Int(f.order) : 0
            let showLabel = f.hasShowLabel ? f.showLabel : true
            let visibilityConfig: VisibilityConfig? = f.hasVisibility ? visibilityConfig(fromProto: f.visibility) : nil
            let fieldSetId = f.hasFieldSetID ? Int(f.fieldSetID) : nil
            
            // Android takes `rf.getMaxValue()`, the proto default 0 when
            // absent (AMSIO.java:740-742). The bounds aren't ordered here;
            // ZinRangeFieldView copes with min >= max.
            let maxValue = f.hasMaxValue ? Int(f.maxValue) : 0
            let minValue = f.hasMinValue ? Int(f.minValue) : 0
            let initialValue = f.hasInitialValue ? Int(f.initialValue) : 0
            
            let label = f.label
            let fieldId = Int(f.externalID)
            let dataId = Int(f.dataID)
            
            let field = AMSRangeField(label: label, fieldId: fieldId, dataId: dataId, required: isRequired, order: order,
                                        validationType: validationType, visibilityConfig: visibilityConfig, fieldSetId: fieldSetId,
                                        externalLabel: externalLabel, showLabel: showLabel,
                                        maxValue: maxValue, initialValue: initialValue, minValue: minValue)

            fields.append(field)
        }
        return fields
    }
        
    fileprivate static func readSeparatorFields(fromProto pb: [Ams_Protos_Template.SeparatorField]) -> [AMSSeparatorField]{
        var fields: [AMSSeparatorField] = []
        for f in pb{
            let order = f.hasOrder ? Int(f.order) : 0
            let showLabel = f.hasShowLabel ? f.showLabel : true
            let label = f.label
            let fieldId = Int(f.externalID)
            let fieldSetId = f.hasFieldSetID ? Int(f.fieldSetID) : nil
            let visibilityConfig: VisibilityConfig? = f.hasVisibility ? visibilityConfig(fromProto: f.visibility) : nil
            
            // Never required: Android's separator sets no such flag
            // (AMSSeparatorField.java:17-19).
            let field = AMSSeparatorField(label: label, fieldId: fieldId, dataId: 0, required: false, order: order, validationType: .always, visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: nil, showLabel: showLabel)
            
            fields.append(field)
        }
        return fields
    }
    
    fileprivate static func readButtonFields(fromProto pb: [Ams_Protos_Template.ButtonField]) -> [AMSButtonField]{
        var fields: [AMSButtonField] = []
        for f in pb{
            let order = f.hasOrder ? Int(f.order) : 0
            let showLabel = f.hasShowLabel ? f.showLabel : true
            let label = f.label
            let fieldSetId = f.hasFieldSetID ? Int(f.fieldSetID) : nil
            let fieldId = Int(f.externalID)
            let visibilityConfig: VisibilityConfig? = f.hasVisibility ? visibilityConfig(fromProto: f.visibility) : nil
            
            // Never required (AMSButtonField.java:9-11), so its label goes
            // over it with no required marker (AMSUI.kt:218).
            let field = AMSButtonField(label: label, fieldId: fieldId, dataId: 0, required: false, order: order, validationType: .always, visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: nil, showLabel: showLabel)
            // Android readButtonField: EVENT carries a trimmed event name.
            if f.hasAction {
                switch f.action {
                case .event:     field.action = .event
                case .command:   field.action = .command
                case .send:      field.action = .send
                case .saveDraft: field.action = .saveDraft
                }
                if f.hasEventName, f.eventName.isNotBlank() {
                    field.eventName = f.eventName.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            
            fields.append(field)
        }
        return fields
    }

    fileprivate static func readDateFields(fromProto pb: [Ams_Protos_Template.DateField]) -> [AMSDateField] {
        var fields: [AMSDateField] = []

        for f in pb {
            let validationType: ValidationType = f.hasValidationType ? (f.validationType == .ifVisible ? .visible : .always) : .always
            let externalLabel = f.hasExternalLabel ? f.externalLabel : nil
            let isRequired = f.hasIsRequired ? f.isRequired : false
            let order = f.hasOrder ? Int(f.order) : 0
            let showLabel = f.hasShowLabel ? f.showLabel : true
            let visibilityConfig: VisibilityConfig? = f.hasVisibility ? visibilityConfig(fromProto: f.visibility) : nil
            let fieldSetId = f.hasFieldSetID ? Int(f.fieldSetID) : nil
            
            let defaultToCurrentTime = f.hasDefaultToCurrentTime ? f.defaultToCurrentTime : true
            // Android (AMSIO) takes the interval only when 0 < n < 60.
            let minuteInterval = f.hasMinuteInterval && f.minuteInterval > 0 && f.minuteInterval < 60 ? Int(f.minuteInterval) : 1
            let defaultDateTime = f.hasDefaultDateTime && f.defaultDateTime.isNotBlank() ? f.defaultDateTime : nil
            let displayStyle: DateDisplayStyle = f.hasStyle && f.style == .wheel ? .wheel : .standard
            let display24Hrs = f.hasDisplay24Hrs ? f.display24Hrs : false
            let defaultDateFormat = f.hasDefaultDateFormat && f.defaultDateFormat.isNotBlank() ? f.defaultDateFormat : nil
            let defaultTimeFormat = f.hasDefaultTimeFormat && f.defaultTimeFormat.isNotBlank() ? f.defaultTimeFormat : nil

            let label = f.label
            let fieldId = Int(f.externalID)
            let dataId = Int(f.dataID)
            
            let dateType = !f.hasDateType ? DateType.date : {
                switch f.dateType {
                case .date:
                    return DateType.date
                case .dateTime:
                    return DateType.dateTime
                case .time:
                    return DateType.time
                }
            }()
            
            
            let field = AMSDateField(label: label, fieldId: fieldId, dataId: dataId,
                                     required: isRequired, order: order, validationType: validationType,
                                     visibilityConfig: visibilityConfig, fieldSetId: fieldSetId, externalLabel: externalLabel,
                                     showLabel: showLabel, dateType: dateType, defaultToCurrentTime: defaultToCurrentTime,
                                     minuteInterval: minuteInterval, defaultDate: defaultDateTime,
                                     displayStyle: displayStyle, display24Hrs: display24Hrs,
                                     defaultDateFormat: defaultDateFormat, defaultTimeFormat: defaultTimeFormat)

            fields.append(field)
        }
        return fields
    }

    fileprivate static func readChoiceGroupFields(fromProto pb: [Ams_Protos_Template.ChoiceGroupField]) -> [AMSChoiceGroupField] {
        var fields: [AMSChoiceGroupField] = []

        for f in pb {
            let label = f.label
            let fieldId = Int(f.externalID)
            let dataId = Int(f.dataID)
            
            let validationType: ValidationType = f.hasValidationType ? (f.validationType == .ifVisible ? .visible : .always) : .always
            let externalLabel = f.hasExternalLabel ? f.externalLabel : nil
            let isRequired = f.hasIsRequired ? f.isRequired : false
            let order = f.hasOrder ? Int(f.order) : 0
            let showLabel = f.hasShowLabel ? f.showLabel : true
            let visibilityConfig: VisibilityConfig? = f.hasVisibility ? visibilityConfig(fromProto: f.visibility) : nil
            let fieldSetId = f.hasFieldSetID ? Int(f.fieldSetID) : nil
            
            let type = !f.hasType ? ChoiceGroupType.popup : {
                switch f.type {
                case .popup:
                    return ChoiceGroupType.popup
                case .multiple:
                    return ChoiceGroupType.multiple
                case .exclusive:
                    return ChoiceGroupType.exclusive
                }
            }()
            
            // Labels only: JS, links and the wire all go by the labels and
            // their indices (AMSJsAPI.java:320, 437); `dataValues` is the
            // web's, and Android never reads it.
            let choices = f.choices

            let isDynamic = f.hasIsDynamic ? f.isDynamic : false
            let isClearable = f.hasClearable ? f.clearable : false
            let displayAsSwitch = f.hasShowAsSwitch ? f.showAsSwitch : false
            
            let labelDataId = isDynamic && f.hasLabelDataID ? Int(f.labelDataID) : nil
            let valueDataId = isDynamic && f.hasValueDataID ? Int(f.valueDataID) : nil
            let requiredDataId = isDynamic && f.hasRequiredDataID ? Int(f.requiredDataID) : nil
            let editableDataId = isDynamic && f.hasEditableDataID ? Int(f.editableDataID) : nil
            let choicesDataId = isDynamic && f.hasChoicesDataID ? Int(f.choicesDataID) : nil
            let showOverflowSeparateScreen = f.hasShowOverflowSeparateScreen ? f.showOverflowSeparateScreen : false
            let displayHorizontal = f.hasDisplayHorizontal ? f.displayHorizontal : false
            
            let style = (f.hasStyle && f.style == .check) ? ChoiceGroupStyle.check : ChoiceGroupStyle.none
            
            let field = AMSChoiceGroupField(label: label, fieldId: fieldId, dataId: dataId, required: isRequired,
                                            order: order, validationType: validationType, visibilityConfig: visibilityConfig,
                                            fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel,
                                            type: type, choices: choices, displayHorizontal: displayHorizontal, displayAsSwitch: displayAsSwitch,
                                            isDynamic: isDynamic, labelDataId: labelDataId, valueDataId: valueDataId, requiredDataId: requiredDataId,
                                            editableDataId: editableDataId, choicesDataId: choicesDataId, isClearable: isClearable, style: style,
                                            showChoicesOverflowOnSeparateScreen: showOverflowSeparateScreen)

            fields.append(field)
        }
        return fields
    }

    fileprivate static func readListFields(fromProto pb: [Ams_Protos_Template.ListField]) -> [AMSListField] {
        var fields: [AMSListField] = []

        for f in pb {
            let label = f.label
            let fieldId = Int(f.externalID)
            let dataId = Int(f.dataID)
            
            let validationType: ValidationType = f.hasValidationType ? (f.validationType == .ifVisible ? .visible : .always) : .always
            let externalLabel = f.hasExternalLabel ? f.externalLabel : nil
            let isRequired = f.hasIsRequired ? f.isRequired : false
            let order = f.hasOrder ? Int(f.order) : 0
            let showLabel = f.hasShowLabel ? f.showLabel : true
            let visibilityConfig: VisibilityConfig? = f.hasVisibility ? visibilityConfig(fromProto: f.visibility) : nil
            let fieldSetId = f.hasFieldSetID ? Int(f.fieldSetID) : nil
            
            let showDetailsForSelection = f.hasShowDetailInSelection ? f.showDetailInSelection : false
            let displayTemplate = f.hasDisplayTemplate ? summaryItems(fromProto: f.displayTemplate) : nil
            let initialFilterTemplate = f.hasInitialFilterTemplate ? summaryItems(fromProto: f.initialFilterTemplate) : nil
            let selectedCategoryTemplate = f.hasSelectedCategoryTemplate ? summaryItems(fromProto: f.selectedCategoryTemplate) : nil
            
            // TODO: replace with string guid?
            if (f.hasNumericListID) {
                let listId = Int(f.numericListID)
            
                let field = AMSListField(label: label, fieldId: fieldId, dataId: dataId, required: isRequired,
                                         order: order, validationType: validationType, visibilityConfig: visibilityConfig,
                                         fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel, listId: listId,
                                         showDetailForSelection: showDetailsForSelection, displayItems: displayTemplate,
                                         initialFilterItems: initialFilterTemplate, selectedCategoryItems: selectedCategoryTemplate)

                fields.append(field)
            }
        }
        return fields
    }

    fileprivate static func readMediaFields(fromProto pb: [Ams_Protos_Template.MediaField]) -> [AMSMediaField] {
        var fields: [AMSMediaField] = []

        for f in pb {
            let label = f.label
            let fieldId = Int(f.externalID)
            let dataId = Int(f.dataID)
            
            let validationType: ValidationType = f.hasValidationType ? (f.validationType == .ifVisible ? .visible : .always) : .always
            let externalLabel = f.hasExternalLabel ? f.externalLabel : nil
            let isRequired = f.hasIsRequired ? f.isRequired : false
            let order = f.hasOrder ? Int(f.order) : 0
            let showLabel = f.hasShowLabel ? f.showLabel : true
            let visibilityConfig: VisibilityConfig? = f.hasVisibility ? visibilityConfig(fromProto: f.visibility) : nil
            let fieldSetId = f.hasFieldSetID ? Int(f.fieldSetID) : nil
            
            // A blank one is none: Android labels the button "Capture" for it
            // (AMSUIMediaField.kt:130-134) and passes the pad no title
            // (EditMessageUtils.kt:345-348).
            let captureMessage = f.hasCaptureMessage && f.captureMessage.isNotBlank() ? f.captureMessage : nil
            let showCaptureBtn = f.hasShowCaptureBtn ? f.showCaptureBtn : true
            let showSelectBtn = f.hasShowSelectBtn ? f.showSelectBtn : true

            // Unset reads DISPLAY, and the field is kept: Android builds
            // every media field from `getType()` (AMSIO.java:785-804).
            let type: MediaFieldType = {
                switch f.type {
                case .image:
                    return MediaFieldType.photo
                case .signature:
                    return MediaFieldType.signature
                case .video:
                    return MediaFieldType.video
                case .display:
                    return MediaFieldType.display
                case .drawing:
                    return MediaFieldType.drawing
                case .file:
                    return MediaFieldType.file
                }
            }()

            // Every type keeps it (AMSIO.java:844-846): the display image, or
            // the guide behind a signature or drawing pad.
            let binaryContent = f.hasBackgroundImage ? f.backgroundImage : nil

            // Absent is landscape: SignatureActivity starts HORIZONTAL and
            // only a field that says otherwise changes it (:67, 98-100).
            let screenOrientation: MediaOrientation = {
                guard f.hasScreenOrientation else { return .horizontal }
                switch f.screenOrientation {
                case .horizontal: return .horizontal
                case .vertical:   return .vertical
                case .none:       return .none
                }
            }()

            let field = AMSMediaField(label: label, fieldId: fieldId, dataId: dataId, required: isRequired, order: order,
                                      validationType: validationType, visibilityConfig: visibilityConfig, fieldSetId: fieldSetId,
                                      externalLabel: externalLabel, showLabel: showLabel, type: type, captureMessage: captureMessage,
                                      showCaptureButton: showCaptureBtn, showSelectButton: showSelectBtn, binaryContent: binaryContent,
                                      screenOrientation: screenOrientation)

            fields.append(field)
        }
        return fields
    }

    fileprivate static func readEmbeddedListFields(fromProto pb: [Ams_Protos_Template.EmbeddedListCardField]) -> [AMSEmbeddedListCardField] {
        var fields: [AMSEmbeddedListCardField] = []

        for f in pb {
            let label = f.label
            let fieldId = Int(f.externalID)
            let dataId = Int(f.dataID)
            
            let externalLabel = f.hasExternalLabel ? f.externalLabel : nil
            let order = f.hasOrder ? Int(f.order) : 0
            let showLabel = f.hasShowLabel ? f.showLabel : true
            let visibilityConfig: VisibilityConfig? = f.hasVisibility ? visibilityConfig(fromProto: f.visibility) : nil
            let fieldSetId = f.hasFieldSetID ? Int(f.fieldSetID) : nil
            
            if (f.hasListCardID) {
                let listCardId = Int(f.listCardID)
                let field = AMSEmbeddedListCardField(label: label, fieldId: fieldId, dataId: dataId, order: order, visibilityConfig: visibilityConfig,
                                                     fieldSetId: fieldSetId, externalLabel: externalLabel, showLabel: showLabel, listCardId: listCardId)
                fields.append(field)
            }
        }
        return fields
    }

    fileprivate static func metaData(fromProto pb: [Ams_Protos_MetaData]) -> [AMSMetaData] {
        var items: [AMSMetaData] = []

        for md in pb {
            if md.hasKey, md.hasDataID {
                let metaData = AMSMetaData(key: md.key, dataId: Int(md.dataID))
                items.append(metaData)
            }
        }

        return items
    }

    /// Whether Android's `AMSIO.readSummaryItemArray` keeps a part
    /// (AMSIO.java:100-118): a STRING only with its stringPart, a DATA only
    /// with its dataId, a DATA_ARRAY only with at least one id. Kept, a DATA
    /// part with no id read as dataId 0. Every reading of a summary
    /// template goes through this, the stored parts included.
    static func keepsSummaryPart(_ part: Ams_Protos_Template.SummaryTemplate.Part) -> Bool {
        switch part.type {
        case .string:    return part.hasStringPart
        case .data:      return part.hasDataID
        case .dataArray: return !part.dataIds.isEmpty
        }
    }

    fileprivate static func summaryItems(fromProto pb: Ams_Protos_Template.SummaryTemplate) -> [AMSSummaryTemplateItem] {
        var items: [AMSSummaryTemplateItem] = []

        for part in pb.part where keepsSummaryPart(part) {
            if part.type == .string {
                let stringPart = AMSStringSummaryTemplateItem(part: part.stringPart)
                items.append(stringPart)
            } else if part.type == .data {
                let dataPart = AMSDataSummaryTemplateItem(dataId: Int(part.dataID))
                items.append(dataPart)
            } else if part.type == .dataArray {
                let dataIds = part.dataIds.map { Int($0) }
                let dataArrayPart = AMSDataArraySummaryTemplateItem(dataIds: dataIds)
                items.append(dataArrayPart)
            }
        }
        return items
    }

    fileprivate static func readRemoteLoadCommands(fromProto pb: [Ams_Protos_Template.RemoteLoadCommand]) -> [AMSRemoteLoadCommand] {
        var cmds: [AMSRemoteLoadCommand] = []

        for c in pb {
            let label = c.label
            let order = c.hasOrder ? Int(c.order) : 0
            let showAsButton = c.hasShowAsButton ? c.showAsButton : false

            // None or blank is the default progress text, "Loading"
            // (EditMessageUtils.kt:1374-1378).
            let loadingMessage = c.hasLoadingMessage && c.loadingMessage.isNotBlank() ? c.loadingMessage : nil
            let requiredDataIds = c.requiredDatalds.count > 0 ? Set(c.requiredDatalds.map{ Int($0) }) : nil
            
            // A remote-load command needn't target a dataId — a pure lookup
            // ("Search Patients") merges whatever the server returns and sends
            // 0, which is what the gateway and the Android client both expect.
            let dataId = c.hasDataID ? Int(c.dataID) : 0
            // No visibility rule: Android never reads the command's
            // (AMSIO.java:1275-1307), so it always shows, as a button and in
            // the menu (AMSUI.kt:440-442, 485-490). Hiding it here would make
            // a template behave one way on each client; a rule wanted there
            // belongs on both.
            let cmd = AMSRemoteLoadCommand(label: label, order: order, showAsButton: showAsButton, visibilityConfig: nil,
                                           dataId: dataId, loadingMessage: loadingMessage, requiredDataIds: requiredDataIds,
                                           resultsHeader: c.hasResultsHeader ? c.resultsHeader : nil,
                                           resultsTitleItems: c.hasResultsTitleSummaryTemplate ? summaryItems(fromProto: c.resultsTitleSummaryTemplate) : nil,
                                           resultsDetailItems: c.hasResultsDetailSummaryTemplate ? summaryItems(fromProto: c.resultsDetailSummaryTemplate) : nil,
                                           emptyResultsMessage: c.hasEmptyResultsMessage ? c.emptyResultsMessage : nil,
                                           unreachableErrorMessage: c.hasUnreachableErrorMessage ? c.unreachableErrorMessage : nil)

            cmds.append(cmd)
        }

        return cmds
    }

    fileprivate static func readSetValueCommands(fromProto pb: [Ams_Protos_Template.SetValueCommand]) -> [AMSSetValueCommand] {
        var cmds: [AMSSetValueCommand] = []

        for c in pb {
            let label = c.label
            let order = c.hasOrder ? Int(c.order) : 0
            let visibilityConfig: VisibilityConfig? = c.hasVisibility ? visibilityConfig(fromProto: c.visibility) : nil
            let showAsButton = c.hasShowAsButton ? c.showAsButton : false
            
            if (c.hasDataID && c.hasValue) {
                let dataId = Int(c.dataID)
                let cmd = AMSSetValueCommand(label: label, order: order, showAsButton: showAsButton, visibilityConfig: visibilityConfig,
                                             dataId: dataId, value: c.value, sendFullMessage: c.sendFullMessage, validateOnSend: c.validateOnSend)
                
                cmds.append(cmd)
            }
        }

        return cmds
    }

    fileprivate static func readCallCommands(fromProto pb: [Ams_Protos_Template.CallCommand]) -> [AMSCallCommand] {
        var cmds: [AMSCallCommand] = []

        for c in pb {
            let label = c.label
            let order = c.hasOrder ? Int(c.order) : 0
            let visibilityConfig: VisibilityConfig? = c.hasVisibility ? visibilityConfig(fromProto: c.visibility) : nil
            let showAsButton = c.hasShowAsButton ? c.showAsButton : false
            
            if (c.hasDataID) {
                let dataId = Int(c.dataID)
                let cmd = AMSCallCommand(label: label, order: order, showAsButton: showAsButton, visibilityConfig: visibilityConfig, dataId: dataId)
                
                cmds.append(cmd)
            }
        }

        return cmds
    }

    fileprivate static func readLocationCommands(fromProto pb: [Ams_Protos_Template.LocationCommand]) -> [AMSLocationCommand] {
        var cmds: [AMSLocationCommand] = []

        for c in pb {
            let label = c.label
            let order = c.hasOrder ? Int(c.order) : 0
            let visibilityConfig: VisibilityConfig? = c.hasVisibility ? visibilityConfig(fromProto: c.visibility) : nil
            let showAsButton = c.hasShowAsButton ? c.showAsButton : false

            // The target is the whole point of the command — without one there
            // is nowhere to put the fix, so drop it rather than stamp dataId 0.
            // Android's readLocationCommand guards the same way.
            if c.hasTargetMetaDataID {
                let cmd = AMSLocationCommand(label: label, order: order, showAsButton: showAsButton,
                                             visibilityConfig: visibilityConfig, targetMetaDataId: Int(c.targetMetaDataID))
                cmds.append(cmd)
            }
        }

        return cmds
    }

    fileprivate static func readActionCommands(fromProto pb: [Ams_Protos_Template.ActionCommand]) -> [AMSActionCommand] {
        var cmds: [AMSActionCommand] = []

        for c in pb {
            let label = c.label
            let order = c.hasOrder ? Int(c.order) : 0
            let visibilityConfig: VisibilityConfig? = c.hasVisibility ? visibilityConfig(fromProto: c.visibility) : nil
            let showAsButton = c.hasShowAsButton ? c.showAsButton : false

            // An action command with an empty action list has nothing to do.
            // Android discards it at the parser; so do we.
            guard c.actions.count > 0 else { continue }

            let actions: [ActionCommandAction] = c.actions.map { a in
                switch a {
                case .triggerEvent:        return .triggerEvent
                case .setValue:            return .setValue
                case .sendMsg:             return .sendMsg
                case .sendPartialMsg:      return .sendPartialMsg
                case .phoneCall:           return .phoneCall
                case .validateAll:         return .validateAll
                case .validateCurrentCard: return .validateCurrentCard
                }
            }

            let cmd = AMSActionCommand(label: label, order: order, showAsButton: showAsButton,
                                       visibilityConfig: visibilityConfig, actions: actions,
                                       eventName: c.hasEventName ? c.eventName : nil,
                                       dataId: c.hasDataID ? Int(c.dataID) : nil,
                                       value: c.hasValue ? c.value : nil)
            cmds.append(cmd)
        }

        return cmds
    }

    /// Android `readLinkCommand` / `readLinkConditional` (AMSIO.java:
    /// 1205-1273). A link is kept only when it can go somewhere: a CARD link
    /// with a cardId, a TEMPLATE link with a numericTemplateId and a dataId,
    /// a CONDITIONAL link with branches. Any other reads as no command, so
    /// no button. A branch needs a condition with an explicit operation, a
    /// dataId and a value, plus a cardId (CARD) or a numericTemplateId and a
    /// dataId (TEMPLATE); one without is dropped, and a conditional link
    /// whose branches all drop is still kept, navigating nowhere.
    fileprivate static func readLinkCommands(fromProto pb: [Ams_Protos_Template.LinkCommand]) -> [AMSLinkCommand] {
        var cmds: [AMSLinkCommand] = []

        for c in pb {
            let label = c.label
            let order = c.hasOrder ? Int(c.order) : 0
            let visibilityConfig: VisibilityConfig? = c.hasVisibility ? visibilityConfig(fromProto: c.visibility) : nil
            let showAsButton = c.hasShowAsButton ? c.showAsButton : false
            
            let showInToolbar = c.hasShowInToolbar ? c.showInToolbar : false
            let validateCurrentCard = c.hasValidateCurrentCard ? c.validateCurrentCard : false
            let labelTemplateItems = c.hasLabelTemplate ? summaryItems(fromProto: c.labelTemplate) : nil
            
            let type: LinkCommandType
            switch c.type {
            case .card:
                guard c.hasCardID else { continue }
                type = .card
            case .template:
                guard c.hasNumericTemplateID, c.hasDataID else { continue }
                type = .template
            case .conditonal:
                guard !c.conditionals.isEmpty else { continue }
                type = .conditional
            }
            
            // `getDataId()`: 0 when unset.
            let dataId = Int(c.dataID)
            let targetCardId = type == .card ? Int(c.cardID) : nil
            let targetTemplateId = type == .template ? Int(c.numericTemplateID) : nil
            
            var conds: [AMSLinkCommandConditional] = []
            
            if type == .conditional {
                for lcond in c.conditionals {
                    // `op != null`: only an operation the template states.
                    guard lcond.hasCondition, lcond.condition.hasOperation,
                          lcond.condition.hasDataID, lcond.condition.hasValue else { continue }
                    let condDataId = Int(lcond.condition.dataID)
                    let condValue = lcond.condition.value
                    let op: LinkCommandConditionalOperation = lcond.condition.operation == .notEqual ? .not_equal : .equal
                    
                    let conditional: AMSLinkCommandConditional
                    switch lcond.type {
                    case .card:
                        guard lcond.hasCardID else { continue }
                        conditional = AMSLinkCommandConditional(type: .card, operation: op, targetCardId: Int(lcond.cardID),
                                                                targetTemplateId: nil, targetDataId: nil,
                                                                dataId: condDataId, value: condValue)
                    case .template:
                        guard lcond.hasNumericTemplateID, lcond.hasDataID else { continue }
                        conditional = AMSLinkCommandConditional(type: .template, operation: op, targetCardId: nil,
                                                                targetTemplateId: Int(lcond.numericTemplateID),
                                                                targetDataId: Int(lcond.dataID),
                                                                dataId: condDataId, value: condValue)
                    case .conditonal:
                        continue
                    }
                    conds.append(conditional)
                }
            }
            
            let cmd = AMSLinkCommand(label: label, order: order, showAsButton: showAsButton,
                                     visibilityConfig: visibilityConfig, type: type, targetCardId: targetCardId,
                                     targetTemplateId: targetTemplateId, dataId: dataId, validateCurrentCard: validateCurrentCard,
                                     conditionals: type == .conditional ? conds : nil, labelItems: labelTemplateItems,
                                     showInToolbar: showInToolbar)
            
            cmds.append(cmd)
        }

        return cmds
    }

    /// Android `readVisibilityConfig` (AMSIO.java:1036-1125), which reads
    /// every field through its getter: one the template leaves out is the
    /// proto's default — grouping OR, comparison IS, value type STRING, an
    /// empty value (the action and a rule's type are required, so a template
    /// without them never decodes) — and a rule is dropped only for want of
    /// its status or its dataId.
    fileprivate static func visibilityConfig(fromProto pb: Ams_Protos_Template.VisibilityConfig) -> VisibilityConfig {
        let action: VisibilityConfigAction = pb.action == .hide ? .hide : .show
        let grouping: VisibilityConfigGrouping = pb.grouping == .and ? .and : .or
        let clearValueOnHide = pb.clearValueOnHide_p
        let resetValueOnHide = pb.resetValueOnHide

        var rules: [VisibilityConfigRule] = []

        for r in pb.rule {
            // Status rules ("show only while the message is NEW / SENT") carry no
            // dataId or value — they compare against the message status instead,
            // and only ever for equality: Android never reads their comparison
            // (StatusVisibilityRule.java:19-21).
            if r.type == .status {
                guard r.hasStatus else { continue }
                rules.append(StatusVisibilityRule(statusType: r.status == .sent ? .sent : .new))
                continue
            }

            guard r.hasDataID else { continue }

            let comparisonType: ComparisonType = {
                switch r.comparison {
                case .is:               return .is
                case .isNot:            return .isNot
                case .contains:         return .contains
                case .doesNotContain:   return .doesNotContain
                case .hasValue:         return .has
                case .doesNotHaveValue: return .doesNotHave
                case .startsWith:       return .startsWith
                case .endsWith:         return .endsWith
                case .matchesRegex:     return .matchesRegex
                }
            }()

            // The value is the rule's own whatever it compares: an absent
            // stringValue is "", which CONTAINS / STARTS_WITH find in any
            // non-blank value, and HAS_VALUE / DOES_NOT_HAVE_VALUE never look.
            let isListRule = r.valueType == .intList
            let rule = ValueVisibilityRule(comparisonType: comparisonType,
                                           valueType: isListRule ? .list : .string,
                                           value: isListRule ? r.intListValue : r.stringValue,
                                           dataId: Int(r.dataID))
            rules.append(rule)
        }

        return VisibilityConfig(action: action, grouping: grouping, rules: rules,
                                clearValueOnHide: clearValueOnHide, resetValueOnHide: resetValueOnHide)
    }

    static func list(fromData data: Data) -> AMSList? {
        if let pb = try? Ams_Protos_List(serializedBytes: data) {
            return readList(fromProto: pb)
        }
        return nil
    }

    fileprivate static func readList(fromProto pb: Ams_Protos_List) -> AMSList? {

        let name = pb.name
        let externalId = Int(pb.externalNumericID)

        let template: AMSTemplate? = pb.template.count > 0 ? readTemplate(fromProto: pb.template[0]) : nil
        
        let itemLabelSummaryItems = pb.hasItemLabelTemplate ? summaryItems(fromProto: pb.itemLabelTemplate) : nil
        let itemSelectedSummaryItems = pb.hasItemSelectedTemplate ? summaryItems(fromProto: pb.itemSelectedTemplate) : nil
        let summaryTemplateItems = pb.hasSummaryTemplate ? summaryItems(fromProto: pb.summaryTemplate) : nil

        let noSelectionMessage = pb.hasNoSelectionMessage ? pb.noSelectionMessage : nil

        let isDynamic = pb.hasListType && pb.listType == .dynamic
        
        var indexMap: [Int: String]? = nil

        if pb.indexMapItems.count > 0 {
            var map = [Int: String]()

            for mi in pb.indexMapItems {
                let k = Int(mi.itemKey)
                let v = mi.itemValue
                map[k] = v
            }

            indexMap = map
        }

        let idDataId = Int(pb.identityFieldID)
        let filterId = Int(pb.filterFieldID)
        let indexDataId = Int(pb.indexFieldID)
        
        let listIdClassType: IdType = pb.identityClassType == .integer ? .int : .string
        
        if let t = template, let idxMap = indexMap {
            return AMSList(name: name, externalId: externalId, amsTemplate: t, idDataId: idDataId, filterId: filterId, indexDataId: indexDataId,
                           itemLabelSummaryItems: itemLabelSummaryItems, itemSelectedSummaryItems: itemSelectedSummaryItems, summaryTemplateItems: summaryTemplateItems,
                           idType: listIdClassType, indexMap: idxMap, noSelectionMessage: noSelectionMessage, dynamic: isDynamic)
        } else {
            return nil
        }
    }

    static func updateListIndexMap(forData data: Data, indexMap theIndexMap: [String:Int]) -> Data? {
        if var pb = try? Ams_Protos_List(serializedBytes: data) {
            pb.indexMapItems = []

            for (k,v) in theIndexMap {
                var imi = Ams_Protos_List.IndexMapItem()
                imi.itemKey = Int32(v)
                imi.itemValue = k
                pb.indexMapItems.append(imi)
            }

            return try? pb.serializedData()
        }
        return nil
    }

    static func authenticationRequest(username: String, password: String, publicKey: String) -> Data? {
        var req = Ams_Protos_AuthenticationRequest()
        req.username = username
        req.password = password
        req.publicKey = publicKey

        return try? req.serializedData()
    }

    static func authenticationResponse(fromData data: Data?) -> AMSAuthenticationResponse? {
        
        guard let dataa = data else {
            return nil
        }
        
        if let pb = try? Ams_Protos_AuthenticationResponse(serializedBytes: dataa) {
            let deviceKey = pb.deviceKey
            let numericDeviceKey = Int(pb.numericDeviceKey)
            return AMSAuthenticationResponse(deviceKey: deviceKey, numericDeviceKey: numericDeviceKey)
        }
        return nil
    }

    static func templateDownloadRequest() -> Data? {
        var req = Ams_Protos_TemplateDownloadRequest()
        req.requestInfo = createRequestInfo()

        return try? req.serializedData()
    }
    
    static func configRequest() -> Data? {
        var req = Ams_Protos_ConfigRequest()
        req.requestInfo = createRequestInfo()
        return try? req.serializedData()
    }
    
    static func pushRequest() -> Data? {
        @AppStorage("fcmToken") var fToken: String = ""
        var req = Ams_Protos_PushRegistrationRequest()
        req.requestInfo = createRequestInfo()
        req.token = fToken
        req.manufacturer = "Apple"
        req.brand = "Apple"
        req.bootloader = "unknown"
        req.deviceOsVersion = UIDevice.current.systemVersion
        req.model = UIDevice.current.model
        req.product = UIDevice.current.name
        return try? req.serializedData()
    }
    
    static func configResponse(fromData data: Data?) -> Ams_Protos_ConfigResponse? {
        
        guard let dataa = data else {
            return nil
        }
        
        if let pb = try? Ams_Protos_ConfigResponse(serializedBytes: dataa) {
            return pb
        }
        return nil
    }

    static func templateDownloadResponse(fromData data: Data) -> AMSTemplateDownloadResponse? {
        if let pb = try? Ams_Protos_TemplateDownloadResponse(serializedBytes: data) {

            var templates: [AMSPartialTemplate] = []

            for t in pb.templates {
                let name = t.name
                let longName = t.hasLongName ? t.longName : nil
                let externalNumericId = Int(t.externalNumericID)
                let version = Int(1)
                let root = t.root

                if let singlepb = try? t.serializedData() {
                    let data = singlepb
                    
                    let pt = AMSPartialTemplate(name: name, longName: longName,
                                                externalNumericId: externalNumericId,
                                                version: version, root: root, data: data)
                    templates.append(pt)
                }
                

            }
            
            return AMSTemplateDownloadResponse(templates: templates)
        }
        return nil
    }
    
    static func tempTgDownloadResponse(fromData data: Data?) -> Ams_Protos_TemplateDownloadResponse? {
        
        guard let dataa = data else {
            return nil
        }
                
        if let pb = try? Ams_Protos_TemplateDownloadResponse(serializedBytes: dataa) {
            return pb
        }
        return nil
    }

    static func listDownloadRequest() -> Data? {
        var req = Ams_Protos_ListDownloadRequest()
        req.requestInfo = createRequestInfo()
        req.includeData = true

        return try? req.serializedData()
    }

    static func listDownloadResponse(fromData data: Data) -> AMSListDownloadResponse? {
        if let pb = try? Ams_Protos_ListDownloadResponse(serializedBytes: data) {

            var lists: [AMSPartialList] = []

            for l in pb.lists {
                let name = l.name
                let externalNumericId = Int(l.externalNumericID)
                let externalId = l.externalID

                if let singlepb = try? l.serializedData() {
                    let data = singlepb
                    
                    let pl = AMSPartialList(name: name, externalId: externalId, externalNumericId: externalNumericId, data: data)
                    lists.append(pl)
                }
            }

            var datas: [AMSPartialListData] = []

            if pb.items.count > 0 {
                for li in pb.items {
                    if li.items.count > 0  && li.hasListID {
                        let listId = li.listID

//                        let items = li.items.map{ dictionary(fromCommonData: $0) }

                        let ld = AMSPartialListData(listId: listId, items: li.items)
                        datas.append(ld)
                    }
                }
            }

            return AMSListDownloadResponse(lists: lists, datas: datas)
        }
        return nil
    }

    static func messageDownloadRequest() -> Data? {
        var req = Ams_Protos_DownloadMessagesRequest()
        req.requestInfo = createRequestInfo()
        req.batch = false

        return try? req.serializedData()
    }
    
    static func messageResponse(fromData data: Data?) -> Ams_Protos_DownloadMessagesResponse? {
        
        guard let dataa = data else {
            return nil
        }
        
        if let pb = try? Ams_Protos_DownloadMessagesResponse(serializedBytes: dataa) {
            return pb
        }
        return nil
    }

    static func listResponse(fromData data: Data?) -> Ams_Protos_ListDownloadResponse? {
        
        guard let dataa = data else {
            return nil
        }
        
        if let pb = try? Ams_Protos_ListDownloadResponse(serializedBytes: dataa) {
            return pb
        }
        return nil
    }
            
    static func messageDownloadResponse(fromData data: Data) -> AMSMessageDownloadResponse? {
        if let pb = try? Ams_Protos_DownloadMessagesResponse(serializedBytes: data) {
//            var msgs: [AMSPartialMessage] = []
//
//            for msg in pb.messages {
//                let pm = partialMessage(fromProto: msg)
//                msgs.append(pm)
//            }
            
            let msgs = pb.messages.map{ partialMessage(fromProto: $0) }
            let hasMore = pb.hasMore_p
            let res = AMSMessageDownloadResponse(messages: msgs, hasMore: hasMore)
            return res
        }
        return nil
    }

    fileprivate static func partialMessage(fromProto msg: Ams_Protos_Message) -> AMSPartialMessage {
        
        let externalId = msg.externalID
        let templateId = msg.templateID
        let numericTemplateId = msg.numericTemplateID

        let msgData = dictionaryFromProtoData(msg.data)
        
        var attachments: [AMSAttachment] = []
        
        if msg.attachments.count > 0 {
            for a in msg.attachments {
                if a.type == .signature {
                    let attachment = AMSAttachment.attachmentForReceivedSignature(id: a.uuid, data: a.data)
                    attachments.append(attachment)
                }
            }
        }
        
        let msgAttachments = attachments.count > 0 ? attachments : nil
        
        let pm = AMSPartialMessage(externalId: externalId, templateId: templateId, numericTemplateId: numericTemplateId, data: msgData, attachments: msgAttachments)
        return pm
    }

    fileprivate static func partialMessage(fromData data: Data) -> AMSPartialMessage? {
        if let msg = try? Ams_Protos_Message(serializedBytes: data) {
            return partialMessage(fromProto: msg)
        }
        return nil
    }

    /// Android `LoadRemoteData.createRequestBody` (LoadRemoteData.java:109-116):
    /// the form's template, the command's dataId, and the form's data map
    /// through the same serializer a post's data goes through
    /// (`ZinMessage.remoteLoadItems`).
    static func remoteLoadRequest(forTemplate theTemplate: AMSTemplate, usingCommand theCmd: AMSRemoteLoadCommand, withItems theItems: [MessageItem]) -> Data? {
        var req = Ams_Protos_RemoteLoadRequest()
        req.requestInfo = createRequestInfo()

        req.numericTemplateID = Int64(theTemplate.templateId)
        req.dataID = Int32(clamping: theCmd.dataId)
        req.remoteData = commonData(fromDictionary: theItems)

        return try? req.serializedData()
    }

    static func remoteLoadResponse(fromData data: Data) -> AMSRemoteLoadResponse? {
        try? remoteLoadResponse(decoding: data)
    }

    /// `remoteLoadResponse(fromData:)`, throwing the decoder's error for a
    /// body that isn't one, which Android shows (LoadRemoteData.java:55-63).
    static func remoteLoadResponse(decoding data: Data) throws -> AMSRemoteLoadResponse {
        let pb = try Ams_Protos_RemoteLoadResponse(serializedBytes: data)

        // An absent status means OK — only an explicit non-OK is a failure.
        let succeeded = !pb.hasStatus || pb.status == .ok
        guard succeeded else {
            // Shown as it is, blank included: Android fails with
            // `Throwable(getErrorMessage())`, "" when the server sent
            // none (LoadRemoteData.java:104-106).
            return AMSRemoteLoadResponse(results: [], errorMessage: pb.errorMessage)
        }

        var attachments: [String: AMSAttachment] = [:]
        for a in pb.remoteAttachment where a.hasUuid && a.hasData {
            attachments[a.uuid] = AMSAttachment(externalId: a.uuid, type: .signature, status: .received,
                                                data: a.data, url: nil, height: nil, width: nil,
                                                mimeType: a.hasMimeType ? a.mimeType : nil, localIdentifier: nil)
        }

        let results = pb.remoteData.count > 0 ? pb.remoteData.map { dictionaryFromProtoData($0) } : [TranssendDictionary]()
        return AMSRemoteLoadResponse(results: results, errorMessage: nil, attachments: attachments)
    }

    static func postMessageRequest(forMessage theMsg: ZinMessage, withAttachments attachments: [AMSAttachment], withLocation theLocation: CLLocation?, inS3Region theRegion: String, inS3Bucket theBucket: String) -> Data? {
        var req = Ams_Protos_PostMessageRequest()
        req.requestInfo = createRequestInfo()

        req.message = message(forMessage: theMsg, withAttachments: attachments, withLocation: theLocation, inS3Region: theRegion, inS3Bucket: theBucket)
                
        return try? req.serializedData()
    }

    /// A queued post with its message's position replaced by `location`, or
    /// taken out with nil: the sender stamps each attempt with the fix it
    /// has then (ZinData.sendQueued). The request as it was when it won't
    /// decode or encode again.
    static func postMessageRequest(_ request: Data, locatedAt location: CLLocation?) -> Data {
        guard var req = try? Ams_Protos_PostMessageRequest(serializedBytes: request) else { return request }
        if let location {
            setLocation(location, on: &req.message)
        } else {
            req.message.clearLatitude()
            req.message.clearLongitude()
            req.message.clearAltitude()
        }
        return (try? req.serializedData()) ?? request
    }

    /// Latitude, longitude and altitude, as Android's sender sets them from
    /// the fix it has (MessageSenderExtensions.kt:426-428).
    private static func setLocation(_ loc: CLLocation, on m: inout Ams_Protos_Message) {
        m.latitude = loc.coordinate.latitude
        m.longitude = loc.coordinate.longitude
        m.altitude = loc.altitude
    }
    
    static func postMessageResponse(fromData data: Data) -> AMSPostMessageResponse? {
        if let pb = try? Ams_Protos_PostMessageResponse(serializedBytes: data) {
            let res = AMSPostMessageResponse(messageId: nil, numericMessageId: 0)

            if pb.hasMessageID {
                res.messageId = pb.messageID
            }

            res.numericMessageId = Int64(truncating: NSNumber(value: pb.numericMessageID))

            // Android AMSIO.fromProtoData (MessageSenderExtensions.kt:366-370),
            // through the same guarded decoder a download uses.
            if pb.hasModifiedData {
                res.modifiedItems = MessageItem.items(fromWire: pb.modifiedData)
            }

            return res
        }
        return nil
    }

    static func awsTokenRequest() -> Data? {
        var req = Ams_Protos_AWSTokenRequest()
        req.requestInfo = createRequestInfo()

        return try? req.serializedData()
    }

    static func awsTokenResponse(fromData data: Data?) -> AMSAWSTokenResponse? {
        guard let dataa = data else {
            return nil
        }
        if let pb = try? Ams_Protos_AWSTokenResponse(serializedBytes: dataa) {
            if pb.hasToken && pb.hasCognitoID {
                return AMSAWSTokenResponse(token: pb.token, cognitoId: pb.cognitoID)
            } else {
                return nil
            }
        }
        return nil
    }

    static func message(forMessage msg: ZinMessage, withAttachments theAttachments: [AMSAttachment]?, withLocation theLocation: CLLocation?, inS3Region theRegion: String, inS3Bucket theBucket: String) -> Ams_Protos_Message {

        var m = Ams_Protos_Message()
        m.externalID = msg.externalId
        // Android writes the token on every message (AMSMessage.java:474): a
        // compose mints one (AMSMessage.java:101) and a reply, resend or
        // partial keeps the original's, which is how the server correlates
        // them. Every message now has one (see ZinStore.markLegacyIncoming for
        // those stored before); the guard only covers one that still has none,
        // where an empty token would tie it to every other such message on the
        // server rather than to none.
        if !msg.token.isEmpty {
            m.token = msg.token
        }
        m.numericTemplateID = msg.numericTemplateId
        let sentTime: Double = Date.init().timeIntervalSince1970 * 1000
        m.sendFromDeviceDateTime = Int64(sentTime)

        if msg.replyToId != "" {
            m.replyToID = msg.replyToId
        }
        m.wasResent = msg.wasResent
        // Ties a resend back to the message it replaces, so the server can
        // resolve the attachments already uploaded under the original's id
        // rather than receiving a message that appears to have none. Android
        // writes the same pair (`setWasResent` / `setResendOfId`).
        if !msg.resendOfId.isEmpty {
            m.resendOfID = msg.resendOfId
        }

        if let loc = theLocation {
            setLocation(loc, on: &m)
        }

        m.data = commonData(fromDictionary: msg.items)

        if let attachments = theAttachments {
            if attachments.count > 0 {
                for a in attachments {
                    var pba = Ams_Protos_Attachment()

                    pba.uuid = a.externalId
                    if let mimeType = a.mimeType {
                        pba.mimeType = mimeType
                    }
                    
                    pba.storage = .s3
                    if a.sendsInline {
                        // A signature that came from the server goes back
                        // with its bytes, under its own uuid, and is never
                        // uploaded (AMSMessage.java:493-500).
                        pba.storage = .local
                        pba.data = a.data
                        pba.type = .signature
                        // Its own type where the server gave one; otherwise
                        // what Android labels every SIGNATURE (:514-516). A
                        // remote load's attachment often comes without one.
                        if a.mimeType?.isNotBlank() != true {
                            pba.mimeType = "image/png"
                        }
                    }else if a.type == .signature{
                        pba.type = .signature
                       // pba.data = a.data ?? Data()
                    }else if a.type == .image{
                        pba.type = .image
                    }else if a.type == .video{
                        pba.type = .video
                    }else{
                        pba.type = .file
                      //  pba.data = a.data ?? Data()
                    }
                   // pba.data = a.data ?? Data()
                    m.attachments.append(pba)
                    
                    /*
                    if a.isSignature() {
                        pba.storage = .local
                        if let d = a.data {
                            pba.data = d
                            pba.type = .signature

                            m.attachments.append(pba)
                        }
                    } else if a.isImageOrVideo() {
                        if a.status == AttachmentStatus.send {
                            pba.storage = .s3
                            if a.isImage() {
                                pba.type = .image
                            } else if a.isVideo() {
                                pba.type = .video
                            } else {
                                pba.type = .unknown
                            }
                            m.attachments.append(pba)
                        }
                    }*/
                    
                }
            }
        }

        return m
    }
    
    
    static func commonData(fromDictionary dict: [MessageItem]) -> Ams_Protos_Data {
        var data = Ams_Protos_Data()
        
        for mitm in dict {
            var item = Ams_Protos_Data.Item()
            var isLocation = false
            item.id = mitm.id
            item.key = mitm.key
            if mitm.key == "latitude" || mitm.key == "longitude" || mitm.key == "altitude" {
                isLocation = true
            }
            
            if mitm.type == .STRING{
                item.value.type = .string
                item.value.stringValue = mitm.stringValue
            }else if mitm.type == .INT{
                item.value.type = .int
                item.value.intValue = mitm.intValue
            }else if mitm.type == .DOUBLE{
                item.value.type = .double
                item.value.doubleValue = mitm.doubleValue
            }else if mitm.type == .INTARRAY{
                item.value.type = .intArray
                item.value.intArrayValue = mitm.intArrayValue
            }else if mitm.type == .STRINGARRAY{
                item.value.type = .stringArray
                item.value.stringArrayValue = mitm.stringArrayValue
            }else if mitm.type == .LONG{
                item.value.type = .long
                item.value.longValue = mitm.longValue
            }else if mitm.type == .DATE{
                item.value.type = .date
                item.value.longValue = mitm.longValue
            }else if mitm.type == .FLOAT{
                item.value.type = .float
                item.value.floatValue = mitm.floatValue
            }else if mitm.type == .BYTES{
                item.value.type = .bytes
                item.value.intValue = mitm.intValue
            }else if mitm.type == .MAPARRAY{
                // Android gives an empty MAP_LIST no type, so it isn't sent
                // (AMSIO.java:1593-1601, 1717).
                if !mitm.mapArrayValue.isEmpty {
                    item.value.type = .mapArray
                    item.value.mapArrayValue = protoDataRecur(mapArrs: mitm.mapArrayValue)
                }
            }else if mitm.type == .MAP{
                // Stored as the single row of mapArrayValue (see
                // MessageItem.fromWire). Android writes a MAP whenever the
                // value has one, an empty map included (AMSIO.java:1588-1592).
                // A MAP with no row at all isn't an empty map but an empty
                // shell: what builds before fromWire stored for a MAP they
                // couldn't hold. Its contents are gone, and sending it would
                // tell the server the map is empty, so it goes nowhere.
                if let row = mitm.mapArrayValue.first {
                    item.value.type = .map
                    item.value.mapValue = commonData(fromDictionary: row.items)
                }
            }
            
            if (item.hasID || item.hasKey) && item.hasValue {
                data.items.append(item)
            }
            
        }
        
        return data
    }
    
    static func protoDataRecur(mapArrs: [MapArray]) -> [Ams_Protos_Data] {
        var proDats: [Ams_Protos_Data] = []
        for mapArr in mapArrs{
            proDats.append(commonData(fromDictionary: mapArr.items))
        }
        return proDats
    }
     


    fileprivate static func createRequestInfo() -> Ams_Protos_RequestInfo {
        var ri = Ams_Protos_RequestInfo()
        
       // @AppStorage("AMSDeviceId") var deviceId: String = ""
       // @AppStorage("AMSNumericDeviceId") var numericDeviceId: String = ""
        
        let sb = Strongbox()
        let deviceKey: String? = sb.unarchive(objectForKey: "AMSDeviceId") as? String
        let numericDeviceKey: String? = sb.unarchive(objectForKey: "AMSNumericDeviceId") as? String

    //    let deviceKey: String? = "633bdc82-1308-49a4-82d5-30b87349acc9" //KeychainHelper.standard.readString("AMSDeviceId")
     //   let numericDeviceKey: String? = "-8457619664746263984" //KeychainHelper.standard.readString("AMSNumericDeviceId")
//        let deviceKey: String? = "c9196436-be63-460d-a1b5-654d8509e98e" //KeychainHelper.standard.readString("AMSDeviceId")
//        let numericDeviceKey: String? = "-7774515875056886096" //KeychainHelper.standard.readString("AMSNumericDeviceId")
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal

          //  ri.deviceKey = deviceId
           // if let k = formatter.number(from: numericDeviceId) {
           //     ri.numericDeviceKey = k.int64Value
          //  }
        
        if let dk = deviceKey, let ndk = numericDeviceKey {
            ri.deviceKey = dk
            if let k = formatter.number(from: ndk) {
                ri.numericDeviceKey = k.int64Value
            }
        }

        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        
        ri.clientType = .ios
        ri.majorVersion = Int32(osVersion.majorVersion)
        ri.minorVersion = Int32(osVersion.minorVersion)
        ri.protocolVersion = Int32(osVersion.patchVersion)

        return ri
    }
    
//    static func dictionary(fromRawData data: Data) -> NSMutableDictionary? {
//        if let pb = try? Ams_Protos_Data(serializedData: data) {
//            return dictionary(fromCommonData: pb)
//        }
//        return nil
//    }
    
    static func dictionaryFromProtoData(_ data: ProtoData) -> TranssendDictionary {
        let dict = TranssendDictionary()
        
        for item in data.items {
            if item.hasID && item.hasValue {
                let key = Int(item.id)
                let v = item.value
                // Read through the getter, as Android's `getType()` is: an
                // item with no type is a STRING (AMSIO.java:1363), and one
                // skipped for having none dropped a remote record's text.
                switch v.type {
                case .string:
                    if v.hasStringValue {
                        dict[key] = v.stringValue
                    }
                case .int:
                    if v.hasIntValue {
                        dict[key] = Int(v.intValue)
                    }
                case .intArray:
                    if v.intArrayValue.count > 0 {
                        dict[key] = v.intArrayValue.compactMap { Int($0) }
                    }
                case .stringArray:
                    if v.stringArrayValue.count > 0 {
                        dict[key] = v.stringArrayValue
                    }
                case .date:
                    if v.hasLongValue {
                        let interval: TimeInterval = Double(v.longValue) / 1000.0 // swift explicitness
                        let date = Date.init(timeIntervalSince1970: interval)
                        dict[key] = date
                    }
                case .long:
                    // An Int64, never an Int: Android keeps AMSLongDataValue
                    // (AMSIO.java:1381-1383), so a small LONG stays a LONG —
                    // for metadata, list-card rows and keys nothing owns —
                    // rather than coming back as an INT.
                    if v.hasLongValue {
                        dict[key] = v.longValue
                    }
                case .map:
                    if v.hasMapValue {
                        dict[key] = dictionaryFromProtoData(v.mapValue)
                    }
                case .mapArray:
                    if v.mapArrayValue.count > 0 {
                        dict[key] = v.mapArrayValue.compactMap { dictionaryFromProtoData($0) }
                    }
                default:
                    // do nothing
                    print("Trying to read value for \(key) of type \(v.type)")
                }
            }
        }
        return dict
    }
    
    static func dictionaryFromRawData(_ data: Data?) -> TranssendDictionary? {
        if let d = data, let pb = try? Ams_Protos_Data(serializedBytes: d) {
            return dictionaryFromProtoData(pb)
        }
        return nil
    }

//    static func dictionary(fromCommonData data: Ams_Protos_Data) -> NSMutableDictionary {
//        let dict = NSMutableDictionary.init(capacity: data.items.count)
//
//        for item in data.items {
//            if item.hasID && item.hasValue {
//                let key = NSNumber(value: item.id)
//                let v = item.value
//                if v.hasType {
//                    switch v.type {
//                    case .string:
//                        if v.hasStringValue {
//                            dict.setObject(v.stringValue, forKey: key)
//                        }
//                    case .int:
//                        if v.hasIntValue {
//                            dict.setObject(NSNumber(value: v.intValue), forKey: key)
//                        }
//                    case .intArray:
//                        if v.intArrayValue.count > 0 {
//                            let a = NSMutableArray(capacity: v.intArrayValue.count)
//                            v.intArrayValue.forEach{
//                                a.add(NSNumber(value: $0))
//                            }
//                            dict.setObject(a, forKey: key)
//                        }
//                    case .stringArray:
//                        if v.stringArrayValue.count > 0 {
//                            let a = NSMutableArray(capacity: v.stringArrayValue.count)
//                            v.stringArrayValue.forEach{
//                                a.add($0)
//                            }
//                            dict.setObject(a, forKey: key)
//                        }
//                    case .date:
//                        if v.hasLongValue {
//                            let interval: TimeInterval = Double(v.longValue) / 1000.0 // swift explicitness
//                            let date = NSDate.init(timeIntervalSince1970: interval)
//                            dict.setObject(date, forKey: key)
//                        }
//                    case .long:
//                        if v.hasLongValue {
//                            dict.setObject(NSNumber(value: v.longValue), forKey: key)
//                        }
//                    case .map:
//                        if v.hasMapValue {
//                            dict.setObject(dictionary(fromCommonData: v.mapValue), forKey: key)
//                        }
//                    case .mapArray:
//                        if v.mapArrayValue.count > 0 {
//                            let a = NSMutableArray(capacity: v.mapArrayValue.count)
//                            v.mapArrayValue.forEach{
//                                a.add(dictionary(fromCommonData: $0))
//                            }
//                            dict.setObject(a, forKey: key)
//                        }
//                    default:
//                        // do nothing
//                        print("Trying to read value for \(key) of type \(v.type)")
//                    }
//                }
//            }
//        }
//        return dict
//    }

    static func data(fromDictionary dict: TranssendDictionary) -> Data? {
        try? protoData(fromDictionary: dict).serializedData()
    }
    
    static func protoData(fromDictionary dict: TranssendDictionary) -> Ams_Protos_Data {
    //        return try? req.serializeProtobuf()
        var data = Ams_Protos_Data()

        for (key, value) in dict.dict {
            var item = Ams_Protos_Data.Item()
            //            var isLocation = false
            
            item.id = Int32(key)
            
            //        TODO: Add custom type for location capture
            //            if let id = key as? NSNumber {
            //                item.id = id.int32Value
            //            } else if let k = key as? String {
            //                item.key = k
            //                if k == "latitude" || k == "longitude" || k == "altitude" {
            //                    isLocation = true
            //                }
            //            }
            
            if let v = value as? String {
                if !v.isEmpty {
                    item.value.type = .string
                    item.value.stringValue = v
                }
            } else if let v = value as? Int {
                // Int32(v) traps on one past 32 bits: that goes as LONG.
                if let exact = Int32(exactly: v) {
                    item.value.type = .int
                    item.value.intValue = exact
                } else {
                    item.value.type = .long
                    item.value.longValue = Int64(v)
                }
            } else if let v = value as? Int64 {
                // A LONG, as `dictionaryFromProtoData` reads one. Ahead of
                // NSNumber, which a boxed Int64 also casts to.
                item.value.type = .long
                item.value.longValue = v
            } else if let v = value as? NSNumber {
                item.value.type = .int
                item.value.intValue = v.int32Value
                
                //                if isLocation {
                //                    item.value.type = .double
                //                    item.value.doubleValue = v.doubleValue
                //                } else {
                //                    item.value.type = .int
                //                    item.value.intValue = v.int32Value
                //                }
            } else if let v = value as? [Int] {
                if v.count > 0 {
                    item.value.type = .intArray
                    item.value.intArrayValue = v.map{Int32($0)}
                }
            } else if let v = value as? [String] {
                if v.count > 0 {
                    item.value.type = .stringArray
                    item.value.stringArrayValue = v.filter{!$0.isEmpty}
                }
            } else if let v = value as? [TranssendDictionary] {
                if v.count > 0 {
                    item.value.type = .mapArray
                    item.value.mapArrayValue = v.map{protoData(fromDictionary: $0)}
                }
            } else if let v = value as? Date {
                item.value.type = .date
                item.value.longValue = Int64(v.timeIntervalSince1970) * 1000
            } else if let v = value as? TranssendDictionary {
                item.value.type = .map
                item.value.mapValue = protoData(fromDictionary: v)
            } else if let v = value as? AMSListItemValue {
                if v.dynamic, let d = v.data as TranssendDictionary? {
                    item.value.type = .map
                    item.value.mapValue = protoData(fromDictionary: d)
                }
                if case .intId(let id) = v.id {
                    item.value.type = .int
                    item.value.intValue = Int32(id)
                } else if case .stringId(let id) = v.id {
                    item.value.type = .string
                    item.value.stringValue = id
                }
            } else if let v = value as? AMSAttachment {
                item.value.type = .string
                item.value.stringValue = v.externalId
            }

            if (item.hasID || item.hasKey) && item.hasValue {
                data.items.append(item)
            }
        }

        return data
    }
}
