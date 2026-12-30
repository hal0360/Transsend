//
//  ValidationRulesTests.swift
//  TranssendTests
//
//  Validation and visibility rules against Android: text validation as
//  AMSTextField.extraIsValid and AMSIO parse it (a method kept only with
//  its inputs, no value never invalid, NumberUtils.isParsable), whether a
//  form may go decided apart from the report's text (isDataValidForForm
//  vs invalidErrorMsg), a link's validateCurrentCard, the visibility config
//  read through the proto's defaults, and rules seeing values by the type
//  Android's data map holds them in.
//

import XCTest
import UIKit
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ValidationRulesTests: XCTestCase {

    // MARK: - Builders

    private nonisolated static let rootNumericId: Int64 = 6161
    private nonisolated static let childNumericId: Int64 = 6262
    private nonisolated static let metaId: Int32 = 9700
    private nonisolated static let listMetaId: Int32 = 9701

    private var containers: [ModelContainer] = []

    private func store() throws -> ZinData {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = container.mainContext
        return zinData
    }

    private func textField(_ id: Int32, _ label: String, required: Bool = false,
                           _ edit: (inout Ams_Protos_Template.TextField) -> Void = { _ in }) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = .singleLine
        f.isRequired = required
        edit(&f)
        return f
    }

    private func formCard(_ id: Int32, _ name: String, root: Bool = false,
                          _ fields: [Ams_Protos_Template.TextField]) -> Ams_Protos_Template.FormCard {
        var card = Ams_Protos_Template.FormCard()
        card.name = name
        card.root = root
        card.externalID = id
        card.order = id
        card.textFields = fields
        return card
    }

    /// A root card "Main" holding `fields`, and two metadata entries.
    private func template(_ fields: [Ams_Protos_Template.TextField] = [],
                          _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> AMSTemplate {
        var pb = Ams_Protos_Template()
        pb.name = "Validation"
        pb.externalID = "vr-root"
        pb.externalNumericID = Self.rootNumericId
        pb.root = true
        pb.formCards = [formCard(1, "Main", root: true, fields)]
        var meta = Ams_Protos_MetaData()
        meta.dataID = Self.metaId
        meta.key = "Flag"
        var listMeta = Ams_Protos_MetaData()
        listMeta.dataID = Self.listMetaId
        listMeta.key = "Picks"
        pb.metaData = [meta, listMeta]
        edit(&pb)
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.adoptStatus(of: ZinMessage(externalId: "m-1", numericTemplateId: Self.rootNumericId, token: "", status: .newMessage))
        return template
    }

    private func listCard(_ id: Int32, _ name: String, dataId: Int32, max: Int32? = nil) -> Ams_Protos_Template.ListCard {
        var list = Ams_Protos_Template.ListCard()
        list.name = name
        list.externalLabel = name
        list.externalID = id
        list.order = id
        list.dataID = dataId
        list.childTemplateNumericID = Self.childNumericId
        list.childTemplateID = "vr-child"
        list.root = false
        list.allowAdd = true
        if let max { list.maxEntries = max }
        return list
    }

    /// An entry of `card`, with nothing required, so it is valid.
    private func addEntry(to card: AMSListCard, of root: AMSTemplate, zinData: ZinData) throws {
        var child = Ams_Protos_Template()
        child.name = "Row"
        child.externalID = "vr-child"
        child.externalNumericID = Self.childNumericId
        child.root = false
        child.formCards = [formCard(1, "Row", root: true, [textField(9990, "Qty")])]
        let entry = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: child.serializedData()))
        entry.prepareAsNewEntry(of: root, in: card, zinData: zinData)
        card.append(entry)
    }

    private func text(_ template: AMSTemplate, _ id: Int32) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(Int(id)) as? AMSTextField)
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", int: Int32 = 0,
                      ints: [Int32] = [], long: Int64 = 0) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: [], intValue: int,
                    intArrayValue: ints, floatValue: 0, doubleValue: 0, longValue: long, mapArrayValue: [])
    }

    /// Action and a rule's type are the two fields the proto requires; a
    /// template without them doesn't decode, here or on Android.
    private func visibility(_ edit: (inout Ams_Protos_Template.VisibilityConfig) -> Void) -> Ams_Protos_Template.VisibilityConfig {
        var config = Ams_Protos_Template.VisibilityConfig()
        config.action = .show
        edit(&config)
        return config
    }

    private func rule(_ type: Ams_Protos_Template.VisibilityConfig.Rule.TypeEnum,
                      _ edit: (inout Ams_Protos_Template.VisibilityConfig.Rule) -> Void) -> Ams_Protos_Template.VisibilityConfig.Rule {
        var r = Ams_Protos_Template.VisibilityConfig.Rule()
        r.type = type
        edit(&r)
        return r
    }

    private func show(_ rule: VisibilityConfigRule) -> VisibilityConfig {
        VisibilityConfig(action: .show, grouping: .or, rules: [rule], clearValueOnHide: false)
    }

    private func valueRule(_ c: ComparisonType, list: [Int32]? = nil, _ value: String = "", at dataId: Int) -> VisibilityConfig {
        if let list {
            return show(ValueVisibilityRule(comparisonType: c, valueType: .list, value: list, dataId: dataId))
        }
        return show(ValueVisibilityRule(comparisonType: c, valueType: .string, value: value, dataId: dataId))
    }

    // MARK: - A text method needs its inputs (#77, #212)

    /// AMSIO.java:564-586: RANGE only with both bounds and min <= max, REGEX
    /// with its pattern, JS with its function; otherwise no method, and a
    /// numeric field falls back to the parse check rather than rejecting
    /// every entry. The error message is read only for a method.
    func testAMethodIsKeptOnlyWithItsInputs() throws {
        let template = try template([
            textField(9701, "OnlyMax") { $0.constraint = .numeric; $0.validationMethod = .range; $0.maxValue = 10 },
            textField(9702, "Inverted") { $0.constraint = .decimal; $0.validationMethod = .range; $0.minValue = 5; $0.maxValue = 1 },
            textField(9703, "NoPattern") { $0.validationMethod = .regex; $0.errorMessage = "Bad pattern" },
            textField(9704, "NoScript") { $0.validationMethod = .js },
            textField(9705, "Scripted") { $0.validationMethod = .js; $0.jsFunction = "check" },
            textField(9706, "MessageOnly") { $0.constraint = .numeric; $0.errorMessage = "never read" },
            textField(9707, "Ranged") { $0.constraint = .decimal; $0.validationMethod = .range; $0.minValue = 1; $0.maxValue = 1 },
        ])

        let onlyMax = try text(template, 9701)
        XCTAssertEqual(onlyMax.validationMethod, .none)
        XCTAssertNil(onlyMax.maxValue, "bounds are read only for a kept RANGE")
        onlyMax.stringValue = "5"
        XCTAssertTrue(onlyMax.extraIsValid(), "the numeric parse check, not a RANGE with no minimum")
        onlyMax.stringValue = "5.5"
        XCTAssertFalse(onlyMax.extraIsValid(), "still numeric")

        let inverted = try text(template, 9702)
        XCTAssertEqual(inverted.validationMethod, .none)
        inverted.stringValue = "3"
        XCTAssertTrue(inverted.extraIsValid())

        let noPattern = try text(template, 9703)
        XCTAssertEqual(noPattern.validationMethod, .none)
        XCTAssertEqual(noPattern.errorMessage, "Bad pattern", "a method was declared, so its message is read")
        noPattern.stringValue = "anything"
        XCTAssertTrue(noPattern.extraIsValid())
        XCTAssertFalse(noPattern.hasExtraValidation)

        let noScript = try text(template, 9704)
        XCTAssertEqual(noScript.validationMethod, .none)
        noScript.stringValue = "x"
        XCTAssertTrue(noScript.extraIsValid())

        let scripted = try text(template, 9705)
        XCTAssertEqual(scripted.validationMethod, .js)
        XCTAssertTrue(scripted.extraIsValid(), "no value, nothing to reject")
        scripted.stringValue = "x"
        XCTAssertFalse(scripted.extraIsValid(), "Android never runs the JS: any value fails")

        let messageOnly = try text(template, 9706)
        XCTAssertNil(messageOnly.errorMessage, "no method, no message")
        XCTAssertEqual(messageOnly.invalidMessage, "Invalid value for MessageOnly.")

        let ranged = try text(template, 9707)
        XCTAssertEqual(ranged.validationMethod, .range, "min == max is a range")
        ranged.stringValue = "1"
        XCTAssertTrue(ranged.extraIsValid())
        ranged.stringValue = "1.5"
        XCTAssertFalse(ranged.extraIsValid())
    }

    // MARK: - No value is never invalid (#76, #192)

    /// An optional field with a RANGE, REGEX or JS method, left empty, lets
    /// the message go: Android's value is null there. A "" JS stored is a
    /// value, and is judged.
    func testAnOptionalValidatedFieldLeftEmptyDoesNotBlockSend() throws {
        let template = try template([
            textField(9711, "Code") { $0.validationMethod = .regex; $0.regexValidation = "[A-Z]{3}"; $0.errorMessage = "Three capitals" },
            textField(9712, "Weight") { $0.constraint = .decimal; $0.validationMethod = .range; $0.minValue = 1; $0.maxValue = 9 },
            textField(9713, "Check") { $0.validationMethod = .js; $0.jsFunction = "check" },
        ])
        XCTAssertTrue(template.isDataValid())
        XCTAssertNil(ZinMessageSend.sendValidation(form: template, zinData: nil))

        try text(template, 9711).stringValue = ""
        XCTAssertFalse(template.isDataValid(), "a stored \"\" is matched against the pattern")
        XCTAssertEqual(ZinMessageSend.sendValidation(form: template, zinData: nil), "Main:\n\nThree capitals\n\n")
    }

    // MARK: - The parse check is NumberUtils.isParsable (#78)

    /// commons-lang3 3.13, checked against the jar, and 3.20.0 (the pinned
    /// version) by its source: no trailing ".", "+", exponent, hex, NaN or
    /// Infinity; any BMP decimal digit.
    func testIsParsableMatchesCommonsLang() {
        let parsable = ["5", ".5", "-5", "-.5", "12.50", "\u{0663}", "12\u{0663}"]
        let rejected = ["", "5.", ".", "-", "--5", "+5", "1e5", "0x10", "NaN", "Infinity", "5.5.5", " 5", "5 ", "1.0d", "\u{1D7CE}"]
        for s in parsable { XCTAssertTrue(AMSTextField.isParsable(s), s) }
        for s in rejected { XCTAssertFalse(AMSTextField.isParsable(s), s) }
    }

    func testTheNumericFallbackRejectsWhatAndroidRejects() throws {
        let template = try template([
            textField(9721, "Decimal") { $0.constraint = .decimal },
            textField(9722, "Loose") { $0.constraint = .decimal; $0.strict = false },
            textField(9723, "Whole") { $0.constraint = .numeric },
        ])
        let decimal = try text(template, 9721)
        for s in ["5.", "1e5", "+5", "0x10", "nan", "inf", "."] {
            decimal.stringValue = s
            XCTAssertFalse(decimal.extraIsValid(), s)
        }
        for s in ["5", "5.25", "-.5", " 7 "] {
            decimal.stringValue = s
            XCTAssertTrue(decimal.extraIsValid(), s)
        }
        let loose = try text(template, 9722)
        loose.stringValue = "."
        XCTAssertTrue(loose.extraIsValid(), "a non-strict decimal takes a lone point")
        loose.stringValue = "5."
        XCTAssertFalse(loose.extraIsValid(), "but not a trailing one")

        let whole = try text(template, 9723)
        whole.stringValue = "-5"
        XCTAssertTrue(whole.extraIsValid())
        whole.stringValue = "5.0"
        XCTAssertFalse(whole.extraIsValid())
        XCTAssertEqual(whole.invalidMessage, "Invalid value for Whole.")
    }

    /// RANGE parses as Java's `Double.parseDouble`, which is lenient where
    /// isParsable isn't — exponents, suffixes, surrounding spaces — and
    /// stricter than Swift's parse — no "inf", "nan" or bare hex.
    func testRangeParsesAsJavaDouble() throws {
        XCTAssertEqual(AMSTextField.javaDouble("5."), 5)
        XCTAssertEqual(AMSTextField.javaDouble(" 1e1 "), 10)
        XCTAssertEqual(AMSTextField.javaDouble("+.5e-3F"), 0.0005)
        XCTAssertEqual(AMSTextField.javaDouble("1.0d"), 1)
        XCTAssertEqual(AMSTextField.javaDouble("0x1.8p1"), 3)
        XCTAssertEqual(AMSTextField.javaDouble("-Infinity"), -.infinity)
        XCTAssertTrue(AMSTextField.javaDouble("NaN")?.isNaN ?? false)
        for s in ["", "0x10", "inf", "nan", "1e", "NaNd", "5.5.5", "\u{0663}"] {
            XCTAssertNil(AMSTextField.javaDouble(s), s)
        }

        let template = try template([
            textField(9731, "Weight") { $0.constraint = .decimal; $0.validationMethod = .range; $0.minValue = 1; $0.maxValue = 20 }
        ])
        let weight = try text(template, 9731)
        for s in ["1e1", "5d", " 5 ", "20"] {
            weight.stringValue = s
            XCTAssertTrue(weight.extraIsValid(), s)
        }
        for s in ["0x10", "inf", "NaN", "21", "abc"] {
            weight.stringValue = s
            XCTAssertFalse(weight.extraIsValid(), s)
        }
    }

    // MARK: - The field's own message (#79)

    /// errorMessageForFields (AMSUI.kt:626-634): the field's message, a
    /// blank one included, and nothing but the line's end for a field with
    /// none. The stock numeric message names the template's label, not the
    /// dynamic one.
    func testTheReportUsesOnlyTheFieldsOwnMessage() throws {
        let template = try template([
            textField(9741, "Code") { $0.validationMethod = .regex; $0.regexValidation = "[A-Z]{3}" },
            textField(9742, "Blank") { $0.validationMethod = .regex; $0.regexValidation = "[0-9]"; $0.errorMessage = "" },
            textField(9743, "Count") { $0.constraint = .numeric; $0.isDynamic = true; $0.labelDataID = Self.metaId; $0.valueDataID = 9743 },
        ])
        try text(template, 9741).stringValue = "abcd"
        XCTAssertEqual(template.validationErrors(), "Main:\n\n\n\n", "no invented message")

        try text(template, 9741).stringValue = "ABC"
        try text(template, 9742).stringValue = "x"
        XCTAssertEqual(template.validationErrors(), "Main:\n\n\n\n", "a blank message is still the message")

        try text(template, 9742).stringValue = "1"
        template.metaWithId(Int(Self.metaId))?.stringValue = "Renamed"
        try text(template, 9743).stringValue = "1.5"
        XCTAssertEqual(template.validationErrors(), "Main:\n\nInvalid value for Count.\n\n")
    }

    // MARK: - Validity apart from the text; list-card lines (#193, #163, #164)

    /// Only the first invalid list card is named, in card order; any card
    /// with a maximum puts a blank line in, and every card over its maximum
    /// has its own line.
    func testTheReportNamesTheFirstInvalidListCardAndTheMaximums() throws {
        let zinData = try store()
        let template = try template { pb in
            pb.listCards = [self.listCard(2, "Loads", dataId: 50, max: 1),
                            self.listCard(3, "Stops", dataId: 51, max: 2),
                            self.listCard(4, "Notes", dataId: 52)]
        }
        let cards = template.getAllListCards()
        XCTAssertEqual(cards.map(\.name), ["Loads", "Stops", "Notes"])
        for _ in 0..<2 { try addEntry(to: cards[0], of: template, zinData: zinData) }
        for _ in 0..<3 { try addEntry(to: cards[1], of: template, zinData: zinData) }

        XCTAssertFalse(template.isDataValid(zinData: zinData))
        XCTAssertEqual(template.validationErrors(zinData: zinData),
                       "Invalid values exists in Loads.\n\nLoads allows at most 1 entry.\nStops allows at most 2 entries.\n")
        XCTAssertEqual(ZinMessageSend.sendValidation(form: template, zinData: zinData),
                       "Invalid values exists in Loads.\n\nLoads allows at most 1 entry.\nStops allows at most 2 entries.\n")
    }

    /// The max-entries block's blank line is there for a form that passes,
    /// so the text can't decide validity: the message goes.
    func testAFormWithAMaximumItKeepsToStillGoes() throws {
        let zinData = try store()
        let template = try template { pb in pb.listCards = [self.listCard(2, "Loads", dataId: 50, max: 2)] }
        try addEntry(to: try XCTUnwrap(template.getAllListCards().first), of: template, zinData: zinData)

        XCTAssertEqual(template.validationErrors(zinData: zinData), "\n", "Android's stray line")
        XCTAssertTrue(template.isDataValid(zinData: zinData))
        XCTAssertNil(ZinMessageSend.sendValidation(form: template, zinData: zinData))
        let setValue = AMSSetValueCommand(label: "Go", order: 0, showAsButton: true, visibilityConfig: nil,
                                          dataId: 9990, value: "x", sendFullMessage: false, validateOnSend: true)
        XCTAssertEqual(ZinMessageSend.setValue(setValue, form: template, message: nil, location: nil, zinData: zinData), .stayed)
    }

    // MARK: - A link's validateCurrentCard (#41, #190)

    /// processLinkCommand: a form card's own fields, hidden VALIDATION_ALWAYS
    /// ones included, and every list card; another card's fields don't
    /// count, and a link on a list card isn't checked at all.
    func testALinkChecksItsOwnFormCardAndTheListCards() throws {
        let zinData = try store()
        let template = try template([
            textField(9751, "Hidden", required: true) { f in
                f.validationType = .always
                // AND with no rules holds, so HIDE hides.
                f.visibility = self.visibility { $0.action = .hide; $0.grouping = .and }
            }
        ]) { pb in
            pb.formCards.append(self.formCard(5, "Second", [self.textField(9752, "Later", required: true)]))
            pb.listCards = [self.listCard(2, "Loads", dataId: 50, max: 1)]
        }
        let main = try XCTUnwrap(template.cards.first { $0.name == "Main" } as? AMSFormCard)
        let second = try XCTUnwrap(template.cards.first { $0.name == "Second" } as? AMSFormCard)
        let loads = try XCTUnwrap(template.getAllListCards().first)
        XCTAssertFalse(try text(template, 9751).getVisibility())

        XCTAssertEqual(ZinMessageSend.linkValidation(from: main, form: template, zinData: zinData),
                       "Main:\n\nPlease enter a value for Hidden.\n\n\n",
                       "the hidden ALWAYS field counts; the other card's doesn't")
        XCTAssertNil(ZinMessageSend.linkValidation(from: loads, form: template, zinData: zinData), "a list card passes")
        XCTAssertNil(ZinMessageSend.linkValidation(from: nil, form: template, zinData: zinData))

        try text(template, 9751).stringValue = "here"
        XCTAssertNil(ZinMessageSend.linkValidation(from: main, form: template, zinData: zinData))
        XCTAssertNotNil(ZinMessageSend.linkValidation(from: second, form: template, zinData: zinData))

        for _ in 0..<2 { try addEntry(to: loads, of: template, zinData: zinData) }
        XCTAssertEqual(ZinMessageSend.linkValidation(from: main, form: template, zinData: zinData),
                       "Invalid values exists in Loads.\n\nLoads allows at most 1 entry.\n",
                       "an invalid list card stops the link")
    }

    // MARK: - The visibility config through the proto's defaults (#200, #214, #215)

    func testTheVisibilityConfigReadsTheProtosDefaults() throws {
        let template = try template([
            textField(9761, "Defaults") { f in
                f.visibility = self.visibility { v in
                    v.rule = [
                        self.rule(.status) { $0.status = .new },
                        self.rule(.value) { $0.dataID = Self.metaId; $0.stringValue = "X" },   // IS, STRING
                        self.rule(.value) { $0.dataID = Self.metaId; $0.comparison = .hasValue },
                        self.rule(.value) { $0.dataID = Self.listMetaId; $0.valueType = .intList; $0.intListValue = [1] },
                        self.rule(.value) { $0.stringValue = "no dataId" },
                        self.rule(.status) { _ in },
                    ]
                }
            },
        ])
        let config = try XCTUnwrap(try text(template, 9761).visibilityConfig)
        XCTAssertEqual(config.action, .show)
        XCTAssertEqual(config.grouping, .or, "OR is the proto's default grouping")
        XCTAssertEqual(config.rules.count, 4, "only the rule with no dataId and the one with no status are dropped")

        let status = try XCTUnwrap(config.rules[0] as? StatusVisibilityRule)
        XCTAssertEqual(status.statusType, .new)
        let plain = try XCTUnwrap(config.rules[1] as? ValueVisibilityRule)
        XCTAssertEqual(plain.comparisonType, .is)
        XCTAssertEqual(plain.valueType, .string)
        XCTAssertEqual(plain.value as? String, "X")
        let has = try XCTUnwrap(config.rules[2] as? ValueVisibilityRule)
        XCTAssertEqual(has.comparisonType, .has)
        XCTAssertEqual(has.value as? String, "", "the rule's own empty value")
        let list = try XCTUnwrap(config.rules[3] as? ValueVisibilityRule)
        XCTAssertEqual(list.valueType, .list)
        XCTAssertEqual(list.value as? [Int32], [1])
    }

    /// Two rules, one true: shown under the default OR, hidden under AND.
    func testAnUngroupedConfigIsAnyOfItsRules() throws {
        func config(_ grouping: Ams_Protos_Template.VisibilityConfig.Grouping?) -> Ams_Protos_Template.VisibilityConfig {
            visibility { v in
                if let grouping { v.grouping = grouping }
                v.rule = [self.rule(.value) { $0.dataID = Self.metaId; $0.stringValue = "A" },
                          self.rule(.value) { $0.dataID = Self.metaId; $0.stringValue = "B" }]
            }
        }
        let template = try template([
            textField(9762, "Ungrouped") { $0.visibility = config(nil) },
            textField(9763, "All") { $0.visibility = config(.and) },
        ])
        template.metaWithId(Int(Self.metaId))?.stringValue = "A"
        XCTAssertTrue(try text(template, 9762).getVisibility())
        XCTAssertFalse(try text(template, 9763).getVisibility())
    }

    /// StatusVisibilityRule compares the status alone: IS_NOT NEW on a new
    /// message holds, as IS NEW does.
    func testAStatusRuleIgnoresItsComparison() throws {
        let template = try template([
            textField(9764, "NotNew") { f in
                f.visibility = self.visibility { v in
                    v.rule = [self.rule(.status) { $0.status = .new; $0.comparison = .isNot }]
                }
            },
        ])
        XCTAssertEqual(template.androidStatus, .new)
        XCTAssertTrue(try text(template, 9764).getVisibility())

        let sent = ZinMessage(externalId: "s", numericTemplateId: Self.rootNumericId, token: "t", status: .deliveredToDevice)
        sent.fullySent = true
        sent.sendState = .sent
        template.adoptStatus(of: sent)
        XCTAssertFalse(try text(template, 9764).getVisibility())
    }

    // MARK: - Rules see typed values (#201, #133)

    /// A date, a range and a photo captured here are values of types no rule
    /// reads: "has value" never passes for them, on Android and here — a
    /// limitation copied on purpose. Unset, they are no value at all.
    func testDatesRangesAndCapturedMediaAreNoValueARuleReads() throws {
        let template = try template { pb in
            var date = Ams_Protos_Template.DateField()
            date.label = "When"; date.externalLabel = "When"; date.externalID = 9771; date.dataID = 9771
            date.order = 20; date.dateType = .dateTime
            var range = Ams_Protos_Template.RangeField()
            range.label = "Load"; range.externalLabel = "Load"; range.externalID = 9772; range.dataID = 9772
            range.order = 21; range.minValue = 0; range.maxValue = 10; range.initialValue = 1
            var photo = Ams_Protos_Template.MediaField()
            photo.label = "Photo"; photo.externalLabel = "Photo"; photo.externalID = 9773; photo.dataID = 9773
            photo.order = 22; photo.type = .image
            pb.formCards[0].dateFields = [date]
            pb.formCards[0].rangeFields = [range]
            pb.formCards[0].mediaFields = [photo]
        }
        for id in [9771, 9772, 9773] {
            guard case .missing = ZinSetUp.ruleValue(at: id, temp: template) else { return XCTFail("\(id) unset") }
            XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.doesNotHave, at: id), temp: template))
        }

        try XCTUnwrap(template.fieldWithDataId(9771) as? AMSDateField).longValue = 1_700_000_000_000
        try XCTUnwrap(template.fieldWithDataId(9772) as? AMSRangeField).setValue = 4
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
        try XCTUnwrap(template.fieldWithDataId(9773) as? AMSMediaField).capture(image: image)
        for id in [9771, 9772, 9773] {
            guard case .other = ZinSetUp.ruleValue(at: id, temp: template) else { return XCTFail("\(id) set") }
            XCTAssertFalse(ZinSetUp.getVisibility(vConfig: valueRule(.has, at: id), temp: template), "\(id): has value")
            XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.doesNotHave, at: id), temp: template))
            XCTAssertFalse(ZinSetUp.getVisibility(vConfig: valueRule(.is, "4", at: id), temp: template))
            XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.isNot, "4", at: id), temp: template))
            XCTAssertFalse(ZinSetUp.getVisibility(vConfig: valueRule(.contains, at: id), temp: template))
        }
    }

    /// A received message's photo is the STRING uuid Android's download
    /// leaves: it has a value.
    func testAReceivedPhotoIsItsUuid() throws {
        let zinData = try store()
        let template = try template { pb in
            var photo = Ams_Protos_Template.MediaField()
            photo.label = "Photo"; photo.externalLabel = "Photo"; photo.externalID = 9774; photo.dataID = 9774
            photo.order = 22; photo.type = .image
            pb.formCards[0].mediaFields = [photo]
        }
        let received = ZinMessage(externalId: "r", numericTemplateId: Self.rootNumericId, token: "t", status: .newMessage)
        received.incoming = true
        received.items = [item(9774, .STRING, string: "img-uuid")]
        _ = template.load(received, zinData: zinData)
        XCTAssertEqual(template.androidStatus, .in)
        guard case .string("img-uuid") = ZinSetUp.ruleValue(at: 9774, temp: template) else {
            return XCTFail("a received photo is its STRING uuid")
        }
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.has, at: 9774), temp: template))
    }

    /// A choice group's IS compares the selection in order, as Trove's list
    /// equality does; metadata is judged by its type.
    func testListsCompareInOrderAndMetadataByType() throws {
        let template = try template { pb in
            var choice = Ams_Protos_Template.ChoiceGroupField()
            choice.label = "Pick"; choice.externalLabel = "Pick"; choice.externalID = 9775; choice.dataID = 9775
            choice.order = 23; choice.type = .multiple; choice.choices = ["A", "B", "C"]
            pb.formCards[0].choiceGroupFields = [choice]
        }
        let choice = try XCTUnwrap(template.fieldWithDataId(9775) as? AMSChoiceGroupField)
        choice.select([0, 2], choiceCount: 3)
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.is, list: [0, 2], at: 9775), temp: template))
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: valueRule(.is, list: [2, 0], at: 9775), temp: template), "ordered")
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.isNot, list: [2, 0], at: 9775), temp: template))
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.contains, list: [2], at: 9775), temp: template))

        template.popolateMeta(mssItems: [item(Self.metaId, .INT, int: 7)])
        guard case .other = ZinSetUp.ruleValue(at: Int(Self.metaId), temp: template) else { return XCTFail("INT metadata") }
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: valueRule(.is, "7", at: Int(Self.metaId)), temp: template))
        template.metaWithId(Int(Self.metaId))?.set(fromJS: "7")
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.is, "7", at: Int(Self.metaId)), temp: template))
        // An empty rule value is in any non-blank value (containsIgnoreCase).
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.contains, "", at: Int(Self.metaId)), temp: template))
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: valueRule(.doesNotContain, "", at: Int(Self.metaId)), temp: template))
    }

    /// Field.isRequired, AMSUI `_isEditable` and realLabel read the dynamic
    /// id as the rules do: any STRING decides, "" included, and a value of
    /// another type leaves the template's required and label but locks the
    /// field.
    func testDynamicAttributesReadTheTypedValue() throws {
        let template = try template([
            textField(9781, "Static", required: true) { f in
                f.isDynamic = true
                f.valueDataID = 9781
                f.labelDataID = Self.metaId
                f.requiredDataID = Self.metaId
                f.editableDataID = Self.metaId
            },
        ])
        let field = try text(template, 9781)
        XCTAssertEqual(field.displayLabel(in: template), "Static")
        XCTAssertTrue(field.isRequired(in: template))
        XCTAssertTrue(field.isEditable(in: template))

        template.metaWithId(Int(Self.metaId))?.set(fromJS: "")
        XCTAssertEqual(field.displayLabel(in: template), "", "an empty STRING is the label")
        XCTAssertFalse(field.isRequired(in: template), "\"\" isn't \"true\"")
        XCTAssertFalse(field.isEditable(in: template))

        template.metaWithId(Int(Self.metaId))?.set(fromJS: "True")
        XCTAssertTrue(field.isRequired(in: template))
        XCTAssertTrue(field.isEditable(in: template))

        template.popolateMeta(mssItems: [item(Self.metaId, .INT, int: 1)])
        XCTAssertEqual(field.displayLabel(in: template), "Static")
        XCTAssertTrue(field.isRequired(in: template), "the template's flag")
        XCTAssertFalse(field.isEditable(in: template), "a value that isn't a STRING locks it")
    }

    // MARK: - Review: edges checked against Android

    /// Field.validateField (Field.java:172-191): a field that isn't required
    /// is checked for its extra validation whether it shows or not, so a
    /// hidden optional numeric field holding text stops the send and a link
    /// on its card. A hidden IF_VISIBLE required field doesn't count.
    func testAHiddenOptionalNumericFieldStillCounts() throws {
        let hidden = { (f: inout Ams_Protos_Template.TextField) in
            f.validationType = .ifVisible
            f.visibility = self.visibility { $0.action = .hide; $0.grouping = .and }
        }
        let template = try template([
            textField(9791, "Qty") { f in hidden(&f); f.constraint = .numeric },
            textField(9792, "Note", required: true) { f in hidden(&f) },
        ])
        let main = try XCTUnwrap(template.cards.first as? AMSFormCard)
        XCTAssertFalse(try text(template, 9791).getVisibility())
        XCTAssertTrue(template.isDataValid(), "hidden and empty: nothing to judge")

        try text(template, 9791).stringValue = "abc"
        XCTAssertFalse(template.isDataValid())
        XCTAssertEqual(template.validationErrors(), "Main:\n\nInvalid value for Qty.\n\n")
        XCTAssertEqual(ZinMessageSend.linkValidation(from: main, form: template, zinData: nil),
                       "Main:\n\nInvalid value for Qty.\n\n")
    }

    /// AMSIO.java:564-586 reads the error message for any declared method,
    /// kept or not: a RANGE dropped for its inverted bounds still names the
    /// numeric field's failure in the template's words.
    func testADroppedMethodKeepsItsMessage() throws {
        let template = try template([
            textField(9793, "Hours") { f in
                f.constraint = .numeric
                f.validationMethod = .range
                f.minValue = 8
                f.maxValue = 4
                f.errorMessage = "Whole hours only"
            },
        ])
        let hours = try text(template, 9793)
        XCTAssertEqual(hours.validationMethod, .none)
        XCTAssertNil(hours.minValue)
        hours.stringValue = "12"
        XCTAssertTrue(hours.extraIsValid(), "no range left to be outside of")
        hours.stringValue = "1.5"
        XCTAssertEqual(template.validationErrors(), "Main:\n\nWhole hours only\n\n")
    }

    /// A remote load's list replaces the fields' own required flags
    /// (CardManager.java:494-507): a listed field is required even hidden, and
    /// named in the report even though that checks only what shows; a field
    /// the template requires but the list leaves out isn't required.
    func testARemoteLoadRequiresOnlyItsListedFields() throws {
        let template = try template([
            textField(9794, "Rego") { f in
                f.validationType = .ifVisible
                f.visibility = self.visibility { $0.action = .hide; $0.grouping = .and }
            },
            textField(9795, "Driver", required: true),
        ])
        XCTAssertFalse(template.isDataValid(requiredDataIds: [9794]))
        XCTAssertEqual(template.validationErrors(checkOnlyIfVisible: true, requiredDataIds: [9794]),
                       "Main:\n\nPlease enter a value for Rego.\n\n")
        try text(template, 9794).stringValue = "ABC123"
        XCTAssertTrue(template.isDataValid(requiredDataIds: [9794]), "Driver isn't listed")
        XCTAssertFalse(template.isDataValid(), "but a Send still needs it")
    }

    /// DownloadMessagesAction.java:268-291 turns a received signature whose
    /// bytes came with the message into an attachment, which no rule reads;
    /// a received photo stays its STRING uuid.
    func testAReceivedSignatureWithItsBytesIsNoValueARuleReads() throws {
        let zinData = try store()
        let template = try template { pb in
            var signature = Ams_Protos_Template.MediaField()
            signature.label = "Sign"; signature.externalLabel = "Sign"; signature.externalID = 9796; signature.dataID = 9796
            signature.order = 24; signature.type = .signature
            pb.formCards[0].mediaFields = [signature]
        }
        let png = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { _ in })
        let received = ZinMessage(externalId: "rs", numericTemplateId: Self.rootNumericId, token: "t", status: .newMessage)
        received.incoming = true
        received.items = [item(9796, .STRING, string: "sig-uuid")]
        received.storedAttachments = [StoredAttachment(externalId: "sig-uuid", type: .signature, mimeType: "image/png", data: png, inline: true)]
        _ = template.load(received, zinData: zinData)
        XCTAssertEqual(template.androidStatus, .in)
        XCTAssertNotNil(try XCTUnwrap(template.fieldWithDataId(9796) as? AMSMediaField).capturedImage, "the bytes are shown")
        guard case .other = ZinSetUp.ruleValue(at: 9796, temp: template) else {
            return XCTFail("a received signature with its bytes is an attachment")
        }
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: valueRule(.has, at: 9796), temp: template))
    }

    /// A reply copies the received message's data map as it is
    /// (CardManager.java:92-119), so its photo is still the STRING uuid
    /// while it is being made. A resend's, or a sent message's, is a photo
    /// taken here: an attachment.
    func testAReplysCopiedPhotoIsStillItsUuid() throws {
        let zinData = try store()
        func opened(_ edit: (ZinMessage) -> Void) throws -> AMSTemplate {
            let template = try self.template { pb in
                var photo = Ams_Protos_Template.MediaField()
                photo.label = "Photo"; photo.externalLabel = "Photo"; photo.externalID = 9774; photo.dataID = 9774
                photo.order = 22; photo.type = .image
                pb.formCards[0].mediaFields = [photo]
            }
            let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: Self.rootNumericId, token: "t", status: .newMessage)
            message.items = [item(9774, .STRING, string: "img-uuid")]
            edit(message)
            _ = template.load(message, zinData: zinData)
            return template
        }

        let reply = try opened { $0.replyToId = "original" }
        guard case .string("img-uuid") = ZinSetUp.ruleValue(at: 9774, temp: reply) else {
            return XCTFail("a reply's copy of a received photo is its STRING uuid")
        }
        XCTAssertTrue(ZinSetUp.getVisibility(vConfig: valueRule(.has, at: 9774), temp: reply))

        let resend = try opened { $0.replyToId = "original"; $0.resendOfId = "sent-reply"; $0.wasResent = true }
        guard case .other = ZinSetUp.ruleValue(at: 9774, temp: resend) else { return XCTFail("a resend's photo") }

        let sent = try opened { $0.fullySent = true; $0.sendState = .sent }
        XCTAssertEqual(sent.androidStatus, .sent)
        guard case .other = ZinSetUp.ruleValue(at: 9774, temp: sent) else { return XCTFail("a sent message's photo") }
        XCTAssertFalse(ZinSetUp.getVisibility(vConfig: valueRule(.has, at: 9774), temp: sent))
    }

    /// `_isEditable` (AMSUI.kt:191-196) reads the editable id `as?
    /// AMSStringDataValue`: a choice group's INT_LIST there locks the field.
    func testAChoiceAtTheEditableIdLocksTheField() throws {
        let template = try template([
            textField(9797, "Gated") { f in
                f.isDynamic = true
                f.valueDataID = 9797
                f.editableDataID = 9798
            },
        ]) { pb in
            var choice = Ams_Protos_Template.ChoiceGroupField()
            choice.label = "Allow"; choice.externalLabel = "Allow"; choice.externalID = 9798; choice.dataID = 9798
            choice.order = 25; choice.type = .exclusive; choice.choices = ["true", "false"]
            pb.formCards[0].choiceGroupFields = [choice]
        }
        let gated = try text(template, 9797)
        XCTAssertTrue(gated.isEditable(in: template), "nothing at the id yet")
        try XCTUnwrap(template.fieldWithDataId(9798) as? AMSChoiceGroupField).select([0], choiceCount: 2)
        XCTAssertFalse(gated.isEditable(in: template), "an INT_LIST is no STRING \"true\"")
    }
}
