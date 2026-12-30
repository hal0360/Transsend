//
//  ZinSymbols.swift
//  Transsend
//
//  Material Symbols rendered from the embedded variable font.
//

import SwiftUI
import CoreText

/// Icons drawn as text from Material Symbols Outlined.
///
/// The font is a variable font: the same glyph is drawn at any weight, fill or
/// grade by moving an axis, so line weight is a runtime value rather than a
/// property baked into an exported asset. Icon names double as ligatures —
/// typing "local_shipping" produces that glyph. The server's `leadingIcon` is
/// one of Android's aliases, not a ligature, so it goes through
/// `SystemEnums.UI.LeadingIconLigatures` first (`AMSTextField
/// .leadingIconLigature`).
enum ZinSymbols {

    /// PostScript name, not the family name: `UIFont(name:size:)` wants the
    /// former and silently returns nil for the latter.
    private static let postScriptName = "MaterialSymbolsOutlined-Regular"

    /// Axis identifiers are four-character codes packed into a UInt32, the
    /// form `kCTFontVariationAxisIdentifierKey` expects. SwiftUI has no API for
    /// variable axes, so the font is built through Core Text and wrapped.
    private enum Axis {
        static let fill  = tag("FILL")   // 0…1     outline to solid
        static let grade = tag("GRAD")   // -50…200 emphasis without changing width
        static let optical = tag("opsz") // 20…48   stroke correction for size
        static let weight  = tag("wght") // 100…700 line weight

        private static func tag(_ code: String) -> UInt32 {
            code.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
        }
    }

    /// A symbol font at `size`, with the axes set from SystemEnums.
    ///
    /// Falls back to the system font when the file isn't registered — the
    /// ligature won't resolve and the caller renders the ligature's name,
    /// which is a visible, diagnosable failure rather than a blank space.
    static func font(size: CGFloat) -> Font {
        guard let base = UIFont(name: postScriptName, size: size) else {
            return .system(size: size)
        }

        let variations: [UInt32: Any] = [
            Axis.weight: SystemEnums.UI.LeadingIconWeight,
            Axis.fill: SystemEnums.UI.LeadingIconFill,
            Axis.grade: SystemEnums.UI.LeadingIconGrade,
            // Matching optical size to point size is what the axis is for:
            // it thins the stroke as the glyph grows so weight reads evenly.
            Axis.optical: Double(min(max(size, 20), 48)),
        ]

        let descriptor = base.fontDescriptor.addingAttributes([
            .init(rawValue: kCTFontVariationAttribute as String): variations
        ])

        return Font(UIFont(descriptor: descriptor, size: size))
    }
}
