//
//  DarkModeTests.swift
//  TranssendTests
//
//  Dark mode, which Android follows from the phone: AppTheme is
//  Theme.Material3.Light in res/values and Theme.Material3.Dark in
//  res/values-night, and its own night-mode preference is commented out.
//  The app follows the system appearance too, light mode looking exactly as
//  it always has, and every colour it sets itself reading in both: form rows
//  that were a fixed white put the system's text, white in dark mode, on
//  white. The signature pad and a signature's thumbnail stay white with
//  black ink in both, as Android's are (fragment_signature.xml,
//  AMSUIMediaField.kt:187-189), and template colours are drawn as given, as
//  Android's TextStyleHelper draws them.
//

import XCTest
import SwiftUI
@testable import Transsend

@MainActor
final class DarkModeTests: XCTestCase {

    // MARK: - Helpers

    private struct RGB: Equatable {
        let red: Int, green: Int, blue: Int, opacity: Double
    }

    private func resolved(_ color: Color, _ scheme: ColorScheme) -> Color.Resolved {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        return color.resolve(in: environment)
    }

    private func rgb(_ color: Color, _ scheme: ColorScheme) -> RGB {
        let r = resolved(color, scheme)
        return RGB(red: Int((r.red * 255).rounded()), green: Int((r.green * 255).rounded()),
                   blue: Int((r.blue * 255).rounded()), opacity: Double(r.opacity))
    }

    private func rgb(hex: String) -> RGB {
        let value = Int(hex, radix: 16)!
        return RGB(red: (value >> 16) & 0xFF, green: (value >> 8) & 0xFF, blue: value & 0xFF, opacity: 1)
    }

    /// WCAG's contrast ratio of `foreground`, laid over `background` at its
    /// own opacity, against `background`.
    private func contrast(_ foreground: Color, on background: Color, _ scheme: ColorScheme) -> Double {
        let fg = resolved(foreground, scheme), bg = resolved(background, scheme)
        let alpha = Double(fg.opacity)
        func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
        let over = luminance(alpha * Double(fg.linearRed) + (1 - alpha) * Double(bg.linearRed),
                             alpha * Double(fg.linearGreen) + (1 - alpha) * Double(bg.linearGreen),
                             alpha * Double(fg.linearBlue) + (1 - alpha) * Double(bg.linearBlue))
        let under = luminance(Double(bg.linearRed), Double(bg.linearGreen), Double(bg.linearBlue))
        return (max(over, under) + 0.05) / (min(over, under) + 0.05)
    }

    private let label = Color(uiColor: .label)
    private let screen = Color(uiColor: .systemGroupedBackground)
    private let plainScreen = Color(uiColor: .systemBackground)

    // MARK: - Following the system

    /// Nothing pins the appearance: no UIUserInterfaceStyle in the built
    /// Info.plist, so the app is light or dark as the phone is, as Android's
    /// AppTheme is.
    func testTheAppFollowsTheSystemAppearance() {
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "UIUserInterfaceStyle"))
    }

    // MARK: - The app's own colours

    /// A form's rows, and an outlined input's box: white in light, as ever;
    /// in dark the system's grouped row, on which the system's text reads.
    func testFormRowsAreWhiteInLightAndTheSystemRowInDark() {
        XCTAssertEqual(rgb(ZinColors.formRow, .light), rgb(hex: "ffffff"))
        XCTAssertEqual(rgb(ZinColors.formRow, .dark), rgb(Color(uiColor: .secondarySystemGroupedBackground), .dark))
        XCTAssertNotEqual(rgb(ZinColors.formRow, .dark), rgb(ZinColors.formRow, .light))
        // An empty box's label is the system's faint placeholder: no fainter
        // in dark than in light.
        XCTAssertGreaterThanOrEqual(contrast(ZinColors.textPlaceholder, on: ZinColors.formRow, .dark),
                                    contrast(ZinColors.textPlaceholder, on: ZinColors.formRow, .light))
        for scheme in [ColorScheme.light, .dark] {
            XCTAssertGreaterThan(contrast(label, on: ZinColors.formRow, scheme), 7, "\(scheme): the row's text")
        }
    }

    /// Each colour keeps its light look exactly and reads on what it sits
    /// on in dark.
    func testTheAppsColoursKeepTheirLightLookAndReadInDark() {
        let ui = SystemEnums.UI.self
        XCTAssertEqual(rgb(ZinColors.listCardSubheading, .light), rgb(hex: ui.ListCardSubheadingHex.light))
        XCTAssertEqual(rgb(ZinColors.listFilterPrompt, .light), rgb(hex: ui.ListFilterPromptHex.light))
        XCTAssertEqual(rgb(ZinColors.leadingIcon, .light), rgb(hex: ui.LeadingIconHex.light))
        XCTAssertEqual(rgb(ZinColors.inlineEntrySeparator, .light), rgb(hex: ui.InlineEntrySeparatorHex.light))
        XCTAssertEqual(rgb(ZinColors.settingsBoxBorder, .light), rgb(hex: ui.SettingsBoxBorderHex.light))

        XCTAssertGreaterThan(contrast(ZinColors.listCardSubheading, on: ZinColors.formRow, .dark), 4.5)
        XCTAssertGreaterThan(contrast(ZinColors.listCardHeading, on: ZinColors.formRow, .dark), 4.5)
        XCTAssertGreaterThan(contrast(ZinColors.listFilterPrompt, on: plainScreen, .dark), 4.5)
        XCTAssertGreaterThan(contrast(ZinColors.characterCounter, on: ZinColors.formRow, .dark), 4.5)
        XCTAssertGreaterThan(contrast(ZinColors.leadingIcon, on: ZinColors.formRow, .dark), 3)
        XCTAssertGreaterThan(contrast(ZinColors.settingsBoxBorder, on: ZinColors.formRow, .dark), 3)
        XCTAssertGreaterThan(contrast(ZinColors.inlineEntrySeparator, on: screen, .dark), 3)
        XCTAssertGreaterThan(contrast(ZinColors.displayText, on: screen, .dark), 4.5)
        XCTAssertGreaterThan(contrast(ZinColors.listCardCompleted, on: ZinColors.formRow, .dark), 3)
    }

    /// The inline entry's rule is the 0xFF909090 Android sets in code, the
    /// same by night (ListCardRecyclerFragment.kt:382-388).
    func testTheInlineEntryRuleIsAndroidsGreyInBoth() {
        XCTAssertEqual(rgb(ZinColors.inlineEntrySeparator, .light), rgb(hex: "909090"))
        XCTAssertEqual(rgb(ZinColors.inlineEntrySeparator, .dark), rgb(hex: "909090"))
    }

    /// An empty side is the system's colour for the role, adaptive by
    /// itself; both empty is that colour as it was.
    func testAnEmptyHexIsTheSystemColour() {
        let pair = SystemEnums.UI.Hex(light: "4b4b4b", dark: "")
        XCTAssertEqual(rgb(ZinColors.adaptive(pair, or: .primary), .light), rgb(hex: "4b4b4b"))
        XCTAssertEqual(rgb(ZinColors.adaptive(pair, or: .primary), .dark), rgb(label, .dark))
        let neither = SystemEnums.UI.Hex(light: "", dark: "")
        for scheme in [ColorScheme.light, .dark] {
            XCTAssertEqual(rgb(ZinColors.adaptive(neither, or: .green), scheme), rgb(.green, scheme))
        }
    }

    /// No colour pair is a fixed white or black the same in both
    /// appearances, which is what put text on a row of its own colour.
    func testNoColourPairIsAFixedWhiteOrBlack() {
        let ui = SystemEnums.UI.self
        let pairs = [ui.FormRowBackgroundHex, ui.SettingsBoxBorderHex, ui.ListCardHeadingHex, ui.ListCardSubheadingHex,
                     ui.ListCardCompletedHex, ui.LeadingIconHex, ui.CharacterCounterHex, ui.ListFilterPromptHex,
                     ui.InlineEntrySeparatorHex]
        for pair in pairs {
            let fixed = ["ffffff", "000000"].contains(pair.light.lowercased()) && pair.dark.lowercased() == pair.light.lowercased()
            XCTAssertFalse(fixed, "\(pair)")
        }
    }

    // MARK: - The logo

    /// The login wordmark is black text: its dark appearance is white text
    /// by the same orange bubble. Android's (transsend_full_trans.xml) has
    /// no night version and is black on the dark screen.
    func testTheLogoHasAWhiteWordmarkInDark() throws {
        func counts(_ style: UIUserInterfaceStyle) throws -> (dark: Int, light: Int, orange: Int) {
            let logo = try XCTUnwrap(UIImage(named: "transLogo", in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: style)))
            let cg = try XCTUnwrap(logo.cgImage)
            let width = 400, height = Int(Double(width) * Double(cg.height) / Double(cg.width))
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                                  bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            var dark = 0, light = 0, orange = 0
            for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] == 255 {
                let (r, g, b) = (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
                if r < 40 && g < 40 && b < 40 { dark += 1 }
                else if r > 215 && g > 215 && b > 215 { light += 1 }
                else if abs(r - 245) < 12 && abs(g - 126) < 12 && abs(b - 32) < 12 { orange += 1 }
            }
            return (dark, light, orange)
        }
        let day = try counts(.light), night = try counts(.dark)
        XCTAssertGreaterThan(day.dark, 1000, "black wordmark in light")
        XCTAssertEqual(day.light, 0)
        XCTAssertEqual(night.dark, 0, "no black left in dark")
        XCTAssertGreaterThan(night.light, day.dark / 2, "the wordmark is white in dark")
        XCTAssertGreaterThan(night.orange, 1000)
        XCTAssertEqual(Double(night.orange), Double(day.orange), accuracy: Double(day.orange) * 0.1, "the bubble keeps its orange")
    }

    // MARK: - List rows marked HTML

    /// A list row's HTML import colours every run, black where the HTML
    /// sets none; that black is left to the row so the text reads in dark
    /// mode too, whichever appearance the import ran in, while a colour the
    /// HTML sets is kept, as Html.fromHtml keeps it (ListItemsAdaptor.java:
    /// 74-87) and draws it the same by night.
    func testHtmlRowTextLeavesItsDefaultColourToTheRow() throws {
        typealias Foreground = AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute
        for style in [UIUserInterfaceStyle.light, .dark] {
            var text = AttributedString()
            UITraitCollection(userInterfaceStyle: style).performAsCurrent {
                text = ZinListHTML.attributed(##"<b>Loader</b> plain <font color="#ff0000">red</font>"##)
            }
            XCTAssertEqual(String(text.characters), "Loader plain red")
            for run in text.runs where !String(text[run.range].characters).contains("red") {
                XCTAssertNil(run[Foreground.self], "\(style): \(String(text[run.range].characters)) is the row's colour")
            }
            let red = try XCTUnwrap(text.runs.first { String(text[$0.range].characters) == "red" })
            let colour = try XCTUnwrap(red[Foreground.self], "\(style): the HTML's own colour is kept")
            for scheme in [ColorScheme.light, .dark] {
                XCTAssertEqual(rgb(colour, scheme), rgb(hex: "ff0000"), "\(style), drawn \(scheme)")
            }
        }
    }

    // MARK: - No fixed white or black again

    /// Each line of the app's own sources, comments taken out, bar the
    /// generated protos and the files named.
    private func sourceLines(except skipped: Set<String> = []) throws -> [(file: String, line: Int, text: String, code: String)] {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let sources = tests.deletingLastPathComponent().appendingPathComponent("Transsend")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && !$0.path.contains("/Protos/") && !skipped.contains($0.lastPathComponent) }
        XCTAssertGreaterThan(files.count, 40, "the app's sources were found")
        var lines: [(file: String, line: Int, text: String, code: String)] = []
        for file in files {
            var inBlockComment = false
            for (index, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines).enumerated() {
                var code = line
                if inBlockComment {
                    guard let end = code.range(of: "*/") else { continue }
                    code = String(code[end.upperBound...])
                    inBlockComment = false
                }
                while let start = code.range(of: "/*") {
                    if let end = code[start.upperBound...].range(of: "*/") {
                        code.removeSubrange(start.lowerBound..<end.upperBound)
                    } else {
                        inBlockComment = true
                        code = String(code[..<start.lowerBound])
                    }
                }
                if let comment = code.range(of: "//") { code = String(code[..<comment.lowerBound]) }
                lines.append((file.lastPathComponent, index + 1, line.trimmingCharacters(in: .whitespaces), code))
            }
        }
        return lines
    }

    /// The app's sources set no fixed white or black on text, a row, a box
    /// or a border, where the system's text colour, white in dark mode, can
    /// end up on it. The two paper surfaces are the exceptions: the
    /// signature pad and a signature's thumbnail, white with black ink as
    /// Android draws them in either appearance, and as the PNG is sent.
    func testNoViewSetsAFixedWhiteOrBlack() throws {
        let forbidden = try NSRegularExpression(pattern: [
            #"\bColor\.(white|black)\b(?!\.opacity)"#,
            #"\bUIColor\.(white|black)\b"#,
            #"\bColor\(\s*(uiColor:\s*)?\.(white|black)\s*\)"#,
            #"\bColor\(\s*white:"#,
            // White text is fine on the brand blue it is drawn on.
            #"\.(fill|background|listRowBackground|border)\(\s*\.white\b"#,
            #"\.(foregroundStyle|foregroundColor|border|fill|background|listRowBackground)\(\s*\.black\b"#,
        ].joined(separator: "|"))
        for source in try sourceLines(except: ["ZinSignatureView.swift", "ZinMediaFieldView.swift"]) {
            let range = NSRange(source.code.startIndex..., in: source.code)
            XCTAssertNil(forbidden.firstMatch(in: source.code, range: range), "\(source.file):\(source.line): \(source.text)")
        }
    }

    /// Nothing in the sources pins an appearance either, which would take
    /// the app off the phone's setting that Android's AppTheme follows.
    func testNoViewForcesAnAppearance() throws {
        let forcing = try NSRegularExpression(pattern: [
            #"\.preferredColorScheme\(\s*\.(light|dark)"#,
            #"\boverrideUserInterfaceStyle\b"#,
            #"\.environment\(\s*\\\.colorScheme"#,
        ].joined(separator: "|"))
        for source in try sourceLines() {
            let range = NSRange(source.code.startIndex..., in: source.code)
            XCTAssertNil(forcing.firstMatch(in: source.code, range: range), "\(source.file):\(source.line): \(source.text)")
        }
    }
}
