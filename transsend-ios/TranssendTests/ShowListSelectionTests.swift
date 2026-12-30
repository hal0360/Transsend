//
//  ShowListSelectionTests.swift
//  TranssendTests
//
//  A list card with showListSelection, against Android's addListCardEntry
//  (ListCardFragment.kt:441-454), displayList (:485-533), the list in ADD
//  mode (ViewListItemsActivity.java:89-105, 320-345) and its result
//  (EditMessage.java:570-626, CardManager.addListItem :216-236): Insert New
//  opens the list, each row tapped is taken, and leaving the list makes one
//  entry a row, each with the row at its list field and its "New List Item"
//  value change run once.
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ShowListSelectionTests: XCTestCase {

    // MARK: - Fixtures and builders

    private static let tallyId: Int32 = 9990
    private static let whoId: Int32 = 9991
    private static let builtId: Int32 = 9992
    private static let seenId: Int32 = 9993

    // The parent, "Job".
    private static let parentId: Int64 = 7301
    private static let pTextId: Int32 = 100
    private static let rowsId: Int32 = 110
    private static let rowsCardId: Int32 = 3

    // The child, "Row".
    private static let childId: Int64 = 7302
    private static let cFixedId: Int32 = 200
    private static let cDateId: Int32 = 201
    private static let cListId: Int32 = 204
    private static let cPhotoId: Int32 = 205
    private static let cOtherListId: Int32 = 206
    private static let cNotesId: Int32 = 207

    // The lists.
    private static let codesListId: Int64 = 7401     // INT ids, one category
    private static let otherListId: Int64 = 7402

    /// Every template's script is the root's, so the functions live there.
    /// `tag` appends the running template's Who to its Tally; `seen` notes
    /// the name of the row its list field holds; `built` counts the builds
    /// of an entry's views, through its capture photo's change; `swap`
    /// replaces the entries of the card labelled RowsCard with one of its
    /// own.
    private static let script = """
        function tag(m) { return { data: { Tally: (m.Tally || '') + m.Who } }; }
        function seen(m) { return { data: { Seen: (m.Seen || '') + (m.CList ? m.CList.Name : '-') } }; }
        function built(m) { return { data: { Built: (m.Built || '') + 'b' } }; }
        function swap(m) { return { data: { RowsCard: [{ Notes: 'from js' }] } }; }
        """

    private var containers: [ModelContainer] = []

    private func action(_ function: String, on dataIds: [Int32]) -> Ams_Protos_Template.Action {
        var a = Ams_Protos_Template.Action()
        a.type = .jsFunction
        a.jsFunctionName = function
        var e = Ams_Protos_Template.Event()
        e.type = .valueChange
        e.sourceDataID = dataIds
        a.event = e
        return a
    }

    private func meta(_ id: Int32, _ key: String) -> Ams_Protos_MetaData {
        var m = Ams_Protos_MetaData()
        m.dataID = id
        m.key = key
        return m
    }

    private func text(_ id: Int32, _ label: String, type: Ams_Protos_Template.TextField.TypeEnum = .singleLine,
                      defaultText: String? = nil) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = id
        f.type = type
        if let defaultText { f.defaultText = defaultText }
        return f
    }

    private func listField(_ id: Int32, _ label: String, list: Int64, order: Int32? = nil) -> Ams_Protos_Template.ListField {
        var f = Ams_Protos_Template.ListField()
        f.label = label
        f.externalLabel = label
        f.externalID = id
        f.dataID = id
        f.order = order ?? id
        f.numericListID = list
        return f
    }

    private func formCard(_ name: String, id: Int32, root: Bool, order: Int32) -> Ams_Protos_Template.FormCard {
        var c = Ams_Protos_Template.FormCard()
        c.name = name
        c.root = root
        c.externalID = id
        c.order = order
        return c
    }

    private func string(_ id: Int32, _ s: String) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        var value = Ams_Protos_Data.Value()
        value.type = .string
        value.stringValue = s
        item.value = value
        return item
    }

    private func int(_ id: Int32, _ i: Int32) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        var value = Ams_Protos_Data.Value()
        value.type = .int
        value.intValue = i
        item.value = value
        return item
    }

    private func row(_ items: Ams_Protos_Data.Item...) -> Ams_Protos_Data {
        var data = Ams_Protos_Data()
        data.items = items
        return data
    }

    /// "Job", with the "Rows" card adding from the list: on its own screen
    /// and editing inline unless told otherwise. `maxEntries` is 2, which an
    /// add from the list doesn't check.
    private func parentProto(actions: [Ams_Protos_Template.Action], edit: (inout Ams_Protos_Template.ListCard) -> Void)
        -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = "Job"
        pb.externalID = "sls-\(Self.parentId)"
        pb.externalNumericID = Self.parentId
        pb.root = true
        pb.metaData = [meta(Self.tallyId, "Tally"), meta(Self.whoId, "Who")]
        pb.jsFunctions = Self.script
        var card = formCard("Job", id: 1, root: true, order: 1)
        card.textFields = [text(Self.pTextId, "PText")]
        var lc = Ams_Protos_Template.ListCard()
        lc.name = "Rows"
        lc.root = false
        lc.externalLabel = "Rows"
        lc.externalID = Self.rowsCardId
        lc.order = 3
        lc.dataID = Self.rowsId
        lc.childTemplateNumericID = Self.childId
        lc.childTemplateID = "sls-\(Self.childId)"
        lc.allowAdd = true
        lc.allowEdit = true
        lc.allowDelete = true
        lc.showListSelection = true
        lc.maxEntries = 2
        edit(&lc)
        if lc.embedable {
            var f = Ams_Protos_Template.EmbeddedListCardField()
            f.label = "Rows"
            f.externalLabel = "Rows"
            f.externalID = Self.rowsId
            f.dataID = Self.rowsId
            f.order = 900
            f.listCardID = Self.rowsCardId
            card.embeddedListCardFields = [f]
        }
        pb.formCards = [card]
        pb.listCards = [lc]
        pb.action = actions
        return pb
    }

    /// "Row": a fixed text with a default, a date defaulting to now, the
    /// list field on its root card, a capture photo, and Who "C" in its
    /// default data.
    private func childProto(actions: [Ams_Protos_Template.Action], edit: (inout Ams_Protos_Template) -> Void)
        -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = "Row"
        pb.externalID = "sls-\(Self.childId)"
        pb.externalNumericID = Self.childId
        pb.root = false
        pb.metaData = [meta(Self.tallyId, "Tally"), meta(Self.whoId, "Who"), meta(Self.builtId, "Built"),
                       meta(Self.seenId, "Seen")]
        var card = formCard("Row", id: 1, root: true, order: 1)
        card.textFields = [text(Self.cFixedId, "Fixed", type: .string, defaultText: "fixed"), text(Self.cNotesId, "Notes")]
        var date = Ams_Protos_Template.DateField()
        date.label = "CDate"; date.externalLabel = "CDate"; date.externalID = Self.cDateId; date.dataID = Self.cDateId
        date.order = Self.cDateId; date.dateType = .date; date.defaultToCurrentTime = true
        card.dateFields = [date]
        card.listFields = [listField(Self.cListId, "CList", list: Self.codesListId)]
        var photo = Ams_Protos_Template.MediaField()
        photo.label = "CPhoto"; photo.externalLabel = "CPhoto"; photo.externalID = Self.cPhotoId; photo.dataID = Self.cPhotoId
        photo.order = Self.cPhotoId; photo.type = .image
        card.mediaFields = [photo]
        pb.formCards = [card]
        var defaults = Ams_Protos_Data()
        defaults.items = [string(Self.whoId, "C"), string(Self.cNotesId, "from defaults")]
        pb.messageDefaultData = defaults
        pb.action = actions
        edit(&pb)
        return pb
    }

    /// Codes: an INT id at 1, a name at 2, a category at 3, all in "One"
    /// unless told otherwise; its template names the columns for JS.
    private func codesList(_ edit: (inout Ams_Protos_List, inout [Ams_Protos_Data]) -> Void = { _, _ in })
        -> (Ams_Protos_List, [Ams_Protos_Data]) {
        var rowTemplate = Ams_Protos_Template()
        rowTemplate.name = "CodeRow"
        rowTemplate.externalID = "code-row"
        rowTemplate.externalNumericID = 7501
        rowTemplate.root = true
        var card = formCard("CodeRow", id: 1, root: true, order: 1)
        card.textFields = [text(1, "Code"), text(2, "Name"), text(3, "Kind")]
        rowTemplate.formCards = [card]
        var list = Ams_Protos_List()
        list.name = "Codes"
        list.externalID = "codes"
        list.externalNumericID = Self.codesListId
        list.identityClassType = .integer
        list.identityFieldID = 1
        list.indexFieldID = 3
        list.template = [rowTemplate]
        var rows = [
            row(int(1, 10), string(2, "Alpha"), string(3, "One")),
            row(int(1, 20), string(2, "Beta"), string(3, "One")),
            row(int(1, 30), string(2, "Gamma"), string(3, "One")),
        ]
        edit(&list, &rows)
        return (list, rows)
    }

    /// A signed-out ZinData on its own store with "Job", "Row" (unless
    /// `withChild` is false) and the lists given; the parent decoded for a
    /// new message, Who "P".
    private func store(parent parentActions: [Ams_Protos_Template.Action] = [],
                       child childActions: [Ams_Protos_Template.Action] = [],
                       card cardEdit: (inout Ams_Protos_Template.ListCard) -> Void = { _ in },
                       childEdit: (inout Ams_Protos_Template) -> Void = { _ in },
                       withChild: Bool = true,
                       lists: [(Ams_Protos_List, [Ams_Protos_Data])]? = nil) throws -> (ZinData, AMSTemplate, AMSListCard) {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let context = container.mainContext
        var pbs = [parentProto(actions: parentActions, edit: cardEdit)]
        if withChild { pbs.append(childProto(actions: childActions, edit: childEdit)) }
        for pb in pbs {
            context.insert(ZinTemplate(externalNumericId: pb.externalNumericID, externalId: pb.externalID, name: pb.name,
                                       sourceSummaryTemplate: pb.sourceSummaryTemplate, sourceTitleTemplate: pb.sourceTitleTemplate,
                                       longName: pb.longName, root: pb.root, fullTemplate: try pb.serializedData()))
        }
        try context.save()
        let zinData = ZinData()
        zinData.isNowLogIn = false
        zinData.modelContext = context
        let chosen = lists ?? [codesList()]
        if !chosen.isEmpty {
            var res = Ams_Protos_ListDownloadResponse()
            res.lists = chosen.map(\.0)
            res.items = chosen.map { list, rows in
                var items = Ams_Protos_ListItems()
                items.listID = list.externalID
                items.items = rows
                return items
            }
            XCTAssertNil(zinData.storeLists(res))
        }
        let parent = try XCTUnwrap(zinData.templateFor(numericId: Self.parentId))
        parent.adoptStatus(of: nil)
        parent.metaWithId(Int(Self.whoId))?.stringValue = "P"
        return (zinData, parent, try XCTUnwrap(parent.getAllListCards().first))
    }

    private func value(_ template: AMSTemplate, _ id: Int32) -> String {
        guard let meta = template.metaWithId(Int(id)), meta.hasValue else { return "" }
        return meta.stringValue
    }

    private func rowNamed(_ name: String, zinData: ZinData) throws -> ListItem {
        let list = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.codesListId)))
        return try XCTUnwrap(list.listItems.first { row in
            row.items.contains { $0.id == 2 && $0.stringValue == name }
        })
    }

    private func codesList(_ zinData: ZinData) -> ZinList? {
        zinData.getListByNumeric(numericId: Int(Self.codesListId))
    }

    /// Insert New on the card's own screen, the parent showing: the chooser
    /// pushed, and its add.
    private func openAdd(_ card: AMSListCard, parent: AMSTemplate, zinData: ZinData,
                         embedded: Bool = false) throws -> ZinListAddition {
        guard case .choosing(let addition) = ZinListCardRows.insertNew(into: card, displayed: parent, embedded: embedded,
                                                                         zinData: zinData) else {
            XCTFail("the list isn't opened")
            throw XCTSkip()
        }
        return addition
    }

    // MARK: - When the card adds from the list (addListCardEntry)

    /// The card's flag and a list field on the child's root card: Insert New
    /// adds nothing and opens the list of the child's list field for it.
    /// Without either it is the plain add.
    func testTheListOpensOnlyForAListFieldOnTheChildsRootCard() throws {
        let (zinData, _, card) = try store()
        guard case .picksFromList(let listId, let fieldDataId) = card.addEntry(zinData: zinData) else {
            return XCTFail("the add doesn't pick from the list")
        }
        XCTAssertEqual(listId, Int(Self.codesListId))
        XCTAssertEqual(fieldDataId, Int(Self.cListId))
        XCTAssertTrue(card.templates.isEmpty, "nothing is added until the rows are picked")
        XCTAssertFalse(card.entryListInData)

        let (plainData, _, plain) = try store(card: { $0.showListSelection = false })
        guard case .added = plain.addEntry(zinData: plainData) else { return XCTFail("the plain add") }

        // The list field only on a card that isn't the root: the plain add.
        let (offRootData, _, offRoot) = try store(childEdit: { pb in
            var other = self.formCard("More", id: 2, root: false, order: 2)
            other.listFields = pb.formCards[0].listFields
            pb.formCards[0].listFields = []
            pb.formCards.append(other)
        })
        XCTAssertFalse(try XCTUnwrap(offRootData.templateFor(numericId: Self.childId)).hasListItemField)
        guard case .added = offRoot.addEntry(zinData: offRootData) else { return XCTFail("no list field on the root card") }

        let (missingData, _, missing) = try store(withChild: false)
        guard case .childMissing = missing.addEntry(zinData: missingData) else { return XCTFail("the child is missing") }
    }

    /// The list field picked for is the first of any form card, in card
    /// order, not the root card's (AMSTemplate.java:473-491).
    func testTheFirstListFieldOfAnyCardIsTheOnePickedFor() throws {
        let (zinData, _, card) = try store(childEdit: { pb in
            var first = self.formCard("First", id: 2, root: false, order: 0)
            first.listFields = [self.listField(Self.cOtherListId, "Other", list: Self.otherListId)]
            pb.formCards.append(first)
        })
        guard case .picksFromList(let listId, let fieldDataId) = card.addEntry(zinData: zinData) else {
            return XCTFail("the add doesn't pick from the list")
        }
        XCTAssertEqual(listId, Int(Self.otherListId))
        XCTAssertEqual(fieldDataId, Int(Self.cOtherListId))
        // That list isn't on the device: Android's "List not found".
        guard case .listNotFound = ZinListCardRows.insertNew(into: card, zinData: zinData) else {
            return XCTFail("a missing list is said so")
        }
        XCTAssertTrue(zinData.path.isEmpty)
    }

    // MARK: - Which screen opens (displayList)

    /// A list with no category is Android's "List contains no items"; one
    /// category opens its rows, more than one the category screen, with no
    /// category picked in advance.
    func testTheListNeedsACategoryAndOpensAsAndroidsDoes() throws {
        let (noneData, _, none) = try store(lists: [codesList { list, _ in list.indexFieldID = 9 }])
        guard case .listHasNoItems = ZinListCardRows.insertNew(into: none, zinData: noneData) else {
            return XCTFail("no category, no chooser")
        }
        XCTAssertTrue(noneData.path.isEmpty)
        XCTAssertNil(noneData.listAddition)

        let (zinData, parent, card) = try store()
        let addition = try openAdd(card, parent: parent, zinData: zinData)
        XCTAssertEqual(zinData.path.count, 1, "the chooser is pushed")
        XCTAssertTrue(zinData.listAddition === addition)
        XCTAssertEqual(addition.listId, Self.codesListId)
        XCTAssertTrue(addition.displayed === parent)
        XCTAssertEqual(ZinListChooser.opening(categoryNames: zinData.listCategoryNames(of: try XCTUnwrap(codesList(zinData))),
                                              preselected: nil), .items("One"))

        let (twoData, _, _) = try store(lists: [codesList { _, rows in rows[2] = self.row(self.int(1, 30), self.string(2, "Gamma"),
                                                                                              self.string(3, "Two")) }])
        XCTAssertEqual(ZinListChooser.opening(categoryNames: twoData.listCategoryNames(of: try XCTUnwrap(codesList(twoData))),
                                              preselected: nil), .categories)
    }

    // MARK: - Picking rows (ViewListItemsActivity ADD mode)

    /// Each tap says "Added Item": the list's item selected template over
    /// the row, or "Item <id> added." without one.
    func testEachTapSaysWhatItAdded() throws {
        let (zinData, parent, card) = try store()
        let addition = try openAdd(card, parent: parent, zinData: zinData)
        let list = codesList(zinData)
        XCTAssertEqual(addition.pick(try rowNamed("Beta", zinData: zinData), in: list, zinData: zinData), "Item 20 added.")

        var summary = Ams_Protos_Template.SummaryTemplate()
        var lead = Ams_Protos_Template.SummaryTemplate.Part()
        lead.type = .string
        lead.stringPart = "Took "
        var name = Ams_Protos_Template.SummaryTemplate.Part()
        name.type = .data
        name.dataID = 2
        name.order = 1
        summary.part = [lead, name]
        let (templated, _, _) = try store(lists: [codesList { list, _ in list.itemSelectedTemplate = summary }])
        let templatedList = codesList(templated)
        XCTAssertEqual(ZinListAddition.addedMessage(for: try rowNamed("Gamma", zinData: templated), in: templatedList,
                                                    zinData: templated), "Took Gamma")
    }

    // MARK: - Leaving the list (EditMessage onActivityResult, addListItem)

    /// Three rows, one of them twice: four entries, in the order picked, the
    /// card's max of 2 not checked. Each has the child's default text and
    /// default data, no date default yet, and the row at its list field,
    /// typed as the list types its ids. Each entry's value change for the
    /// list field ran once, on its own data, with the row already there —
    /// and a view reporting that write later runs nothing again. The
    /// parent's value change for the card's dataId ran once after them
    /// ("List Card Change"). No form is opened.
    func testThreeRowsOneTwiceMakeFourEntriesEachRunningItsJSOnce() throws {
        let (zinData, parent, card) = try store(parent: [action("tag", on: [Self.rowsId])],
                                                child: [action("tag", on: [Self.cListId]),
                                                        action("seen", on: [Self.cListId])])
        let addition = try openAdd(card, parent: parent, zinData: zinData)
        let list = codesList(zinData)
        for name in ["Alpha", "Beta", "Alpha", "Gamma"] {
            _ = addition.pick(try rowNamed(name, zinData: zinData), in: list, zinData: zinData)
        }
        XCTAssertTrue(card.templates.isEmpty, "nothing is added while the list is open")

        zinData.path.removeLast()

        XCTAssertTrue(zinData.path.isEmpty, "no entry form is opened")
        XCTAssertNil(zinData.listAddition)
        XCTAssertEqual(card.templates.count, 4, "no max check (addListItem)")
        XCTAssertTrue(card.entryListInData)
        let lists = card.templates.compactMap { $0.fieldWithDataId(Int(Self.cListId)) as? AMSListField }
        XCTAssertEqual(lists.map { $0.identity?.value }, ["10", "20", "10", "30"])
        XCTAssertEqual(lists.map { $0.identity?.intValue }, [10, 20, 10, 30], "typed as the list's INT ids")
        XCTAssertNotNil(lists[0].listItm, "the row itself, for display and JS")
        for (entry, name) in zip(card.templates, ["Alpha", "Beta", "Alpha", "Gamma"]) {
            XCTAssertTrue(entry.parentTemplate === parent)
            XCTAssertTrue(entry.parentListCard === card)
            XCTAssertEqual(value(entry, Self.tallyId), "C", "its own JS, once, on its own data")
            XCTAssertEqual(value(entry, Self.seenId), name, "run with the row already at the field")
            XCTAssertEqual((entry.fieldWithDataId(Int(Self.cFixedId)) as? AMSTextField)?.stringValue, "fixed")
            XCTAssertEqual((entry.fieldWithDataId(Int(Self.cNotesId)) as? AMSTextField)?.stringValue, "from defaults")
            XCTAssertFalse(try XCTUnwrap(entry.fieldWithDataId(Int(Self.cDateId)) as? AMSDateField).hasValue,
                           "the date default is the render's")
            XCTAssertTrue(entry.liveCardIds.isEmpty, "nothing is built yet")
        }
        XCTAssertEqual(value(parent, Self.tallyId), "P", "List Card Change, once")

        card.templates[0].onJSvalue(dataId: Int(Self.cListId), zinData: zinData, displayed: parent)
        XCTAssertEqual(value(card.templates[0], Self.tallyId), "C", "the write's own report runs nothing again")
    }

    /// Only leaving the chooser for the form it was opened from adds: a
    /// category's rows pushed and popped over it add nothing, nor does a
    /// stack emptied past the form, nor leaving with nothing picked — which
    /// raises no List Card Change either.
    func testOnlyLeavingTheChooserForItsFormAdds() throws {
        let (zinData, parent, card) = try store(parent: [action("tag", on: [Self.rowsId])])
        zinData.path.append(Route.templatesDetail(parent, nil))
        let addition = try openAdd(card, parent: parent, zinData: zinData)
        XCTAssertEqual(addition.depth, 2)
        _ = addition.pick(try rowNamed("Alpha", zinData: zinData), in: codesList(zinData), zinData: zinData)
        zinData.path.append(Route.listAddCategory(addition, category: "One"))
        _ = addition.pick(try rowNamed("Beta", zinData: zinData), in: codesList(zinData), zinData: zinData)
        zinData.path.removeLast()
        XCTAssertTrue(card.templates.isEmpty, "back on the category screen: still choosing")
        XCTAssertTrue(zinData.listAddition === addition)
        zinData.path.removeLast()
        XCTAssertEqual(card.templates.count, 2, "picks from both screens")
        XCTAssertEqual(zinData.path.count, 1)

        // The stack emptied under the chooser: the form went too.
        let gone = try openAdd(card, parent: parent, zinData: zinData)
        _ = gone.pick(try rowNamed("Gamma", zinData: zinData), in: codesList(zinData), zinData: zinData)
        zinData.backToRoot()
        XCTAssertEqual(card.templates.count, 2)
        XCTAssertNil(zinData.listAddition)

        // Nothing picked.
        let (emptyData, emptyParent, emptyCard) = try store(parent: [action("tag", on: [Self.rowsId])])
        _ = try openAdd(emptyCard, parent: emptyParent, zinData: emptyData)
        emptyData.path.removeLast()
        XCTAssertTrue(emptyCard.templates.isEmpty)
        XCTAssertFalse(emptyCard.entryListInData)
        XCTAssertEqual(value(emptyParent, Self.tallyId), "", "no List Card Change")
    }

    /// A second Insert New while the chooser is open — a double tap as it
    /// slides in — opens no other over it, so the one chooser's picks all
    /// land; once it is left, the next Insert New opens one again.
    func testASecondInsertNewWhileTheListIsOpenOpensNoOtherChooser() throws {
        let (zinData, parent, card) = try store()
        let addition = try openAdd(card, parent: parent, zinData: zinData)
        guard case .nothing = ZinListCardRows.insertNew(into: card, displayed: parent, zinData: zinData) else {
            return XCTFail("a second chooser is opened")
        }
        XCTAssertEqual(zinData.path.count, 1)
        XCTAssertTrue(zinData.listAddition === addition)
        _ = addition.pick(try rowNamed("Alpha", zinData: zinData), in: codesList(zinData), zinData: zinData)
        zinData.path.removeLast()
        XCTAssertEqual(card.templates.count, 1)
        _ = try openAdd(card, parent: parent, zinData: zinData)
        XCTAssertEqual(zinData.path.count, 1)
    }

    /// Mike's rule for each entry's change: the entry's own action, else the
    /// parent's for the list field's dataId, on the parent's data.
    func testAnEntryWithoutItsOwnActionRunsTheParentsForItsListField() throws {
        let (zinData, parent, card) = try store(parent: [action("tag", on: [Self.cListId])])
        let addition = try openAdd(card, parent: parent, zinData: zinData)
        for name in ["Alpha", "Beta"] {
            _ = addition.pick(try rowNamed(name, zinData: zinData), in: codesList(zinData), zinData: zinData)
        }
        zinData.path.removeLast()
        XCTAssertEqual(card.templates.map { value($0, Self.tallyId) }, ["", ""])
        XCTAssertEqual(value(parent, Self.tallyId), "PP", "the parent's, once for each entry")
    }

    /// A dynamic list's row goes in whole, as picking it into the field
    /// does; Android's addListItem puts only its id, which such a field then
    /// shows as missing.
    func testADynamicListsRowGoesInWhole() throws {
        let (zinData, parent, card) = try store(lists: [codesList { list, _ in list.listType = .dynamic }])
        let addition = try openAdd(card, parent: parent, zinData: zinData)
        _ = addition.pick(try rowNamed("Beta", zinData: zinData), in: codesList(zinData), zinData: zinData)
        zinData.path.removeLast()
        let field = try XCTUnwrap(card.templates.first?.fieldWithDataId(Int(Self.cListId)) as? AMSListField)
        XCTAssertNotNil(field.rowValue)
        XCTAssertFalse(field.showsItemMissing)
    }

    // MARK: - Showing the new entries

    /// The card's own screen binds its rows again (`rowRebinds`); an
    /// embedded table builds every row again, the old ones too; flat
    /// embedded entries are built as they are added.
    func testEachPresentationShowsTheNewEntries() throws {
        let built = [action("built", on: [Self.cPhotoId])]

        let (ownData, ownParent, own) = try store(child: built)
        let ownAdd = try openAdd(own, parent: ownParent, zinData: ownData)
        _ = ownAdd.pick(try rowNamed("Alpha", zinData: ownData), in: codesList(ownData), zinData: ownData)
        XCTAssertEqual(own.rowRebinds, 0)
        ownData.path.removeLast()
        XCTAssertEqual(own.rowRebinds, 1, "every row bound again")
        XCTAssertEqual(value(own.templates[0], Self.builtId), "", "as the rows show, not here")

        let (tableData, tableParent, table) = try store(child: built, card: { $0.embedable = true; $0.displayAsTable = true })
        // An entry there already, to be built again.
        let first = try XCTUnwrap(tableData.templateFor(numericId: Self.childId))
        first.prepareAsNewEntry(of: tableParent, in: table, zinData: tableData)
        table.append(first)
        let tableAdd = try openAdd(table, parent: tableParent, zinData: tableData, embedded: true)
        _ = tableAdd.pick(try rowNamed("Beta", zinData: tableData), in: codesList(tableData), zinData: tableData)
        tableData.path.removeLast()
        XCTAssertEqual(table.templates.count, 2)
        XCTAssertEqual(table.rowRebinds, 0)
        XCTAssertEqual(table.templates.map { value($0, Self.builtId) }, ["b", "b"], "every row built again, once")
        XCTAssertTrue(table.templates[0] === first)

        let (flatData, flatParent, flat) = try store(child: built, card: { $0.embedable = true })
        let flatAdd = try openAdd(flat, parent: flatParent, zinData: flatData, embedded: true)
        _ = flatAdd.pick(try rowNamed("Gamma", zinData: flatData), in: codesList(flatData), zinData: flatData)
        flatData.path.removeLast()
        XCTAssertEqual(flat.templates.map { value($0, Self.builtId) }, ["b"])
        XCTAssertTrue(try XCTUnwrap(flat.templates[0].fieldWithDataId(Int(Self.cDateId)) as? AMSDateField).hasValue,
                      "built: the date default went in")
    }

    /// Flat embedded entries are built as they are added — only those still
    /// on the card: the parent's script, run for the new entry's list field,
    /// replaced the card's entries, so the entry it was run for is gone and
    /// its views are never built.
    func testAFlatEmbeddedEntryAScriptTookOffTheCardIsNotBuilt() throws {
        let (zinData, parent, card) = try store(parent: [action("swap", on: [Self.cListId])],
                                                child: [action("built", on: [Self.cPhotoId])],
                                                // Its own label: the embedded field's "Rows" comes
                                                // first for a key (fields before list cards).
                                                card: { $0.embedable = true; $0.externalLabel = "RowsCard" })
        let row = try rowNamed("Alpha", zinData: zinData)
        let pick = AMSListCard.ListPick(row: row, identity: codesList(zinData)?.typedIdentity(items: row.items), isDynamic: false)
        let added = try XCTUnwrap(card.addListItems([pick], fieldDataId: Int(Self.cListId), embedded: true, displayed: parent,
                                                    zinData: zinData).first)
        XCTAssertFalse(card.templates.contains { $0 === added }, "the script replaced the entries")
        XCTAssertEqual(card.templates.compactMap { ($0.fieldWithDataId(Int(Self.cNotesId)) as? AMSTextField)?.stringValue },
                       ["from js"])
        XCTAssertEqual(value(added, Self.builtId), "", "an entry off the card isn't built")
    }

    // MARK: - Through the screens

    /// The card's own screen, inline, with the chooser pushed over it: the
    /// chooser opens on the one category's rows; leaving it adds the rows
    /// picked, which then show and bind as the screen comes back, and the
    /// entry already there binds again too ("List Card Change"). Leaving
    /// with nothing picked binds nothing again.
    func testThroughTheScreensTheNewEntriesShowAndEveryRowBindsAgain() throws {
        let (zinData, parent, card) = try store(child: [action("built", on: [Self.cPhotoId])])
        let existing = try XCTUnwrap(zinData.templateFor(numericId: Self.childId))
        existing.prepareAsNewEntry(of: parent, in: card, zinData: zinData)
        card.append(existing)
        let container = try XCTUnwrap(zinData.modelContext?.container)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // Inline entries are drawn open: a window tall enough for all three
        // keeps every one in view.
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 4000)
        window.rootViewController = UIHostingController(rootView: ListAddHost(zinData: zinData, listCard: card, form: parent)
            .modelContainer(container).environment(zinData))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(value(existing, Self.builtId), "b", "bound as it showed")

        let addition = try openAdd(card, parent: parent, zinData: zinData)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        for name in ["Gamma", "Alpha"] {
            _ = addition.pick(try rowNamed(name, zinData: zinData), in: codesList(zinData), zinData: zinData)
        }
        zinData.path.removeLast()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(card.templates.count, 3)
        XCTAssertEqual(card.templates.map { value($0, Self.builtId) }, ["bb", "b", "b"],
                       "the new rows bound as they showed, the old one again")
        let dates = card.templates.dropFirst().compactMap { $0.fieldWithDataId(Int(Self.cDateId)) as? AMSDateField }
        XCTAssertEqual(dates.map(\.hasValue), [true, true], "their binds put the date default")

        _ = try openAdd(card, parent: parent, zinData: zinData)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        zinData.path.removeLast()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(card.templates.map { value($0, Self.builtId) }, ["bb", "b", "b"], "nothing picked, nothing bound again")
    }

    /// A window showing `view`, the app's store and ZinData around it; the
    /// window goes when `body` returns.
    private func hosting<V: View>(_ view: V, zinData: ZinData, _ body: (UIWindow) throws -> Void) throws {
        let container = try XCTUnwrap(zinData.modelContext?.container)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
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

    /// A standalone table with the chooser pushed over it and left by Back:
    /// Android builds every row once, as the screen resumes after the rows
    /// were added (ListCardTableFragment.kt:52-55, after EditMessage's
    /// onActivityResult) — the row already there again, the new ones for
    /// the first time. Left with nothing picked, the table still builds
    /// again as its screen resumes.
    func testAStandaloneTableBuildsEveryRowOnceBackFromTheList() throws {
        let (zinData, parent, card) = try store(child: [action("built", on: [Self.cPhotoId])],
                                                card: { $0.displayAsTable = true })
        let existing = try XCTUnwrap(zinData.templateFor(numericId: Self.childId))
        existing.prepareAsNewEntry(of: parent, in: card, zinData: zinData)
        card.append(existing)
        try hosting(ListAddHost(zinData: zinData, listCard: card, form: parent), zinData: zinData) { _ in
            XCTAssertEqual(value(existing, Self.builtId), "b", "built as it showed")

            let addition = try openAdd(card, parent: parent, zinData: zinData)
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            for name in ["Gamma", "Alpha"] {
                _ = addition.pick(try rowNamed(name, zinData: zinData), in: codesList(zinData), zinData: zinData)
            }
            zinData.path.removeLast()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(card.templates.map { value($0, Self.builtId) }, ["bb", "b", "b"], "every row built once")

            _ = try openAdd(card, parent: parent, zinData: zinData)
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            zinData.path.removeLast()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(card.templates.map { value($0, Self.builtId) }, ["bbb", "bb", "bb"],
                           "nothing picked: built again as the screen resumes")
        }
    }

    /// An interactive swipe back shows the card's screen before the chooser
    /// is left, so the screen appears while the add is still open. Android
    /// builds nothing until the rows are in (onActivityResult comes before
    /// onResume), so the table waits and builds every row once when the
    /// chooser is left — picks or none — not once as it shows and again
    /// once they land.
    func testATableShownBeforeTheChooserIsLeftBuildsOnceWhenItIs() throws {
        let (zinData, parent, card) = try store(child: [action("built", on: [Self.cPhotoId])],
                                                card: { $0.displayAsTable = true })
        let existing = try XCTUnwrap(zinData.templateFor(numericId: Self.childId))
        existing.prepareAsNewEntry(of: parent, in: card, zinData: zinData)
        card.append(existing)
        // Opened with no stack bound, so the card's screen stays up under
        // it: the swipe's state as the screen appears.
        let addition = try openAdd(card, parent: parent, zinData: zinData)
        let screen = ZinListCardView(listCard: card).environment(\.displayedForm, parent)
        try hosting(screen, zinData: zinData) { window in
            XCTAssertEqual(value(existing, Self.builtId), "", "nothing built while the list is open")
            for name in ["Gamma", "Alpha"] {
                _ = addition.pick(try rowNamed(name, zinData: zinData), in: codesList(zinData), zinData: zinData)
            }
            zinData.path.removeLast()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(card.templates.map { value($0, Self.builtId) }, ["b", "b", "b"], "every row built once")

            // Again with nothing picked: the screen shown anew under an open
            // add, then the add left.
            _ = try openAdd(card, parent: parent, zinData: zinData)
            let container = try XCTUnwrap(zinData.modelContext?.container)
            window.rootViewController = UIHostingController(rootView: screen.modelContainer(container).environment(zinData))
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(card.templates.map { value($0, Self.builtId) }, ["b", "b", "b"])
            zinData.path.removeLast()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(card.templates.map { value($0, Self.builtId) }, ["bb", "bb", "bb"],
                           "nothing picked: built once as the chooser is left")
        }
    }
}

/// The card's own screen as the form shows it, with the chooser's screens
/// resolved as the app resolves them.
private struct ListAddHost: View {
    @Bindable var zinData: ZinData
    let listCard: AMSListCard
    let form: AMSTemplate

    var body: some View {
        NavigationStack(path: $zinData.path) {
            ZinListCardView(listCard: listCard)
                .environment(\.displayedForm, form)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .listAdd(let addition):
                        ZinListIndexView(listId: addition.listId, listField: nil, addition: addition)
                    case .listAddCategory(let addition, let category):
                        ZinListItemsView(listId: addition.listId, category: category, listField: nil,
                                         addition: addition, initialFilter: "", popsOnPick: 0)
                    default:
                        Text("sub-screen")
                    }
                }
        }
    }
}
