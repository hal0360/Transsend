//
//  ConcertinaTests.swift
//  TranssendTests
//
//  displayAsTable list cards drawn as Android's concertina (AMSUIConcertina
//  .kt, 7514c9f6), chosen in Settings → Display: the two settings and their
//  defaults, which sections are open and when, a section's title, the
//  embedded title using the field's label, the rows built whether a section
//  is open or not, and Next running through open sections only. A section
//  is the child's first form card laid out as a form (GRADLE_9_CHILDLISTS
//  94bd3b0c): its field sets, its fields alone built, its JS and pickers.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ConcertinaTests: XCTestCase {

    private typealias Key = SystemEnums.Settings.Key
    private typealias State = AMSListCard.ConcertinaState

    private static let tallyId: Int32 = 9990
    private static let snapId: Int32 = 9982
    /// The child's fields used here: Start (5), Finish (6), Hours (12),
    /// Notes (25), the one text input.
    private static let startId = 5
    private static let finishId = 6
    private static let hoursId = 12
    private static let notesId = 25

    private var suite: UserDefaults!
    private var suiteName = ""
    private var savedStore: UserDefaults = .standard
    private var containers: [ModelContainer] = []

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "ConcertinaTests-\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
        savedStore = ZinSettings.store
        ZinSettings.store = suite
    }

    override func tearDown() async throws {
        ZinSettings.store = savedStore
        suite.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    // MARK: - Fixtures

    private func useConcertina(openAll: Bool = false) {
        suite.set(SystemEnums.Settings.ListTableLayout.concertina.rawValue, forKey: Key.listTableLayout)
        suite.set(openAll, forKey: Key.concertinaOpenAll)
    }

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
    /// embeddable — and, unless `withChild` is false, its child.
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
    /// field labelled "Entries" whose showLabel is `showLabel`.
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

    /// The child's summary: its Notes.
    private func summarisesNotes(_ pb: inout Ams_Protos_Template) {
        var part = Ams_Protos_Template.SummaryTemplate.Part()
        part.order = 0
        part.type = .data
        part.dataID = Int32(Self.notesId)
        var summary = Ams_Protos_Template.SummaryTemplate()
        summary.part = [part]
        pb.summaryTemplate = summary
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

    private func notes(_ entry: AMSTemplate) throws -> AMSTextField {
        try XCTUnwrap(entry.fieldWithDataId(Self.notesId) as? AMSTextField)
    }

    private func open(_ card: AMSListCard, embedded: Bool) -> [Bool] {
        card.templates.map { card.isConcertinaSectionOpen($0, embedded: embedded) }
    }

    private func millis(hour: Int, minute: Int) -> Int64 {
        Int64(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!.timeIntervalSince1970) * 1000
    }

    /// `view` shown in a window of its own, tall enough that a List lays out
    /// every row, for `body`.
    private func hosting(_ view: some View, container: ModelContainer, zinData: ZinData,
                         _ body: (UIWindow) throws -> Void) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 3000)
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

    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    }

    /// The card's own screen on a stack, for the form `parent`.
    private func screen(_ card: AMSListCard, parent: AMSTemplate) -> some View {
        NavigationStack { ZinListCardView(listCard: card) }
            .environment(\.displayedForm, parent)
    }

    /// The parent's root card as its screen shows it, built as it shows.
    private func form(_ parent: AMSTemplate, zinData: ZinData) throws -> some View {
        let root = try XCTUnwrap(parent.rootCard() as? AMSFormCard)
        parent.onCardRendered(root, editable: parent.messageEditable, zinData: zinData, displayed: parent)
        return NavigationStack { Form { ZinFormCardView(formCard: root) } }.environment(\.displayedForm, parent)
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

    // MARK: - Settings (C1)

    /// Android's Display category: List Table Layout, Table unless it holds
    /// exactly "concertina", and Open All Concertina Sections, off
    /// (preferences.xml:59-78, strings.xml:407-425, AMSLibController.java:
    /// 477-487) — with Android's titles and summaries.
    func testTheDisplaySettingsDefaultToATableAndOneSectionAtATime() {
        XCTAssertEqual(SystemEnums.Settings.listTableLayout, "table")
        XCTAssertFalse(SystemEnums.Settings.concertinaOpenAll)
        XCTAssertFalse(ZinSettings.listsAsConcertina)
        XCTAssertFalse(ZinSettings.concertinaOpenAll)
        XCTAssertEqual(SystemEnums.Settings.ListTableLayout.allCases.map(\.rawValue), ["table", "concertina"])
        XCTAssertEqual(SystemEnums.Settings.ListTableLayout.allCases.map(\.title), ["Table", "Concertina"])

        let display = SystemEnums.Settings.Display.self
        XCTAssertEqual(display.sectionTitle, "Display")
        XCTAssertEqual(display.listTableLayoutTitle, "List Table Layout")
        XCTAssertEqual(display.listTableLayoutSummary, "How lists are shown when the template asks for a table layout.")
        XCTAssertEqual(display.concertinaOpenAllTitle, "Open All Concertina Sections")
        XCTAssertEqual(display.concertinaOpenAllSummary,
                       "Show every concertina section open and let several stay open at once. When off, one section is open at a time.")

        suite.set("concertina", forKey: Key.listTableLayout)
        XCTAssertTrue(ZinSettings.listsAsConcertina)
        for other in ["table", "Concertina", "grid", ""] {
            suite.set(other, forKey: Key.listTableLayout)
            XCTAssertFalse(ZinSettings.listsAsConcertina, other)
        }
        suite.set(true, forKey: Key.concertinaOpenAll)
        XCTAssertTrue(ZinSettings.concertinaOpenAll)
    }

    /// Android has no restriction key for either (its restrictions map and
    /// schema, AMSLibController.java:100-125), so a managed configuration
    /// sets neither, whatever it names.
    func testNoManagedConfigurationSetsTheDisplaySettings() {
        suite.set(["embedded_list_layout": "concertina", "AMSEmbeddedListLayout": "concertina",
                   "concertina_open_all": true, "AMSConcertinaOpenAll": true],
                  forKey: SystemEnums.Settings.managedConfigurationKey)
        XCTAssertFalse(ZinSettings.listsAsConcertina)
        XCTAssertFalse(ZinSettings.concertinaOpenAll)
    }

    // MARK: - Open and closed (C4)

    /// One at a time: nothing opens on the first rebuild; opening a section
    /// closes the other; a count grown since the last rebuild opens the last
    /// entry alone; entries that have gone are forgotten
    /// (AMSUIConcertina.kt:98-146).
    func testOneAtATimeOpensNothingFirstThenOnlyTheEntryJustAdded() {
        let objects = (0..<4).map { _ in NSObject() }
        let (a, b, c, d) = (ObjectIdentifier(objects[0]), ObjectIdentifier(objects[1]),
                            ObjectIdentifier(objects[2]), ObjectIdentifier(objects[3]))
        var state = State()
        XCTAssertEqual(state.lastCount, -1)
        state.rebuilt(entries: [a, b], openAll: false)
        XCTAssertEqual(state.lastCount, 2)
        XCTAssertFalse(state.isOpen(a, openAll: false) || state.isOpen(b, openAll: false), "nothing open at first")

        state.toggle(a, openAll: false)
        XCTAssertTrue(state.isOpen(a, openAll: false))
        state.toggle(b, openAll: false)
        XCTAssertFalse(state.isOpen(a, openAll: false), "opening one closes the other")
        XCTAssertTrue(state.isOpen(b, openAll: false))
        state.toggle(b, openAll: false)
        XCTAssertFalse(state.isOpen(b, openAll: false), "and it closes again")

        state.toggle(a, openAll: false)
        state.rebuilt(entries: [a, b, c], openAll: false)
        XCTAssertEqual(state.expanded, [c], "the entry just added opens alone")

        state.rebuilt(entries: [a, c], openAll: false)
        XCTAssertEqual(state.expanded, [c], "a delete closes nothing else")
        state.rebuilt(entries: [a], openAll: false)
        XCTAssertTrue(state.expanded.isEmpty, "a deleted entry is forgotten")
        state.rebuilt(entries: [a], openAll: false)
        XCTAssertTrue(state.expanded.isEmpty, "the same count opens nothing")
        state.rebuilt(entries: [a, d], openAll: false)
        XCTAssertEqual(state.expanded, [d])
    }

    /// Open All: every section open, new ones included; each closes and
    /// opens on its own, the others staying as they are.
    func testOpenAllOpensEverySectionAndEachClosesOnItsOwn() {
        let objects = (0..<3).map { _ in NSObject() }
        let (a, b, c) = (ObjectIdentifier(objects[0]), ObjectIdentifier(objects[1]), ObjectIdentifier(objects[2]))
        var state = State()
        state.rebuilt(entries: [a, b], openAll: true)
        XCTAssertTrue(state.isOpen(a, openAll: true) && state.isOpen(b, openAll: true))
        state.toggle(a, openAll: true)
        XCTAssertFalse(state.isOpen(a, openAll: true))
        XCTAssertTrue(state.isOpen(b, openAll: true), "closing one leaves the other open")
        state.toggle(b, openAll: true)
        state.rebuilt(entries: [a, b, c], openAll: true)
        XCTAssertEqual([a, b, c].map { state.isOpen($0, openAll: true) }, [false, false, true], "a new entry is open")
        state.toggle(a, openAll: true)
        XCTAssertEqual([a, b, c].map { state.isOpen($0, openAll: true) }, [true, false, true])
        state.rebuilt(entries: [c], openAll: true)
        XCTAssertTrue(state.collapsed.isEmpty, "deleted entries are forgotten")
    }

    /// On the card's own screen the state lasts as long as the message is
    /// open — Android's activity-scoped ViewModel — and is rebuilt with the
    /// rows: an add opens the new entry alone, a delete forgets its own. The
    /// embedded view's state is its own (ListCardTableFragment.kt:15-21).
    func testTheCardsOwnScreenOpensTheEntryAddedAndForgetsTheOneDeleted() throws {
        useConcertina()
        let (zinData, parent, _) = try store()
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        table.renderRows(editable: true, zinData: zinData, displayed: parent, embedded: false)
        XCTAssertEqual(open(table, embedded: false), [false, false], "nothing open as the screen first shows")

        guard case .added(_, false) = ZinListCardTable.add(to: table, embedded: false, editable: true,
                                                           displayed: parent, zinData: zinData) else {
            return XCTFail("added in place")
        }
        XCTAssertEqual(open(table, embedded: false), [false, false, true])

        table.toggleConcertinaSection(entries[0], embedded: false)
        XCTAssertEqual(open(table, embedded: false), [true, false, false])
        table.renderRows(editable: true, zinData: zinData, displayed: parent, embedded: false)
        XCTAssertEqual(open(table, embedded: false), [true, false, false], "shown again, as it was left")

        ZinListCardTable.delete(entries[0], from: table, editable: true, displayed: parent, zinData: zinData)
        XCTAssertEqual(open(table, embedded: false), [false, false])
        XCTAssertTrue(table.concertina(embedded: false).expanded.isEmpty)
        XCTAssertEqual(table.concertina(embedded: true).lastCount, -1, "the embedded state isn't touched")
    }

    /// Embedded, the state is the embedded view's: made afresh each time the
    /// form card holding it is built, nothing then open, and kept through
    /// the view's own add, delete and value-change refreshes
    /// (AMSUIEmbeddedListCard.kt:36-100).
    func testAnEmbeddedConcertinaStartsAfreshEachTimeItsFormCardIsBuilt() throws {
        useConcertina()
        let (zinData, parent, _) = try store(parent: embedding())
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        let root = try XCTUnwrap(parent.rootCard() as? AMSFormCard)
        parent.onCardRendered(root, editable: true, zinData: zinData, displayed: parent)
        XCTAssertEqual(open(table, embedded: true), [false, false])

        table.toggleConcertinaSection(entries[1], embedded: true)
        guard case .added(_, false) = ZinListCardTable.add(to: table, embedded: true, editable: true,
                                                           displayed: parent, zinData: zinData) else {
            return XCTFail("added under the form")
        }
        XCTAssertEqual(open(table, embedded: true), [false, false, true], "the new entry opens, the other closes")

        // A JS result that changes the card's entries: the value change
        // Android's embedded view refreshes on.
        _ = try add(1, to: table, zinData: zinData)
        parent.listCardEntriesReplaced(table, zinData: zinData, displayed: parent)
        XCTAssertEqual(open(table, embedded: true), [false, false, false, true])

        parent.onCardRendered(root, editable: true, zinData: zinData, displayed: parent)
        XCTAssertEqual(open(table, embedded: true), [false, false, false, false], "a new view, a new state")
        XCTAssertEqual(table.concertina(embedded: true).lastCount, 4)
        XCTAssertEqual(table.concertina(embedded: false).lastCount, -1, "the card's own screen keeps its own")
    }

    /// An entry the state remembers stays alive until the state forgets it,
    /// however it left the card — here a remote load's `load(rows:)`, which
    /// drops the entries with no rebuild on the card's own screen. Freed, its
    /// identity could be a new entry's, which would open (or, with Open
    /// All, close) a section nobody touched: Android's partitionId is never
    /// reused.
    func testARememberedEntryIsHeldUntilTheStateForgetsIt() throws {
        for openAll in [false, true] {
            useConcertina(openAll: openAll)
            let (zinData, parent, _) = try store()
            let table = try card(parent)
            weak var toggled: AMSTemplate?
            weak var untouched: AMSTemplate?
            try autoreleasepool {
                let entries = try add(2, to: table, zinData: zinData)
                table.renderRows(editable: true, zinData: zinData, displayed: parent, embedded: false)
                table.toggleConcertinaSection(entries[1], embedded: false)
                toggled = entries[1]
                untouched = entries[0]
                table.load(rows: [])
            }
            XCTAssertNotNil(toggled, "held while its section is remembered (openAll \(openAll))")
            XCTAssertEqual(table.concertina(embedded: false).named, [ObjectIdentifier(try XCTUnwrap(toggled))])
            XCTAssertNil(untouched, "an entry the state doesn't name isn't held (openAll \(openAll))")

            table.renderRows(editable: true, zinData: zinData, displayed: parent, embedded: false)
            XCTAssertTrue(table.concertina(embedded: false).named.isEmpty)
            XCTAssertNil(toggled, "let go once forgotten (openAll \(openAll))")
        }
    }

    /// A message never sees another's: each open decodes its own template,
    /// whose card starts with nothing open.
    func testEachMessagesCardHasItsOwnState() throws {
        useConcertina()
        let (zinData, first, _) = try store()
        let firstCard = try card(first)
        let entries = try add(2, to: firstCard, zinData: zinData)
        firstCard.renderRows(editable: true, zinData: zinData, displayed: first, embedded: false)
        firstCard.toggleConcertinaSection(entries[1], embedded: false)
        let second = try XCTUnwrap(zinData.templateFor(numericId: first.templateId))
        let secondCard = try card(second)
        XCTAssertEqual(secondCard.concertina(embedded: false), State())
        XCTAssertEqual(secondCard.concertina(embedded: true), State())
    }

    // MARK: - Built as the table is (C2)

    /// Every entry is built as a table row is — defaults put, value changes
    /// run — shut or open, and opening or closing a section runs nothing:
    /// "Built even while collapsed" (AMSUIConcertina.kt:219-226).
    func testClosedSectionsAreBuiltAndOpeningOneRunsNothing() throws {
        useConcertina()
        let (zinData, parent, container) = try store(parent: embedding(), child: countsBuilds)
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        let view = try form(parent, zinData: zinData)
        XCTAssertEqual(entries.map(tally), ["b", "b"], "built, though no section is open")
        try hosting(view, container: container, zinData: zinData) { _ in
            table.toggleConcertinaSection(entries[0], embedded: true)
            settle()
            table.toggleConcertinaSection(entries[1], embedded: true)
            settle()
            table.toggleConcertinaSection(entries[1], embedded: true)
            settle()
            XCTAssertEqual(entries.map(tally), ["b", "b"], "opening and closing ran nothing")
        }
    }

    // MARK: - Titles (C2, C3)

    /// A section is named by the child's summary against the entry's data;
    /// blank, by the card's name and its number; with no name either,
    /// "Entry" and its number (AMSUIConcertina.kt:235-250).
    func testASectionIsNamedByItsSummaryElseTheCardsNameAndNumber() throws {
        let (zinData, parent, _) = try store(child: summarisesNotes)
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        XCTAssertEqual(ZinListCardConcertina.entryTitle(entries[1], position: 1, in: table, zinData: zinData),
                       "Timesheet Entry 2")
        try notes(entries[0]).stringValue = "Late start"
        XCTAssertEqual(ZinListCardConcertina.entryTitle(entries[0], position: 0, in: table, zinData: zinData), "Late start")
        try notes(entries[1]).stringValue = "   "
        XCTAssertEqual(ZinListCardConcertina.entryTitle(entries[1], position: 1, in: table, zinData: zinData),
                       "Timesheet Entry 2", "a blank summary is no summary")

        let (unnamedData, unnamed, _) = try store(parent: { $0.listCards[0].name = " " })
        let unnamedCard = try card(unnamed)
        let first = try XCTUnwrap(add(1, to: unnamedCard, zinData: unnamedData).first)
        XCTAssertEqual(ZinListCardConcertina.entryTitle(first, position: 0, in: unnamedCard, zinData: unnamedData), "Entry 1")
    }

    /// Embedded, the title is the field's label, on a table (C3:
    /// `getTitleLabel(…, f.label)`) and a concertina alike; on the card's own
    /// screen, the card's name. A concertina shows its title embedded when
    /// the field shows its label, embeddable or not (`addTitle`); on its own
    /// screen when the card is embeddable, as the table does, since there is
    /// no Insert New for one.
    func testTheTitleIsTheFieldsLabelEmbeddedAndTheCardsNameOnItsOwnScreen() throws {
        let (_, shown, _) = try store(parent: embedding(showLabel: true))
        let shownCard = try card(shown)
        let field = try embeddedField(shown)
        XCTAssertEqual(ZinListCardTable.titleText(shownCard, embeddedField: field), "Entries")
        XCTAssertEqual(ZinListCardTable.titleText(shownCard, embeddedField: nil), "Timesheet Entry")
        XCTAssertTrue(ZinListCardConcertina.showsTitle(shownCard, embeddedField: field))
        XCTAssertTrue(ZinListCardConcertina.showsTitle(shownCard, embeddedField: nil), "embeddable, on its own screen")

        let (_, unlabelled, _) = try store(parent: embedding(showLabel: false))
        XCTAssertFalse(ZinListCardConcertina.showsTitle(try card(unlabelled), embeddedField: try embeddedField(unlabelled)))

        let (_, notEmbeddable, _) = try store(parent: embedding(showLabel: true) { $0.listCards[0].embedable = false })
        let plainCard = try card(notEmbeddable)
        XCTAssertTrue(ZinListCardConcertina.showsTitle(plainCard, embeddedField: try embeddedField(notEmbeddable)),
                      "embedded, the card needn't be embeddable")
        XCTAssertFalse(ZinListCardTable.showsTitle(plainCard, embeddedField: try embeddedField(notEmbeddable)),
                       "where the table's does")
        XCTAssertFalse(ZinListCardConcertina.showsTitle(plainCard, embeddedField: nil), "Insert New adds instead")
    }

    // MARK: - Next (C2)

    /// Next runs through the open sections' text fields only, in order; a
    /// closed section's have no views. The table keeps its own order.
    func testNextRunsThroughOpenSectionsOnly() throws {
        useConcertina()
        let (zinData, parent, _) = try store()
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        table.renderRows(editable: true, zinData: zinData, displayed: parent, embedded: false)
        XCTAssertTrue(ZinFocusOrder.listCardScreen(table).isEmpty, "nothing open")
        table.toggleConcertinaSection(entries[1], embedded: false)
        XCTAssertEqual(ZinFocusOrder.listCardScreen(table).map(ObjectIdentifier.init), [ObjectIdentifier(try notes(entries[1]))])

        suite.set(true, forKey: Key.concertinaOpenAll)
        XCTAssertEqual(ZinFocusOrder.listCardScreen(table).map(ObjectIdentifier.init),
                       try entries.map { ObjectIdentifier(try notes($0)) })
        parent.messageEditable = false
        table.templates.forEach { $0.messageEditable = false }
        XCTAssertTrue(ZinFocusOrder.listCardScreen(table).isEmpty, "a read-only message")

        let (embeddedData, embeddedParent, _) = try store(parent: embedding())
        let embeddedCard = try card(embeddedParent)
        let embeddedEntries = try add(2, to: embeddedCard, zinData: embeddedData)
        let root = try XCTUnwrap(embeddedParent.rootCard() as? AMSFormCard)
        suite.set(false, forKey: Key.concertinaOpenAll)
        embeddedParent.onCardRendered(root, editable: true, zinData: embeddedData, displayed: embeddedParent)
        let entryNotes = try embeddedEntries.map { ObjectIdentifier(try notes($0)) }
        XCTAssertFalse(ZinFocusOrder.form(root).map(ObjectIdentifier.init).contains { entryNotes.contains($0) })
        embeddedCard.toggleConcertinaSection(embeddedEntries[0], embedded: true)
        let order = ZinFocusOrder.form(root).map(ObjectIdentifier.init)
        XCTAssertTrue(order.contains(entryNotes[0]))
        XCTAssertFalse(order.contains(entryNotes[1]))

        suite.set("table", forKey: Key.listTableLayout)
        let tableOrder = ZinFocusOrder.form(root).map(ObjectIdentifier.init)
        XCTAssertTrue(tableOrder.contains(entryNotes[0]) && tableOrder.contains(entryNotes[1]), "a table's every row")
    }

    // MARK: - On screen

    /// The card's own screen shows a section's fields only while it is open,
    /// taking the message's editability as the table's cells do.
    func testTheCardsOwnScreenShowsOnlyTheOpenSectionsFields() throws {
        useConcertina()
        let (zinData, parent, container) = try store()
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        try hosting(screen(table, parent: parent), container: container, zinData: zinData) { window in
            XCTAssertEqual(inputCount(in: window), 0, "nothing open")
            table.toggleConcertinaSection(entries[0], embedded: false)
            settle()
            XCTAssertEqual(inputCount(in: window), 1, "the open section's Notes")
            table.toggleConcertinaSection(entries[1], embedded: false)
            settle()
            XCTAssertEqual(inputCount(in: window), 1, "one at a time")
            suite.set(true, forKey: Key.concertinaOpenAll)
            table.toggleConcertinaSection(entries[1], embedded: false)
            table.toggleConcertinaSection(entries[1], embedded: false)
            settle()
            XCTAssertEqual(inputCount(in: window), 2, "Open All")
        }

        let (readOnlyData, readOnly, readOnlyContainer) = try store()
        let readOnlyCard = try card(readOnly)
        _ = try add(2, to: readOnlyCard, zinData: readOnlyData)
        readOnly.messageEditable = false
        readOnlyCard.templates.forEach { $0.messageEditable = false }
        suite.set(true, forKey: Key.concertinaOpenAll)
        try hosting(screen(readOnlyCard, parent: readOnly), container: readOnlyContainer, zinData: readOnlyData) { window in
            XCTAssertEqual(inputCount(in: window), 0, "a read-only message's open sections")
        }
    }

    /// Embedded, the sections are rows of the form; their fields take the
    /// card's editability (`listIsEditable`, AMSUIEmbeddedListCard.kt:33).
    func testAnEmbeddedConcertinasFieldsTakeTheCardsEditability() throws {
        useConcertina(openAll: true)
        for allowEdit in [true, false] {
            let (zinData, parent, container) = try store(parent: embedding { $0.listCards[0].allowEdit = allowEdit })
            _ = try add(2, to: try card(parent), zinData: zinData)
            try hosting(try form(parent, zinData: zinData), container: container, zinData: zinData) { window in
                XCTAssertEqual(inputCount(in: window), allowEdit ? 2 : 0)
            }
        }
    }

    /// A field's edit in an open section runs its own entry's JS on that
    /// entry's data, on the card's screen and embedded alike (Mike's rule,
    /// through the entry dispatcher): Start and Finish set on the first
    /// entry give it its Hours; the second keeps its own.
    func testASectionsEditRunsItsEntrysOwnJS() throws {
        useConcertina(openAll: true)
        for embedded in [false, true] {
            let (zinData, parent, container) = try store(parent: embedded ? embedding() : { _ in })
            let table = try card(parent)
            let entries = try add(2, to: table, zinData: zinData)
            let view = embedded ? AnyView(try form(parent, zinData: zinData)) : AnyView(screen(table, parent: parent))
            try hosting(view, container: container, zinData: zinData) { _ in
                let before = try XCTUnwrap(entries[1].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue
                try XCTUnwrap(entries[0].fieldWithDataId(Self.startId) as? AMSDateField).longValue = millis(hour: 7, minute: 30)
                settle()
                try XCTUnwrap(entries[0].fieldWithDataId(Self.finishId) as? AMSDateField).longValue = millis(hour: 15, minute: 30)
                settle()
                XCTAssertEqual(try XCTUnwrap(entries[0].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue, "8.00",
                               embedded ? "embedded" : "its own screen")
                XCTAssertEqual(try XCTUnwrap(entries[1].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue, before,
                               "the other entry keeps its own")
            }
        }
    }

    /// The table is still the default, and a concertina is rows of the form
    /// holding it where the table sits in the field's one row.
    func testTheTableIsTheDefaultAndAConcertinaIsRowsOfTheForm() throws {
        let (_, parent, _) = try store(parent: embedding())
        let field = try embeddedField(parent)
        XCTAssertFalse(ZinEmbeddedView.drawsOwnRows(field))
        useConcertina()
        XCTAssertTrue(ZinEmbeddedView.drawsOwnRows(field))
    }

    // MARK: - A section is the child's full form (CL1)

    // GRADLE_9_CHILDLISTS 86e7dd0d: `entrySection` and a flat embedded entry
    // lay out `childFormViews` — every form card of `displayableCards`
    // through `buildLayout`, with its command buttons, by its card's rule
    // (AMSUI.kt:184-211) — where 94bd3b0c laid out the first form card alone.

    private static let supervisorId = 40
    private static let crewId = 41
    private static let crewAId = 42
    private static let crewBId = 43
    private static let hiddenId = 44
    private static let extraSnapId: Int32 = 9983
    private static let remedialsId = 28
    private static let jobId = 7
    private static let jobListId: Int64 = 3368378763109816570

    private func textField(_ id: Int, _ label: String, order: Int32, fieldSet: Int32? = nil) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = Int32(id)
        f.dataID = Int32(id)
        f.order = order
        f.type = .singleLine
        f.showLabel = true
        if let fieldSet { f.fieldSetID = fieldSet }
        return f
    }

    private func formCard(_ name: String, id: Int32, order: Int32, fields: [Ams_Protos_Template.TextField]) -> Ams_Protos_Template.FormCard {
        var c = Ams_Protos_Template.FormCard()
        c.name = name
        c.root = false
        c.externalID = id
        c.order = order
        c.textFields = fields
        return c
    }

    /// An "Extra" form card after the root card, with a Supervisor input.
    private func withExtraCard(_ pb: inout Ams_Protos_Template) {
        pb.formCards.append(formCard("Extra", id: 2, order: 1, fields: [textField(Self.supervisorId, "Supervisor", order: 0)]))
    }

    /// A list card sorting ahead of every form card, then a "Header" form
    /// card that isn't the root, the root card, and the Extra card.
    private func headed(_ pb: inout Ams_Protos_Template) {
        var sub = Ams_Protos_Template.ListCard()
        sub.name = "Sub"
        sub.externalID = 50
        sub.dataID = 50
        sub.order = -2
        sub.root = false
        sub.childTemplateID = "nowhere"
        sub.childTemplateNumericID = 424242
        pb.listCards.append(sub)
        pb.formCards.append(formCard("Header", id: 3, order: -1, fields: [textField(Self.crewId, "Crew", order: 0)]))
        withExtraCard(&pb)
    }

    /// A set a field in is shown only while Remedials is Yes.
    private func shownWhileRemedials() -> Ams_Protos_Template.VisibilityConfig {
        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value
        rule.comparison = .contains
        rule.dataID = Int32(Self.remedialsId)
        rule.valueType = .intList
        rule.intListValue = [1]
        var vis = Ams_Protos_Template.VisibilityConfig()
        vis.action = .show
        vis.grouping = .and
        vis.rule = [rule]
        return vis
    }

    /// After Notes on the root card: Crew A and Crew B in a horizontal set,
    /// then Hidden in a set shown only while Remedials is Yes. And the Extra
    /// card.
    private func withFieldSets(_ pb: inout Ams_Protos_Template) {
        var across = Ams_Protos_Template.FieldSet()
        across.externalID = 1
        across.name = "Crew"
        across.layoutHorizontal = true
        var hidden = Ams_Protos_Template.FieldSet()
        hidden.externalID = 2
        hidden.name = "Hidden"
        hidden.visibility = shownWhileRemedials()
        pb.formCards[0].fieldSet = [across, hidden]
        pb.formCards[0].textFields += [textField(Self.crewAId, "Crew A", order: 20, fieldSet: 1),
                                       textField(Self.crewBId, "Crew B", order: 21, fieldSet: 1),
                                       textField(Self.hiddenId, "Hidden", order: 22, fieldSet: 2)]
        withExtraCard(&pb)
    }

    /// Start and Finish, whose values give Hours by the child's JS, in one
    /// horizontal set.
    private func timesSideBySide(_ pb: inout Ams_Protos_Template) {
        var across = Ams_Protos_Template.FieldSet()
        across.externalID = 1
        across.name = "Times"
        across.layoutHorizontal = true
        pb.formCards[0].fieldSet = [across]
        for i in pb.formCards[0].dateFields.indices { pb.formCards[0].dateFields[i].fieldSetID = 1 }
    }

    /// The parent's root card, embedding the concertina, as its screen
    /// builds it, or the card's own screen as it shows.
    private func built(_ parent: AMSTemplate, embedded: Bool, zinData: ZinData) throws -> AnyView {
        if embedded { return AnyView(try form(parent, zinData: zinData)) }
        try card(parent).renderRows(editable: true, zinData: zinData, displayed: parent, embedded: false)
        return AnyView(screen(try card(parent), parent: parent))
    }

    /// Next's order through whatever shows the concertina.
    private func stops(_ parent: AMSTemplate, embedded: Bool) throws -> [ZinFocusOrder.Stop] {
        embedded ? ZinFocusOrder.formStops(try XCTUnwrap(parent.rootCard() as? AMSFormCard))
                 : ZinFocusOrder.listCardScreenStops(try card(parent))
    }

    private func dataIds(_ stops: [ZinFocusOrder.Stop]) -> [Int] {
        stops.map(\.field.dataId)
    }

    /// Every form card in card order, the list card sorting first passed
    /// over: Header, the root card, Extra — each shown, live and in Next's
    /// order, on the card's own screen and embedded (`childFormViews`,
    /// GRADLE_9_CHILDLISTS 86e7dd0d). A table has every form card too.
    func testASectionIsEveryFormCardOfTheChildInCardOrder() throws {
        useConcertina()
        for embedded in [false, true] {
            let (zinData, parent, container) = try store(parent: embedded ? embedding() : { _ in }, child: headed)
            let table = try card(parent)
            let entries = try add(2, to: table, zinData: zinData)
            let entry = entries[0]
            XCTAssertTrue(entry.cards.first is AMSListCard, "a list card sorts first")
            XCTAssertEqual(entry.childFormCards.map(\.name), ["Header", "Time Hour Entry", "Extra"])
            let header = try XCTUnwrap(entry.childFormCards.first)
            XCTAssertEqual(header.name, "Header")
            XCTAssertFalse(header.root)
            let root = try XCTUnwrap(entry.rootCard() as? AMSFormCard)
            XCTAssertEqual(root.name, "Time Hour Entry")

            let view = try built(parent, embedded: embedded, zinData: zinData)
            for e in entries {
                XCTAssertTrue(e.isLive(cardId: header.cardId), "built as its section is (embedded \(embedded))")
                XCTAssertTrue(e.isLive(cardId: root.cardId))
                XCTAssertTrue(e.isLive(cardId: 2), "and the Extra card")
            }
            table.toggleConcertinaSection(entry, embedded: embedded)
            XCTAssertEqual(dataIds(try stops(parent, embedded: embedded)), [Self.crewId, Self.notesId, Self.supervisorId],
                           "the Header's Crew, the root card's Notes, Extra's Supervisor")
            try hosting(view, container: container, zinData: zinData) { window in
                XCTAssertEqual(inputCount(in: window), 3, embedded ? "embedded" : "its own screen")
            }
        }

        suite.set("table", forKey: Key.listTableLayout)
        let (zinData, parent, _) = try store(child: headed)
        let table = try card(parent)
        let entry = try XCTUnwrap(add(1, to: table, zinData: zinData).first)
        table.renderRows(editable: true, zinData: zinData, displayed: parent, embedded: false)
        for card in entry.cards.compactMap({ $0 as? AMSFormCard }) {
            XCTAssertTrue(entry.isLive(cardId: card.cardId), "a table's row is every form card (\(card.name))")
        }
    }

    /// Every form card of a section is built, as a table's row is: a
    /// capture photo on another form card raises its change in both, open
    /// or not.
    func testEveryCardOfASectionIsBuilt() throws {
        func extraSnap(_ pb: inout Ams_Protos_Template) {
            countsBuilds(&pb)
            var media = Ams_Protos_Template.MediaField()
            media.label = "Extra Snap"
            media.externalLabel = "ExtraSnap"
            media.externalID = Self.extraSnapId
            media.dataID = Self.extraSnapId
            media.order = 1
            media.type = .image
            var extra = formCard("Extra", id: 2, order: 1, fields: [])
            extra.mediaFields = [media]
            pb.formCards.append(extra)
            pb.jsFunctions += "\nfunction extra(m) { return { data: { Tally: (m.Tally || '') + 'x' } }; }"
            var action = Ams_Protos_Template.Action()
            action.type = .jsFunction
            action.jsFunctionName = "extra"
            var e = Ams_Protos_Template.Event()
            e.type = .valueChange
            e.sourceDataID = [Self.extraSnapId]
            action.event = e
            pb.action.append(action)
        }
        for layout in ["concertina", "table"] {
            for embedded in [false, true] {
                suite.set(layout, forKey: Key.listTableLayout)
                let (zinData, parent, _) = try store(parent: embedded ? embedding() : { _ in }, child: extraSnap)
                let entries = try add(2, to: try card(parent), zinData: zinData)
                _ = try built(parent, embedded: embedded, zinData: zinData)
                XCTAssertEqual(entries.map(tally), ["bx", "bx"], "\(layout), embedded \(embedded)")
            }
        }
    }

    /// Field sets shape a section as they do a form: a horizontal set's
    /// fields share one row, and a set's rule hides its fields, whose inputs
    /// Next then passes over, until the rule holds. The Extra card follows.
    func testFieldSetsShapeASection() throws {
        useConcertina()
        for embedded in [false, true] {
            let (zinData, parent, container) = try store(parent: embedded ? embedding() : { _ in }, child: withFieldSets)
            let table = try card(parent)
            let entries = try add(2, to: table, zinData: zinData)
            let view = try built(parent, embedded: embedded, zinData: zinData)
            table.toggleConcertinaSection(entries[0], embedded: embedded)

            let order = try stops(parent, embedded: embedded)
            XCTAssertEqual(dataIds(order), [Self.notesId, Self.crewAId, Self.crewBId, Self.supervisorId],
                           "embedded \(embedded)")
            let crewA = try XCTUnwrap(entries[0].fieldWithDataId(Self.crewAId))
            XCTAssertEqual(order[1].row, ZinFocusRow(crewA))
            XCTAssertEqual(order[2].row, ZinFocusRow(crewA), "Crew B shares Crew A's row")
            XCTAssertNotEqual(order[0].row, ZinFocusRow(crewA))
            try hosting(view, container: container, zinData: zinData) { window in
                XCTAssertEqual(inputCount(in: window), 4, "Notes, Crew A, Crew B and Supervisor")
            }

            try XCTUnwrap(entries[0].fieldWithDataId(Self.remedialsId) as? AMSChoiceGroupField).singleValue = 1
            XCTAssertEqual(dataIds(try stops(parent, embedded: embedded)),
                           [Self.notesId, Self.crewAId, Self.crewBId, Self.hiddenId, Self.supervisorId],
                           "its set's rule holds")
        }
    }

    /// Android's `.first()` throws for a child with no form card, so its
    /// concertina never draws. Here each section has its header alone:
    /// nothing is built, nothing is live, nothing takes typing.
    func testAChildWithNoFormCardHasItsHeaderAlone() throws {
        func listOnly(_ pb: inout Ams_Protos_Template) {
            var only = Ams_Protos_Template.ListCard()
            only.name = "Only"
            only.root = true
            only.externalID = 60
            only.dataID = 60
            only.childTemplateID = "nowhere"
            only.childTemplateNumericID = 424242
            pb.formCards = []
            pb.listCards = [only]
        }
        useConcertina(openAll: true)
        for embedded in [false, true] {
            let (zinData, parent, container) = try store(parent: embedded ? embedding() : { _ in }, child: listOnly)
            let table = try card(parent)
            let entries = try add(2, to: table, zinData: zinData)
            XCTAssertTrue(entries[0].childFormCards.isEmpty)
            let view = try built(parent, embedded: embedded, zinData: zinData)
            XCTAssertFalse(entries[0].isLive(cardId: 60))
            XCTAssertTrue(open(table, embedded: embedded).allSatisfy { $0 })
            XCTAssertTrue(try stops(parent, embedded: embedded).isEmpty)
            XCTAssertEqual(ZinListCardConcertina.entryTitle(entries[1], position: 1, in: table, zinData: zinData),
                           "Timesheet Entry 2")
            try hosting(view, container: container, zinData: zinData) { window in
                XCTAssertEqual(inputCount(in: window), 0, embedded ? "embedded" : "its own screen")
            }
        }
    }

    /// A field in a horizontal set still runs its own entry's JS on its
    /// edit, where Android's section drops the change on a relay nothing
    /// reads: Start and Finish side by side give the first entry its Hours.
    func testASectionsFieldInAHorizontalSetRunsItsEntrysJS() throws {
        useConcertina(openAll: true)
        for embedded in [false, true] {
            let (zinData, parent, container) = try store(parent: embedded ? embedding() : { _ in }, child: timesSideBySide)
            let entries = try add(2, to: try card(parent), zinData: zinData)
            let start = try XCTUnwrap(entries[0].fieldWithDataId(Self.startId))
            XCTAssertTrue(try XCTUnwrap(entries[0].childFormCards.first).fieldRuns().contains { $0.isHorizontal && $0.fields.first === start })
            try hosting(try built(parent, embedded: embedded, zinData: zinData), container: container, zinData: zinData) { _ in
                let before = try XCTUnwrap(entries[1].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue
                try XCTUnwrap(start as? AMSDateField).longValue = millis(hour: 7, minute: 30)
                settle()
                try XCTUnwrap(entries[0].fieldWithDataId(Self.finishId) as? AMSDateField).longValue = millis(hour: 15, minute: 30)
                settle()
                XCTAssertEqual(try XCTUnwrap(entries[0].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue, "8.00",
                               embedded ? "embedded" : "its own screen")
                XCTAssertEqual(try XCTUnwrap(entries[1].fieldWithDataId(Self.hoursId) as? AMSTextField).stringValue, before)
            }
        }
    }

    /// The card's own screen on a stack bound to the app's path, noting the
    /// list field whose chooser a route opens.
    private struct ChooserStack<Content: View>: View {
        @Bindable var zinData: ZinData
        let content: Content
        let opened: (AMSListField?) -> Void

        var body: some View {
            NavigationStack(path: $zinData.path) {
                content.navigationDestination(for: Route.self) { route in
                    if case .listsIndex(_, let field) = route {
                        Text("chooser").onAppear { opened(field) }
                    } else {
                        Text("elsewhere")
                    }
                }
            }
        }
    }

    /// Every row the window's lists hold, selected in turn as a tap on it
    /// would, until `done`.
    private func tapRows(in view: UIView, until done: () -> Bool) {
        if let list = view as? UICollectionView {
            for section in 0..<list.numberOfSections {
                for item in 0..<list.numberOfItems(inSection: section) where !done() {
                    let path = IndexPath(item: item, section: section)
                    guard list.delegate?.collectionView?(list, shouldSelectItemAt: path) ?? true else { continue }
                    list.delegate?.collectionView?(list, didSelectItemAt: path)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                }
            }
        }
        for sub in view.subviews where !done() { tapRows(in: sub, until: done) }
    }

    /// A section's list field opens its chooser from the section, as a
    /// form's does, for the form showing: Android's `SelectListItemEvent`
    /// goes to the relay nothing reads, so it opens nothing there.
    func testASectionsListFieldOpensItsChooser() throws {
        useConcertina()
        let (zinData, parent, container) = try store()
        let jobs = ZinList(externalId: "jobs", externalNumericId: Self.jobListId, name: "Jobs", noSelectionMessage: "",
                           template: nil, identityClassType: .STRING, identityFieldId: 1, identityField: "JobID",
                           serverFilterFieldId: 0, sourceSummaryTemplate: "", sourceItemLabelTemplate: "", indexFieldID: 2)
        func item(_ id: Int32, _ key: String, _ value: String) -> MessageItem {
            MessageItem(id: id, key: key, type: .STRING, stringValue: value, stringArrayValue: [],
                        intValue: 0, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: [])
        }
        var row = ListItem()
        row.items = [item(1, "JobID", "J-100"), item(2, "Category", "Jobs")]
        jobs.listItems = [row]
        container.mainContext.insert(jobs)
        try container.mainContext.save()
        let table = try card(parent)
        let entries = try add(2, to: table, zinData: zinData)
        let job = try XCTUnwrap(entries[0].fieldWithDataId(Self.jobId) as? AMSListField)
        table.renderRows(editable: true, zinData: zinData, displayed: parent, embedded: false)
        table.toggleConcertinaSection(entries[0], embedded: false)
        var opened: AMSListField?
        let view = ChooserStack(zinData: zinData, content: ZinListCardView(listCard: table), opened: { opened = $0 })
            .environment(\.displayedForm, parent)
        try hosting(view, container: container, zinData: zinData) { window in
            XCTAssertTrue(job.chooserForm === parent, "its pick raises its change for the form showing")
            tapRows(in: window) { opened != nil }
            XCTAssertTrue(opened === job, "the section's Job No opened its chooser")
        }
        zinData.backToRoot()
    }

    // MARK: - Entry command buttons (GRADLE_9_CHILDLISTS 86e7dd0d)

    /// A Set Value button on the child's Extra card, putting "Set" in its
    /// Supervisor.
    private func extraButton(_ pb: inout Ams_Protos_Template) {
        withExtraCard(&pb)
        var cmd = Ams_Protos_Template.SetValueCommand()
        cmd.label = "Mark"
        cmd.order = 0
        cmd.dataID = Int32(Self.supervisorId)
        cmd.value = "Set"
        cmd.showAsButton = true
        let extra = pb.formCards.firstIndex { $0.name == "Extra" }!
        pb.formCards[extra].setValueCommands.append(cmd)
    }

    /// A table's rows end in a buttons cell only when a form card of the
    /// child has a command shown as a button (`commandCards`, AMSUITable.kt:
    /// 62-68).
    func testATableHasAButtonsColumnOnlyForAChildWithButtons() throws {
        let (plainData, plain, _) = try store(child: withExtraCard)
        XCTAssertFalse(ZinListCardTable.hasCommandColumn(plainData.templateFor(numericId: try card(plain).childTemplateId)))
        XCTAssertFalse(ZinListCardTable.hasCommandColumn(nil), "nor for a child the device hasn't got")

        let (zinData, parent, _) = try store(child: extraButton)
        let child = zinData.templateFor(numericId: try card(parent).childTemplateId)
        XCTAssertTrue(ZinListCardTable.hasCommandColumn(child))
    }

    /// An entry's button belongs to the entry, so its tap reaches the
    /// screen's dispatch with the entry (`ZinCommandButtonList.tap`), and a
    /// Set Value there writes into that entry alone — not the form showing,
    /// not another entry (`doCommandAction(cmd, partitionId)`,
    /// EditMessageUtils.kt:1536-1556).
    func testAnEntrysButtonActsOnThatEntry() throws {
        let (zinData, parent, _) = try store(child: extraButton)
        let entries = try add(2, to: try card(parent), zinData: zinData)
        let cmd = try XCTUnwrap(entries[0].cardWithId(2)?.commands.first as? AMSSetValueCommand)
        XCTAssertEqual(ZinCommandButtonList.shown(on: try XCTUnwrap(entries[0].cardWithId(2) as? AMSFormCard)).count, 1)

        var tapped: (AMSCommand, AMSTemplate)?
        ZinCommandButtonList.tap(cmd, action: ZinCommandAction { tapped = ($0, $1) })
        XCTAssertTrue(tapped?.0 === cmd)
        XCTAssertTrue(tapped?.1 === entries[0], "the entry drew it")

        XCTAssertEqual(ZinMessageSend.setValue(cmd, form: parent, target: entries[0], message: nil, location: nil,
                                               zinData: zinData), .stayed)
        func supervisor(_ t: AMSTemplate) -> String? {
            (t.fieldWithDataId(Self.supervisorId) as? AMSTextField)?.stringValue
        }
        XCTAssertEqual(supervisor(entries[0]), "Set")
        XCTAssertNotEqual(supervisor(entries[1]), "Set")
        XCTAssertNil(parent.fieldWithDataId(Self.supervisorId), "the form showing has no such field to write")
    }

    /// An embedded card that isn't a table draws each entry as its full
    /// child form too: every form card built, live, and in Next's order,
    /// one entry after another (AMSUIEmbeddedListCard.kt:121-131).
    func testAFlatEmbeddedEntryIsEveryFormCard() throws {
        let (zinData, parent, container) = try store(parent: embedding { $0.listCards[0].displayAsTable = false },
                                                     child: headed)
        let entries = try add(2, to: try card(parent), zinData: zinData)
        let view = try form(parent, zinData: zinData)
        for e in entries {
            for formCard in e.childFormCards {
                XCTAssertTrue(e.isLive(cardId: formCard.cardId), formCard.name)
            }
        }
        XCTAssertEqual(dataIds(try stops(parent, embedded: true)),
                       [Self.crewId, Self.notesId, Self.supervisorId, Self.crewId, Self.notesId, Self.supervisorId])
        try hosting(view, container: container, zinData: zinData) { window in
            XCTAssertEqual(inputCount(in: window), 6, "three cards' inputs for each entry")
        }
    }
}
