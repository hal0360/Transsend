//
//  AMSTextStyle.swift
//  Transsend iOS
//
//  A text field's UIStyle, as Android applies it to the field shown as text:
//  the style and its condition as read (UIStyle.java:32-89, AMSKIO.kt:82-118),
//  which style is chosen (`selectUIStyle`, AMSUITextField.kt:346-352), how a
//  condition is judged (AMSConditional.kt:8-37), what applying one leaves on
//  the TextView (TextStyleHelper.java:28-98), and when the view looks again
//  (AMSUITextField.kt:146-167, 368-401, 443-448;
//  ListCardRecyclerFragment.kt:610-676).
//

import Foundation

/// Android `UIStyle`. Colours are kept as the template wrote them, for
/// ZinColors to read; sizes are dp and shadow and padding pixels, as Android
/// takes them.
struct AMSTextStyle: Equatable {
    enum Alignment: Equatable { case left, right, center }
    enum TextStyle: Equatable { case normal, bold, italic }

    let color: String?
    /// Nil when unset, which applies as centred.
    let alignment: Alignment?
    /// dp; 0 leaves the size alone.
    let size: Float
    /// NORMAL when unset.
    let textStyle: TextStyle
    /// Read, and never applied by TextStyleHelper.
    let family: String?
    /// "" when unset: no shadow.
    let shadowColor: String
    let shadowRadius: Float
    let shadowDx: Float
    let shadowDy: Float
    /// The first of the proto's background colours.
    let backgroundColor: String?
    /// dp: the width and height of the oval the text sits in.
    let backgroundRadius: Float
    /// dp.
    let backgroundStrokeWidth: Int
    let backgroundStrokeColor: String?
    /// Pixels, on every side.
    let padding: Float
    /// What a conditional style needs to hold to be chosen; one without a
    /// condition never is (`evalCondition(null)` is false).
    let condition: AMSStyleCondition?
}

/// Android `Condition`: rules joined by AND or OR.
struct AMSStyleCondition: Equatable {
    enum Grouping: Equatable { case and, or }

    struct Rule: Equatable {
        enum Comparison: Equatable { case `is`, isNot, hasValue }
        /// A STRING or an INT_LIST, the only values a rule is read with.
        enum Value: Equatable {
            case string(String)
            case list([Int32])
        }
        let comparison: Comparison
        let dataId: Int
        let value: Value

        /// `evalRule` (AMSConditional.kt:25-39): nothing at the dataId is
        /// false whatever the comparison. IS is Android's `equals` — the same
        /// type holding the same value, a STRING matching only a STRING and
        /// an INT_LIST only the same list — IS_NOT its negation, and
        /// HAS_VALUE any value at all, "" and a date included.
        func holds(in template: AMSTemplate) -> Bool {
            let current = ZinSetUp.ruleValue(at: dataId, temp: template)
            let equal: Bool
            switch (current, value) {
            case (.missing, _):
                return false
            case (.string(let held), .string(let wanted)):
                equal = held == wanted
            case (.list(let held), .list(let wanted)):
                equal = held == wanted
            default:
                equal = false
            }
            switch comparison {
            case .is:       return equal
            case .isNot:    return !equal
            case .hasValue: return true
            }
        }
    }

    let grouping: Grouping
    let rules: [Rule]

    /// `evalCondition`: every rule for AND, any for OR — so an AND with no
    /// rules holds and an OR with none doesn't.
    func holds(in template: AMSTemplate) -> Bool {
        switch grouping {
        case .and: return rules.allSatisfy { $0.holds(in: template) }
        case .or:  return rules.contains { $0.holds(in: template) }
        }
    }
}

/// What Android's TextView shows once one or more styles have been applied
/// to it. `TextStyleHelper.applyStyle` sets the alignment, the text style and
/// the padding outright every time, but the colour, the size, the shadow and
/// the background only when the style has one, so those carry over from an
/// earlier style. Starts as a plain TextView: no colour of its own, no size,
/// no shadow, no background.
struct AMSTextAppearance: Equatable {
    struct Shadow: Equatable {
        let color: String
        /// Pixels, as `setShadowLayer` takes them.
        let radius: Float
        let dx: Float
        let dy: Float
    }

    struct Background: Equatable {
        let color: String
        /// dp, whole: the layout params' width and height.
        let diameter: Int
        /// dp.
        let strokeWidth: Int
        let strokeColor: String?
    }

    var color: String?
    var alignment: AMSTextStyle.Alignment = .center
    var size: Float?
    var textStyle: AMSTextStyle.TextStyle = .normal
    var shadow: Shadow?
    var background: Background?
    /// Whole pixels: `(int) uiStyle.getPadding()`.
    var padding: Int = 0

    func applying(_ style: AMSTextStyle) -> AMSTextAppearance {
        var next = self
        if let color = style.color, !color.isEmpty { next.color = color }
        next.alignment = style.alignment ?? .center
        if style.size > 0 { next.size = style.size }
        next.textStyle = style.textStyle
        if !style.shadowColor.isEmpty {
            // `setShadowLayer` with a radius of 0 removes the shadow.
            next.shadow = style.shadowRadius > 0
                ? Shadow(color: style.shadowColor, radius: style.shadowRadius, dx: style.shadowDx, dy: style.shadowDy)
                : nil
        }
        if let background = style.backgroundColor, !background.isEmpty {
            let stroke = style.backgroundStrokeColor.flatMap { $0.isEmpty ? nil : $0 }
            next.background = Background(color: background, diameter: Int(style.backgroundRadius),
                                         strokeWidth: style.backgroundStrokeWidth, strokeColor: stroke)
        }
        next.padding = Int(style.padding)
        return next
    }
}

/// When a text field shown as text looks at its style again, and what it saw
/// last time, so a pass can tell what changed.
struct AMSTextStyleWatch: Equatable {
    /// Android's `uiObserver`: a change to a rule's data selects again. A
    /// form card installs it only when a style applied as the view was built
    /// (AMSUITextField.kt:150-166); the inline editor always
    /// (ListCardRecyclerFragment.kt:651-654).
    let followsRules: Bool
    var rules: [ZinSetUp.RuleValue]
    /// The field's own value: the text change listener selects again when
    /// it changes, whatever was built (AMSUITextField.kt:420-448).
    var own: ZinSetUp.RuleValue
}

extension AMSTextField {

    /// `selectUIStyle`: with conditional styles, the first whose condition
    /// holds — none holding is no style, the base style never standing in;
    /// without them, the base style.
    func selectedStyle(in template: AMSTemplate) -> AMSTextStyle? {
        if !conditionalUiStyles.isEmpty {
            return conditionalUiStyles.first { $0.condition?.holds(in: template) ?? false }
        }
        return uiStyle
    }

    /// `ruleSourceIds`: every conditional style's rule dataIds; none without
    /// conditional styles. A conditional style with no condition adds none —
    /// Android's `c.condition.rules` throws on it.
    var styleRuleDataIds: [Int] {
        conditionalUiStyles.flatMap { $0.condition?.rules.map(\.dataId) ?? [] }
    }

    /// Whether the field has any style to show.
    var hasTextStyle: Bool { uiStyle != nil || !conditionalUiStyles.isEmpty }

    /// Its view being built on a form card, an embedded card's entry or a
    /// table row (`textFieldView`, AMSUITextField.kt:108-167). Shown as text,
    /// a fresh TextView takes the style chosen now and sits in the styled
    /// container; only then does a change to the rules' data look again. An
    /// input never styles.
    func buildStyle(asText: Bool, in template: AMSTemplate) {
        guard asText, hasTextStyle else {
            resetStyle()
            return
        }
        let style = selectedStyle(in: template)
        show(style.map { AMSTextAppearance().applying($0) }, contained: style != nil)
        styleWatch = watch(followsRules: style != nil, in: template)
    }

    /// The inline editor binding the entry's row (ListCardRecyclerFragment
    /// .kt:610-676): its init function applies a style chosen then, and its
    /// change function chooses again, applies what it chose over what is
    /// shown and puts it in the styled container — or, choosing none, leaves
    /// the text out of it, still showing what it had. `initPass` is the first.
    func bindStyleInline(asText: Bool, initPass: Bool, in template: AMSTemplate) {
        guard asText, hasTextStyle else {
            resetStyle()
            return
        }
        let style = selectedStyle(in: template)
        let shown = style.map { (shownStyle ?? AMSTextAppearance()).applying($0) } ?? shownStyle
        if initPass {
            show(shown, contained: styleContained)
            return
        }
        show(shown, contained: style != nil)
        styleWatch = watch(followsRules: true, in: template)
    }

    /// After a value change on the form: the rule observer, when there is
    /// one and a rule's data changed, and the text change listener, when the
    /// field's own value changed, each choose again; a style chosen applies
    /// over what is shown, and none leaves it (AMSUITextField.kt:389-397,
    /// 443-448).
    func restyle(in template: AMSTemplate) {
        guard var watch = styleWatch else { return }
        let rules = styleRuleDataIds.map { ZinSetUp.ruleValue(at: $0, temp: template) }
        let own = ZinSetUp.ruleValue(at: realDataId, temp: template)
        let looks = own != watch.own || (watch.followsRules && !rules.isEmpty && rules != watch.rules)
        watch.rules = rules
        watch.own = own
        styleWatch = watch
        guard looks, let style = selectedStyle(in: template) else { return }
        show((shownStyle ?? AMSTextAppearance()).applying(style), contained: styleContained)
    }

    private func watch(followsRules: Bool, in template: AMSTemplate) -> AMSTextStyleWatch {
        AMSTextStyleWatch(followsRules: followsRules,
                          rules: styleRuleDataIds.map { ZinSetUp.ruleValue(at: $0, temp: template) },
                          own: ZinSetUp.ruleValue(at: realDataId, temp: template))
    }

    /// Set only what changed: every write re-renders the views observing it.
    private func show(_ appearance: AMSTextAppearance?, contained: Bool) {
        if shownStyle != appearance { shownStyle = appearance }
        if styleContained != contained { styleContained = contained }
    }

    private func resetStyle() {
        show(nil, contained: false)
        styleWatch = nil
    }
}
