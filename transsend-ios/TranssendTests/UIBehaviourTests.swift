//
//  UIBehaviourTests.swift
//  TranssendTests
//
//  Screen behaviour against Android's: the keyboard's Next through a whole
//  screen (FocusFinder's forward search), a UPC-A's scanned value, a list
//  field whose list is missing, held tab titles, a sub-form's return, a
//  user's pick after an unanswered code write, an inline entry left off
//  screen by a pushed screen, the chooser's row order, list cards' search
//  and sort across a stop, the call command and a remote load's failures.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
import AVFoundation
@testable import Transsend

@MainActor
final class UIBehaviourTests: XCTestCase {

    private static let parentId: Int64 = 9601
    private static let childId: Int64 = 9602
    private static let codesListId: Int64 = 9611
    private static let tallyId: Int32 = 9990
    private static let flagId: Int32 = 9991

    private var containers: [ModelContainer] = []

    // MARK: - Builders

    private func text(_ id: Int32, _ label: String) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = .singleLine
        f.showLabel = true
        return f
    }

    private func rootCard(_ name: String, _ texts: [Ams_Protos_Template.TextField]) -> Ams_Protos_Template.FormCard {
        var c = Ams_Protos_Template.FormCard()
        c.name = name
        c.root = true
        c.externalID = 1
        c.order = 1
        c.textFields = texts
        return c
    }

    private func proto(_ name: String, id: Int64, root: Bool, card: Ams_Protos_Template.FormCard) -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = name
        pb.externalID = "g4-\(id)"
        pb.externalNumericID = id
        pb.root = root
        pb.formCards = [card]
        var tally = Ams_Protos_MetaData()
        tally.dataID = Self.tallyId
        tally.key = "Tally"
        pb.metaData.append(tally)
        return pb
    }

    /// The child every entry is: X (11) and Y (12).
    private func childProto() -> Ams_Protos_Template {
        proto("Child", id: Self.childId, root: false, card: rootCard("Child", [text(11, "X"), text(12, "Y")]))
    }

    /// The parent: A (1), then its list card (3) — embedded at 2 when
    /// `embedded`, else a card of its own — then B (4).
    private func parentProto(embedded: Bool, allowEdit: Bool = true) -> Ams_Protos_Template {
        var card = rootCard("Parent", [text(1, "A"), text(4, "B")])
        var lc = Ams_Protos_Template.ListCard()
        lc.name = "Rows"
        lc.externalLabel = "Rows"
        lc.externalID = 3
        lc.order = 3
        lc.dataID = 30
        lc.root = false
        lc.childTemplateNumericID = Self.childId
        lc.childTemplateID = "g4-\(Self.childId)"
        lc.embedable = embedded
        lc.allowEdit = allowEdit
        if embedded {
            var field = Ams_Protos_Template.EmbeddedListCardField()
            field.label = "Rows"
            field.externalLabel = "Rows"
            field.externalID = 30
            field.dataID = 30
            field.order = 2
            field.listCardID = 3
            field.showLabel = true
            card.embeddedListCardFields = [field]
        }
        var pb = proto("Parent", id: Self.parentId, root: true, card: card)
        pb.listCards = [lc]
        return pb
    }

    private func store(_ pbs: [Ams_Protos_Template],
                       lists: [(Ams_Protos_List, [Ams_Protos_Data])] = []) throws -> (ZinData, ModelContainer) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        for pb in pbs {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        if !lists.isEmpty {
            var res = Ams_Protos_ListDownloadResponse()
            res.lists = lists.map(\.0)
            res.items = lists.map { list, rows in
                var items = Ams_Protos_ListItems()
                items.listID = list.externalID
                items.items = rows
                return items
            }
            XCTAssertNil(zinData.storeLists(res))
        }
        return (zinData, container)
    }

    /// The parent with `count` entries added to its list card.
    private func parentWithEntries(embedded: Bool, allowEdit: Bool = true, count: Int = 2) throws
        -> (ZinData, ModelContainer, AMSTemplate, AMSListCard, [AMSTemplate]) {
        let (zinData, container) = try store([parentProto(embedded: embedded, allowEdit: allowEdit), childProto()])
        let parent = try XCTUnwrap(zinData.templateFor(numericId: Self.parentId))
        parent.adoptStatus(of: nil)
        let card = try XCTUnwrap(parent.getAllListCards().first)
        let entries: [AMSTemplate] = try (0..<count).map { _ in
            guard case .added(let entry, _) = card.addEntry(zinData: zinData) else { throw XCTSkip("nothing added") }
            return entry
        }
        return (zinData, container, parent, card, entries)
    }

    private func textField(_ template: AMSTemplate, _ id: Int) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(id) as? AMSTextField)
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", int: Int32 = 0) -> MessageItem {
        MessageItem(id: id, key: "k\(id)", type: type, stringValue: string, stringArrayValue: [], intValue: int,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
    }

    private func listItem(_ items: MessageItem...) -> ListItem {
        var row = ListItem()
        row.items = items
        return row
    }

    // MARK: - Keyboard Next (F13)

    /// From A, Next runs through the embedded card's entries in order, each
    /// entry's X then Y, then on to B, as Android's forward focus search
    /// does through the form's container; nothing follows B.
    func testNextRunsThroughEmbeddedEntriesAndOnToTheForm() throws {
        let (_, _, parent, _, entries) = try parentWithEntries(embedded: true)
        let root = try XCTUnwrap(parent.rootCard() as? AMSFormCard)
        let a = try textField(parent, 1), b = try textField(parent, 4)
        let x1 = try textField(entries[0], 11), y1 = try textField(entries[0], 12)
        let x2 = try textField(entries[1], 11), y2 = try textField(entries[1], 12)
        let order = ZinFocusOrder.form(root)
        XCTAssertEqual(order.map(ObjectIdentifier.init), [a, x1, y1, x2, y2, b].map(ObjectIdentifier.init))
        XCTAssertTrue(ZinFocusOrder.next(after: a, in: order) === x1, "into the first entry")
        XCTAssertTrue(ZinFocusOrder.next(after: y1, in: order) === x2, "on into the next entry, whose ids are the same")
        XCTAssertTrue(ZinFocusOrder.next(after: y2, in: order) === b, "out to the form's next field")
        XCTAssertNil(ZinFocusOrder.next(after: b, in: order), "nothing past the last")
    }

    /// A card that doesn't edit leaves its entries out of the chain.
    func testNextSkipsTheEntriesOfACardThatDoesntEdit() throws {
        let (_, _, parent, _, _) = try parentWithEntries(embedded: true, allowEdit: false)
        let root = try XCTUnwrap(parent.rootCard() as? AMSFormCard)
        let order = ZinFocusOrder.form(root)
        XCTAssertEqual(order.map(ObjectIdentifier.init), [try textField(parent, 1), try textField(parent, 4)].map(ObjectIdentifier.init))
    }

    /// The inline editor's screen runs from one entry's last field into the
    /// next entry's first (the RecyclerView lays it out to find it).
    func testNextRunsFromOneInlineEntryIntoTheNext() throws {
        let (_, _, _, card, entries) = try parentWithEntries(embedded: false)
        let order = ZinFocusOrder.listCardScreen(card)
        let y1 = try textField(entries[0], 12), x2 = try textField(entries[1], 11), y2 = try textField(entries[1], 12)
        XCTAssertEqual(order.count, 4)
        XCTAssertTrue(ZinFocusOrder.next(after: y1, in: order) === x2)
        XCTAssertNil(ZinFocusOrder.next(after: y2, in: order))
    }

    /// On screen: the return key moves the focus down the chain — through
    /// both entries and out to B — and from B, the last, round to A, as
    /// FocusFinder's forward search wraps; the keyboard never goes down.
    func testTheReturnKeyWalksTheScreenAndGoesRoundFromTheLast() throws {
        let (zinData, container, parent, _, entries) = try parentWithEntries(embedded: true)
        try textField(parent, 1).stringValue = "a"
        try textField(parent, 4).stringValue = "b"
        for (index, entry) in entries.enumerated() {
            try textField(entry, 11).stringValue = "x\(index)"
            try textField(entry, 12).stringValue = "y\(index)"
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            ZinTemplateDetailView(template: parent, message: nil)
        }.modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(1))

        func fields(_ view: UIView) -> [UITextField] {
            (view as? UITextField).map { [$0] } ?? view.subviews.flatMap(fields)
        }
        func field(_ text: String) throws -> UITextField {
            try XCTUnwrap(fields(window).first { $0.text == text }, "no field showing \(text)")
        }
        func focused() -> String? { fields(window).first { $0.isFirstResponder }?.text }

        XCTAssertTrue(try field("a").becomeFirstResponder())
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        for expected in ["x0", "y0", "x1", "y1", "b", "a", "x0"] {
            fields(window).first { $0.isFirstResponder }?.insertText("\n")
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            XCTAssertEqual(focused(), expected)
        }
    }

    /// FocusFinder's `getNextFocusable`: the next, round from the last to
    /// the first, and nowhere with fewer than two. In the inline editor the
    /// way round lands on the first entry the RecyclerView has laid out.
    func testNextGoesRoundToTheFirstLaidOutInput() throws {
        let (_, _, parent, card, entries) = try parentWithEntries(embedded: false, count: 3)
        let root = try XCTUnwrap(parent.rootCard() as? AMSFormCard)
        let a = try textField(parent, 1), b = try textField(parent, 4)
        let form = ZinFocusOrder.formStops(root)
        XCTAssertTrue(ZinFocusOrder.nextStop(from: a, in: form, laidOut: { _ in false })?.field === b)
        XCTAssertTrue(ZinFocusOrder.nextStop(from: b, in: form, laidOut: { _ in false })?.field === a, "round to the first")
        XCTAssertNil(ZinFocusOrder.nextStop(from: a, in: Array(form.prefix(1)), laidOut: { _ in true }),
                     "a lone input: nowhere else to go")

        let inline = ZinFocusOrder.listCardScreenStops(card)
        let last = try textField(entries[2], 12)
        XCTAssertTrue(inline.allSatisfy { $0.entry != nil })
        XCTAssertTrue(ZinFocusOrder.nextStop(from: last, in: inline, laidOut: { $0 !== entries[0] })?.field
                      === (try textField(entries[1], 11)), "the first entry laid out, the one above it recycled")
        XCTAssertTrue(ZinFocusOrder.nextStop(from: last, in: inline, laidOut: { _ in true })?.field
                      === (try textField(entries[0], 11)))
    }

    /// Each field sits in the Form row Next scrolls to: its own, or its
    /// horizontal set's (by the set's first field), an embedded entry's
    /// field in its own, a table's cells in the table's.
    func testEachStopNamesTheRowItIsDrawnIn() throws {
        let (_, _, parent, _, entries) = try parentWithEntries(embedded: true)
        let root = try XCTUnwrap(parent.rootCard() as? AMSFormCard)
        let stops = ZinFocusOrder.formStops(root)
        let x1 = try textField(entries[0], 11)
        XCTAssertEqual(stops.first { $0.field === x1 }?.row, ZinFocusRow(x1), "an embedded entry's field is a row")
        let a = try textField(parent, 1)
        XCTAssertEqual(stops.first { $0.field === a }?.row, ZinFocusRow(a))
    }

    /// A long form: Next scrolls a field out of sight into view before it
    /// moves there — a Form row that isn't on screen can't take focus —
    /// all the way down, and from the last back up to the first.
    func testNextBringsAFieldOutOfSightIntoView() throws {
        let pb = proto("Long", id: 9650, root: true, card: rootCard("Long", (1...20).map { text(Int32($0), "F\($0)") }))
        let (zinData, container) = try store([pb])
        let template = try XCTUnwrap(zinData.templateFor(numericId: 9650))
        template.adoptStatus(of: nil)
        for i in 1...20 { try textField(template, i).stringValue = "v\(i)" }
        let window = try show(ZinTemplateDetailView(template: template, message: nil), container: container, zinData: zinData)
        defer { hide(window) }

        XCTAssertTrue(try field("v1", in: window).becomeFirstResponder())
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        for expected in (2...20).map({ "v\($0)" }) + ["v1", "v2"] {
            pressReturn(in: window)
            XCTAssertEqual(focused(in: window), expected)
        }
    }

    /// The inline editor's screen: Next runs from entry to entry, scrolling
    /// each into view, and from the last entry's last field round to the
    /// first entry laid out — not the first entry, long scrolled away.
    func testTheInlineEditorGoesRoundToTheFirstEntryLaidOut() throws {
        var pb = parentProto(embedded: false)
        pb.formCards[0].root = false
        pb.listCards[0].root = true
        let (zinData, container) = try store([pb, childProto()])
        let parent = try XCTUnwrap(zinData.templateFor(numericId: Self.parentId))
        parent.adoptStatus(of: nil)
        let card = try XCTUnwrap(parent.getAllListCards().first)
        let entries: [AMSTemplate] = try (0..<12).map { _ in
            guard case .added(let entry, _) = card.addEntry(zinData: zinData) else { throw XCTSkip("nothing added") }
            return entry
        }
        for (index, entry) in entries.enumerated() {
            try textField(entry, 11).stringValue = "x\(index)"
            try textField(entry, 12).stringValue = "y\(index)"
        }
        let window = try show(ZinTemplateDetailView(template: parent, message: nil), container: container, zinData: zinData)
        defer { hide(window) }

        XCTAssertTrue(try field("x0", in: window).becomeFirstResponder())
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        for index in 0..<12 {
            if index > 0 {
                pressReturn(in: window)
                XCTAssertEqual(focused(in: window), "x\(index)")
            }
            pressReturn(in: window)
            XCTAssertEqual(focused(in: window), "y\(index)")
        }
        pressReturn(in: window)
        let landed = try XCTUnwrap(focused(in: window))
        XCTAssertTrue(landed.hasPrefix("x"), "an entry's first field: \(landed)")
        XCTAssertNotEqual(landed, "x0", "the first entry laid out, not the first entry")
    }

    // MARK: - On screen

    private func show<V: View>(_ view: V, container: ModelContainer, zinData: ZinData) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: NavigationStack { view }
            .modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        return window
    }

    private func hide(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    private func fields(in view: UIView) -> [UITextField] {
        (view as? UITextField).map { [$0] } ?? view.subviews.flatMap { fields(in: $0) }
    }

    private func field(_ text: String, in window: UIWindow) throws -> UITextField {
        try XCTUnwrap(fields(in: window).first { $0.text == text }, "no field showing \(text)")
    }

    private func focused(in window: UIWindow) -> String? {
        fields(in: window).first { $0.isFirstResponder }?.text
    }

    /// The return key, and time for Next's scroll and focus move.
    private func pressReturn(in window: UIWindow) {
        fields(in: window).first { $0.isFirstResponder }?.insertText("\n")
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    }

    // MARK: - Scanning a UPC-A (F14)

    /// An EAN-13 with a leading 0 is the UPC-A ML Kit reads as 12 digits.
    func testAUPCAScansAsItsTwelveDigits() {
        XCTAssertEqual(ZinBarcode.value("0012345678905", type: .ean13), "012345678905")
        XCTAssertEqual(ZinBarcode.value("4006381333931", type: .ean13), "4006381333931", "a real EAN-13")
        XCTAssertEqual(ZinBarcode.value("0012345678905", type: .code128), "0012345678905", "only an EAN-13 read")
        XCTAssertEqual(ZinBarcode.value("012345678905", type: .ean13), "012345678905")
    }

    // MARK: - A list field whose list is missing (S2)

    /// Only the inline editor says so; anywhere else the field shows nothing.
    func testOnlyTheInlineEditorSaysTheListIsMissing() {
        XCTAssertTrue(ZinEntryContext.inlineListCard.showsMissingList)
        for context in [ZinEntryContext.form, .table] {
            XCTAssertFalse(context.showsMissingList)
        }
    }

    // MARK: - Held tabs (F27)

    /// Tabs every card of which a change hid keep the titles they had, as
    /// Android's TabLayout keeps its text; once a card shows again the bar
    /// follows the data.
    func testHeldTabsKeepTheirTitles() throws {
        var card = rootCard("Main", [text(501, "JobNo")])
        var job = Ams_Protos_Template.SummaryTemplate.Part()
        job.type = .string
        job.order = 1
        job.stringPart = "Job "
        var jobNo = Ams_Protos_Template.SummaryTemplate.Part()
        jobNo.type = .data
        jobNo.order = 2
        jobNo.dataID = 501
        card.titleTemplate.part = [job, jobNo]
        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value
        rule.comparison = .is
        rule.dataID = Self.flagId
        rule.valueType = .string
        rule.stringValue = "show"
        var shown = Ams_Protos_Template.VisibilityConfig()
        shown.action = .show
        shown.grouping = .and
        shown.rule = [rule]
        card.visibility = shown
        var second = Ams_Protos_Template.FormCard()
        second.name = "Second"
        second.root = false
        second.externalID = 2
        second.order = 2
        second.visibility = shown
        var pb = proto("Tabs", id: 9621, root: true, card: card)
        pb.formCards.append(second)
        pb.settings.showCardsAsTabs = true
        var flag = Ams_Protos_MetaData()
        flag.dataID = Self.flagId
        flag.key = "Flag"
        pb.metaData.append(flag)
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.adoptStatus(of: nil)
        let flagMeta = try XCTUnwrap(template.metaWithId(Int(Self.flagId)))
        let number = try textField(template, 501)

        flagMeta.stringValue = "show"
        number.stringValue = "42"
        let held = ZinCardNavigation.tabs(in: template, held: [], zinData: nil)
        XCTAssertEqual(held, [.init(cardId: 1, title: "Job 42"), .init(cardId: 2, title: "Second")])

        number.stringValue = "43"
        flagMeta.stringValue = "hide"
        XCTAssertEqual(ZinCardNavigation.tabs(in: template, held: held, zinData: nil), held, "the titles they had")

        flagMeta.stringValue = "show"
        XCTAssertEqual(ZinCardNavigation.tabs(in: template, held: held, zinData: nil).first?.title, "Job 43")
    }

    // MARK: - Back from a sub-form (F29)

    /// Only the path coming back to the form's own depth is the return: a
    /// screen over the sub-form, a swipe that shows the form and is
    /// cancelled (the path unchanged), and a path cut below the form are
    /// not.
    func testASubFormsReturnIsThePathComingBack() {
        var subForm = ZinSubFormReturn()
        XCTAssertFalse(subForm.pathChanged(to: 1), "no sub-form open")
        subForm.opened(atDepth: 2)
        XCTAssertFalse(subForm.pathChanged(to: 3), "the sub-form pushed")
        XCTAssertFalse(subForm.pathChanged(to: 4), "a chooser over it")
        XCTAssertFalse(subForm.pathChanged(to: 3), "back to the sub-form")
        XCTAssertTrue(subForm.pathChanged(to: 2), "back to the form")
        XCTAssertFalse(subForm.pathChanged(to: 2), "once")
        XCTAssertNil(subForm.depth)

        subForm.opened(atDepth: 2)
        XCTAssertFalse(subForm.pathChanged(to: 0), "every screen of the message closed")
        XCTAssertNil(subForm.depth)
    }

    // MARK: - A pick after an unanswered code write (F30)

    private func codesList() -> (Ams_Protos_List, [Ams_Protos_Data]) {
        var t = proto("CodeRow", id: 9612, root: true, card: rootCard("CodeRow", [text(1, "Code")]))
        t.metaData = []
        var list = Ams_Protos_List()
        list.name = "Codes"
        list.externalID = "g4-codes"
        list.externalNumericID = Self.codesListId
        list.identityClassType = .string
        list.identityFieldID = 1
        list.template = [t]
        var value = Ams_Protos_Data.Value()
        value.type = .string
        value.stringValue = "A-1"
        var cell = Ams_Protos_Data.Item()
        cell.id = 1
        cell.key = "Code"
        cell.value = value
        var row = Ams_Protos_Data()
        row.items = [cell]
        return (list, [row])
    }

    /// JS wrote the field while it wasn't on screen, so no view answered
    /// its mark; the user then picks the row holding the same text. Android
    /// raises every pick, and so every pick runs its value-change JS; a
    /// Clear too.
    func testAUserPickAfterAnUnansweredCodeWriteRunsItsJS() throws {
        var card = rootCard("Pick", [])
        var list = Ams_Protos_Template.ListField()
        list.label = "Code"
        list.externalLabel = "Code"
        list.externalID = 2
        list.dataID = 2
        list.order = 2
        list.numericListID = Self.codesListId
        card.listFields = [list]
        var pb = proto("Pick", id: 9613, root: true, card: card)
        pb.jsFunctions = "function picked(m) { return { data: { Tally: (m.Tally || '') + 'v' } }; }"
        var action = Ams_Protos_Template.Action()
        action.type = .jsFunction
        action.jsFunctionName = "picked"
        var event = Ams_Protos_Template.Event()
        event.type = .valueChange
        event.sourceDataID = [2]
        action.event = event
        pb.action = [action]
        let (zinData, _) = try store([pb], lists: [codesList()])
        let template = try XCTUnwrap(zinData.templateFor(numericId: 9613))
        template.adoptStatus(of: nil)
        let field = try XCTUnwrap(template.fieldWithDataId(2) as? AMSListField)
        let zinList = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.codesListId)))
        let row = try XCTUnwrap(zinList.listItems.first)
        func tally() -> String { template.metaWithId(Int(Self.tallyId))?.stringValue ?? "" }

        template.willWriteProgrammatically(field, newValue: "A-1")
        field.confirmPick(row, in: zinList, zinData: zinData)
        XCTAssertEqual(ZinSetUp.stringValue(of: field, temp: template), "A-1", "the text the mark holds")
        // What the field's onChange raises for the pick.
        template.onJSvalue(dataId: 2, zinData: zinData, displayed: template)
        XCTAssertEqual(tally(), "v", "the user's pick ran its JS")

        template.willWriteProgrammatically(field, newValue: "")
        field.clearByUser()
        template.onJSvalue(dataId: 2, zinData: zinData, displayed: template)
        XCTAssertEqual(tally(), "vv", "and so did the Clear")
    }

    // MARK: - An inline entry left off screen (F31)

    /// Covered by a pushed screen, an entry that isn't back in view once
    /// the screen has gone forgets what it held, and is bound when it next
    /// scrolls in; one back in view with the pop — or shown as a swipe back
    /// begins, the swipe then cancelled — is not bound.
    func testACoveredEntryNotBackInViewIsBoundWhenItScrollsIn() {
        let zinData = ZinData()
        zinData.path = NavigationPath([Route.settings])
        let presence = ZinEntryPresence()
        var binds = 0
        presence.bind = { binds += 1 }

        presence.partAppeared(depth: 1, screenDepth: 1)
        XCTAssertEqual(binds, 1)
        zinData.path.append(Route.lists)
        presence.partDisappeared(depth: 2, zinData: zinData)
        XCTAssertTrue(presence.isHeldCovered)
        zinData.path.removeLast()
        RunLoop.main.run(until: Date().addingTimeInterval(SystemEnums.UI.CoveredEntryReturnSettle + 0.4))
        XCTAssertFalse(presence.isHeldCovered, "not back in view: forgotten")
        presence.partAppeared(depth: 1, screenDepth: 1)
        XCTAssertEqual(binds, 2, "scrolled in later: bound as a RecyclerView row is")

        // Back in view with the pop.
        zinData.path.append(Route.lists)
        presence.partDisappeared(depth: 2, zinData: zinData)
        zinData.path.removeLast()
        presence.partAppeared(depth: 1, screenDepth: 1)
        RunLoop.main.run(until: Date().addingTimeInterval(SystemEnums.UI.CoveredEntryReturnSettle + 0.4))
        XCTAssertEqual(binds, 2, "back with the pop: nothing changed in it")

        // Covered again before it settled, by a screen pushed straight after
        // the pop: held under that one too, and not bound as it goes.
        zinData.path.append(Route.lists)
        presence.partDisappeared(depth: 2, zinData: zinData)
        zinData.path.removeLast()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        zinData.path.append(Route.lists)
        RunLoop.main.run(until: Date().addingTimeInterval(SystemEnums.UI.CoveredEntryReturnSettle + 0.4))
        XCTAssertTrue(presence.isHeldCovered, "still under a screen")
        zinData.path.removeLast()
        presence.partAppeared(depth: 1, screenDepth: 1)
        XCTAssertEqual(binds, 2, "back with that screen's pop: nothing changed in it")

        // A swipe back shows it, and is cancelled: still covered.
        zinData.path.append(Route.lists)
        presence.partDisappeared(depth: 2, zinData: zinData)
        presence.partAppeared(depth: 2, screenDepth: 1)
        presence.partDisappeared(depth: 2, zinData: zinData)
        XCTAssertTrue(presence.isHeldCovered, "covered again")
        zinData.path.removeLast()
        presence.partAppeared(depth: 1, screenDepth: 1)
        XCTAssertEqual(binds, 2)
    }

    // MARK: - The chooser's order (S1)

    /// A row without the column compares equal to every other, which is no
    /// order at all: where it lands is Java's TimSort's, a binary insertion
    /// sort under 32 rows. [B, -, A, C] is one ascending run to it.
    func testRowsWithoutTheColumnLandWhereJavasSortLeavesThem() {
        func name(_ s: String) -> MessageItem { item(2, .STRING, string: s) }
        let rows = [listItem(name("B"), item(5, .STRING, string: "B")), listItem(name("X")),
                    listItem(name("A"), item(5, .STRING, string: "A")), listItem(name("C"), item(5, .STRING, string: "C"))]
        let ordered = ZinListChooser.ordered(rows, by: 5, descending: false)
        XCTAssertEqual(ordered.map { $0.items.first { $0.id == 2 }?.stringValue }, ["B", "X", "A", "C"])
        let sorted = ZinListChooser.ordered([rows[3], rows[0], rows[2]], by: 5, descending: false)
        XCTAssertEqual(sorted.map { $0.items.first { $0.id == 2 }?.stringValue }, ["A", "B", "C"])
    }

    // MARK: - Search and sort across a stop (S4)

    /// A stop drops every list card's search and sort but the one on
    /// screen's, whose fragment outlives it.
    func testAStopDropsEveryListCardsStateButTheOneShowing() throws {
        var pb = parentProto(embedded: false)
        var other = pb.listCards[0]
        other.externalID = 5
        other.dataID = 50
        other.name = "Other"
        pb.listCards.append(other)
        let (zinData, _) = try store([pb, childProto()])
        let template = try XCTUnwrap(zinData.templateFor(numericId: Self.parentId))
        template.creation = .compose
        let message = ZinMessage(externalId: UUID().uuidString, numericTemplateId: Self.parentId, token: "t", status: .newMessage)
        _ = template.load(message, zinData: zinData)
        let cards = template.getAllListCards()
        XCTAssertEqual(cards.count, 2)
        cards[0].viewState.searchQuery = "first"
        cards[1].viewState.searchQuery = "second"
        cards[1].viewState.sortLabel = "By name"
        template.shownListCardState = cards[1].stateKey

        let open = ZinOpenMessage()
        open.begin(template: template, message: message, zinData: zinData)
        zinData.persistOpenMessage()
        XCTAssertEqual(cards[0].viewState, AMSListCard.ViewState(), "a card not on screen starts afresh")
        XCTAssertEqual(cards[1].viewState.searchQuery, "second", "the card on screen keeps its own")
        XCTAssertEqual(cards[1].viewState.sortLabel, "By name")

        template.shownListCardState = nil
        zinData.persistOpenMessage()
        XCTAssertEqual(cards[1].viewState, AMSListCard.ViewState(), "none on screen: all go")
        open.end()
    }

    // MARK: - The call command (S11, S12)

    /// Anything that isn't blank is dialled, a short code included; only
    /// none or a blank value is "No number defined". A field's dial button
    /// still waits for a number.
    func testACallDialsAnyValueThatIsntBlank() {
        XCTAssertNil(ZinPhone.callURL(from: nil))
        XCTAssertNil(ZinPhone.callURL(from: ""))
        XCTAssertNil(ZinPhone.callURL(from: " \n "))
        XCTAssertEqual(ZinPhone.callURL(from: "12")?.absoluteString, "tel:12")
        XCTAssertEqual(ZinPhone.callURL(from: "000")?.absoluteString, "tel:000")
        XCTAssertEqual(ZinPhone.callURL(from: "+61 4 1234")?.absoluteString, "tel:+6141234")
        XCTAssertNil(ZinPhone.dialURL(from: "12"), "the dial button's own rule")
    }

    // MARK: - Remote-load failures (S13)

    private func stubGateway() {
        StubGateway.reset()
        URLProtocol.registerClass(StubGateway.self)
        addTeardownBlock {
            URLProtocol.unregisterClass(StubGateway.self)
            StubGateway.reset()
        }
    }

    /// "Unable to contact Transsend server" only offline; otherwise the
    /// failure's own message, as Android's throwable's.
    func testARemoteLoadFailureIsItsOwnMessageUnlessOffline() async throws {
        stubGateway()
        let (zinData, _) = try store([parentProto(embedded: false), childProto()])
        let template = try XCTUnwrap(zinData.templateFor(numericId: Self.parentId))
        let command = AMSRemoteLoadCommand(label: "Load", order: 1, showAsButton: true, visibilityConfig: nil,
                                           dataId: 77, loadingMessage: nil, requiredDataIds: nil,
                                           resultsHeader: nil, resultsTitleItems: nil, resultsDetailItems: nil,
                                           emptyResultsMessage: nil, unreachableErrorMessage: nil)
        func failure() async -> String? {
            if case .failure(let text) = await zinData.remoteLoad(template: template, command: command) { return text }
            return nil
        }

        StubGateway.reply("rl", .offline)
        let offline = await failure()
        XCTAssertEqual(offline, "Unable to contact Transsend server")
        StubGateway.reply("rl", .status(500, Data()))
        let status = await failure()
        XCTAssertEqual(status, "HTTP 500 Internal Server Error", "Retrofit's HttpException")
        StubGateway.reply("rl", .status(404, Data("not here".utf8)))
        let missing = await failure()
        XCTAssertEqual(missing, "HTTP 404 Not Found")
        StubGateway.reply("rl", .status(200, Data("<html></html>".utf8)))
        let page = await failure()
        XCTAssertEqual(page, SystemEnums.DefaultStrings.ProtobufInvalidEndTag, "an HTML page's first tag")
        StubGateway.reply("rl", .status(200, Data([0x0A, 0x05, 0x01])))
        let cut = await failure()
        XCTAssertEqual(cut, SystemEnums.DefaultStrings.ProtobufTruncated)

        let timeout = URLError(.timedOut)
        XCTAssertEqual(ZinData.remoteLoadFailure(ZinData.RemoteLoadFailure.transport(timeout), body: nil),
                       timeout.localizedDescription)
        // No network Android would call connected: roaming off, mobile data
        // off for the app.
        for code in [URLError.Code.internationalRoamingOff, .dataNotAllowed] {
            XCTAssertEqual(ZinData.remoteLoadFailure(ZinData.RemoteLoadFailure.transport(URLError(code)), body: nil),
                           SystemEnums.DefaultStrings.RemoteLoadUnreachable)
        }
    }
}
