//
//  TableModeTests.swift
//  TranssendTests
//
//  displayAsTable list cards against Android's AMSUITable, ListCardTableFragment
//  and AMSUIEmbeddedListCard: the header from the child's fields, a row of
//  cells per entry, the embeddable title and its "+", the X's delete, which
//  editability the cells take on the card's own screen and embedded, the
//  field types' table branches, and a cell's JS running for its own entry.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class TableModeTests: XCTestCase {

    // MARK: - Fixtures

    private static let tallyId: Int32 = 9990
    private static let snapId: Int32 = 9982
    /// The child's fields: Start (5), Finish (6), Hours (12), Notes (25).
    private static let startId = 5
    private static let finishId = 6
    private static let hoursId = 12
    private static let notesId = 25

    private var containers: [ModelContainer] = []

    private func fixture(_ name: String, _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        var tally = Ams_Protos_MetaData()
        tally.dataID = Self.tallyId
        tally.key = "Tally"
        pb.metaData.append(tally)
        edit(&pb)
        return pb
    }

    /// A signed-out ZinData on its own store holding the Daily Timesheet —
    /// its "Timesheet Entry" card a table that edits inline and isn't
    /// embeddable, as the server sends it — and, unless `withChild` is
    /// false, its "Timesheet Hour Entry" child.
    private func store(parent parentEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       child childEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       withChild: Bool = true) throws -> (ZinData, AMSTemplate, ModelContainer) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        var pbs = [try fixture("3. Daily Timesheet_proto.txt", parentEdit)]
        if withChild { pbs.append(try fixture("Timesheet Hour Entry_proto.txt", childEdit)) }
        for pb in pbs {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        let parent = try XCTUnwrap(zinData.templateFor(numericId: pbs[0].externalNumericID))
        parent.adoptStatus(of: nil)
        return (zinData, parent, container)
    }

    /// The parent with its card embedded at the top of its root card, by a
    /// field whose showLabel is `showLabel`.
    private func embedding(showLabel: Bool = true, _ edit: @escaping (inout Ams_Protos_Template) -> Void = { _ in })
        -> (inout Ams_Protos_Template) -> Void {
        { pb in
            let root = pb.formCards.firstIndex(where: { $0.root })!
            pb.listCards[0].embedable = true
            var field = Ams_Protos_Template.EmbeddedListCardField()
            field.label = "Entries"
            field.externalID = 9971
            field.dataID = 9971
            field.order = -1
            field.showLabel = showLabel
            field.listCardID = pb.listCards[0].externalID
            pb.formCards[root].embeddedListCardFields.append(field)
            edit(&pb)
        }
    }

    /// A capture photo on the child, whose change every build raises
    /// (AMSUIMediaField.kt:179), counted into the entry's Tally.
    private func countsBuilds(_ pb: inout Ams_Protos_Template) {
        var media = Ams_Protos_Template.MediaField()
        media.label = "Snap"
        media.externalLabel = "Snap"
        media.externalID = Self.snapId
        media.dataID = Self.snapId
        media.order = 99
        media.type = .image
        pb.formCards[0].mediaFields.append(media)
        pb.jsFunctions += "\nfunction built(m) { return { data: { Tally: (m.Tally || '') + 'b' } }; }"
        var action = Ams_Protos_Template.Action()
        action.type = .jsFunction
        action.jsFunctionName = "built"
        var e = Ams_Protos_Template.Event()
        e.type = .valueChange
        e.sourceDataID = [Self.snapId]
        action.event = e
        pb.action.append(action)
    }

    private func card(_ parent: AMSTemplate) throws -> AMSListCard {
        try XCTUnwrap(parent.getAllListCards().first)
    }

    private func embeddedField(_ parent: AMSTemplate) throws -> AMSEmbeddedListCardField {
        try XCTUnwrap(parent.getAllFields().compactMap { $0 as? AMSEmbeddedListCardField }.first)
    }

    private func tally(_ template: AMSTemplate) -> String {
        template.metaWithId(Int(Self.tallyId))?.stringValue ?? ""
    }

    private func add(_ count: Int, to card: AMSListCard, zinData: ZinData) throws -> [AMSTemplate] {
        try (0..<count).map { _ in
            guard case .added(let entry, _) = card.addEntry(zinData: zinData) else {
                XCTFail("nothing added")
                throw XCTSkip()
            }
            return entry
        }
    }

    private func millis(hour: Int, minute: Int) -> Int64 {
        Int64(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!.timeIntervalSince1970) * 1000
    }

    /// `view` shown in a window of its own for `body`, as the app shows it.
    private func hosting(_ view: some View, container: ModelContainer, zinData: ZinData,
                         _ body: (UIWindow) throws -> Void) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: view.modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        try body(window)
    }

    /// The card's own screen on a stack, for the form `parent`.
    private func screen(_ card: AMSListCard, parent: AMSTemplate) -> some View {
        NavigationStack { ZinListCardView(listCard: card) }
            .environment(\.displayedForm, parent)
    }

    /// The inputs the window holds that take typing.
    private func inputCount(in view: UIView) -> Int {
        let own: Int
        if let field = view as? UITextField {
            own = field.isEnabled ? 1 : 0
        } else if let text = view as? UITextView {
            own = text.isEditable ? 1 : 0
        } else {
            own = 0
        }
        return own + view.subviews.reduce(0) { $0 + inputCount(in: $1) }
    }

    /// Where the window's inputs that take typing sit, in its coordinates.
    private func inputFrames(in view: UIView, window: UIWindow) -> [CGRect] {
        var own: [CGRect] = []
        if let field = view as? UITextField, field.isEnabled {
            own = [field.convert(field.bounds, to: window)]
        } else if let text = view as? UITextView, text.isEditable {
            own = [text.convert(text.bounds, to: window)]
        }
        return own + view.subviews.flatMap { inputFrames(in: $0, window: window) }
    }

    private func presentsAlert(_ controller: UIViewController?) -> Bool {
        guard let controller else { return false }
        if controller is UIAlertController { return true }
        return presentsAlert(controller.presentedViewController) || controller.children.contains { presentsAlert($0) }
    }

    // MARK: - Header, title and add (#148)

    /// A column per field of the child, every form card's, headed by its
    /// label, hidden fields included (AMSUITable.kt:59, 234-243); no child,
    /// Android's text in place of the table (:42-46).
    func testTheHeaderIsEveryFieldOfTheChild() throws {
        let (zinData, parent, _) = try store(child: { pb in
            var second = Ams_Protos_Template.FormCard()
            second.name = "More"
            second.externalID = 77
            second.root = false
            var date = Ams_Protos_Template.DateField()
            date.label = "Logged"
            date.externalLabel = "Logged"
            date.externalID = 9981
            date.dataID = 9981
            date.order = 0
            date.dateType = .dateTime
            second.dateFields.append(date)
            pb.formCards.append(second)
        })
        let child = zinData.templateFor(numericId: try card(parent).childTemplateId)
        XCTAssertEqual(ZinListCardTable.columns(of: child),
                       .labels(["Start:", "Break", "Finish:", "Hours:", "Job No:", "Remedials", "Plant No:",
                                "Activity:", "Out Division", "Division", "Notes", "Logged"]))
        XCTAssertEqual(ZinListCardTable.columns(of: nil), .childMissing)
        XCTAssertEqual(SystemEnums.DefaultStrings.ListCardTemplateNotFound,
                       "Child template for list card not found. Check it is assigned.")
    }

    /// Only an embeddable card's table has the title: always on its own
    /// screen, embedded only when the field shows its label; a card that
    /// isn't embeddable has none, embedded or not (AMSUITable.kt:97-113).
    func testOnlyAnEmbeddableCardsTableHasATitle() throws {
        let (_, plain, _) = try store()
        XCTAssertFalse(ZinListCardTable.showsTitle(try card(plain), embeddedField: nil), "Insert New adds instead")

        let (_, linked, _) = try store(parent: { $0.listCards[0].embedable = true })
        XCTAssertTrue(ZinListCardTable.showsTitle(try card(linked), embeddedField: nil), "a link to it: its own screen")

        let (_, shown, _) = try store(parent: embedding(showLabel: true))
        XCTAssertTrue(ZinListCardTable.showsTitle(try card(shown), embeddedField: try embeddedField(shown)))

        let (_, unlabelled, _) = try store(parent: embedding(showLabel: false))
        XCTAssertFalse(ZinListCardTable.showsTitle(try card(unlabelled), embeddedField: try embeddedField(unlabelled)))

        let (_, notEmbeddable, _) = try store(parent: embedding(showLabel: true) { $0.listCards[0].embedable = false })
        XCTAssertFalse(ZinListCardTable.showsTitle(try card(notEmbeddable), embeddedField: try embeddedField(notEmbeddable)),
                       "embedded all the same, but not marked embeddable")
    }

    /// The title's "+" asks only allowAdd and maxEntries, not whether the
    /// message is editable (`setAddBtn`, AMSUITable.kt:133-134).
    func testTheTitlesAddAsksOnlyForRoom() throws {
        let (zinData, parent, _) = try store(parent: { $0.listCards[0].embedable = true; $0.listCards[0].maxEntries = 2 })
        let table = try card(parent)
        XCTAssertTrue(ZinListCardTable.offersAdd(table))
        _ = try add(2, to: table, zinData: zinData)
        XCTAssertFalse(ZinListCardTable.offersAdd(table), "full")
        table.templates.removeLast()
        parent.messageEditable = false
        XCTAssertTrue(ZinListCardTable.offersAdd(table), "a read-only message still offers it")

        let (_, closed, _) = try store(parent: { $0.listCards[0].embedable = true; $0.listCards[0].allowAdd = false })
        XCTAssertFalse(ZinListCardTable.offersAdd(try card(closed)))
    }

    /// A table on its own screen adds through Insert New — Android's FAB —
    /// unless it is embeddable; with no child template it keeps it and
    /// alerts on the tap, where the inline editor turns it off
    /// (EditMessageUtils.kt:1585-1592).
    func testInsertNewOnATablesOwnScreen() throws {
        let (zinData, parent, _) = try store(parent: { $0.listCards[0].maxEntries = 1 })
        let table = try card(parent)
        XCTAssertTrue(ZinListCardRows.showsInsertNew(table, messageEditable: true, childStored: true))
        XCTAssertFalse(ZinListCardRows.showsInsertNew(table, messageEditable: false, childStored: true))
        XCTAssertTrue(ZinListCardRows.showsInsertNew(table, messageEditable: true, childStored: false),
                      "a table keeps it without its child")
        _ = try add(1, to: table, zinData: zinData)
        XCTAssertFalse(ZinListCardRows.showsInsertNew(table, messageEditable: true, childStored: true), "full")

        let (_, linked, _) = try store(parent: { $0.listCards[0].embedable = true })
        XCTAssertFalse(ZinListCardRows.showsInsertNew(try card(linked), messageEditable: true, childStored: true),
                       "an embeddable card adds from its title")

        let (_, inline, _) = try store(parent: { $0.listCards[0].displayAsTable = false })
        XCTAssertFalse(ZinListCardRows.showsInsertNew(try card(inline), messageEditable: true, childStored: false))
        XCTAssertTrue(ZinListCardRows.showsInsertNew(try card(inline), messageEditable: true, childStored: true))
    }

    /// The title's "+" on the card's own screen opens a new entry that
    /// doesn't edit inline, and builds every row for one that does; embedded,
    /// it opens nothing and builds the rows (processListAddEvent,
    /// ListCardFragment.kt:419-430; AMSUIEmbeddedListCard.kt:56-58).
    func testTheTitlesAddOpensOrBuilds() throws {
        let (openData, openParent, _) = try store(parent: { $0.listCards[0].embedable = true; $0.listCards[0].allowEdit = false },
                                                  child: countsBuilds)
        guard case .added(let opened, true) = ZinListCardTable.add(to: try card(openParent), embedded: false, editable: true,
                                                                   displayed: openParent, zinData: openData) else {
            return XCTFail("the entry's form opens")
        }
        XCTAssertEqual(openData.path.count, 1)
        XCTAssertEqual(tally(opened), "", "built as the table shows again, not here")

        let (inlineData, inlineParent, _) = try store(parent: { $0.listCards[0].embedable = true }, child: countsBuilds)
        let inline = try card(inlineParent)
        let first = try XCTUnwrap(add(1, to: inline, zinData: inlineData).first)
        guard case .added(_, false) = ZinListCardTable.add(to: inline, embedded: false, editable: true,
                                                           displayed: inlineParent, zinData: inlineData) else {
            return XCTFail("added in place")
        }
        XCTAssertTrue(inlineData.path.isEmpty)
        XCTAssertEqual(inline.templates.count, 2)
        XCTAssertTrue(inline.templates[0] === first)
        XCTAssertEqual(inline.templates.map(tally), ["b", "b"], "every row built again, once")

        let (embeddedData, embeddedParent, _) = try store(parent: embedding { $0.listCards[0].allowEdit = false },
                                                          child: countsBuilds)
        let embedded = try card(embeddedParent)
        guard case .added(let entry, false) = ZinListCardTable.add(to: embedded, embedded: true, editable: false,
                                                                   displayed: embeddedParent, zinData: embeddedData) else {
            return XCTFail("added under the form")
        }
        XCTAssertTrue(embeddedData.path.isEmpty, "nothing reloads the form's screen")
        XCTAssertEqual(tally(entry), "b")
    }

    /// The X's Yes removes its own entry, by identity, and builds the rest
    /// again (ListCardFragment.kt:377-385; AMSUIEmbeddedListCard.kt:70-81).
    func testTheXDeletesItsEntryAndBuildsTheRest() throws {
        let (zinData, parent, _) = try store(child: countsBuilds)
        let table = try card(parent)
        let entries = try add(3, to: table, zinData: zinData)
        ZinListCardTable.delete(entries[1], from: table, editable: true, displayed: parent, zinData: zinData)
        XCTAssertEqual(table.templates.count, 2)
        XCTAssertTrue(table.templates[0] === entries[0])
        XCTAssertTrue(table.templates[1] === entries[2])
        XCTAssertEqual(table.templates.map(tally), ["b", "b"])
        XCTAssertEqual(tally(entries[1]), "", "the deleted entry isn't built")
    }

    // MARK: - Cells (#148, #141)

    /// A table cell has no label and no counter, centres what it shows,
    /// pads blank text, lays a date out Android's table way, clears a list
    /// from its menu and grows a multi-line input; nowhere else does. (Every
    /// context now labels an input in its box, draws a date row with no
    /// label and an exclusive group as radio buttons: FieldViewsTests.)
    func testTheTableCellRules() {
        let table = ZinEntryContext.table
        XCTAssertFalse(table.showsCharacterCount)
        XCTAssertTrue(table.centresValue)
        XCTAssertTrue(table.padsBlankText)
        XCTAssertTrue(table.setsDateFromValue)
        XCTAssertTrue(table.clearsListFromMenu)
        XCTAssertTrue(table.growsMultilineInput)
        XCTAssertFalse(table.separatorSpansContainer, "a rule spans its cell")
        XCTAssertFalse(table.labelsSeparator, "its column heading is its only label (AMSUI.kt:211-231)")
        XCTAssertTrue(table.showsTextAccessories, "a scannable cell keeps its scan button")
        XCTAssertTrue(table.linkifiesText)
        XCTAssertFalse(table.showsStoredTextOnly)
        for context in [ZinEntryContext.form, .inlineListCard] {
            XCTAssertFalse(context.centresValue)
            XCTAssertFalse(context.padsBlankText)
            XCTAssertFalse(context.setsDateFromValue)
            XCTAssertFalse(context.clearsListFromMenu)
            XCTAssertFalse(context.growsMultilineInput)
            XCTAssertTrue(context.separatorSpansContainer)
            XCTAssertTrue(context.labelsSeparator)
        }
    }

    /// A switch group's cell is on for the first choice and off for the
    /// second (AMSUIChoiceGroup.kt:103-105), and shows what is stored.
    func testASwitchCellIsOnForTheFirstChoice() {
        var selection = 1
        let binding = Binding(get: { selection }, set: { selection = $0 })
        let toggle = ZinChoiceGroupFieldView.switchBinding(binding)
        XCTAssertFalse(toggle.wrappedValue)
        toggle.wrappedValue = true
        XCTAssertEqual(selection, 0)
        XCTAssertTrue(toggle.wrappedValue)
        toggle.wrappedValue = false
        XCTAssertEqual(selection, 1)
        selection = -1
        XCTAssertFalse(toggle.wrappedValue, "nothing chosen is off")
    }

    /// Blank read-only text in a cell is a single space, so its row keeps
    /// its height (AMSUITextField.kt:130).
    func testBlankTextInACellIsASpace() {
        XCTAssertEqual(ZinTextFieldView.cellText("", padsBlank: true), " ")
        XCTAssertEqual(ZinTextFieldView.cellText(" \n", padsBlank: true), " ")
        XCTAssertEqual(ZinTextFieldView.cellText("8.00", padsBlank: true), "8.00")
        XCTAssertEqual(ZinTextFieldView.cellText("", padsBlank: false), "")
    }

    /// In a cell the value opens the picker while the field takes input, and
    /// Set goes once there is a value (AMSUIDateField.kt:63-67, 107-111,
    /// 135-139, 180-184) — back as soon as the value is cleared. A form's
    /// date keeps Set and a value that only shows.
    func testADateCellSetsFromItsValue() {
        XCTAssertTrue(ZinDateFieldView.valueOpensPicker(setsDateFromValue: true, enabled: true))
        XCTAssertFalse(ZinDateFieldView.valueOpensPicker(setsDateFromValue: true, enabled: false))
        XCTAssertFalse(ZinDateFieldView.valueOpensPicker(setsDateFromValue: false, enabled: true))

        XCTAssertFalse(ZinDateFieldView.offersSet(setsDateFromValue: true, enabled: true, hasValue: true))
        XCTAssertTrue(ZinDateFieldView.offersSet(setsDateFromValue: true, enabled: true, hasValue: false))
        XCTAssertFalse(ZinDateFieldView.offersSet(setsDateFromValue: true, enabled: false, hasValue: false))
        XCTAssertTrue(ZinDateFieldView.offersSet(setsDateFromValue: false, enabled: true, hasValue: true))
        XCTAssertFalse(ZinDateFieldView.offersSet(setsDateFromValue: false, enabled: false, hasValue: true))
    }

    /// Next moves along the row to the next field that shows and takes
    /// typing, whatever card it sits on — Start and Finish are dates, Hours
    /// is only shown, so Notes is a row's one — and from the row's last
    /// into the next row's, as Android's focus search runs on through the
    /// TableLayout (#F13).
    func testNextMovesAlongTheRowAndOn() throws {
        let (zinData, parent, _) = try store()
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        let notes = try XCTUnwrap(entries[0].fieldWithDataId(Self.notesId) as? AMSTextField)
        let nextNotes = try XCTUnwrap(entries[1].fieldWithDataId(Self.notesId) as? AMSTextField)
        let order = ZinFocusOrder.listCardScreen(table)
        XCTAssertEqual(order.map(ObjectIdentifier.init), [notes, nextNotes].map(ObjectIdentifier.init))
        XCTAssertTrue(ZinFocusOrder.next(after: notes, in: order) === nextNotes, "on into the next row")
        XCTAssertNil(ZinFocusOrder.next(after: nextNotes, in: order), "the table's last")
        parent.messageEditable = false
        XCTAssertTrue(ZinFocusOrder.listCardScreen(table).isEmpty, "a read-only table")
    }

    // MARK: - On screen

    /// The cells take the message's editability on the card's own screen,
    /// allowEdit ignored (ListCardTableFragment.kt:32), and the card's too
    /// embedded (AMSUIEmbeddedListCard.kt:33): each entry's Notes is an
    /// input only then.
    func testWhichCellsTakeInput() throws {
        func inputs(parent edit: @escaping (inout Ams_Protos_Template) -> Void, readOnly: Bool = false,
                    embedded: Bool = false) throws -> Int {
            let (zinData, parent, container) = try store(parent: edit)
            let table = try card(parent)
            _ = try add(2, to: table, zinData: zinData)
            if readOnly {
                parent.messageEditable = false
                table.templates.forEach { $0.messageEditable = false }
            }
            var count = 0
            if embedded {
                let field = try embeddedField(parent)
                let view = ScrollView { ZinEmbeddedView(embedField: field) }.environment(\.displayedForm, parent)
                try hosting(view, container: container, zinData: zinData) { count = inputCount(in: $0) }
            } else {
                try hosting(screen(table, parent: parent), container: container, zinData: zinData) { count = inputCount(in: $0) }
            }
            return count
        }
        XCTAssertEqual(try inputs(parent: { _ in }), 2)
        XCTAssertEqual(try inputs(parent: { $0.listCards[0].allowEdit = false }), 2, "allowEdit isn't asked")
        XCTAssertEqual(try inputs(parent: { _ in }, readOnly: true), 0)
        XCTAssertEqual(try inputs(parent: embedding(), embedded: true), 2)
        XCTAssertEqual(try inputs(parent: embedding { $0.listCards[0].allowEdit = false }, embedded: true), 0)
        XCTAssertEqual(try inputs(parent: embedding(), readOnly: true, embedded: true), 0)
    }

    /// A cell's edit runs its own entry's JS on that entry's data: Start and
    /// Finish set on the first row give that row its Hours, on the card's
    /// screen and embedded alike (Mike's rule; Android runs an embedded
    /// table's cells in the parent's scope, #239).
    func testACellsEditRunsItsEntrysOwnJS() throws {
        for embedded in [false, true] {
            let (zinData, parent, container) = try store(parent: embedded ? embedding() : { _ in })
            let table = try card(parent)
            let entries = try add(2, to: table, zinData: zinData)
            let view: AnyView
            if embedded {
                let root = try XCTUnwrap(parent.rootCard() as? AMSFormCard)
                parent.onCardRendered(root, editable: true, zinData: zinData, displayed: parent)
                view = AnyView(NavigationStack { Form { ZinFormCardView(formCard: root) } }.environment(\.displayedForm, parent))
            } else {
                view = AnyView(screen(table, parent: parent))
            }
            try hosting(view, container: container, zinData: zinData) { _ in
                let before = try XCTUnwrap(entries[1].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue
                try XCTUnwrap(entries[0].fieldWithDataId(Self.startId) as? AMSDateField).longValue = millis(hour: 7, minute: 30)
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                try XCTUnwrap(entries[0].fieldWithDataId(Self.finishId) as? AMSDateField).longValue = millis(hour: 15, minute: 30)
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                XCTAssertEqual(try XCTUnwrap(entries[0].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue, "8.00",
                               embedded ? "embedded" : "its own screen")
                XCTAssertEqual(try XCTUnwrap(entries[1].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue, before,
                               "the other row keeps its own")
            }
        }
    }

    /// Every field is a cell in its own column (`params.column = idx`,
    /// AMSUITable.kt:191-207), whatever its view draws: a photo with no
    /// value and no buttons draws nothing on one row, and that row's later
    /// cells — its Notes — stay under their headings, level with the row
    /// whose photo shows.
    func testACellThatDrawsNothingKeepsItsColumn() throws {
        let (zinData, parent, container) = try store(child: { pb in
            var media = Ams_Protos_Template.MediaField()
            media.label = "Snap"
            media.externalLabel = "Snap"
            media.externalID = Self.snapId
            media.dataID = Self.snapId
            media.order = -1
            media.type = .image
            media.showCaptureBtn = false
            media.showSelectBtn = false
            pb.formCards[0].mediaFields.append(media)
        })
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        try XCTUnwrap(entries[0].fieldWithDataId(Int(Self.snapId)) as? AMSMediaField)
            .capture(image: UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { ctx in
                UIColor.red.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            })
        try hosting(screen(table, parent: parent), container: container, zinData: zinData) { window in
            let notes = inputFrames(in: window, window: window).sorted { $0.minY < $1.minY }
            XCTAssertEqual(notes.count, 2, "each row's Notes")
            guard notes.count == 2 else { return }
            XCTAssertEqual(notes[0].midX, notes[1].midX, accuracy: 1, "the photo that shows nothing keeps its column")
        }
    }

    /// Showing the row or inline screen puts the card's empty list in the
    /// data, which JS then sees as [] (entriesForListCard); a table only
    /// reads it (AMSUITable.kt:71), so JS sees none until an entry is added.
    func testShowingATableLeavesItsListOutOfTheData() throws {
        for asTable in [true, false] {
            let (zinData, parent, container) = try store(parent: { $0.listCards[0].displayAsTable = asTable })
            let table = try card(parent)
            try hosting(screen(table, parent: parent), container: container, zinData: zinData) { _ in
                XCTAssertEqual(table.entryListInData, !asTable, asTable ? "a table" : "the inline editor")
            }
        }
    }

    /// The inline editor alerts as it opens without its child template; a
    /// table says so in its own place instead (AMSUITable.kt:42-46).
    func testATableWithNoChildDoesntAlertAsItOpens() throws {
        for asTable in [true, false] {
            let (zinData, parent, container) = try store(parent: { $0.listCards[0].displayAsTable = asTable }, withChild: false)
            try hosting(screen(try card(parent), parent: parent), container: container, zinData: zinData) { window in
                XCTAssertEqual(presentsAlert(window.rootViewController), !asTable, asTable ? "a table" : "the inline editor")
            }
        }
    }
}
