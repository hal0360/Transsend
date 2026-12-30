//
//  VisibilityConfig.swift
//
//

import Foundation


protocol AMSVisibility {
    var visibilityConfig: VisibilityConfig { get }
    var hasVisibilityConfig: Bool { get }
}

enum VisibilityConfigAction {
    case show, hide
}

enum VisibilityConfigGrouping {
    case and, or
}

protocol VisibilityConfigRule {}

enum ComparisonType {
    case `is`, isNot, contains, doesNotContain, has, doesNotHave, startsWith, endsWith, matchesRegex
}

enum ValueType {
    case string, list
}

enum StatusType {
    case new, sent
}

struct ValueVisibilityRule: VisibilityConfigRule {
    let comparisonType: ComparisonType
    let valueType: ValueType
    let value: Any
    let dataId: Int
}

/// True while the message's status is `statusType`. It has no comparison:
/// Android's never reads one, so IS_NOT reads as IS (StatusVisibilityRule
/// .java:19-21).
struct StatusVisibilityRule: VisibilityConfigRule {
    let statusType: StatusType
}

class VisibilityConfig {
    let action: VisibilityConfigAction
    let grouping: VisibilityConfigGrouping
    let rules: [VisibilityConfigRule]
    /// When the target goes hidden, drop its value (Android `data.remove`).
    let clearValueOnHide: Bool
    /// When the target goes hidden, put its template default back.
    let resetValueOnHide: Bool

    init(action: VisibilityConfigAction, grouping: VisibilityConfigGrouping, rules: [VisibilityConfigRule],
         clearValueOnHide: Bool, resetValueOnHide: Bool = false) {
        self.action = action
        self.grouping = grouping
        self.rules = rules
        self.clearValueOnHide = clearValueOnHide
        self.resetValueOnHide = resetValueOnHide
    }
}

extension VisibilityConfig {
    
    func visibilityRulesAreTrueForMessageWithStatus(_ status: MessageStatus, data: TranssendDictionary) -> Bool {
        
        var numberOfTrueRules = 0
        var numberOfFalseRules = 0
        
        for rule in rules {
            if let vr  = rule as? ValueVisibilityRule {
                let value: Any? = data[vr.dataId]
                if value == nil {
                    switch vr.comparisonType {
                    case .is , .contains, .has, .startsWith, .endsWith, .matchesRegex:
                        numberOfFalseRules += 1
                    case .isNot, .doesNotContain, .doesNotHave:
                        numberOfTrueRules += 1
                    }
                } else {
                    if vr.comparisonType == .has {
                        if vr.valueType == .string, let strVal = value as? String {
                            if strVal.isNotBlank() {
                                numberOfTrueRules += 1
                            } else {
                                numberOfFalseRules += 1
                            }
                        } else if let arrVal = value as? Array<Any> { // FIXME
                            if arrVal.count > 0 {
                                numberOfTrueRules += 1
                            } else {
                                numberOfFalseRules += 1
                            }
                        } else {
                            numberOfTrueRules += 1
                        }
                    } else if vr.comparisonType == .doesNotHave {
                        if vr.valueType == .string, let strVal = value as? String {
                            if strVal.isNotBlank() {
                                numberOfFalseRules += 1
                            } else {
                                numberOfTrueRules += 1
                            }
                        } else if let arrVal = value as? Array<Any> { // FIXME
                            if arrVal.count > 0 {
                                numberOfFalseRules += 1
                            } else {
                                numberOfTrueRules += 1
                            }
                        } else {
                            numberOfFalseRules += 1
                        }
                    } else if vr.valueType == .string, let strVal = value as? String, let ruleValue = vr.value as? String {
                        let valuesAreEqual = strVal == ruleValue
                        if (vr.comparisonType == .is && valuesAreEqual) {
                            numberOfTrueRules += 1
                        } else if (vr.comparisonType == .isNot && !valuesAreEqual) {
                            numberOfTrueRules += 1
                        } else if (vr.comparisonType == .contains && strVal.contains(ruleValue)) {
                            numberOfTrueRules += 1
                        } else if (vr.comparisonType == .doesNotContain && !strVal.contains(ruleValue)) {
                            numberOfTrueRules += 1
                        } else if (vr.comparisonType == .startsWith && strVal.caseInsensitiveHasPrefix(ruleValue)) {
//                                   NSPredicate(format: "SELF STARTSWITH[cd] %@", argumentArray: [ruleValue]).evaluate(with: strVal)) {
                            numberOfTrueRules += 1
                        } else if (vr.comparisonType == .endsWith && strVal.caseInsensitiveHasSuffix(ruleValue)) {
//                                   NSPredicate(format: "SELF ENDSWITH[cd] %@", argumentArray: [ruleValue]).evaluate(with: strVal)) {
                            numberOfTrueRules += 1
                        } else if (vr.comparisonType == .matchesRegex &&
                                   NSPredicate(format: "SELF MATCHES %@", argumentArray: [ruleValue]).evaluate(with: strVal)) {
                            numberOfTrueRules += 1
                        } else {
                            numberOfFalseRules += 1
                        }
                        
                    } else if let arrVal = value as? Array<Any> { // FIXME
                        
//                        NSArray *listValue = (NSArray *)value;
//                        NSArray *ruleListValue = (NSArray *)[vr value];
//                        BOOL valueExists = NO;
//                        if ([listValue count] > 0) {
//                            for (NSNumber *n in ruleListValue) {
//                                if ([listValue containsObject:n]) {
//                                    valueExists = YES;
//                                    break;
//                                }
//                            }
//                        }
//                        if ([vr containsComparison] && valueExists) {
//                            ++numberOfTrueRules;
//                        } else if ([vr doesNotContainComparison] && !valueExists) {
//                            ++numberOfTrueRules;
//                        } else {
//                            ++numberOfFalseRules;
//                        }
                    } else {
                        numberOfFalseRules += 1
                    }
                }
            } else if let sr = rule as? StatusVisibilityRule {
                numberOfFalseRules += 1 // FIXME
                
//                StatusVisibilityRule *sr = (StatusVisibilityRule *)rule;
//                if (sr.newStatus) {
//                    if (0 == status.integerValue) { // NEW
//                        if (sr.isComparison) {
//                            ++numberOfTrueRules;
//                        } else if (sr.isNotComparison) {
//                            ++numberOfFalseRules;
//                        }
//                    } else {
//                        if (sr.isComparison) {
//                            ++numberOfFalseRules;
//                        } else if (sr.isNotComparison) {
//                            ++numberOfTrueRules;
//                        }
//                    }
//                } else if (sr.sentStatus) {
//                    if (3 == status.integerValue) { // SENT
//                        if (sr.isComparison) {
//                            ++numberOfTrueRules;
//                        } else if (sr.isNotComparison) {
//                            ++numberOfFalseRules;
//                        }
//                    } else {
//                        if (sr.isComparison) {
//                            ++numberOfFalseRules;
//                        } else if (sr.isNotComparison) {
//                            ++numberOfTrueRules;
//                        }
//                    }
//                } else {
//                    ++numberOfFalseRules;
//                }
            } else {
                numberOfFalseRules += 1
            }
        }
        
        switch grouping {
        case .or:
            return numberOfTrueRules > 0 ? true : false;
        case .and:
            return numberOfFalseRules > 0 ? false : true;
        default:
            return false
        }
    }
    
    
}

