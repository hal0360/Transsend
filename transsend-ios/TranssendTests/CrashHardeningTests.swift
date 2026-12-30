//
//  CrashHardeningTests.swift
//  TranssendTests
//
//  Values and lifetimes that used to trap: JS numbers and dates that don't
//  fit, range bounds that don't form a range, models deleted under an open
//  screen, and template graphs that never let go.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
import UniformTypeIdentifiers
@testable import Transsend

@MainActor
final class CrashHardeningTests: XCTestCase {

    // MARK: - Fixtures

    /// The Yellow Card as the device decodes it, edited first.
    private func yellowCard(_ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/1.1 Pre Start Check- Yellow Card_proto.txt")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: text, options: opts)
        edit(&pb)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    private static let gaugeId: Int32 = 9301

    /// A range field on the root card; nil leaves that bound absent.
    private func addGauge(_ pb: inout Ams_Protos_Template, min: Int32?, max: Int32?, initial: Int32 = 3, required: Bool = false) {
        var gauge = Ams_Protos_Template.RangeField()
        gauge.label = "Gauge"; gauge.externalLabel = "Gauge"
        gauge.externalID = Self.gaugeId; gauge.dataID = Self.gaugeId; gauge.order = 950
        gauge.isRequired = required
        if let min { gauge.minValue = min }
        if let max { gauge.maxValue = max }
        gauge.initialValue = initial
        let root = pb.formCards.firstIndex(where: { $0.root })!
        pb.formCards[root].rangeFields.append(gauge)
    }

    private func gauge(min: Int32?, max: Int32?, initial: Int32 = 3, required: Bool = false) throws -> (AMSTemplate, AMSRangeField) {
        let template = try yellowCard { addGauge(&$0, min: min, max: max, initial: initial, required: required) }
        let field = try XCTUnwrap(template.fieldWithDataId(Int(Self.gaugeId)) as? AMSRangeField)
        return (template, field)
    }

    /// A template whose named event `run` returns `{ data: <result> }`.
    private func scripted(_ result: String) throws -> AMSTemplate {
        try yellowCard { pb in
            addGauge(&pb, min: 0, max: 10)
            pb.jsFunctions += "\nfunction probe(m) { return { data: \(result) }; }"
            var a = Ams_Protos_Template.Action()
            a.type = .jsFunction
            a.jsFunctionName = "probe"
            var e = Ams_Protos_Template.Event()
            e.type = .named
            e.sourceEventName = "run"
            a.event = e
            pb.action.append(a)
        }
    }

    /// Put a view on screen long enough for SwiftUI to evaluate it.
    @discardableResult
    private func render<V: View>(_ view: V, zinData: ZinData, seconds: TimeInterval = 0.4) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view.environment(zinData))
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        return window
    }

    /// Take the window down and let SwiftUI finish with it. A render still
    /// queued when the test returns would outlive the test's in-memory
    /// container, and SwiftData traps on a fetch from a context whose
    /// container has gone.
    private func dismiss(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    private func inMemoryContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    // MARK: - JS numbers and dates (#0, #59, #118)

    /// JavaScriptCore delivers these as NSNumber nan/inf/1e20 and an NSDate
    /// whose interval is NaN. Each one used to reach an Int()/Int64()/Int32()
    /// conversion that traps.
    func testNonFiniteJSResultsDoNotTrap() throws {
        let template = try scripted("""
            { Gauge: parseInt(''), U_Date: new Date(undefined), MeterStart: new Date(undefined),
              Source: 1/0, JobNo1: 1e20, GPSLat: parseInt(''), metaData10: new Date(undefined) }
            """)
        let gauge = try XCTUnwrap(template.fieldWithDataId(Int(Self.gaugeId)) as? AMSRangeField)
        let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)
        let meter = try XCTUnwrap(template.fieldWithDataId(13) as? AMSTextField)
        date.longValue = 1_709_600_000_000
        template.metaWithId(127)?.stringValue = "kept"
        // The initial value its card's render puts there.
        gauge.setValue = 3

        template.onJSnamed(eventName: "run")

        XCTAssertEqual(gauge.setValue, 3, "NaN isn't an Integer; Android drops it and so does this")
        XCTAssertEqual(date.longValue, 0, "an Invalid Date clears the field (Android stores Date(0))")
        XCTAssertEqual(meter.stringValue, "", "an Invalid Date has no text form")
        // Metadata is a STRING data item: no number or Date is stored there
        // (AMSMetaData.java:26-28, AMSJsAPI.java:283-290).
        XCTAssertEqual(template.metaWithId(122)?.hasValue, false, "Infinity isn't a string")
        XCTAssertEqual(template.metaWithId(202)?.hasValue, false, "nor is 1e20")
        XCTAssertEqual(template.metaWithId(124)?.hasValue, false, "nor NaN")
        XCTAssertEqual(template.metaWithId(127)?.stringValue, "kept", "an Invalid Date leaves metadata alone")

        // Everything downstream of those values.
        for meta in template.metaData ?? [] { _ = meta.messageItem(); _ = meta.jsValue }
        let message = ZinMessage(externalId: "m", numericTemplateId: template.templateId, token: "", status: .newMessage)
        _ = message.saveItems(template: template)
        XCTAssertEqual(message.items.first { $0.id == Self.gaugeId }?.intValue, 3)
        XCTAssertNil(message.items.first { $0.id == 1 && $0.type == .DATE }, "a cleared date is not sent")
        _ = template.remoteLoadPayload()
    }

    /// Android's INT rule: only a whole number that is an Integer. Its DATE
    /// rule: only a Date (jsToJava throws on a number or string, and the
    /// catch skips it).
    func testRangeTakesOnlyWholeInt32AndDateOnlyADate() throws {
        let whole = try scripted("{ Gauge: 7, U_Date: new Date(Date.UTC(2020, 0, 2)) }")
        whole.onJSnamed(eventName: "run")
        XCTAssertEqual((whole.fieldWithDataId(Int(Self.gaugeId)) as? AMSRangeField)?.setValue, 7)
        XCTAssertEqual((whole.fieldWithDataId(1) as? AMSDateField)?.longValue, 1_577_923_200_000)

        for rejected in ["2.5", "'5'", "true", "1/0", "4294967296"] {
            let template = try scripted("{ Gauge: \(rejected) }")
            template.onJSnamed(eventName: "run")
            XCTAssertEqual((template.fieldWithDataId(Int(Self.gaugeId)) as? AMSRangeField)?.setValue, 3, rejected)
        }

        for rejected in ["1577923200000", "'1577923200000'"] {
            let template = try scripted("{ U_Date: \(rejected) }")
            let date = try XCTUnwrap(template.fieldWithDataId(1) as? AMSDateField)
            date.longValue = 42
            template.onJSnamed(eventName: "run")
            XCTAssertEqual(date.longValue, 42, rejected)
        }
    }

    func testConversionHelpers() {
        XCTAssertEqual(ZinJSON.int32(NSNumber(value: 7)), 7)
        XCTAssertEqual(ZinJSON.int32(NSNumber(value: -2_147_483_648.0)), Int32.min)
        XCTAssertNil(ZinJSON.int32(NSNumber(value: Double.nan)))
        XCTAssertNil(ZinJSON.int32(NSNumber(value: Double.infinity)))
        XCTAssertNil(ZinJSON.int32(NSNumber(value: 2.5)))
        XCTAssertNil(ZinJSON.int32(NSNumber(value: 2_147_483_648.0)))
        XCTAssertNil(ZinJSON.int32(NSNumber(value: true)))
        XCTAssertNil(ZinJSON.int32("7"))

        XCTAssertEqual(ZinJSON.epochMillis(Date(timeIntervalSince1970: 1.5)), 1500)
        XCTAssertNil(ZinJSON.epochMillis(Date(timeIntervalSince1970: .nan)))
        XCTAssertNil(ZinJSON.epochMillis(Date(timeIntervalSince1970: .infinity)))
    }

    /// `setValue` is an Int32, as Android's AMSIntDataValue: the extremes
    /// go into text, INT and remote data exactly, where a Float rounded
    /// Int32.max to 2^31 and the send swapped in the initial value.
    func testRangeValuesThatDontFitNeverTrapDownstream() throws {
        let (template, field) = try gauge(min: 0, max: 10, initial: 4)
        for extreme in [Int32.max, Int32.min, 16_777_217] {
            field.setValue = extreme
            XCTAssertEqual(ZinSetUp.stringValue(of: field, temp: template), String(extreme))
            XCTAssertEqual(field.displayValue, String(extreme))
            let message = ZinMessage(externalId: "m", numericTemplateId: 1, token: "", status: .newMessage)
            _ = message.saveItems(template: template)
            XCTAssertEqual(message.items.first { $0.id == Self.gaugeId }?.intValue, extreme, "sent as it is")
            XCTAssertEqual(template.remoteLoadPayload()[Int(Self.gaugeId)] as? Int, Int(extreme))
            XCTAssertEqual(ZinJSON.msgData(for: template, zinData: nil)["Gauge"] as? Double, Double(extreme))
        }
        field.clearStoredValue()
        XCTAssertEqual(ZinSetUp.stringValue(of: field, temp: template), "")
        field.setValue = 6
        XCTAssertEqual(ZinSetUp.stringValue(of: field, temp: template), "6")

        // Remote/default data: only an INT is a range value. One past Int32
        // is a LONG, held as it came with no value (AMSUIRangeField.kt:
        // 38-46), and sent back so.
        AMSTemplate.applyValue(Int(Int32.max) + 1, to: field, attachments: [:])
        XCTAssertFalse(field.hasValue)
        XCTAssertEqual(field.passthroughItem?.type, .LONG)
        XCTAssertEqual(field.passthroughItem?.longValue, Int64(Int32.max) + 1)
        AMSTemplate.applyValue(8, to: field, attachments: [:])
        XCTAssertEqual(field.setValue, 8)
        XCTAssertNil(field.passthroughItem)
    }

    /// `toJava` types metadata STRING (AMSMetaData.java:26-28): a string is
    /// stored, and a number — finite or not — a boolean or a Date, valid or
    /// not, leaves the value as it was (AMSJsAPI.java:283-290).
    func testMetadataFromJSTakesOnlyAString() {
        let meta = AMSMetaData(key: "Rate", dataId: 1)
        for ignored: Any in [NSNumber(value: Double.infinity), NSNumber(value: 1e20), NSNumber(value: 12),
                             NSNumber(value: true), Date(timeIntervalSince1970: .nan), Date()] {
            XCTAssertFalse(meta.set(fromJS: ignored))
        }
        XCTAssertFalse(meta.hasValue)
        XCTAssertTrue(meta.set(fromJS: "12"))
        XCTAssertEqual(meta.valueType, .STRING)
        XCTAssertEqual(meta.messageItem().stringValue, "12")
        XCTAssertFalse(meta.set(fromJS: NSNumber(value: 5_000_000_000.0)))
        XCTAssertEqual(meta.stringValue, "12")
        XCTAssertEqual(meta.valueType, .STRING)
    }

    // MARK: - Range bounds (#1, #58, #170, #204)

    func testAbsentBoundsDefaultToZeroLikeAndroid() throws {
        let (_, field) = try gauge(min: nil, max: nil)
        XCTAssertEqual(field.minValue, 0)
        XCTAssertEqual(field.maxValue, 0, "Android takes the proto default, not 5")
        XCTAssertFalse(field.hasSlidableRange)
    }

    /// min > max (given, or a lone min above the absent max), and min == max:
    /// none of these may build a Slider, and all of them must draw.
    func testUnorderedOrEmptyBoundsRenderWithoutASlider() throws {
        let zinData = ZinData()
        let cases: [(Int32, Int32?)] = [(10, 2), (10, nil), (4, 4), (0, 10)]
        for (min, max) in cases {
            let (template, field) = try gauge(min: min, max: max, required: true)
            XCTAssertEqual(field.hasSlidableRange, (max ?? 0) > min)
            let window = try render(Form { ZinRangeFieldView(rangeField: field) }, zinData: zinData)
            dismiss(window)

            // Validation judges a value only against a range the user can
            // slide back into; a slidable range still catches a stray value.
            field.setValue = 11
            template.errorMessage = ""
            field.getValidate()
            if field.hasSlidableRange {
                XCTAssertTrue(template.errorMessage.contains("Gauge"), "\(min)...\(max ?? 0)")
            } else {
                XCTAssertEqual(template.errorMessage, "", "\(min)...\(max ?? 0)")
            }
            // Showing it again leaves a value it holds alone: Android puts
            // the initial value only where there is none, and never checks
            // the bounds (AMSUIRangeField.kt:24-30).
            XCTAssertFalse(template.applyDefaultOnVisible(field))
            XCTAssertEqual(field.setValue, 11)
        }
    }

    /// A required range with no bounds (both 0, as on Android) and an
    /// initial value off that point shows no Slider, so failing validation
    /// would leave a message that can be neither fixed nor sent; Android
    /// sends the value. Showing it puts its initial value only while it has
    /// none — that is a write, and raises its value change on Android —
    /// and never again once it holds one.
    func testRangeTheUserCannotMoveNeverBlocksAndTakesItsDefaultOnce() throws {
        let (template, field) = try gauge(min: nil, max: nil, initial: 3, required: true)
        XCTAssertEqual(field.setValue, 3)
        template.errorMessage = ""
        field.getValidate()
        XCTAssertEqual(template.errorMessage, "")
        XCTAssertTrue(template.applyDefaultOnVisible(field), "no value yet: it takes its initial value")
        XCTAssertTrue(field.hasValue)
        XCTAssertFalse(template.applyDefaultOnVisible(field), "holding one, it takes nothing")

        // A slidable range whose initial value lies outside it still takes
        // that value: Android never checks a range's bounds.
        let (_, outside) = try gauge(min: 0, max: 10, initial: 12)
        XCTAssertTrue(template.applyDefaultOnVisible(outside))
        XCTAssertEqual(outside.setValue, 12)
        XCTAssertFalse(template.applyDefaultOnVisible(outside))
    }

    // MARK: - Multiple choice index (#117)

    private func multiChoice(_ template: AMSTemplate) throws -> AMSChoiceGroupField {
        try XCTUnwrap(template.getAllFields().compactMap { $0 as? AMSChoiceGroupField }.first { $0.type == .multiple })
    }

    private func withMultiChoice() throws -> AMSTemplate {
        try yellowCard { pb in
            var multi = Ams_Protos_Template.ChoiceGroupField()
            multi.label = "Multi"; multi.externalLabel = "TestMulti"
            multi.externalID = 9401; multi.dataID = 9401; multi.order = 960
            multi.type = .multiple
            multi.choices = ["A", "B", "C"]
            let root = pb.formCards.firstIndex(where: { $0.root })!
            pb.formCards[root].choiceGroupFields.append(multi)
        }
    }

    func testMultipleChoiceSelectionsAreSizedToTheChoices() throws {
        let template = try withMultiChoice()
        let multi = try multiChoice(template)
        XCTAssertEqual(multi.boolArrayVal.count, 3, "sized at init")

        let card = try XCTUnwrap(template.cards.compactMap { $0 as? AMSFormCard }.first { $0.fields.contains { $0 === multi } })
        multi.boolArrayVal = [true]
        card.clearFields()
        XCTAssertEqual(multi.boolArrayVal, [false, false, false])

        let item = MessageItem(id: 9401, key: "TestMulti", type: .INTARRAY, stringValue: "", stringArrayValue: [],
                               intValue: 0, intArrayValue: [2, 7], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        card.populateFields(mssItems: [item])
        XCTAssertEqual(multi.boolArrayVal, [false, false, true], "out-of-range indices are dropped")
    }

    /// More stored selections than choices used to index past `choices`.
    func testMultipleChoiceRendersWhenSelectionsOutnumberChoices() throws {
        let template = try withMultiChoice()
        let multi = try multiChoice(template)
        for mismatch in [[false, false, false, true, true], [true], []] {
            multi.boolArrayVal = mismatch
            dismiss(try render(Form { ZinChoiceGroupFieldView(choiceGroup: multi) }, zinData: ZinData()))
        }
    }

    // MARK: - Camera availability (#119)

    func testCaptureNeedsACamera() throws {
        let camera = UIImagePickerController.isSourceTypeAvailable(.camera)
        let types = UIImagePickerController.availableMediaTypes(for: .camera) ?? []
        XCTAssertEqual(ZinCameraView.canCapture(.photo), camera && types.contains(UTType.image.identifier))
        XCTAssertEqual(ZinCameraView.canCapture(.video), camera && types.contains(UTType.movie.identifier))

        // The backstop: presenting Capture where it can't capture must not
        // assign `.camera` (NSInvalidArgumentException). The iOS 26
        // simulator has a photo camera but no video one.
        guard let missing = [MediaFieldType.video, .photo].first(where: { !ZinCameraView.canCapture($0) }) else {
            throw XCTSkip("This device can capture both photo and video")
        }
        let media = AMSMediaField(label: "Media", fieldId: 1, dataId: 1, required: false, order: 0,
                                  validationType: .always, visibilityConfig: nil, fieldSetId: nil,
                                  externalLabel: "Media", showLabel: true, type: missing, captureMessage: nil,
                                  showCaptureButton: true, showSelectButton: true, binaryContent: nil)
        dismiss(try render(ZinCameraView(mediaField: media), zinData: ZinData()))
    }

    // MARK: - Lists replaced under an open screen (#89)

    private func list(rows: [String]) -> ZinList {
        let list = ZinList(externalId: "jobs", externalNumericId: 55, name: "Jobs", noSelectionMessage: "",
                           template: nil, identityClassType: .STRING, identityFieldId: 1, identityField: "Job",
                           serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 0)
        list.listItems = rows.map { value in
            var item = ListItem()
            item.items = [MessageItem(id: 1, key: "Job", type: .STRING, stringValue: value, stringArrayValue: [],
                                      intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])]
            return item
        }
        return list
    }

    /// `getLists` deletes every ZinList and inserts fresh ones. Screens used
    /// to hold the old model and trap on their next read of it.
    func testListScreensSurviveTheirListBeingReplaced() throws {
        let container = try inMemoryContainer()
        let context = container.mainContext
        let zinData = ZinData()
        zinData.modelContext = context
        context.insert(list(rows: ["J-100", "J-200"]))
        try context.save()
        let row = try XCTUnwrap(zinData.getListByNumeric(numericId: 55)?.listItems.first)

        let window = try render(NavigationStack {
            VStack {
                ZinListIndexView(listId: 55, listField: nil)
                ZinListDetailView(listId: 55, listItem: row, showDetail: false)
            }
        }, zinData: zinData)

        // What a sync does: replace every list, then say so.
        try context.delete(model: ZinList.self)
        context.insert(list(rows: ["J-300"]))
        try context.save()
        zinData.listsVersion += 1
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(zinData.getListByNumeric(numericId: 55)?.listItems.first?.items.first?.stringValue, "J-300")

        // And a sync that no longer carries the list at all.
        try context.delete(model: ZinList.self)
        try context.save()
        zinData.listsVersion += 1
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertNil(zinData.getListByNumeric(numericId: 55))
        dismiss(window)
    }

    // MARK: - Auto-delete under an open screen (#286)

    private var savedDefaults: [String: Any?] = [:]
    private let purgeKeys = ["AutoDelMss", "TypeOfAutoDel", "ExpiryTime", "MessageLimit", "AutoSaveMss"]

    override func setUp() async throws {
        try await super.setUp()
        savedDefaults = Dictionary(uniqueKeysWithValues: purgeKeys.map { ($0, UserDefaults.standard.object(forKey: $0)) })
    }

    override func tearDown() async throws {
        for (key, value) in savedDefaults {
            if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        try await super.tearDown()
    }

    private func completedMessage(_ id: String, in context: ModelContext) -> ZinMessage {
        let message = ZinMessage(externalId: id, numericTemplateId: 1, token: "", status: .deliveredToDevice)
        message.fullySent = true
        message.sendState = .sent
        message.completedDate = Date().addingTimeInterval(-90 * 86_400)
        context.insert(message)
        return message
    }

    func testPurgeSkipsMessagesAnOpenScreenIsShowing() async throws {
        UserDefaults.standard.set(true, forKey: "AutoDelMss")
        UserDefaults.standard.set(1, forKey: "TypeOfAutoDel")
        UserDefaults.standard.set(7, forKey: "ExpiryTime")

        let container = try inMemoryContainer()
        let context = container.mainContext
        let zinData = ZinData()
        zinData.modelContext = context
        let shown = completedMessage("shown", in: context)
        _ = completedMessage("hidden", in: context)
        try context.save()

        var claim: DisplayedMessageClaim? = DisplayedMessageClaim()
        claim?.hold(shown, in: zinData)
        claim?.hold(shown, in: zinData)   // a repeat onAppear is not a second screen
        XCTAssertTrue(zinData.isDisplayed(shown))

        zinData.purgeCompletedMessages()
        var left = try context.fetch(FetchDescriptor<ZinMessage>()).map(\.externalId)
        XCTAssertEqual(left, ["shown"], "the displayed message waits; the other goes")

        // The screen is popped: its state, and the claim, go with it.
        claim = nil
        for _ in 0..<20 where zinData.isDisplayed(shown) { await Task.yield() }
        XCTAssertFalse(zinData.isDisplayed(shown))

        zinData.purgeCompletedMessages()
        left = try context.fetch(FetchDescriptor<ZinMessage>()).map(\.externalId)
        XCTAssertEqual(left, [], "the next sweep catches it")
    }

    /// The claim rides on the detail screen's @State, so it has to survive a
    /// sub-screen pushed on top (onDisappear fires then) and go only when the
    /// screen leaves the stack. Driven through a real NavigationStack, since
    /// that lifetime is SwiftUI's, not the claim's.
    func testDetailScreenHoldsItsMessageUntilPopped() async throws {
        UserDefaults.standard.set(true, forKey: "AutoDelMss")
        UserDefaults.standard.set(1, forKey: "TypeOfAutoDel")
        UserDefaults.standard.set(7, forKey: "ExpiryTime")
        UserDefaults.standard.set(false, forKey: "AutoSaveMss")

        let container = try inMemoryContainer()
        let context = container.mainContext
        let zinData = ZinData()
        zinData.modelContext = context
        let shown = completedMessage("shown", in: context)
        try context.save()
        let template = try yellowCard()

        let window = try render(DetailHost(zinData: zinData).modelContainer(container), zinData: zinData)
        defer { dismiss(window) }
        zinData.path.append(Route.templatesDetail(template, shown))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(zinData.isDisplayed(shown), "claimed on appear")

        // A sub-screen on top is not leaving.
        zinData.path.append(Route.lists)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(zinData.isDisplayed(shown), "still claimed under a pushed screen")
        zinData.purgeCompletedMessages()
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessage>()).map(\.externalId), ["shown"])

        zinData.backToRoot()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        for _ in 0..<20 where zinData.isDisplayed(shown) { await Task.yield() }
        XCTAssertFalse(zinData.isDisplayed(shown), "released once popped")
        zinData.purgeCompletedMessages()
        XCTAssertEqual(try context.fetch(FetchDescriptor<ZinMessage>()).count, 0)
    }

    // MARK: - Template graphs are released (#203)

    private func timesheet(_ fixture: String) throws -> AMSTemplate {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(fixture)")
        let text = try String(contentsOf: url, encoding: .utf8)
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: text, options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        return try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
    }

    func testDecodedTemplateGraphIsReleased() throws {
        weak var templateProbe: AMSTemplate?
        weak var cardProbe: AMSCard?
        weak var entryProbe: AMSTemplate?
        var keptField: AMSField?
        var keptCommand: AMSCommand?

        try autoreleasepool {
            let template = try timesheet("3. Daily Timesheet_proto.txt")
            template.primeVisibilityState()
            templateProbe = template
            cardProbe = template.cards.first
            keptField = template.getAllFields().first { $0.visibilityConfig != nil } ?? template.getAllFields().first
            keptCommand = template.cards.flatMap(\.commands).first

            // An entry, as Insert New makes one, and a JS run over both.
            let card = try XCTUnwrap(template.getAllListCards().first)
            let entry = try timesheet("Timesheet Hour Entry_proto.txt")
            entry.prepareAsNewEntry(of: card.rootTemp, zinData: nil)
            card.templates.append(entry)
            entry.onJSvalue(dataId: 5)
            template.onJSlink(dataId: 91)
            entryProbe = entry
        }

        XCTAssertNil(templateProbe, "cards, fields and commands no longer hold their template")
        XCTAssertNil(cardProbe)
        XCTAssertNil(entryProbe)
        // A field or command outliving its template reads as visible rather
        // than trapping on the old force unwrap.
        XCTAssertNotNil(keptField)
        XCTAssertNil(keptField?.rootTemp)
        XCTAssertNil(keptField?.rootCard)
        XCTAssertEqual(keptField?.getVisibility(), true)
        XCTAssertEqual(keptCommand?.getVisibility() ?? true, true)
    }
}

/// The app's navigation in miniature: a stack on `zinData.path` resolving
/// the detail route to the real screen, and any other route to a stand-in.
private struct DetailHost: View {
    @Bindable var zinData: ZinData

    var body: some View {
        NavigationStack(path: $zinData.path) {
            Text("root")
                .navigationDestination(for: Route.self) { route in
                    if case .templatesDetail(let template, let message) = route {
                        ZinTemplateDetailView(template: template, message: message)
                    } else {
                        Text("sub-screen")
                    }
                }
        }
    }
}
