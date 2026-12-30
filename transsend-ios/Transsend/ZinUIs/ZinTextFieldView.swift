//
//  ZinTextFieldView.swift
//  Transsend iOS
//
//  Created on 24/06/24.
//

import SwiftUI

/// Which text field holds a screen's focus: the field itself, by identity.
/// Entries of one list card are instances of one template and share field
/// ids, so an id alone can't tell one entry's field from the next's. Plain
/// data only: a weak reference to the field held in the focus value
/// crashed as SwiftUI copied it.
struct ZinFocusKey: Hashable {
    private let id: ObjectIdentifier

    init(_ field: AMSTextField) {
        id = ObjectIdentifier(field)
    }
}

/// A screen's keyboard focus and where Next takes it. Android sets
/// `IME_ACTION_NEXT` on every editable field (AMSUITextField.kt:225;
/// ListCardRecyclerFragment.kt:689), and its action key searches forward
/// through the whole window for the next input, so one chain runs through
/// every text field on the screen — a form's, its embedded entries' and
/// table rows', an inline editor's entries one after another
/// (`ZinFocusOrder`). Set by the form's screen for everything drawn on it.
struct ZinScreenFocus {
    let focus: FocusState<ZinFocusKey?>.Binding
    /// The screen's text fields that take typing, in Android's order, as
    /// they stand when Next is pressed.
    let order: () -> [ZinFocusOrder.Stop]
    /// The screen's scroll view, and which of its inline entries show.
    var scroll: ZinFocusScroll? = nil

    /// The field `key` names, among those.
    @MainActor
    func field(for key: ZinFocusKey) -> AMSTextField? {
        order().first { ZinFocusKey($0.field) == key }?.field
    }

    /// Next from `field`: where Android's forward search lands
    /// (`ZinFocusOrder.nextStop`) — the screen's next text field, and from
    /// the last round to the first. With nowhere else to go the key does
    /// nothing and the focus stays: the return key would otherwise take
    /// the keyboard down.
    ///
    /// Android's requestFocus scrolls the field it lands on into view
    /// (`requestChildFocus`), and a Form row out of sight can't take focus
    /// at all. So the keyboard stays on this field while the next scrolls
    /// in, and moves to it once it has.
    @MainActor
    func moveOn(from field: AMSTextField) {
        let here = ZinFocusKey(field)
        guard let stop = ZinFocusOrder.nextStop(from: field, in: order(), laidOut: { scroll?.isLaidOut($0) ?? true }) else {
            focus.wrappedValue = here
            return
        }
        let next = ZinFocusKey(stop.field)
        guard let scroll else {
            focus.wrappedValue = next
            return
        }
        focus.wrappedValue = here
        scroll.reveal(stop)
        DispatchQueue.main.async { focus.wrappedValue = next }
    }
}

/// A screen's scroll view, for Next to bring the field it moves to into
/// view — its reader's proxy, kept as the screen shows — and the inline
/// entries a row of which is on screen, as a RecyclerView lays out only
/// those (`ZinEntryPart`).
@MainActor
final class ZinFocusScroll {
    var proxy: ScrollViewProxy?
    private var shownEntries: Set<ObjectIdentifier> = []

    func entry(_ entry: AMSTemplate, isShown: Bool) {
        if isShown {
            shownEntries.insert(ObjectIdentifier(entry))
        } else {
            shownEntries.remove(ObjectIdentifier(entry))
        }
    }

    func isLaidOut(_ entry: AMSTemplate) -> Bool {
        shownEntries.contains(ObjectIdentifier(entry))
    }

    /// Scroll to the stop's Form row, or in a plain scroll view to its
    /// field; the one that isn't there is passed over.
    func reveal(_ stop: ZinFocusOrder.Stop) {
        proxy?.scrollTo(stop.row)
        proxy?.scrollTo(ZinFocusKey(stop.field))
    }
}

private struct ZinScreenFocusKey: EnvironmentKey {
    static let defaultValue: ZinScreenFocus? = nil
}

extension EnvironmentValues {
    var screenFocus: ZinScreenFocus? {
        get { self[ZinScreenFocusKey.self] }
        set { self[ZinScreenFocusKey.self] = newValue }
    }
}

struct ZinTextFieldView: View {

    @Bindable var textField: AMSTextField
    /// Whether the message and the field's editableDataId let it be edited.
    /// Either that failing or the field itself being non-editable shows the
    /// value as text, as Android shows a TextView (AMSUITextField.kt:110).
    var editable: Bool = true
    /// Android's `n/maxSize` counter goes under form fields — a form card's
    /// and an embedded card's entries — never a table cell
    /// (AMSUITextField.kt:215-218) or a list card's inline entry, whose
    /// editor has none (ListCardRecyclerFragment.kt:689-707).
    var showsCharacterCount: Bool = false
    /// Where the field is drawn: a list card's inline editor labels an input
    /// in its box and shows only a stored value as text.
    @Environment(\.zinEntryContext) private var context
    /// The screen's Next chain, which the field joins while it takes input.
    @Environment(\.screenFocus) private var focusChain
    /// Whether the input has the keyboard, however it got it — a tap, Next —
    /// which floats its label (`floatingLabel`).
    @FocusState private var hasFocus: Bool

    var body: some View {

        if textField.isNonEditable || !editable {

            // Android linkifies it (`Linkify.ALL`, AMSUITextField.kt:135-136),
            // so a received job's phone number, email or address is tappable;
            // a list card's inline editor shows it plain
            // (ListCardRecyclerFragment.kt:610-620). Full width like the
            // input it stands in for, so a trailing accessory keeps its place;
            // a table cell's is centred, and blank is a space there.
            let shown = Self.cellText(context.showsStoredTextOnly ? textField.inlineDisplayText : textField.displayText,
                                      padsBlank: context.padsBlankText)
            let text = context.linkifiesText ? Text(ZinTextFieldView.linkified(shown)) : Text(shown)
            if let style = textField.shownStyle {
                ZinStyledText(text: text, style: style, contained: textField.styleContained)
            } else {
                text
                    .foregroundStyle(ZinColors.displayText)
                    .multilineTextAlignment(context.centresValue ? .center : .leading)
                    .frame(maxWidth: .infinity, alignment: context.centresValue ? .center : .leading)
            }

        } else {

            Group {
                if showsCharacterCount && textField.showCharactersRemaining {
                    VStack(alignment: .trailing, spacing: getCounterSpacing()) {
                        labelledInput
                        Text(counterText)
                            .font(.caption)
                            .foregroundStyle(ZinColors.characterCounter)
                    }
                } else {
                    labelledInput
                }
            }
            .onChange(of: textField.editText) { old, new in
                textField.controlTextChanged(from: old, to: new)
            }

        }

    }

    /// The input, with its label floated above it where nothing over the
    /// field labels it (`floatingLabel`). Always the one stack, the label an
    /// optional part of it, so taking focus or the first character typed
    /// doesn't rebuild the input and take its focus away.
    private var labelledInput: some View {
        VStack(alignment: .leading, spacing: getFloatingLabelSpacing()) {
            if let floatedLabel {
                Text(floatedLabel)
                    .font(.caption)
                    .foregroundStyle(ZinColors.textPlaceholder)
            }
            input
        }
    }

    /// The label floated above the input, or nil (`floatingLabel`).
    private var floatedLabel: String? {
        Self.floatingLabel(prompt: context.floatsLabel(textField, editable: editable) ? prompt : "",
                           text: textField.editText, focused: hasFocus)
    }

    /// What the empty box shows: the label, until it has floated above.
    private var boxPrompt: String {
        Self.boxPrompt(prompt, floated: floatedLabel != nil)
    }

    @ViewBuilder
    private var input: some View {
        switch textField.type {
        case .secure:
            // Always masked. Android only masks a PASSWORD whose constraint is
            // NONE: its password variation is lost when OR'd into a number,
            // phone, email or URL input type (AMSUITextField.kt:46-62).
            SecureField(boxPrompt, text: $textField.editText)
                .keyboardType(getPad())
                .textInputAutocapitalization(.never)
                .chained(focusChain, as: textField, submits: true, tracking: $hasFocus)
        case .singleLine:
            TextField(boxPrompt, text: $textField.editText)
                .keyboardType(getPad())
                .textInputAutocapitalization(getCapitalization())
                .autocorrectionDisabled(!(textField.autoCorrect || textField.autoSuggest))
                .chained(focusChain, as: textField, submits: true, tracking: $hasFocus)
        case .multiLine where context.growsMultilineInput:
            // A table cell's: one line to start, growing with the text;
            // Return is a newline, as below.
            TextField(boxPrompt, text: $textField.editText, axis: .vertical)
                .keyboardType(getPad())
                .textInputAutocapitalization(getCapitalization())
                .autocorrectionDisabled(!(textField.autoCorrect || textField.autoSuggest))
                .chained(focusChain, as: textField, submits: false, tracking: $hasFocus)
        case .multiLine:
            // Return is a newline here: a multi-line EditText gets no action
            // key (IME_FLAG_NO_ENTER_ACTION), so it can be moved to but not on.
            TextEditor(text: $textField.editText).frame(height: 80)
                // A TextEditor has no placeholder of its own.
                .overlay(alignment: .topLeading) {
                    if !boxPrompt.isEmpty && textField.editText.isEmpty {
                        Text(boxPrompt)
                            .foregroundStyle(ZinColors.textPlaceholder)
                            .padding(getEditorPromptInsets())
                            .allowsHitTesting(false)
                    }
                }
                .keyboardType(getPad())
                .textInputAutocapitalization(getCapitalization())
                .autocorrectionDisabled(!(textField.autoCorrect || textField.autoSuggest))
                .chained(focusChain, as: textField, submits: false, tracking: $hasFocus)
        case .nonEditable:
            EmptyView()
        }
    }

    /// Read-only text as shown: a table cell shows a single space for
    /// nothing, or only whitespace (`text.isBlank() && isTable`,
    /// AMSUITextField.kt:130).
    static func cellText(_ text: String, padsBlank: Bool) -> String {
        padsBlank && text.isBlank() ? " " : text
    }

    /// What the empty box shows: the field's label, with no required
    /// marker, wherever it is drawn and whatever showLabel says — Android's
    /// hint on every input (textInputLayout.hint, AMSUITextField.kt:199-209;
    /// et.hint in the inline editor, ListCardRecyclerFragment.kt:702). A
    /// field with showLabel off is otherwise an unlabelled box.
    private var prompt: String {
        textField.displayLabel(in: textField.rootTemp)
    }

    /// The label over the input once it has focus or text. Android's hint
    /// is a TextInputLayout's floating hint (AMSUITextField.kt:176-209,
    /// ListCardRecyclerFragment.kt:702-712): in the box while it is empty
    /// and unfocused, above it as soon as it takes focus, empty or not, and
    /// while it holds text, so a filled field still says what it is. Nil
    /// for an empty box without focus, or where a label over the field says
    /// it (`ZinEntryContext.floatsLabel`).
    static func floatingLabel(prompt: String, text: String, focused: Bool = false) -> String? {
        !prompt.isEmpty && (!text.isEmpty || focused) ? prompt : nil
    }

    /// The placeholder in the box: the label, gone once it has floated
    /// above, as a collapsed hint leaves a focused empty box blank.
    static func boxPrompt(_ prompt: String, floated: Bool) -> String {
        floated ? "" : prompt
    }

    /// Gap between a floated label and the text under it.
    private func getFloatingLabelSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 2
        } else {
            return 2
        }
    }

    /// Where a TextEditor's placeholder sits, over the editor's own text
    /// inset so it lines up with what is typed.
    private func getEditorPromptInsets() -> EdgeInsets {
        if #available(iOS 26.0, *) {
            return EdgeInsets(top: 8, leading: 5, bottom: 0, trailing: 5)
        } else {
            return EdgeInsets(top: 8, leading: 5, bottom: 0, trailing: 5)
        }
    }

    /// Counted as Android's counter counts, in UTF-16 units. With no maxSize
    /// there is no limit to show, only the count.
    private var counterText: String {
        let count = textField.editText.utf16.count
        return textField.maxSize > 0 ? "\(count)/\(textField.maxSize)" : "\(count)"
    }

    /// Gap between the box and the counter beneath it.
    private func getCounterSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 2
        } else {
            return 3
        }
    }

    /// Android's input types (AMSUITextField.kt:46-58). Numbers are signed
    /// there, and the iPhone number and decimal pads have no minus key, so
    /// both get the numbers-and-punctuation keyboard; the input filter keeps
    /// only what Android's digits listener would.
    private func getPad() -> UIKeyboardType{
        switch textField.constraint {
        case .decimal, .numeric: return .numbersAndPunctuation
        case .phone:             return .phonePad
        case .url:               return .URL
        case .email:             return .emailAddress
        case .any:               return .default
        }
    }

    /// Android's capitalisation flags only reach a plain text keyboard
    /// (AMSUITextField.kt:76-85); an email, URL or number keyboard, or a
    /// password, never capitalises.
    private func getCapitalization() -> TextInputAutocapitalization {
        guard textField.constraint == .any else { return .never }
        switch textField.capitalization {
        case .words:      return .words
        case .sentences:  return .sentences
        case .characters: return .characters
        case .none:       return .never
        }
    }

    // MARK: - Linkified display text

    private static let linkDetector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
            | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
            | NSTextCheckingResult.CheckingType.address.rawValue)

    /// `text` with its web addresses, email addresses, phone numbers and
    /// street addresses as links — Android's `Linkify.ALL`: http(s) and
    /// mailto as found, a phone number to dial, an address to look up in Maps.
    static func linkified(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        guard !text.isEmpty, let linkDetector else { return attributed }
        let whole = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in linkDetector.matches(in: text, options: [], range: whole) {
            guard let url = linkURL(for: match, in: text),
                  let range = Range(match.range, in: attributed) else { continue }
            attributed[range].link = url
        }
        return attributed
    }

    /// A query value: an "&" or "+" in the address would otherwise end or
    /// change it.
    private static let mapsQueryAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&+=?#")
        return set
    }()

    private static func linkURL(for match: NSTextCheckingResult, in text: String) -> URL? {
        switch match.resultType {
        case .link:
            return match.url
        case .phoneNumber:
            return ZinPhone.dialURL(from: match.phoneNumber)
        case .address:
            guard let range = Range(match.range, in: text),
                  let query = String(text[range]).addingPercentEncoding(withAllowedCharacters: mapsQueryAllowed) else { return nil }
            return URL(string: "https://maps.apple.com/?q=" + query)
        default:
            return nil
        }
    }

}

/// Read-only text as Android's `TextStyleHelper.applyStyle` leaves its
/// TextView (TextStyleHelper.java:28-98): the colour, the alignment of the
/// text and of the view (centred when the style names none), a dp text size,
/// bold or italic, the shadow, and the padding — pixels, as Android takes
/// them. A background colour makes the view an oval of `backgroundRadius`
/// dp across, stroked when the style gives a stroke colour.
struct ZinStyledText: View {

    let text: Text
    let style: AMSTextAppearance
    /// Android's styled container: centred in the row, with its padding
    /// above and below. Without it the view sits at the field's start.
    let contained: Bool

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if let background = style.background, let fill = ZinColors.android(background.color) {
                badge(background, fill: fill)
            } else {
                styledText
                    .padding(pixels(style.padding))
                    .frame(maxWidth: .infinity, alignment: frameAlignment)
            }
        }
        .padding(.vertical, contained ? SystemEnums.UI.StyledTextVerticalPadding : 0)
    }

    /// The oval: the layout params' width and height, the text laid out
    /// inside it by the style's gravity. A diameter of 0 leaves Android's
    /// view 0 by 0 and the text unseen; here the oval takes the text's size.
    @ViewBuilder
    private func badge(_ background: AMSTextAppearance.Background, fill: Color) -> some View {
        let padded = styledText.padding(pixels(style.padding))
        Group {
            if background.diameter > 0 {
                padded.frame(width: CGFloat(background.diameter), height: CGFloat(background.diameter),
                             alignment: frameAlignment)
            } else {
                padded
            }
        }
        .background { Ellipse().fill(fill) }
        .overlay {
            if let stroke = ZinColors.android(background.strokeColor) {
                // A 0dp stroke is Android's hairline.
                Ellipse().strokeBorder(stroke, lineWidth: max(CGFloat(background.strokeWidth), 1 / displayScale))
            }
        }
        .frame(maxWidth: .infinity, alignment: contained ? .center : .leading)
    }

    private var styledText: some View {
        var styled = text.foregroundStyle(ZinColors.android(style.color) ?? ZinColors.displayText)
        if let size = style.size {
            styled = styled.font(.system(size: CGFloat(size)))
        }
        switch style.textStyle {
        case .bold:   styled = styled.bold()
        case .italic: styled = styled.italic()
        case .normal: break
        }
        return styled
            .multilineTextAlignment(textAlignment)
            .shadow(color: shadowColor, radius: pixels(style.shadow?.radius ?? 0),
                    x: pixels(style.shadow?.dx ?? 0), y: pixels(style.shadow?.dy ?? 0))
    }

    /// No shadow is a clear one.
    private var shadowColor: Color {
        guard let shadow = style.shadow else { return .clear }
        return ZinColors.android(shadow.color) ?? .clear
    }

    private var textAlignment: TextAlignment {
        switch style.alignment {
        case .left:   return .leading
        case .right:  return .trailing
        case .center: return .center
        }
    }

    /// Gravity START and END leave the text at the top; CENTER centres it
    /// both ways.
    private var frameAlignment: Alignment {
        switch style.alignment {
        case .left:   return .topLeading
        case .right:  return .topTrailing
        case .center: return .center
        }
    }

    private func pixels<T: BinaryInteger>(_ value: T) -> CGFloat { CGFloat(value) / displayScale }
    private func pixels(_ value: Float) -> CGFloat { CGFloat(value) / displayScale }
}

private extension View {

    /// Join the screen's Next chain: focusable as this field, and — where
    /// the keyboard has a return key to carry it — Next moves on
    /// (AMSUITextField.kt:225). The phone pad has none: its screen puts
    /// Next above it. `tracking` follows the field's focus, chain or none.
    @ViewBuilder
    func chained(_ chain: ZinScreenFocus?, as field: AMSTextField, submits: Bool,
                 tracking focus: FocusState<Bool>.Binding) -> some View {
        let tracked = self.focused(focus)
        if let chain {
            // Its id is what a plain scroll view scrolls to for Next
            // (`ZinFocusScroll.reveal`).
            if submits {
                tracked.focused(chain.focus, equals: ZinFocusKey(field))
                    .submitLabel(.next)
                    .onSubmit { chain.moveOn(from: field) }
                    .id(ZinFocusKey(field))
            } else {
                tracked.focused(chain.focus, equals: ZinFocusKey(field))
                    .id(ZinFocusKey(field))
            }
        } else {
            tracked
        }
    }
}
