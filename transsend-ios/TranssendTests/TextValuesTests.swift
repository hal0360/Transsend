//
//  TextValuesTests.swift
//  TranssendTests
//
//  A text field as Android holds it: the data map keeps typed text stripped,
//  or nothing when only whitespace is left, while JS and remote writes are
//  kept as they came, "" included. The filters Android installs on the
//  EditText, the read-only and untyped cases, and the keyboard options the
//  template can set.
//

import XCTest
import SwiftProtobuf
@testable import Transsend

@MainActor
final class TextValuesTests: XCTestCase {

    // MARK: - Fixtures and builders

    private func yellowCardProto() throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        return try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
    }

    /// The Yellow Card with extra text fields on its root card, in order.
    private func yellowCard(adding extra: [Ams_Protos_Template.TextField] = [],
                            _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> AMSTemplate {
        var pb = try yellowCardProto()
        let root = try XCTUnwrap(pb.formCards.firstIndex(where: { $0.root }))
        pb.formCards[root].textFields.append(contentsOf: extra)
        edit(&pb)
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.primeVisibilityState()
        return template
    }

    /// A text field high in the root card's order, so it lands after the
    /// fixture's own fields.
    private func textField(_ id: Int32, _ label: String,
                           _ configure: (inout Ams_Protos_Template.TextField) -> Void = { _ in }) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = 1000 + id
        f.type = .singleLine
        configure(&f)
        return f
    }

    private func text(_ template: AMSTemplate, _ id: Int) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(id) as? AMSTextField)
    }

    private func saved(_ template: AMSTemplate) -> [MessageItem] {
        let message = ZinMessage(externalId: "m", numericTemplateId: template.templateId, token: "", status: .newMessage)
        _ = message.saveItems(template: template)
        return message.items
    }

    private func item(_ id: Int32, in items: [MessageItem]) -> MessageItem? {
        items.first { $0.id == id }
    }

    /// What typing does: the control writes its text, then the view reports
    /// the change.
    private func type(_ text: String, into field: AMSTextField) {
        let old = field.editText
        field.editText = text
        field.controlTextChanged(from: old, to: text)
        // SwiftUI reports the model's own correction as a further change.
        if field.editText != text {
            field.controlTextChanged(from: text, to: field.editText)
        }
    }

    private func jsAction(_ fn: String, name: String) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = .jsFunction
        a.jsFunctionName = fn
        var e = Ams_Protos_Template.Event()
        e.type = .named
        e.sourceEventName = name
        a.event = e
        return a
    }

    // MARK: - Stored value vs typed text

    func testTypedTextIsStoredStrippedAndBlankIsNoValue() throws {
        let template = try yellowCard(adding: [textField(9401, "Note")])
        let note = try text(template, 9401)

        type("  hello ", into: note)
        XCTAssertEqual(note.editText, "  hello ", "the control keeps what the user typed")
        XCTAssertEqual(note.stringValue, "hello", "StringUtils.stripToNull")
        XCTAssertTrue(note.hasValue)
        XCTAssertEqual(item(9401, in: saved(template))?.stringValue, "hello")
        XCTAssertEqual(ZinJSON(template: template).msgData()["Note"] as? String, "hello")
        guard case .string("hello") = ZinSetUp.ruleValue(at: 9401, temp: template) else {
            return XCTFail("rules compare the stripped value")
        }

        type("   ", into: note)
        XCTAssertEqual(note.editText, "   ")
        XCTAssertFalse(note.hasValue, "only whitespace left: the key is removed")
        XCTAssertNil(note.storedValue)
        XCTAssertNil(item(9401, in: saved(template)), "no value, nothing sent")
        XCTAssertNil(template.remoteLoadPayload()[9401])
        guard case .missing = ZinSetUp.ruleValue(at: 9401, temp: template) else {
            return XCTFail("an absent value is missing to a rule")
        }
    }

    func testWhitespaceInAnOptionalValidatedFieldIsNoValueNotAnInvalidOne() throws {
        let template = try yellowCard(adding: [
            textField(9402, "Count") { $0.constraint = .numeric },
            textField(9429, "Plate") { $0.validationMethod = .regex; $0.regexValidation = "[A-Z]{3}[0-9]{3}" },
        ])
        let count = try text(template, 9402)
        let plate = try text(template, 9429)

        type("   ", into: plate)
        XCTAssertFalse(plate.hasValue)
        XCTAssertTrue(plate.extraIsValid(), "Android sees no value, so nothing to reject")
        XCTAssertFalse(template.validationErrors().contains("Invalid value for Plate."))
        type(" ABC123 ", into: plate)
        XCTAssertTrue(plate.extraIsValid(), "the stripped value is what's matched")

        type(" 12 ", into: count)
        XCTAssertEqual(count.stringValue, "12", "the digits listener takes no spaces")
        XCTAssertTrue(count.extraIsValid())
        type("12.5", into: count)
        XCTAssertEqual(count.stringValue, "125", "nor a point in a whole number")
        count.stringValue = "12.5"
        XCTAssertFalse(count.extraIsValid(), "a numeric field still refuses a decimal JS put there")
    }

    func testCodeWritesAreKeptVerbatimAndAnEmptyStringIsSent() throws {
        let template = try yellowCard(adding: [textField(9403, "Code"), textField(9404, "Gone")]) { pb in
            pb.jsFunctions += "\nfunction blank(m) { return { data: { Code: '' } }; }"
            pb.jsFunctions += "\nfunction padded(m) { return { data: { Code: '  x ' } }; }"
            pb.jsFunctions += "\nfunction drop(m) { return { data: {}, delete: ['Gone'] }; }"
            pb.action.append(jsAction("blank", name: "blank"))
            pb.action.append(jsAction("padded", name: "padded"))
            pb.action.append(jsAction("drop", name: "drop"))
        }
        let code = try text(template, 9403)
        let gone = try text(template, 9404)
        XCTAssertFalse(code.hasValue)
        XCTAssertNil(item(9403, in: saved(template)), "an untouched field sends nothing")

        template.onJSnamed(eventName: "blank")
        XCTAssertTrue(code.hasValue, "JS put a STRING there, even an empty one")
        XCTAssertEqual(code.storedValue, "")
        let sentBlank = try XCTUnwrap(item(9403, in: saved(template)))
        XCTAssertEqual(sentBlank.type, .STRING)
        XCTAssertEqual(sentBlank.stringValue, "", "toProtoData skips only a missing value")

        template.onJSnamed(eventName: "padded")
        XCTAssertEqual(code.stringValue, "  x ", "a JS value isn't stripped")
        XCTAssertEqual(code.editText, "  x ", "the control shows it")
        // The refresh reaching the view is not typing: nothing is stripped.
        code.controlTextChanged(from: "", to: "  x ")
        XCTAssertEqual(code.stringValue, "  x ")

        gone.stringValue = "here"
        template.onJSnamed(eventName: "drop")
        XCTAssertFalse(gone.hasValue, "a JS delete removes the value")
        XCTAssertEqual(gone.editText, "")
        XCTAssertNil(item(9404, in: saved(template)))
    }

    func testAPresentEmptyStringSurvivesADraftRoundTrip() throws {
        let template = try yellowCard(adding: [textField(9405, "Blank")])
        let blank = try text(template, 9405)
        blank.stringValue = ""
        let items = saved(template)
        XCTAssertEqual(item(9405, in: items)?.type, .STRING)

        let reopened = try yellowCard(adding: [textField(9405, "Blank")])
        reopened.repopulate(mssItems: items)
        XCTAssertTrue(try text(reopened, 9405).hasValue)
        XCTAssertEqual(item(9405, in: saved(reopened))?.stringValue, "")

        // And a message with nothing there leaves nothing there.
        reopened.repopulate(mssItems: [])
        XCTAssertFalse(try text(reopened, 9405).hasValue)
    }

    func testLinkConditionsNeedAValue() throws {
        let template = try yellowCard(adding: [textField(9406, "Answer")])
        let answer = try text(template, 9406)
        let notYes = AMSLinkCommandConditional(type: .card, operation: .not_equal, targetCardId: 2, targetTemplateId: nil,
                                               targetDataId: nil, dataId: 9406, value: "Yes")
        XCTAssertFalse(ZinSetUp.linkConditionMet(notYes, temp: template, currentCard: template.rootCard()), "no value: Android's eval is false")
        type("No", into: answer)
        XCTAssertTrue(ZinSetUp.linkConditionMet(notYes, temp: template, currentCard: template.rootCard()))
    }

    // MARK: - Read-only and untyped fields

    func testReadOnlyFieldIsNonEditable() throws {
        let template = try yellowCard(adding: [
            textField(9407, "Before"),
            textField(9408, "Locked") { $0.isReadOnly = true },
            textField(9409, "Label") { $0.type = .string },
            textField(9410, "After"),
        ])
        let before = try text(template, 9407)
        let locked = try text(template, 9408)
        XCTAssertTrue(locked.isNonEditable, "isReadOnly: Android isNonEditable")
        XCTAssertEqual(locked.type, .singleLine)
        XCTAssertTrue(try text(template, 9409).isNonEditable)
        XCTAssertFalse(before.isNonEditable)

        // Next passes over both, straight to the next input.
        let root = try XCTUnwrap(template.rootCard() as? AMSFormCard)
        let order = ZinFocusOrder.form(root)
        XCTAssertEqual(ZinFocusOrder.next(after: before, in: order)?.dataId, 9410)
        XCTAssertNil(ZinFocusOrder.next(after: try text(template, 9410), in: order), "nothing after the last")
    }

    func testNextSkipsHiddenFieldsAndStopsOnAReadOnlyMessage() throws {
        var hidden = Ams_Protos_Template.VisibilityConfig()
        hidden.action = .show
        hidden.grouping = .or
        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value
        rule.comparison = .is
        rule.valueType = .string
        rule.dataID = 128
        rule.stringValue = "never"
        hidden.rule = [rule]
        let template = try yellowCard(adding: [
            textField(9411, "First"),
            textField(9412, "Hidden") { $0.visibility = hidden },
            textField(9413, "Multi") { $0.type = .multiline },
        ])
        let root = try XCTUnwrap(template.rootCard() as? AMSFormCard)
        let first = try text(template, 9411)
        XCTAssertEqual(ZinFocusOrder.next(after: first, in: ZinFocusOrder.form(root))?.dataId, 9413,
                       "a multi-line field can be moved to")

        let received = ZinMessage(externalId: "r", numericTemplateId: 1, token: "t", status: .newMessage)
        received.incoming = true
        template.adoptStatus(of: received)
        XCTAssertNil(ZinFocusOrder.next(after: first, in: ZinFocusOrder.form(root)), "nothing takes typing on a received message")
    }

    func testUntypedFieldIsASingleLineInput() throws {
        let template = try yellowCard(adding: [textField(9414, "Untyped") { $0.clearType() }])
        let untyped = try text(template, 9414)
        XCTAssertEqual(untyped.type, .singleLine, "the proto default, SINGLE_LINE")
        XCTAssertFalse(untyped.isNonEditable)
    }

    func testDisplayTextMasksPasswordsAndFallsBackToTheDefault() throws {
        let template = try yellowCard(adding: [
            textField(9415, "Pin") { $0.type = .password; $0.isReadOnly = true },
            textField(9416, "Shown") { $0.type = .string; $0.defaultText = "Fallback" },
        ])
        let pin = try text(template, 9415)
        pin.stringValue = "1234"
        XCTAssertEqual(pin.displayText, "*****")
        let shown = try text(template, 9416)
        XCTAssertEqual(shown.displayText, "Fallback")
        shown.stringValue = "Value"
        XCTAssertEqual(shown.displayText, "Value")
    }

    // MARK: - Parsing

    func testKeyboardOptionsStrictAndCounterAreParsed() throws {
        let template = try yellowCard(adding: [
            textField(9417, "Words") { $0.capitalization = .words; $0.autoCorrect = true },
            textField(9418, "Sentences") { $0.capitalization = .sentances; $0.autoSuggest = true },
            textField(9419, "Caps") { $0.capitalization = .characters },
            textField(9420, "Off") { $0.capitalization = .off },
            textField(9421, "Loose") { $0.constraint = .decimal; $0.strict = false; $0.showCharactersRemaining = true; $0.maxSize = 8 },
            textField(9422, "Plain"),
        ])
        XCTAssertEqual(try text(template, 9417).capitalization, .words)
        XCTAssertTrue(try text(template, 9417).autoCorrect)
        XCTAssertEqual(try text(template, 9418).capitalization, .sentences)
        XCTAssertTrue(try text(template, 9418).autoSuggest)
        XCTAssertEqual(try text(template, 9419).capitalization, .characters)
        XCTAssertEqual(try text(template, 9420).capitalization, .none, "OFF is NONE")

        let plain = try text(template, 9422)
        XCTAssertEqual(plain.capitalization, .none)
        XCTAssertFalse(plain.autoCorrect)
        XCTAssertFalse(plain.autoSuggest)
        XCTAssertTrue(plain.strict, "strict defaults to true")
        XCTAssertFalse(plain.showCharactersRemaining)
        XCTAssertEqual(plain.maxSize, 0, "no has-check: absent is 0")
        XCTAssertNil(plain.inputFilter.maxLength, "and 0 is no limit here")

        let loose = try text(template, 9421)
        XCTAssertFalse(loose.strict)
        XCTAssertTrue(loose.showCharactersRemaining)
        loose.stringValue = "."
        XCTAssertTrue(loose.extraIsValid(), "a non-strict decimal accepts a lone '.'")
    }

    func testMaxDecimalPointsIsReadForDecimalsOnly() throws {
        let template = try yellowCard(adding: [
            textField(9423, "Litres") { $0.constraint = .decimal; $0.maxDecimalPoints = 2 },
            textField(9424, "Whole") { $0.constraint = .numeric; $0.maxDecimalPoints = 2 },
        ])
        XCTAssertEqual(try text(template, 9423).maxDecimalPlaces, 2)
        XCTAssertNil(try text(template, 9424).maxDecimalPlaces)
    }

    // MARK: - Input filters

    func testLengthFilterKeepsAsMuchOfTheInsertionAsFits() {
        let filter = AMSTextInputFilter(maxLength: 6, maxDecimalPlaces: nil, characters: .any)
        XCTAssertEqual(filter.apply(old: "abcd", new: "abXYZcd"), "abXYcd", "the insertion is cut, not the text")
        XCTAssertEqual(filter.apply(old: "abcdef", new: "abcdefg"), "abcdef", "full: refused")
        XCTAssertEqual(filter.apply(old: "", new: "0123456789"), "012345", "a paste is cut")
        XCTAssertEqual(filter.apply(old: "abcdef", new: "abcde"), "abcde", "deleting always works")
        XCTAssertEqual(filter.apply(old: "abcdef", new: "abXef"), "abXef", "replacing a selection within the limit")
        // Counted in UTF-16 units as Java counts; a character is never split.
        XCTAssertEqual(filter.apply(old: "abcde", new: "abcde😀"), "abcde")
        XCTAssertEqual(filter.apply(old: "abcd", new: "abcd😀"), "abcd😀")
        XCTAssertEqual(filter.lengthLimited("0123456789"), "012345")
        XCTAssertEqual(AMSTextInputFilter(maxLength: nil, maxDecimalPlaces: nil, characters: .any)
            .apply(old: "", new: String(repeating: "x", count: 500)).count, 500)
    }

    func testDecimalFilterCountsPlacesFromTheOldPoint() {
        let filter = AMSTextInputFilter(maxLength: nil, maxDecimalPlaces: 2, characters: .number(signed: true, decimal: true))
        XCTAssertEqual(filter.apply(old: "1.2", new: "1.23"), "1.23")
        XCTAssertEqual(filter.apply(old: "1.23", new: "1.234"), "1.23", "a third place is refused")
        XCTAssertEqual(filter.apply(old: "1.23", new: "41.23"), "1.23", "Android's quirk: typing before the point counts too")
        XCTAssertEqual(filter.apply(old: "123", new: "1234"), "1234", "no point yet: nothing to count")
        XCTAssertEqual(filter.apply(old: "123", new: "123."), "123.")
        XCTAssertEqual(filter.apply(old: "1.23", new: "1.453"), "1.3", "a refused replacement still removes the selection")
        XCTAssertEqual(filter.apply(old: "12.345", new: "16"), "16", "past the end of the old point: stands")
        XCTAssertEqual(AMSTextInputFilter(maxLength: nil, maxDecimalPlaces: 0, characters: .any)
            .apply(old: "1.2", new: "1.2345"), "1.2345", "0 places filters nothing")
    }

    func testNumberKeysTakeDigitsOneLeadingSignAndOnePoint() {
        let decimal = AMSTextInputFilter(maxLength: nil, maxDecimalPlaces: nil, characters: .number(signed: true, decimal: true))
        XCTAssertEqual(decimal.apply(old: "", new: "-"), "-")
        XCTAssertEqual(decimal.apply(old: "-1", new: "-1.5"), "-1.5")
        XCTAssertEqual(decimal.apply(old: "1.5", new: "1.5."), "1.5", "one point")
        XCTAssertEqual(decimal.apply(old: "1", new: "1-"), "1", "a sign only in front")
        XCTAssertEqual(decimal.apply(old: "-5", new: "3-5"), "-5", "nothing in front of a sign")
        XCTAssertEqual(decimal.apply(old: "-5", new: "--5"), "-5", "one sign")
        XCTAssertEqual(decimal.apply(old: "", new: "+5"), "+5", "plus is a sign there too")
        XCTAssertEqual(decimal.apply(old: "", new: "1,234.5a"), "1234.5", "a paste keeps only what the keys could type")
        XCTAssertEqual(decimal.apply(old: "12", new: "12a"), "12")

        let numeric = AMSTextInputFilter(maxLength: nil, maxDecimalPlaces: nil, characters: .number(signed: true, decimal: false))
        XCTAssertEqual(numeric.apply(old: "12", new: "12."), "12", "no point in a whole number")
        XCTAssertEqual(numeric.apply(old: "", new: "-12"), "-12")

        let phone = AMSTextInputFilter(maxLength: nil, maxDecimalPlaces: nil, characters: .phone)
        XCTAssertEqual(phone.apply(old: "", new: "+64 (03) 555-1234;2"), "+64 (03) 555-1234;2")
        XCTAssertEqual(phone.apply(old: "021", new: "021x"), "021", "the dialler's characters only")
    }

    func testAFieldAppliesItsFiltersToTypingButNotToCode() throws {
        let template = try yellowCard(adding: [textField(9425, "Short") { $0.maxSize = 4; $0.constraint = .decimal; $0.maxDecimalPoints = 1 }])
        let short = try text(template, 9425)

        type("1.5", into: short)
        type("1.55", into: short)
        XCTAssertEqual(short.editText, "1.5", "the refused edit is undone in the control")
        XCTAssertEqual(short.stringValue, "1.5")
        type("x1.5", into: short)
        XCTAssertEqual(short.stringValue, "1.5")

        short.stringValue = "123.456"
        XCTAssertEqual(short.stringValue, "123.456", "JS and remote values are stored whole")
        XCTAssertEqual(short.editText, "123.", "and shown through the length filter, as setText shows them")
        XCTAssertEqual(item(9425, in: saved(template))?.stringValue, "123.456")
    }

    func testTheOilFieldsInTheFixtureHoldThreeCharacters() throws {
        let template = try yellowCard()
        let oil = try text(template, 33)
        XCTAssertEqual(oil.maxSize, 3)
        type("1.25", into: oil)
        XCTAssertEqual(oil.stringValue, "1.2")
    }

    // MARK: - Scan

    func testScanIsTrimmedBlankIgnoredAndAppendedOrOverwritten() throws {
        let template = try yellowCard(adding: [
            textField(9426, "Append") { $0.isScannable = true },
            textField(9427, "Replace") { $0.isScannable = true; $0.overwriteOnScan = true },
        ])
        let append = try text(template, 9426)
        let replace = try text(template, 9427)

        XCTAssertFalse(append.applyScan("  \n"), "a blank read changes nothing")
        XCTAssertFalse(append.hasValue)
        XCTAssertTrue(append.applyScan(" 123 "))
        XCTAssertEqual(append.stringValue, "123")
        append.applyScan("456")
        XCTAssertEqual(append.stringValue, "123456")

        replace.applyScan("A1")
        replace.applyScan("\tB2 ")
        XCTAssertEqual(replace.stringValue, "B2")

        // Not text: replaced whatever overwriteOnScan says.
        append.repopulate(from: MessageItem(id: 9426, key: "Append", type: .INT, stringValue: "", stringArrayValue: [],
                                            intValue: 7, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0,
                                            mapArrayValue: []), in: template)
        XCTAssertNotNil(append.passthroughItem)
        append.applyScan("9")
        XCTAssertEqual(append.stringValue, "9")
        XCTAssertNil(append.passthroughItem)

        // Stored whole, past maxSize, as data.put stores it.
        let limited = try yellowCard(adding: [textField(9428, "Limited") { $0.isScannable = true; $0.maxSize = 3 }])
        let field = try text(limited, 9428)
        field.applyScan("ABCDEF")
        XCTAssertEqual(field.stringValue, "ABCDEF")
        XCTAssertEqual(field.editText, "ABC")
    }

    // MARK: - Display text

    func testDisplayTextLinksPhoneNumbersEmailsAndWebAddresses() {
        let text = ZinTextFieldView.linkified("Call 021 555 1234 or mail ops@example.com, see https://example.com")
        let links = text.runs.compactMap { $0.link }
        XCTAssertTrue(links.contains { $0.scheme == "tel" }, "\(links)")
        XCTAssertTrue(links.contains { $0.scheme == "mailto" }, "\(links)")
        XCTAssertTrue(links.contains { $0.absoluteString == "https://example.com" }, "\(links)")
        XCTAssertEqual(String(text.characters), "Call 021 555 1234 or mail ops@example.com, see https://example.com")
        XCTAssertTrue(ZinTextFieldView.linkified("").runs.allSatisfy { $0.link == nil })
    }

    // MARK: - Held values, value changes and the control

    private func held(_ id: Int32, int: Int32) -> MessageItem {
        MessageItem(id: id, key: "", type: .INT, stringValue: "", stringArrayValue: [], intValue: int,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    func testAHeldValueOfAnotherTypeShowsAsNothingInAnInput() throws {
        let template = try yellowCard(adding: [textField(9430, "Count") { $0.constraint = .numeric }])
        let count = try text(template, 9430)
        template.repopulate(mssItems: [held(9430, int: 5)])

        XCTAssertEqual(count.displayText, "5", "display text shows textForDataValue")
        XCTAssertEqual(count.editText, "", "an EditText takes only a String: dataValue is `as? AMSStringDataValue`")

        // A keystroke the digits listener refuses changes nothing: the INT stays.
        type("x", into: count)
        XCTAssertNotNil(count.passthroughItem)
        XCTAssertEqual(item(9430, in: saved(template))?.type, .INT)
        XCTAssertEqual(count.userEdits, 0, "a refused insertion tells no watcher")

        // Typing starts from empty, as Android's does, rather than after the digits.
        type("8", into: count)
        XCTAssertNil(count.passthroughItem)
        XCTAssertEqual(count.stringValue, "8")
        XCTAssertEqual(item(9430, in: saved(template))?.stringValue, "8")
    }

    func testEveryEditIsAValueChangeButACodeWriteIsNot() throws {
        let template = try yellowCard(adding: [textField(9431, "Word")])
        let word = try text(template, 9431)

        type("go", into: word)
        let afterWord = word.valueChange
        type("go ", into: word)
        XCTAssertEqual(word.storedValue, "go", "the space is stripped")
        XCTAssertNotEqual(word.valueChange, afterWord, "but it is an edit, and Android raises a value change for it")
        XCTAssertEqual(word.valueChange.edits, afterWord.edits + 1)

        let beforeCode = word.valueChange
        word.stringValue = "js"
        XCTAssertEqual(word.valueChange.edits, beforeCode.edits, "a code write is answered by its programmatic mark")
        XCTAssertNotEqual(word.valueChange, beforeCode)

        word.applyScan("s")
        XCTAssertEqual(word.valueChange.edits, beforeCode.edits + 1, "a scan raises a value change like an edit")
    }

    func testTheModelsOwnRefreshIsNeverTypingHoweverOftenItIsReported() throws {
        let template = try yellowCard(adding: [textField(9432, "Code")])
        let code = try text(template, 9432)
        code.stringValue = "  x "
        // Every view showing the field reports the refresh, not just the first.
        code.controlTextChanged(from: "", to: "  x ")
        code.controlTextChanged(from: "", to: "  x ")
        XCTAssertEqual(code.stringValue, "  x ", "a code value isn't stripped")
        XCTAssertEqual(code.userEdits, 0)

        code.stringValue = ""
        code.controlTextChanged(from: "  x ", to: "")
        code.controlTextChanged(from: "  x ", to: "")
        XCTAssertTrue(code.hasValue, "a JS '' stays a value")

        // The user's next change is typing again.
        type("y", into: code)
        XCTAssertEqual(code.stringValue, "y")
        XCTAssertEqual(code.userEdits, 1)
    }

    func testAUserEditRunsItsJSEvenWhereACodeWriteLeftAMark() throws {
        let template = try yellowCard(adding: [textField(9433, "Source"), textField(9434, "Runs")]) { pb in
            pb.jsFunctions += "\nfunction countRuns(m) { return { data: { Runs: String(Number(m.Runs || 0) + 1) } }; }"
            var a = Ams_Protos_Template.Action()
            a.type = .jsFunction
            a.jsFunctionName = "countRuns"
            var e = Ams_Protos_Template.Event()
            e.type = .valueChange
            e.sourceDataID = [9433]
            a.event = e
            pb.action.append(a)
        }
        let source = try text(template, 9433)
        let runs = try text(template, 9434)
        type("5", into: source)
        template.onJSuserEdit(dataId: 9433)
        XCTAssertEqual(runs.stringValue, "1")

        // Code rewrote the value already there, so no view reported it and
        // its mark was never answered.
        source.stringValue = "5"
        template.willWriteProgrammatically(source, newValue: "5")
        type("5 ", into: source)
        template.onJSuserEdit(dataId: 9433)
        XCTAssertEqual(runs.stringValue, "2", "the space is an edit; the stale mark doesn't swallow its JS")
        template.onJSvalue(dataId: 9433)
        XCTAssertEqual(runs.stringValue, "3", "and the mark is gone for good")
    }

    func testALinkConditionOnAHeldValueOfAnotherTypeIsNeverMet() throws {
        let template = try yellowCard(adding: [textField(9435, "Held")])
        template.repopulate(mssItems: [held(9435, int: 5)])
        for operation in [LinkCommandConditionalOperation.equal, .not_equal] {
            let cond = AMSLinkCommandConditional(type: .card, operation: operation, targetCardId: 2, targetTemplateId: nil,
                                                 targetDataId: nil, dataId: 9435, value: "5")
            XCTAssertFalse(ZinSetUp.linkConditionMet(cond, temp: template, currentCard: template.rootCard()),
                           "an INT is neither equal nor not equal (AMSLinkCommandConditional.java:52-60)")
        }
    }
}

private extension AMSTextField {
    /// Load one item the way `populateFields` does.
    @MainActor
    func repopulate(from item: MessageItem, in template: AMSTemplate) {
        rootCard?.populateFields(mssItems: [item])
    }
}
