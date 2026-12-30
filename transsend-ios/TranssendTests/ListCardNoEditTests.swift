//
//  ListCardNoEditTests.swift
//  TranssendTests
//
//  A list card that doesn't edit inline, against Android's ListCardFragment
//  and ListCardItemsAdaptor3: Insert New opening the new entry's form, rows
//  rendered from the child's title and summary templates with the
//  completion marker, search and sort kept for the message's session, and
//  leaving an entry's form — its done JS, validation and Ignore.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ListCardNoEditTests: XCTestCase {

    // MARK: - Fixtures

    private func fixture(_ name: String, _ edit: (inout Ams_Protos_Template) -> Void = { _ in }) throws -> Ams_Protos_Template {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true
        var pb = try Ams_Protos_Template(textFormatString: String(contentsOf: url, encoding: .utf8), options: opts)
        DailyTimesheetTests.convertForMobile(&pb)
        edit(&pb)
        return pb
    }

    private var containers: [ModelContainer] = []

    /// A signed-out ZinData on its own store, holding the Daily Timesheet
    /// with its "Timesheet Entry" card set to rows (allowEdit off, no
    /// table) and, unless `withChild` is false, its "Timesheet Hour Entry"
    /// child.
    private func store(parent parentEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       child childEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       withChild: Bool = true) throws -> (ZinData, AMSTemplate) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        var pbs = [try fixture("3. Daily Timesheet_proto.txt") { pb in
            pb.listCards[0].allowEdit = false
            pb.listCards[0].displayAsTable = false
            parentEdit(&pb)
        }]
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
        return (zinData, parent)
    }

    private func part(_ text: String) -> Ams_Protos_Template.SummaryTemplate.Part {
        var p = Ams_Protos_Template.SummaryTemplate.Part()
        p.type = .string
        p.order = 0
        p.stringPart = text
        return p
    }

    private func part(_ dataId: Int32) -> Ams_Protos_Template.SummaryTemplate.Part {
        var p = Ams_Protos_Template.SummaryTemplate.Part()
        p.type = .data
        p.order = 0
        p.dataID = dataId
        return p
    }

    private func summary(_ parts: Ams_Protos_Template.SummaryTemplate.Part...) -> Ams_Protos_Template.SummaryTemplate {
        var s = Ams_Protos_Template.SummaryTemplate()
        s.part = parts
        return s
    }

    private func sortOption(_ label: String, field: String? = nil, js: String? = nil) -> Ams_Protos_SortOption {
        var so = Ams_Protos_SortOption()
        so.label = label
        if let field { so.type = .field; so.field = field }
        if let js { so.type = .js; so.js = js }
        return so
    }

    /// Hours (12) and Notes (25) are the child's text fields; Employee (13)
    /// is one of its metadata entries.
    private static let hoursId = 12
    private static let notesId = 25
    private static let employeeId = 13

    /// An entry added as Insert New adds it, with the values given.
    private func addEntry(_ card: AMSListCard, zinData: ZinData, hours: String? = nil, notes: String? = nil,
                          employee: String? = nil) throws -> AMSTemplate {
        guard case .added(let entry, _) = card.addEntry(zinData: zinData) else {
            XCTFail("nothing added")
            throw XCTSkip()
        }
        if let hours { try text(entry, Self.hoursId).stringValue = hours }
        if let notes { try text(entry, Self.notesId).stringValue = notes }
        if let employee { entry.metaWithId(Self.employeeId)?.stringValue = employee }
        return entry
    }

    private func text(_ template: AMSTemplate, _ dataId: Int) throws -> AMSTextField {
        try XCTUnwrap(template.fieldWithDataId(dataId) as? AMSTextField)
    }

    private func card(_ parent: AMSTemplate) throws -> AMSListCard {
        try XCTUnwrap(parent.getAllListCards().first)
    }

    // MARK: - Insert New (#150)

    /// A card that doesn't edit inline opens the new entry's form, a table
    /// too; the entry is already in the card, parented and started with
    /// the child's defaults (CardManager.java:251-276).
    func testInsertNewOnACardThatDoesntEditInlineOpensTheNewEntry() throws {
        let (zinData, parent) = try store()
        let rows = try card(parent)
        guard case .added(let entry, let opensForm) = rows.addEntry(zinData: zinData) else {
            return XCTFail("nothing added")
        }
        XCTAssertTrue(opensForm)
        XCTAssertEqual(rows.templates.count, 1)
        XCTAssertTrue(rows.templates[0] === entry, "in the data before its form is left")
        XCTAssertTrue(entry.parentTemplate === parent)
        XCTAssertTrue(entry.parentListCard === rows)
        XCTAssertTrue(rows.entryListInData)
        let remedials = try XCTUnwrap(entry.fieldWithDataId(28) as? AMSChoiceGroupField)
        XCTAssertFalse(ZinSetUp.selectedIndices(of: remedials).isEmpty, "the child's default data went in")

        let (tableData, tableParent) = try store(parent: { $0.listCards[0].displayAsTable = true })
        guard case .added(_, let tableOpens) = try card(tableParent).addEntry(zinData: tableData) else {
            return XCTFail("nothing added")
        }
        XCTAssertTrue(tableOpens, "a table that doesn't edit inline opens it too (processListAddEvent)")

        let (inlineData, inlineParent) = try store(parent: { $0.listCards[0].allowEdit = true })
        guard case .added(_, let inlineOpens) = try card(inlineParent).addEntry(zinData: inlineData) else {
            return XCTFail("nothing added")
        }
        XCTAssertFalse(inlineOpens, "an inline card edits it where it is")
    }

    /// No child on the device is Android's alert; a child with no root
    /// card adds nothing.
    func testInsertNewWithNoChildOrNoRootCard() throws {
        let (zinData, parent) = try store(withChild: false)
        guard case .childMissing = try card(parent).addEntry(zinData: zinData) else {
            return XCTFail("the child is missing")
        }

        let (rootless, rootlessParent) = try store(child: { pb in
            for i in pb.formCards.indices { pb.formCards[i].root = false }
        })
        guard case .nothing = try card(rootlessParent).addEntry(zinData: rootless) else {
            return XCTFail("a child with no root card adds nothing")
        }
        XCTAssertTrue(try card(rootlessParent).templates.isEmpty)
    }

    /// From the card's own screen: Insert New pushes the new entry's form
    /// with the card below it, so its Back checks it, and a row's tap does
    /// the same for an entry already there; an inline card pushes nothing.
    func testInsertNewAndARowsTapOpenTheEntryOverItsCard() throws {
        let (zinData, parent) = try store()
        let rows = try card(parent)
        guard case .added(let entry, true) = ZinListCardRows.insertNew(into: rows, zinData: zinData) else {
            return XCTFail("the new entry's form isn't opened")
        }
        XCTAssertEqual(zinData.path.count, 1, "its form is pushed")
        XCTAssertTrue(entry.linkSourceListCard === rows)
        let root = try XCTUnwrap(entry.rootCard()).cardId
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(entry, cards: [root]) === rows)

        let other = try addEntry(rows, zinData: zinData)
        XCTAssertEqual(zinData.path.count, 1, "the model's add opens nothing itself")
        XCTAssertNil(other.linkSourceListCard)
        XCTAssertTrue(ZinListCardRows.open(other, from: rows, zinData: zinData))
        XCTAssertEqual(zinData.path.count, 2)
        XCTAssertTrue(other.linkSourceListCard === rows)

        let (inlineData, inlineParent) = try store(parent: { $0.listCards[0].allowEdit = true })
        guard case .added(let inline, false) = ZinListCardRows.insertNew(into: try card(inlineParent), zinData: inlineData) else {
            return XCTFail("nothing added")
        }
        XCTAssertTrue(inlineData.path.isEmpty, "an inline card edits it where it is")
        XCTAssertNil(inline.linkSourceListCard)
    }

    // MARK: - Rows (#151, #223)

    /// The title template, else the name; the summary template beneath; the
    /// marker only for exactly the STRING "true" at completedDataId.
    func testRowsRenderTheEntrysTitleSummaryAndCompletion() throws {
        let (zinData, parent) = try store(child: { pb in
            pb.titleTemplate = self.summary(self.part(Int32(Self.hoursId)), self.part(" hrs"))
            pb.summaryTemplate = self.summary(self.part("Notes: "), self.part(Int32(Self.notesId)))
            pb.completedDataID = Int32(Self.employeeId)
        })
        let rows = try card(parent)
        let entry = try addEntry(rows, zinData: zinData, hours: "7.50", notes: "Yard")
        let data = ZinListCardRows.data(of: entry, zinData: zinData)
        XCTAssertEqual(ZinListCardRows.title(of: entry, data: data, zinData: zinData), "7.50 hrs")
        XCTAssertEqual(ZinListCardRows.summary(of: entry, data: data, zinData: zinData), "Notes: Yard")

        let marker = try XCTUnwrap(entry.metaWithId(Self.employeeId))
        marker.clear()
        XCTAssertFalse(ZinListCardRows.isCompleted(entry), "no value: no marker")
        marker.stringValue = "True"
        XCTAssertFalse(ZinListCardRows.isCompleted(entry), "compared exactly")
        marker.set(from: MessageItem(id: Int32(Self.employeeId), key: "Employee", type: .INT, stringValue: "", stringArrayValue: [],
                                     intValue: 1, intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: 0, mapArrayValue: []))
        XCTAssertFalse(ZinListCardRows.isCompleted(entry), "an INT is no STRING")
        marker.stringValue = "true"
        XCTAssertTrue(ZinListCardRows.isCompleted(entry))

        // No title template: the child's name. None at completedDataId: no marker.
        let (plainData, plainParent) = try store()
        let plain = try addEntry(try card(plainParent), zinData: plainData, hours: "1")
        let plainRecord = ZinListCardRows.data(of: plain, zinData: plainData)
        XCTAssertEqual(ZinListCardRows.title(of: plain, data: plainRecord, zinData: plainData), "Timesheet Hour Entry")
        XCTAssertEqual(ZinListCardRows.summary(of: plain, data: plainRecord, zinData: plainData), "")
        XCTAssertFalse(ZinListCardRows.isCompleted(plain))
    }

    /// Every row is two lines high: Android's title and summary TextViews
    /// are always there and, wrap_content, each still a line tall with no
    /// text (list_card_item.xml:21-37). Its title is bold (:21-28).
    func testEveryRowKeepsItsSummaryLineUnderABoldTitle() throws {
        XCTAssertEqual(ZinListCardRows.rowLine(""), " ")
        XCTAssertEqual(ZinListCardRows.rowLine("Notes: Yard"), "Notes: Yard")
        XCTAssertEqual(ZinListCardRows.rowLine("  "), "  ", "blank is text to show")
        XCTAssertEqual(SystemEnums.UI.ListCardRowTitleWeight, .bold)

        let (zinData, parent) = try store(child: { pb in
            pb.titleTemplate = self.summary(self.part(Int32(Self.hoursId)))
            pb.summaryTemplate = self.summary(self.part(Int32(Self.notesId)))
        })
        let rows = try card(parent)
        _ = try addEntry(rows, zinData: zinData, hours: "7.50", notes: "Yard")
        _ = try addEntry(rows, zinData: zinData, hours: "2.00")
        // A title that renders blank is a line too: the label TextView is
        // wrap_content as well (:21-28).
        _ = try addEntry(rows, zinData: zinData, notes: "Depot")
        let container = try XCTUnwrap(containers.last)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: NavigationStack { ZinListCardView(listCard: rows) }
            .environment(\.displayedForm, parent).modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        func cells(in view: UIView) -> [UICollectionViewCell] {
            ((view as? UICollectionViewCell).map { [$0] } ?? []) + view.subviews.flatMap { cells(in: $0) }
        }
        let heights = cells(in: window).filter { !$0.isHidden }.map(\.bounds.height)
        XCTAssertEqual(heights.count, 3)
        XCTAssertEqual(heights.min() ?? 0, heights.max() ?? -1, accuracy: 0.5,
                       "the rows with no summary and with a blank title are as tall: \(heights)")
    }

    /// A title template with no parts is no title, as `isNotEmpty` says.
    func testAnEmptyTitleTemplateShowsTheName() throws {
        let (zinData, parent) = try store(child: { pb in pb.titleTemplate = self.summary() })
        let entry = try addEntry(try card(parent), zinData: zinData, hours: "2")
        XCTAssertEqual(ZinListCardRows.title(of: entry, data: ZinListCardRows.data(of: entry, zinData: zinData), zinData: zinData),
                       "Timesheet Hour Entry")
    }

    // MARK: - Search (#158, #223)

    /// The search template, else the title template, else the summary —
    /// the first the child has, empty or not — lower-cased on both sides.
    func testSearchMatchesTheSearchThenTitleThenSummaryText() throws {
        let (zinData, parent) = try store(child: { pb in
            pb.titleTemplate = self.summary(self.part(Int32(Self.hoursId)), self.part(" hrs"))
            pb.summaryTemplate = self.summary(self.part(Int32(Self.notesId)))
        })
        let rows = try card(parent)
        let yard = try addEntry(rows, zinData: zinData, hours: "8.00", notes: "Yard work")
        let depot = try addEntry(rows, zinData: zinData, hours: "3.25", notes: "Loading at DEPOT")

        XCTAssertTrue(ZinListCardRows.shown(rows, searchable: true, zinData: zinData).elementsEqual([yard, depot], by: ===),
                      "no query: every entry, in order")
        rows.viewState.searchQuery = "3.2"
        XCTAssertTrue(ZinListCardRows.shown(rows, searchable: true, zinData: zinData).elementsEqual([depot], by: ===))
        rows.viewState.searchQuery = "depot"
        XCTAssertTrue(ZinListCardRows.shown(rows, searchable: true, zinData: zinData).isEmpty,
                      "a title template is searched in place of the summary")
        XCTAssertEqual(ZinListCardRows.shown(rows, searchable: false, zinData: zinData).count, 2,
                       "a card without the search shows everything")

        let (searchData, searchParent) = try store(child: { pb in
            pb.titleTemplate = self.summary(self.part(Int32(Self.hoursId)))
            pb.searchTemplate = self.summary(self.part(Int32(Self.notesId)))
        })
        let searched = try card(searchParent)
        _ = try addEntry(searched, zinData: searchData, hours: "8.00", notes: "Yard work")
        let found = try addEntry(searched, zinData: searchData, hours: "3.25", notes: "Loading at DEPOT")
        searched.viewState.searchQuery = "DePoT"
        XCTAssertTrue(ZinListCardRows.shown(searched, searchable: true, zinData: searchData).elementsEqual([found], by: ===))

        let (summaryData, summaryParent) = try store(child: { pb in
            pb.summaryTemplate = self.summary(self.part(Int32(Self.notesId)))
        })
        let bySummary = try card(summaryParent)
        let only = try addEntry(bySummary, zinData: summaryData, notes: "Loading at DEPOT")
        _ = try addEntry(bySummary, zinData: summaryData, notes: "Yard")
        bySummary.viewState.searchQuery = "depot"
        XCTAssertTrue(ZinListCardRows.shown(bySummary, searchable: true, zinData: summaryData).elementsEqual([only], by: ===),
                      "no search or title template: the summary")
    }

    // MARK: - Sort (#157, #224)

    /// A field option sorts STRINGs case-insensitively and leaves anything
    /// else where Java's sort puts it; the rows are the entries themselves.
    func testSortByAFieldComparesOnlyStringsCaseInsensitively() throws {
        let (zinData, parent) = try store(parent: { pb in
            pb.listCards[0].sortOption = [self.sortOption("By notes", field: "Notes"),
                                          self.sortOption("Scripted", js: "sortIt"),
                                          self.sortOption("Nowhere", field: "NoSuchLabel")]
        })
        let rows = try card(parent)
        let c = try addEntry(rows, zinData: zinData, notes: "charlie")
        let a = try addEntry(rows, zinData: zinData, notes: "Alpha")
        let b = try addEntry(rows, zinData: zinData, notes: "bravo")
        XCTAssertEqual(rows.sortOptions?.map(\.label), ["By notes", "Scripted", "Nowhere"])

        rows.viewState.sortLabel = "By notes"
        XCTAssertTrue(ZinListCardRows.shown(rows, searchable: true, zinData: zinData).elementsEqual([a, b, c], by: ===))
        XCTAssertTrue(rows.templates.elementsEqual([c, a, b], by: ===), "the card's own order is untouched")

        rows.viewState.sortLabel = "Scripted"
        XCTAssertTrue(ZinListCardRows.shown(rows, searchable: true, zinData: zinData).elementsEqual([c, a, b], by: ===),
                      "a JS option changes nothing")
        rows.viewState.sortLabel = "Nowhere"
        XCTAssertTrue(ZinListCardRows.shown(rows, searchable: true, zinData: zinData).elementsEqual([c, a, b], by: ===))

        // A blank Notes is no value: it compares equal to everything, and
        // the run Java's sort finds leaves [charlie, missing, Alpha] as it is.
        let (mixedData, mixedParent) = try store(parent: { pb in
            pb.listCards[0].sortOption = [self.sortOption("By notes", field: "Notes")]
        })
        let mixed = try card(mixedParent)
        let first = try addEntry(mixed, zinData: mixedData, notes: "charlie")
        let blank = try addEntry(mixed, zinData: mixedData)
        let last = try addEntry(mixed, zinData: mixedData, notes: "Alpha")
        mixed.viewState.sortLabel = "By notes"
        XCTAssertTrue(ZinListCardRows.shown(mixed, searchable: true, zinData: mixedData).elementsEqual([first, blank, last], by: ===))
    }

    /// Metadata comes first in the label lookup, and only a STRING compares;
    /// a missing completion value is "false".
    func testSortByMetadataAndTheCompletionField() throws {
        let (zinData, parent) = try store(parent: { pb in
            pb.listCards[0].sortOption = [self.sortOption("Done", field: "Employee")]
        }, child: { pb in pb.completedDataID = Int32(Self.employeeId) })
        let rows = try card(parent)
        let done = try addEntry(rows, zinData: zinData, employee: "true")
        let unset = try addEntry(rows, zinData: zinData)
        unset.metaWithId(Self.employeeId)?.clear()
        let notDone = try addEntry(rows, zinData: zinData, employee: "False")
        rows.viewState.sortLabel = "Done"
        // "true", "false" (missing), "False": false/False tie, true last.
        XCTAssertTrue(ZinListCardRows.shown(rows, searchable: true, zinData: zinData).elementsEqual([unset, notDone, done], by: ===))
    }

    /// Sort options are read as Android reads them: a FIELD one with no
    /// field, and a JS one with no script, are still listed.
    func testSortOptionsWithoutAFieldOrScriptAreStillListed() throws {
        var bare = Ams_Protos_SortOption()
        bare.label = "Bare"
        var js = Ams_Protos_SortOption()
        js.label = "JS"
        js.type = .js
        let (_, parent) = try store(parent: { pb in pb.listCards[0].sortOption = [bare, js] })
        let options = try XCTUnwrap(try card(parent).sortOptions)
        XCTAssertEqual(options.map(\.label), ["Bare", "JS"])
        XCTAssertEqual(options.map(\.type), [.field, .js])
        XCTAssertEqual(options[0].field, "")
    }

    /// Such an option's blank field names no field, even one whose external
    /// label is there but blank — Android keeps no blank label on a field
    /// (AMSIO.java:588-589) — though metadata keyed "" it does name.
    func testASortOptionWithNoFieldNamesNoBlankLabelledField() throws {
        var bare = Ams_Protos_SortOption()
        bare.label = "Bare"
        let (zinData, parent) = try store(parent: { pb in pb.listCards[0].sortOption = [bare] }, child: { pb in
            for i in pb.formCards[0].textFields.indices where pb.formCards[0].textFields[i].dataID == Int32(Self.notesId) {
                pb.formCards[0].textFields[i].externalLabel = " "
            }
        })
        let rows = try card(parent)
        let zulu = try addEntry(rows, zinData: zinData, notes: "Zulu")
        let alpha = try addEntry(rows, zinData: zinData, notes: "alpha")
        XCTAssertEqual(try text(zulu, Self.notesId).externalLabel, " ", "the label is there, blank")
        XCTAssertNil(ZinListCardRows.sortDataId(named: " ", in: zulu))
        XCTAssertNil(ZinListCardRows.sortDataId(named: "", in: zulu))
        rows.viewState.sortLabel = "Bare"
        XCTAssertTrue(ZinListCardRows.shown(rows, searchable: true, zinData: zinData).elementsEqual([zulu, alpha], by: ===))

        let (keyedData, keyedParent) = try store(child: { pb in
            var meta = Ams_Protos_MetaData()
            meta.dataID = 90
            meta.key = ""
            pb.metaData.append(meta)
        })
        let keyed = try addEntry(try card(keyedParent), zinData: keyedData)
        XCTAssertEqual(ZinListCardRows.sortDataId(named: "", in: keyed), 90, "metadata keyed \"\" is named by it")
    }

    /// The search and sort are the message's: kept on its own template for
    /// the session, whatever screen shows the card, and never another
    /// message's.
    func testSearchAndSortLastForTheMessageAlone() throws {
        let (zinData, parent) = try store()
        let rows = try card(parent)
        rows.viewState = AMSListCard.ViewState(searchQuery: "abc", sortLabel: "x")
        XCTAssertEqual(parent.listCardViewStates.count, 1)
        XCTAssertEqual(rows.viewState, AMSListCard.ViewState(searchQuery: "abc", sortLabel: "x"))

        let other = try XCTUnwrap(zinData.templateFor(numericId: parent.templateId))
        XCTAssertEqual(try card(other).viewState, AMSListCard.ViewState(), "another open of the template starts clean")
    }

    /// Java's case-insensitive order, as Android's sort compares. The
    /// dotted İ, whose full lower-case mapping is two units, and the Greek
    /// ᾀ, whose full upper-case one is, compare as Java 8 has them.
    func testCompareIgnoreCaseIsJavas() {
        let pairs: [(String, String, Int)] = [("_x", "abc", -1), ("B", "a", 1), ("a", "B", -1), ("ß", "SS", 1),
                                              ("a", "A", 0), ("abc", "ab", 1), ("Zulu", "alpha", 1),
                                              ("École", "ecole", 1), ("école", "ÉCOLE", 0),
                                              ("İ", "i", 0), ("İ", "I", 0), ("İstanbul", "istanbul", 0),
                                              ("İ", "Zulu", -1), ("ı", "İ", 0), ("ᾀ", "ᾈ", 0)]
        for (a, b, sign) in pairs {
            XCTAssertEqual(ZinJavaSort.compareIgnoreCase(a, b).signum(), sign, "\(a) vs \(b)")
        }
    }

    /// `java.util.TimSort` under the list card's comparator — STRINGs by
    /// Java's case-insensitive order, a missing value equal to everything —
    /// reproduces the orders Java 8's `Collections.sort` gives, short lists
    /// and merged runs alike. Expected orders computed with Java 8.
    func testTheSortReproducesJavasOrder() {
        let pool = ["alpha", "Bravo", "charlie", "ALPHA", "delta", "bravo", "Echo", "_x", "echo", "Zulu", "zulu", "a"]
        func keys(_ n: Int, seed: Int64) -> [String?] {
            var s = seed
            return (0..<n).map { _ in
                s = (s * 1103515245 + 12345) % 2147483648
                let r = s >> 8
                return r % 4 == 0 ? nil : pool[Int((r / 4) % Int64(pool.count))]
            }
        }
        func sorted(_ n: Int, seed: Int64) -> [Int] {
            let k = keys(n, seed: seed)
            var idx = Array(0..<n)
            ZinJavaSort.sort(&idx) { a, b in
                guard let v1 = k[a], let v2 = k[b] else { return 0 }
                return ZinJavaSort.compareIgnoreCase(v1, v2)
            }
            return idx
        }
        XCTAssertEqual(sorted(6, seed: 7), [1, 0, 2, 3, 4, 5])
        XCTAssertEqual(sorted(20, seed: 99), [0, 6, 17, 10, 18, 1, 3, 5, 8, 9, 11, 12, 2, 4, 7, 13, 14, 15, 16, 19])
        XCTAssertEqual(sorted(40, seed: 3), [10, 2, 4, 13, 15, 17, 11, 0, 8, 9, 1, 3, 5, 6, 7, 12, 14, 16, 18, 19, 20, 21,
                                             37, 38, 22, 26, 28, 29, 35, 24, 25, 27, 32, 23, 30, 31, 33, 34, 36, 39])
        XCTAssertEqual(sorted(100, seed: 12345), [6, 11, 9, 0, 1, 2, 3, 4, 22, 7, 13, 14, 5, 8, 10, 12, 15, 24, 16, 17, 18, 19,
                                                  20, 21, 23, 25, 27, 30, 31, 26, 28, 46, 35, 36, 42, 38, 29, 33, 32, 34, 37,
                                                  39, 40, 41, 43, 44, 45, 47, 48, 49, 50, 51, 52, 53, 54, 58, 61, 63, 99, 59,
                                                  77, 57, 73, 82, 91, 55, 60, 78, 79, 90, 96, 56, 62, 72, 98, 68, 70, 71, 75,
                                                  64, 65, 66, 67, 69, 76, 81, 83, 84, 80, 85, 86, 94, 74, 87, 88, 89, 92, 93,
                                                  95, 97])
        // Java throws "Comparison method violates its general contract!"
        // here, which crashes Android's screen; this keeps every row.
        XCTAssertEqual(sorted(257, seed: 42).sorted(), Array(0..<257))

        // A proper order sorts stably, as any stable sort does.
        var numbers = (0..<500).map { ($0 * 7919) % 97 }
        let expected = numbers.enumerated().sorted { $0.element == $1.element ? $0.offset < $1.offset : $0.element < $1.element }
        var tagged = Array(numbers.enumerated())
        ZinJavaSort.sort(&tagged) { $0.element - $1.element }
        XCTAssertEqual(tagged.map(\.offset), expected.map(\.offset))
        numbers.reverse()
        ZinJavaSort.sort(&numbers) { $0 - $1 }
        XCTAssertEqual(numbers, numbers.sorted())
    }

    // MARK: - Leaving an entry's form (#16, #152, #195)

    /// The card below an entry's form is the one whose screen opened it, so
    /// Back from its root card checks it; from a card it moved to, a form
    /// card is below and Back just leaves. Ignore is the card's to allow,
    /// on an editable message.
    func testAnEntryOpenedFromItsCardIsCheckedOnLeavingItsRootCard() throws {
        let (zinData, parent) = try store()
        let rows = try card(parent)
        let entry = try addEntry(rows, zinData: zinData)
        let root = try XCTUnwrap(entry.rootCard()).cardId

        XCTAssertNil(ZinTemplateLinks.checksOnLeaving(entry, cards: [root]), "opened from no list card's screen")
        entry.linkSourceListCard = rows
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(entry, cards: []) === rows, "before the screen seeds its cards")
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(entry, cards: [root]) === rows)
        XCTAssertNil(ZinTemplateLinks.checksOnLeaving(entry, cards: [root, 99]), "a tab or card moved to: a form card below")
        XCTAssertTrue(ZinTemplateLinks.checksOnLeaving(entry, cards: [root, 99, root]) === rows, "back on its root card")
        XCTAssertNil(ZinTemplateLinks.checksOnLeaving(parent, cards: [1]), "the message's own form")

        XCTAssertTrue(ZinTemplateLinks.offersIgnore(entry, cards: [root]), "allowValidationIgnore")
        XCTAssertFalse(ZinTemplateLinks.offersIgnore(entry, cards: [root, 99]))
        parent.messageEditable = false
        entry.inheritMessageState(from: parent)
        XCTAssertFalse(ZinTemplateLinks.offersIgnore(entry, cards: [root]), "not on a read-only message")

        let (strictData, strictParent) = try store(parent: { $0.listCards[0].allowValidationIgnore = false })
        let strictRows = try card(strictParent)
        let strict = try addEntry(strictRows, zinData: strictData)
        strict.linkSourceListCard = strictRows
        XCTAssertFalse(ZinTemplateLinks.offersIgnore(strict, cards: [try XCTUnwrap(strict.rootCard()).cardId]))

        let (_, defaultParent) = try store(parent: { $0.listCards[0].clearAllowValidationIgnore() })
        XCTAssertTrue(try card(defaultParent).allowValidationIgnore, "absent is true, as Android reads it")
    }

    /// Leaving runs the entry's performDone and raises its changes, then
    /// its JS validation and the standard check, JS message first; a valid
    /// entry, or any entry of a read-only message, just leaves.
    func testLeavingAnEntryRunsItsDoneAndValidation() throws {
        let (zinData, parent) = try store(child: { pb in
            // Only Hours is required, so what the check says is Hours' alone.
            for c in pb.formCards.indices {
                for i in pb.formCards[c].textFields.indices where pb.formCards[c].textFields[i].dataID != Int32(Self.hoursId) {
                    pb.formCards[c].textFields[i].isRequired = false
                }
                for i in pb.formCards[c].choiceGroupFields.indices { pb.formCards[c].choiceGroupFields[i].isRequired = false }
                for i in pb.formCards[c].dateFields.indices { pb.formCards[c].dateFields[i].isRequired = false }
                for i in pb.formCards[c].listFields.indices { pb.formCards[c].listFields[i].isRequired = false }
            }
            pb.jsDoneFunction = "function performDone(m) { return { data: { Notes: 'done' } }; }"
            pb.jsValidationFunction = "function performValidation(m) { return (!m.Hours || m.Hours == 'bad') ? { valid: false, errorMessage: 'No bad hours' } : { valid: true }; }"
            // performDone's change is raised as the entry's value change.
            pb.jsFunctions = "function noted(m) { return { data: { Employee: 'noted' } }; }"
            var action = Ams_Protos_Template.Action()
            action.type = .jsFunction
            action.jsFunctionName = "noted"
            var event = Ams_Protos_Template.Event()
            event.type = .valueChange
            event.sourceDataID = [Int32(Self.notesId)]
            action.event = event
            pb.action.append(action)
        })
        let rows = try card(parent)
        let entry = try addEntry(rows, zinData: zinData)
        entry.linkSourceListCard = rows
        try text(entry, Self.hoursId).clearAndForget()

        let report = try XCTUnwrap(ZinTemplateLinks.leavingReport(entry, zinData: zinData), "Hours is required")
        XCTAssertTrue(report.hasPrefix("No bad hours\n\n"), "the JS message, a blank line, then the check's: \(report)")
        XCTAssertTrue(report.dropFirst("No bad hours\n\n".count).contains("Hours"), report)
        XCTAssertEqual(try text(entry, Self.notesId).storedValue, "done", "the entry's performDone ran on it")
        XCTAssertEqual(entry.metaWithId(Self.employeeId)?.stringValue, "noted", "and its change was raised")

        try text(entry, Self.hoursId).stringValue = "bad"
        XCTAssertEqual(ZinTemplateLinks.leavingReport(entry, zinData: zinData), "No bad hours", "the JS message alone")

        try text(entry, Self.hoursId).stringValue = "8"
        XCTAssertNil(ZinTemplateLinks.leavingReport(entry, zinData: zinData), "a valid entry leaves")

        parent.messageEditable = false
        entry.inheritMessageState(from: parent)
        try text(entry, Self.hoursId).stringValue = "bad"
        XCTAssertNil(ZinTemplateLinks.leavingReport(entry, zinData: zinData), "a read-only message just leaves")
    }
}

extension ListCardNoEditTests {

    /// Through the real screen: an entry's form opened from its card's
    /// screen hides the system back — which would pop around the check, and
    /// swipe-back with it — for its own Back; one with no list card below
    /// keeps the system's.
    func testAnEntrysFormOpenedFromItsCardTakesOverBack() throws {
        let (zinData, parent) = try store()
        let rows = try card(parent)
        let checked = try addEntry(rows, zinData: zinData)
        checked.linkSourceListCard = rows
        let plain = try addEntry(rows, zinData: zinData)

        let container = try XCTUnwrap(containers.last)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: NoEditFormHost(zinData: zinData)
            .modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        func topItem() throws -> UINavigationItem {
            func find(_ vc: UIViewController?) -> UINavigationController? {
                guard let vc else { return nil }
                if let nav = vc as? UINavigationController { return nav }
                for child in vc.children { if let nav = find(child) { return nav } }
                return nil
            }
            let nav = try XCTUnwrap(find(window.rootViewController))
            return try XCTUnwrap(nav.topViewController?.navigationItem)
        }

        zinData.path.append(Route.templatesDetail(checked, nil))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(try topItem().hidesBackButton, "Back goes through the entry's check")

        zinData.path.removeLast()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        zinData.path.append(Route.templatesDetail(plain, nil))
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertFalse(try topItem().hidesBackButton, "no list card below: the system's plain pop")
    }
}

/// The app's navigation in miniature, resolving the detail route to the real
/// screen.
private struct NoEditFormHost: View {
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

private extension AMSTextField {
    /// No value at all, as a field never typed in has.
    func clearAndForget() {
        rootTemp?.clearValue(of: self)
    }
}
