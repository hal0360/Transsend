//
//  UIUtil.swift
//  Transsend iOS
//
//  Created by John Bruce on 20/5/2022.
//

import Foundation
import SwiftUI


class UIUtil {
    
    private static let requiredRed = UIColor(red: (200/255.0), green: (65/255.0), blue: (49/255.0), alpha: 1.0)
    
    private static let requiredStar: AttributedString = {
        var star = AttributedString("*")
        star.foregroundColor = requiredRed
        return star
    }()
    
    
    static func isVisible(_ visibilityConfig: VisibilityConfig?, data: TranssendDictionary, dataId: Int?, status: MessageStatus) -> Bool {
        guard let config = visibilityConfig else {
            return true
        }
        let rulesAreTrue = config.visibilityRulesAreTrueForMessageWithStatus(status, data: data)
        let visible = config.action == .hide ? !rulesAreTrue : rulesAreTrue
//            if !visible && config.clearValueOnHide {
//                data.removeValue(forKey: dataId)
//            }
        return visible
    }
    
    static func labelValue(_ field: AMSField, data: TranssendDictionary) -> String? {
        var label: String? = field.label

        if let tf = field as? AMSTextField, tf.isDynamic, let labelDataId = tf.labelDataId {
            label = data[labelDataId] as? String
        } else if let cg = field as? AMSChoiceGroupField, cg.isDynamic, let labelDataId = cg.labelDataId {
            label = data[labelDataId] as? String
        }

        return label
    }
    
    static func hexStringToUIColor (_ hex: String) -> UIColor {
        var cString:String = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        
        if (cString.hasPrefix("#")) {
            cString.remove(at: cString.startIndex)
        }
        
        if ((cString.count) != 6) {
            return UIColor.secondarySystemFill
        }
        
        var rgbValue:UInt64 = 0
        Scanner(string: cString).scanHexInt64(&rgbValue)
        
        return UIColor(
            red: Double((rgbValue & 0xFF0000) >> 16) / 255.0,
            green: Double((rgbValue & 0x00FF00) >> 8) / 255.0,
            blue: Double(rgbValue & 0x0000FF) / 255.0,
            alpha: Double(1.0)
        )
    }
    
    static func hexStringToColor (_ hex: String) -> Color {
        var cString:String = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        
        if (cString.hasPrefix("#")) {
            cString.remove(at: cString.startIndex)
        }
        
        if ((cString.count) != 6) {
            return .secondary
        }
        
        var rgbValue:UInt64 = 0
        Scanner(string: cString).scanHexInt64(&rgbValue)
        
        return Color(
            red: Double((rgbValue & 0xFF0000) >> 16) / 255.0,
            green: Double((rgbValue & 0x00FF00) >> 8) / 255.0,
            blue: Double(rgbValue & 0x0000FF) / 255.0,
            opacity: Double(1.0)
        )
    }
    
    private static func fieldLabelText(text: String, required: Bool, style: AMSUIStyle?) -> AttributedString {
        let endText = text[text.index(before: text.endIndex)]
        var modifiedLabel = text
        if endText != ":" && endText != "?" {
            modifiedLabel += ":"
        }
        
        var labelText = AttributedString(modifiedLabel)
        labelText.foregroundColor = style?.uiColor ?? .primary
        
        if required {
            labelText.append(requiredStar)
        }
        
        return labelText
    }
    
    @ViewBuilder
    static func fieldLabel(text: String?, required: Bool, showLabel: Bool, style: AMSUIStyle?) -> some View {
        if showLabel, let _text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !_text.isEmpty {
            Text(fieldLabelText(text: _text, required: required, style: style))
        } else {
            EmptyView()
        }
    }
    
}
