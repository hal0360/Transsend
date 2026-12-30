//
//  ZinColors.swift
//  Transsend iOS
//
//  Created on 20/05/24.
//

import Foundation
import SwiftUI

/*
extension ToolbarContent {
    @ToolbarContentBuilder func hideSharedBackgroundIfAvailable() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
 */

class ZinColors {
    static let blue = Color(UIUtil.hexStringToUIColor("6190c5"))
    static let orange = Color(UIUtil.hexStringToUIColor("f57e20"))

    /// A SystemEnums colour pair as one colour that follows the appearance
    /// it is drawn in: the light hex in light mode, the dark hex in dark,
    /// and `fallback` — a system colour, which adapts by itself — for a side
    /// left empty, rather than forcing a literal black or white on it.
    static func adaptive(_ pair: SystemEnums.UI.Hex, or fallback: Color) -> Color {
        if pair.light.isEmpty && pair.dark.isEmpty { return fallback }
        return Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? pair.dark : pair.light
            return value.isEmpty ? UIColor(fallback).resolvedColor(with: traits) : UIUtil.hexStringToUIColor(value)
        })
    }

    /// A field's row in a form, and an outlined input's box.
    static var formRow: Color {
        adaptive(SystemEnums.UI.FormRowBackgroundHex, or: Color(uiColor: .secondarySystemGroupedBackground))
    }
    /// A settings text box's border.
    static var settingsBoxBorder: Color { adaptive(SystemEnums.UI.SettingsBoxBorderHex, or: .primary) }
    static var listCardHeading: Color { adaptive(SystemEnums.UI.ListCardHeadingHex, or: .primary) }
    static var listCardSubheading: Color { adaptive(SystemEnums.UI.ListCardSubheadingHex, or: .primary) }
    /// A row-style list card's completion marker.
    static var listCardCompleted: Color { adaptive(SystemEnums.UI.ListCardCompletedHex, or: .green) }
    static var leadingIcon: Color { adaptive(SystemEnums.UI.LeadingIconHex, or: .secondary) }
    /// A text field's `n/maxSize` counter.
    static var characterCounter: Color { adaptive(SystemEnums.UI.CharacterCounterHex, or: .secondary) }
    /// The list chooser's search hint and magnifying glass.
    static var listFilterPrompt: Color { adaptive(SystemEnums.UI.ListFilterPromptHex, or: .secondary) }
    /// A text field shown as text, when its style gives it no colour.
    static var displayText: Color { .cyan }
    /// The rule under each inline list-card entry.
    static var inlineEntrySeparator: Color { adaptive(SystemEnums.UI.InlineEntrySeparatorHex, or: .gray) }
    /// A text field's label shown inside the empty box, where the system
    /// puts a placeholder.
    static var textPlaceholder: Color { Color(uiColor: .placeholderText) }

    /// A colour as Android's `Color.parseColor` reads a template's: `#RRGGBB`,
    /// `#AARRGGBB`, or one of its colour names in any case. Nil for anything
    /// else, which Android throws on — and so crashes the form — where here
    /// the attribute is left as it was.
    static func android(_ value: String?) -> Color? {
        guard let value, !value.isEmpty else { return nil }
        let argb: UInt64
        if value.hasPrefix("#") {
            let digits = value.dropFirst()
            guard digits.count == 6 || digits.count == 8,
                  digits.allSatisfy(\.isHexDigit),
                  let parsed = UInt64(digits, radix: 16) else { return nil }
            argb = digits.count == 6 ? parsed | 0xFF00_0000 : parsed
        } else {
            guard let named = androidColorNames[value.lowercased()] else { return nil }
            argb = named
        }
        return Color(.sRGB,
                     red: Double((argb >> 16) & 0xFF) / 255,
                     green: Double((argb >> 8) & 0xFF) / 255,
                     blue: Double(argb & 0xFF) / 255,
                     opacity: Double((argb >> 24) & 0xFF) / 255)
    }

    /// `Color.sColorNameMap`.
    private static let androidColorNames: [String: UInt64] = [
        "black": 0xFF00_0000, "darkgray": 0xFF44_4444, "gray": 0xFF88_8888, "lightgray": 0xFFCC_CCCC,
        "white": 0xFFFF_FFFF, "red": 0xFFFF_0000, "green": 0xFF00_FF00, "blue": 0xFF00_00FF,
        "yellow": 0xFFFF_FF00, "cyan": 0xFF00_FFFF, "magenta": 0xFFFF_00FF, "aqua": 0xFF00_FFFF,
        "fuchsia": 0xFFFF_00FF, "darkgrey": 0xFF44_4444, "grey": 0xFF88_8888, "lightgrey": 0xFFCC_CCCC,
        "lime": 0xFF00_FF00, "maroon": 0xFF80_0000, "navy": 0xFF00_0080, "olive": 0xFF80_8000,
        "purple": 0xFF80_0080, "silver": 0xFFC0_C0C0, "teal": 0xFF00_8080,
    ]
}

enum ZinMetrics {

    /// Body text at the default (Large) Dynamic Type setting. The percentage in
    /// SystemEnums is measured against this, and `@ScaledMetric` scales the
    /// result to whatever type size the user has actually chosen — so the base
    /// deliberately does *not* read the live font, or the two would compound.
    private static let bodyPointSize: CGFloat = 17

    /// Unscaled point size for a leading icon. Feed this to `@ScaledMetric`
    /// rather than using it directly.
    static var leadingIconBase: CGFloat {
        bodyPointSize * SystemEnums.UI.LeadingIconSizePercent / 100
    }

    /// Gap between a leading icon and the field it belongs to.
    static var leadingIconGap: CGFloat { SystemEnums.UI.LeadingIconGap }
}

extension SystemEnums.UI.Weight {
    /// "bolder" maps to heavy — a step above bold, still a standard system
    /// weight so it renders with the real face rather than a synthesised one.
    var fontWeight: Font.Weight {
        switch self {
        case .normal:   return .regular
        case .medium:   return .medium
        case .semibold: return .semibold
        case .bold:     return .bold
        case .bolder:   return .heavy
        }
    }
}
