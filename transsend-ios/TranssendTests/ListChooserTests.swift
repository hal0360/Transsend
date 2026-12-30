//
//  ListChooserTests.swift
//  TranssendTests
//
//  The list chooser as Android runs it: the categories a list's rows give
//  and which rows each offers (DownloadListsAction.java:70-106), which
//  screen a tap opens (ListCardFragment.kt:485-529), a Selected Category
//  Template picking one (AMSUIListField.kt:181-194), the order and search of
//  a category's rows (ListsManager.java:551-568, ViewListItemsActivity.java:
//  183-199, 245-285, 366-416), the list options behind them (AMSList.java:
//  85-154), row styles (ListItemsAdaptor.java:35-97), the list field's
//  prompts (AMSUIListField.kt:50-57, 104) and a row's record
//  (AMSUIListField.kt:63-91).
//

import XCTest
import SwiftUI
import SwiftData
import SwiftProtobuf
@testable import Transsend

@MainActor
final class ListChooserTests: XCTestCase {

    private static let plantListId: Int64 = 8801   // INT ids, categories at column 4
    private static let codeListId: Int64 = 8802    // STRING ids, no index column

    private var containers: [ModelContainer] = []

    // MARK: - Builders

    private func text(_ id: Int32, _ label: String) -> Ams_Protos_Template.TextField {
        var f = Ams_Protos_Template.TextField()
        f.label = label; f.externalLabel = label
        f.externalID = id; f.dataID = id; f.order = 1000 + id
        f.type = .singleLine
        return f
    }

    private func templateProto(_ name: String, id: Int64, card: Ams_Protos_Template.FormCard) -> Ams_Protos_Template {
        var pb = Ams_Protos_Template()
        pb.name = name
        pb.externalID = name
        pb.externalNumericID = id
        pb.root = true
        var root = card
        root.name = name
        root.externalID = 1
        root.root = true
        pb.formCards = [root]
        return pb
    }

    private func wire(_ id: Int32, _ fill: (inout Ams_Protos_Data.Value) -> Void) -> Ams_Protos_Data.Item {
        var item = Ams_Protos_Data.Item()
        item.id = id
        item.key = "k\(id)"
        var value = Ams_Protos_Data.Value()
        fill(&value)
        item.value = value
        return item
    }

    private func string(_ id: Int32, _ s: String) -> Ams_Protos_Data.Item {
        wire(id) { $0.type = .string; $0.stringValue = s }
    }

    private func int(_ id: Int32, _ i: Int32) -> Ams_Protos_Data.Item {
        wire(id) { $0.type = .int; $0.intValue = i }
    }

    private func row(_ items: Ams_Protos_Data.Item...) -> Ams_Protos_Data {
        var data = Ams_Protos_Data()
        data.items = items
        return data
    }

    /// Plants: an INT id at 1, a name at 2, a site at 3, a category at 4 and
    /// an hours count at 5. The Crusher row's id is a STRING, which an INT
    /// list doesn't offer; the last row has no category at all.
    private func plantList(_ edit: (inout Ams_Protos_List) -> Void = { _ in }) -> (Ams_Protos_List, [Ams_Protos_Data]) {
        var card = Ams_Protos_Template.FormCard()
        card.textFields = [text(1, "Plant No"), text(2, "Plant Name"), text(3, "Site"), text(4, "Kind")]
        var list = Ams_Protos_List()
        list.name = "Plant"; list.externalID = "plant"; list.externalNumericID = Self.plantListId
        list.identityClassType = .integer; list.identityFieldID = 1
        list.indexFieldID = 4
        list.template = [templateProto("PlantRow", id: 8900, card: card)]
        edit(&list)
        let rows = [
            row(int(1, 30), string(2, "loader"), string(3, "North"), string(4, "Loaders"), int(5, 12)),
            row(int(1, 10), string(2, "Excavator"), string(3, "South"), string(4, "Diggers"), int(5, 40)),
            row(int(1, 20), string(2, "Bulldozer"), string(3, "North pit"), string(4, "Loaders"), int(5, 7)),
            row(string(1, "C-1"), string(2, "Crusher"), string(4, "Crushers")),
            row(int(1, 40), string(2, "Grader"), string(4, "  ")),
            row(int(1, 50), string(2, "Truck"), string(3, "East")),
        ]
        return (list, rows)
    }

    private func codeList() -> (Ams_Protos_List, [Ams_Protos_Data]) {
        var card = Ams_Protos_Template.FormCard()
        card.textFields = [text(1, "Code"), text(2, "Name")]
        var list = Ams_Protos_List()
        list.name = "Codes"; list.externalID = "codes"; list.externalNumericID = Self.codeListId
        list.identityClassType = .string; list.identityFieldID = 1
        list.template = [templateProto("CodeRow", id: 8901, card: card)]
        return (list, [row(string(1, "Z-1"), string(2, "North"))])
    }

    private func store(_ lists: [(Ams_Protos_List, [Ams_Protos_Data])]) throws -> ZinData {
        let schema = Schema(versionedSchema: ZinSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        containers.append(container)
        let zinData = ZinData()
        zinData.modelContext = container.mainContext
        var res = Ams_Protos_ListDownloadResponse()
        res.lists = lists.map(\.0)
        res.items = lists.map { list, rows in
            var items = Ams_Protos_ListItems()
            items.listID = list.externalID
            items.items = rows
            return items
        }
        XCTAssertNil(zinData.storeLists(res))
        return zinData
    }

    private func item(_ id: Int32, _ type: MessageItemType, string: String = "", int: Int32 = 0, long: Int64 = 0,
                      key: String? = nil) -> MessageItem {
        MessageItem(id: id, key: key ?? "k\(id)", type: type, stringValue: string, stringArrayValue: [], intValue: int,
                    intArrayValue: [], floatValue: 0, doubleValue: 0, longValue: long, mapArrayValue: [])
    }

    private func listItem(_ items: MessageItem...) -> ListItem {
        var row = ListItem()
        row.items = items
        return row
    }

    private func names(_ rows: [ListItem]) -> [String] {
        rows.map { row in row.items.first { $0.id == 2 }?.stringValue ?? "?" }
    }

    // MARK: - List options (AMSList.java:85-154)

    /// Each option only when the wire has it, Android's default otherwise:
    /// the wire's own defaults are SINGLE_LINE, STARTS_WITH and 0.
    func testAListSyncStoresTheChooserOptionsHasGuarded() throws {
        let zinData = try store([plantList(), codeList()])
        let plain = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.plantListId)))
        XCTAssertEqual(plain.orderFieldDataId, -1)
        XCTAssertFalse(plain.orderDesc)
        XCTAssertEqual(plain.searchType, .contains)
        XCTAssertFalse(plain.singleLine, "no item style is MULTI_LINE")
        XCTAssertFalse(plain.processHtml)
        XCTAssertEqual(plain.filterHint, "")
        XCTAssertEqual(plain.filterFieldId, 0)
        XCTAssertEqual(plain.filterFields, [], "no filter field configured")
        XCTAssertEqual(plain.indexMap, ["Loaders", "Diggers", "Crushers"],
                       "first-appearance order; a blank or absent index value is no category")

        let configured = try store([plantList {
            $0.orderFieldDataID = 5
            $0.defaultOrderType = .desc
            $0.defaultSearchType = .startsWith
            $0.itemStyle = .singleLine
            $0.processHtml = true
            $0.filterHint = "Plant number"
            $0.filterFieldID = 2
        }])
        let options = try XCTUnwrap(configured.getListByNumeric(numericId: Int(Self.plantListId)))
        XCTAssertEqual(options.orderFieldDataId, 5)
        XCTAssertTrue(options.orderDesc)
        XCTAssertEqual(options.searchType, .startsWith)
        XCTAssertTrue(options.singleLine)
        XCTAssertTrue(options.processHtml)
        XCTAssertEqual(options.filterHint, "Plant number")
        XCTAssertEqual(options.filterFieldId, 2)
        XCTAssertEqual(options.filterFields, [ListFilterField(id: 2, name: "")],
                       "the gateway strips the filter field's name; its id alone is the column")

        let multiLine = try store([plantList { $0.itemStyle = .multiLine; $0.defaultSearchType = .endsWith }])
        let other = try XCTUnwrap(multiLine.getListByNumeric(numericId: Int(Self.plantListId)))
        XCTAssertFalse(other.singleLine)
        XCTAssertEqual(other.searchType, .endsWith)
    }

    /// Android reads one multiple filter id per multiple filter name
    /// (AMSList.java:92-98), so the names decide whether there are several;
    /// ids alone leave the single filterFieldId in charge.
    func testMultipleFilterFieldsFollowTheNames() throws {
        let both = try store([plantList {
            $0.multipleFilterField = ["Plant Name", "Site"]
            $0.multipleFilterFieldID = [2, 3]
            $0.filterFieldID = 1
        }])
        XCTAssertEqual(try XCTUnwrap(both.getListByNumeric(numericId: Int(Self.plantListId))).filterFields,
                       [ListFilterField(id: 2, name: "Plant Name"), ListFilterField(id: 3, name: "Site")])

        let idsOnly = try store([plantList {
            $0.multipleFilterFieldID = [2, 3]
            $0.filterFieldID = 1
        }])
        XCTAssertEqual(try XCTUnwrap(idsOnly.getListByNumeric(numericId: Int(Self.plantListId))).filterFields,
                       [ListFilterField(id: 1, name: "")])
    }

    // MARK: - Categories (DownloadListsAction.java:70-106, ViewListActivity.java)

    /// A row is offered under its category only with an id of the list's
    /// type; its category counts anyway. The category screen lists those
    /// with rows, by name, "Name (count)", searched by name ignoring case.
    func testCategoriesOfferOnlyRowsWithATypedId() throws {
        let zinData = try store([plantList()])
        let categories = try XCTUnwrap(zinData.listCategories(numericId: Self.plantListId))
        XCTAssertEqual(categories.map(\.name), ["Loaders", "Diggers", "Crushers"])
        XCTAssertEqual(categories.map(\.key), [0, 1, 2])
        XCTAssertEqual(categories.map { names($0.rows) }, [["loader", "Bulldozer"], ["Excavator"], []],
                       "the Crusher's STRING id isn't an INT list's")

        XCTAssertEqual(ZinListChooser.listed(categories, matching: "").map(\.name), ["Diggers", "Loaders"],
                       "a category with nothing to offer isn't listed")
        XCTAssertEqual(ZinListChooser.listed(categories, matching: "  ").map(\.name), ["Diggers", "Loaders"])
        XCTAssertEqual(ZinListChooser.listed(categories, matching: "LOAD").map(\.name), ["Loaders"])
        XCTAssertEqual(ZinListChooser.listed(categories, matching: "x").map(\.name), [])

        // Java's compareTo: unit by unit, upper case first.
        let mixed = ["b", "B", "a", "Ä"].enumerated().map { ZinListCategory(key: $0.offset, name: $0.element, rows: [ListItem()]) }
        XCTAssertEqual(ZinListChooser.listed(mixed, matching: "").map(\.name), ["B", "a", "b", "Ä"])
    }

    /// ListsActivity's cursor, `list_name ASC` (AMSDatabase.java:93):
    /// SQLite's BINARY order of the UTF-8 bytes, upper case first; a
    /// repeated name keeps its stored order.
    func testTheListsScreenOrdersByNameAsSQLiteDoes() {
        func list(_ name: String, _ id: Int64) -> ZinList {
            ZinList(externalId: "l\(id)", externalNumericId: id, name: name, noSelectionMessage: "", template: nil,
                    identityClassType: .STRING, identityFieldId: 1, serverFilterFieldId: 0, sourceSummaryTemplate: "",
                    sourceItemLabelTemplate: "", indexFieldID: 4)
        }
        let stored = [list("b", 1), list("Plant", 2), list("B", 3), list("a", 4), list("Ä", 5), list("B", 6), list("", 7)]
        XCTAssertEqual(ZinListChooser.listsScreenOrder(stored).map(\.externalNumericId), [7, 3, 6, 2, 4, 1, 5])
        XCTAssertEqual(ZinListChooser.listsScreenOrder([]).count, 0)
    }

    /// A STRING list wants a STRING id; a list whose rows give no category
    /// has none, and nothing to open.
    func testAListWithoutCategoriesOpensNothing() throws {
        let zinData = try store([codeList()])
        let codes = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.codeListId)))
        XCTAssertEqual(codes.categoryNames, [], "no index column")
        XCTAssertEqual(ZinListChooser.opening(categoryNames: codes.categoryNames, preselected: nil), .noItems)

        let typed = ZinListChooser.categories(rows: [listItem(item(1, .STRING, string: "A"), item(4, .STRING, string: "X")),
                                                     listItem(item(1, .INT, int: 3), item(4, .STRING, string: "X")),
                                                     listItem(item(4, .STRING, string: "Y"))],
                                              indexFieldId: 4, identityFieldId: 1, identityField: "",
                                              identityType: .STRING, orderFieldDataId: -1, descending: false)
        XCTAssertEqual(typed.map(\.name), ["X", "Y"])
        XCTAssertEqual(typed.map(\.rows.count), [1, 0])

        // An INT at the index column is no category (`hasStringValue`).
        XCTAssertNil(ZinListChooser.indexValue(of: [item(4, .INT, int: 1)], indexFieldId: 4))
        XCTAssertEqual(ZinListChooser.indexValue(of: [item(4, .INT, int: 1), item(4, .STRING, string: "Z")], indexFieldId: 4), "Z")
    }

    /// ListCardFragment.kt:485-529: a category picked in advance opens its
    /// rows; more than one opens the category screen; one opens its rows;
    /// none opens nothing. A category with nothing to offer still counts.
    func testWhichScreenATapOpens() {
        XCTAssertEqual(ZinListChooser.opening(categoryNames: [], preselected: nil), .noItems)
        XCTAssertEqual(ZinListChooser.opening(categoryNames: ["Only"], preselected: nil), .items("Only"))
        XCTAssertEqual(ZinListChooser.opening(categoryNames: ["A", "B"], preselected: nil), .categories)
        XCTAssertEqual(ZinListChooser.opening(categoryNames: ["A", "B"], preselected: "B"), .items("B"))
    }

    /// AMSList.getIndexForCategory: exact, case and all; blank is none.
    func testAPreselectedCategoryMatchesExactly() {
        let names = ["Loaders", "Diggers"]
        XCTAssertEqual(ZinListChooser.category(named: "Diggers", in: names), "Diggers")
        XCTAssertNil(ZinListChooser.category(named: "diggers", in: names))
        XCTAssertNil(ZinListChooser.category(named: "Diggers ", in: names))
        XCTAssertNil(ZinListChooser.category(named: "  ", in: names))
        XCTAssertNil(ZinListChooser.category(named: "e\u{301}", in: ["\u{E9}"]), "unit for unit, as Java's equals")
    }

    /// AMSUIListField.kt:181-194: the Selected Category Template rendered
    /// over the form the field is on.
    func testASelectedCategoryTemplateRendersOverTheForm() throws {
        let zinData = try store([plantList()])
        var card = Ams_Protos_Template.FormCard()
        card.textFields = [text(10, "Kind wanted")]
        var plant = Ams_Protos_Template.ListField()
        plant.label = "Plant"; plant.externalLabel = "Plant"
        plant.externalID = 11; plant.dataID = 11; plant.order = 1011
        plant.numericListID = Self.plantListId
        var part = Ams_Protos_Template.SummaryTemplate.Part()
        part.type = .data; part.dataID = 10; part.order = 0
        plant.selectedCategoryTemplate.part = [part]
        card.listFields = [plant]
        let form = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: templateProto("Prestart", id: 8950, card: card).serializedData()))
        let field = try XCTUnwrap(form.fieldWithDataId(11) as? AMSListField)
        let kind = try XCTUnwrap(form.fieldWithDataId(10) as? AMSTextField)
        let names = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.plantListId))).categoryNames

        XCTAssertNil(ZinListChooser.preselectedCategory(for: field, names: names, zinData: zinData), "renders blank")
        kind.stringValue = "Diggers"
        XCTAssertEqual(ZinListChooser.preselectedCategory(for: field, names: names, zinData: zinData), "Diggers")
        kind.stringValue = "Graders"
        XCTAssertNil(ZinListChooser.preselectedCategory(for: field, names: names, zinData: zinData))
    }

    // MARK: - Order (ListsManager.java:551-568)

    /// Two STRINGs by Java's compareTo, two INTs by value, reversed for
    /// DESC; any other pair, and a row without the column, stays put.
    func testRowsOrderByTheOrderColumn() {
        let rows = [
            listItem(item(2, .STRING, string: "b"), item(5, .INT, int: 12), item(6, .LONG, long: 3)),
            listItem(item(2, .STRING, string: "B"), item(5, .INT, int: -4), item(6, .LONG, long: 1)),
            listItem(item(2, .STRING, string: "a"), item(5, .INT, int: 40), item(6, .LONG, long: 2)),
        ]
        XCTAssertEqual(names(ZinListChooser.ordered(rows, by: 2, descending: false)), ["B", "a", "b"])
        XCTAssertEqual(names(ZinListChooser.ordered(rows, by: 2, descending: true)), ["b", "a", "B"])
        XCTAssertEqual(names(ZinListChooser.ordered(rows, by: 5, descending: false)), ["B", "b", "a"])
        XCTAssertEqual(names(ZinListChooser.ordered(rows, by: 5, descending: true)), ["a", "b", "B"])
        XCTAssertEqual(names(ZinListChooser.ordered(rows, by: 6, descending: false)), ["b", "B", "a"],
                       "LONGs don't compare: download order")
        XCTAssertEqual(names(ZinListChooser.ordered(rows, by: -1, descending: true)), ["b", "B", "a"], "-1 is no order")

        // Past what Android's subtraction can hold.
        let extremes = [listItem(item(2, .STRING, string: "max"), item(5, .INT, int: .max)),
                        listItem(item(2, .STRING, string: "min"), item(5, .INT, int: .min))]
        XCTAssertEqual(names(ZinListChooser.ordered(extremes, by: 5, descending: false)), ["min", "max"])

        // Equal keys keep their order, DESC too.
        let ties = ["p", "q", "r"].map { listItem(item(2, .STRING, string: $0), item(5, .INT, int: 1)) }
        XCTAssertEqual(names(ZinListChooser.ordered(ties, by: 5, descending: true)), ["p", "q", "r"])
    }

    func testACategorysRowsComeOrdered() throws {
        let zinData = try store([plantList { $0.orderFieldDataID = 5 }])
        let loaders = try XCTUnwrap(zinData.listCategories(numericId: Self.plantListId)?.first)
        XCTAssertEqual(names(loaders.rows), ["Bulldozer", "loader"], "7 hours before 12")
    }

    // MARK: - Search (ViewListItemsActivity.java:245-285, 366-416)

    func testSearchMatchesEachFilterColumnByType() {
        let items = [item(1, .INT, int: 2045), item(2, .STRING, string: "Excavator"), item(3, .STRING, string: " "),
                     item(7, .LONG, long: 9)]
        func match(_ query: String, _ fields: [ListFilterField], _ type: ListSearchType = .contains) -> Bool {
            ZinListChooser.matches(query, items: items, search: .init(fields: fields, type: type), title: "Title")
        }
        let name = [ListFilterField(id: 2, name: "")]
        XCTAssertTrue(match("", name))
        XCTAssertTrue(match("   ", name), "a blank search keeps every row")
        XCTAssertTrue(match("CAVA", name))
        XCTAssertFalse(match("cava", name, .startsWith))
        XCTAssertTrue(match("exc", name, .startsWith))
        XCTAssertTrue(match("TOR", name, .endsWith))
        XCTAssertFalse(match("exc", name, .endsWith))

        let blank = [ListFilterField(id: 3, name: "")]
        XCTAssertTrue(match(" ", [ListFilterField(id: 99, name: "")]), "a blank search, whatever the column")
        XCTAssertFalse(match("a", blank), "a blank STRING never matches")
        XCTAssertFalse(match("a", [ListFilterField(id: 99, name: "")]), "no such column")

        let number = [ListFilterField(id: 1, name: "")]
        XCTAssertTrue(match("04", number))
        XCTAssertTrue(match("20", number, .startsWith))
        XCTAssertFalse(match("2045.0", number), "only digits search an INT")
        XCTAssertFalse(match("-2", number))
        XCTAssertFalse(match("x", number))

        XCTAssertTrue(match("anything", [ListFilterField(id: 7, name: "")]), "a LONG matches whatever the search")
        XCTAssertTrue(match("2045", [ListFilterField(id: 2, name: ""), ListFilterField(id: 1, name: "")]), "any column")

        // A column known only by name, and a list with no filter at all,
        // which searches the row's title.
        let keyed = [item(8, .STRING, string: "Pit", key: "Site")]
        XCTAssertTrue(ZinListChooser.matches("pit", items: keyed, search: .init(fields: [ListFilterField(id: 0, name: "Site")], type: .contains),
                                             title: ""))
        XCTAssertTrue(match("itl", []))
        XCTAssertFalse(match("xyz", []))
    }

    /// Android searches and orders its data map, which never holds a DOUBLE
    /// or a BOOLEAN (AMSIO.fromProtoData): one an older build stored is no
    /// value there, so a search on it keeps nothing and an order skips it.
    func testSearchAndOrderReadOnlyWhatTheDataMapHolds() {
        func match(_ query: String, _ items: [MessageItem], column: Int32) -> Bool {
            ZinListChooser.matches(query, items: items, search: .init(fields: [ListFilterField(id: column, name: "")], type: .contains),
                                   title: "")
        }
        XCTAssertFalse(match("x", [item(1, .INT, int: 7), item(9, .DOUBLE)], column: 9),
                       "a DOUBLE is no value to Android: never a match, not always")
        XCTAssertTrue(match("x", [item(9, .LONG, long: 1)], column: 9), "a LONG is one, which any search matches")
        XCTAssertFalse(match("zzz", [item(2, .STRING, string: "Pit"), item(2, .BOOLEAN)], column: 2),
                       "the STRING the map holds, not the BOOLEAN stored after it")
        XCTAssertFalse(ZinListChooser.matches("x", items: [item(8, .DOUBLE, key: "Site")],
                                              search: .init(fields: [ListFilterField(id: 0, name: "Site")], type: .contains), title: ""))

        let rows = [
            listItem(item(2, .STRING, string: "b"), item(5, .INT, int: 2), item(5, .DOUBLE)),
            listItem(item(2, .STRING, string: "a"), item(5, .INT, int: 1)),
        ]
        XCTAssertEqual(names(ZinListChooser.ordered(rows, by: 5, descending: false)), ["a", "b"],
                       "ordered by the INT the map holds, not the DOUBLE after it")
    }

    /// A list stored before its index map was kept reads its categories from
    /// its rows, through the per-sync cache a field's every redraw asks.
    func testAListStoredWithoutAnIndexMapReadsItsRows() throws {
        let zinData = try store([plantList(), codeList()])
        let plant = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.plantListId)))
        XCTAssertEqual(zinData.listCategoryNames(of: plant), ["Loaders", "Diggers", "Crushers"], "the stored map")
        plant.indexMap = nil
        XCTAssertEqual(plant.categoryNames, ["Loaders", "Diggers", "Crushers"])
        XCTAssertEqual(zinData.listCategoryNames(of: plant), ["Loaders", "Diggers", "Crushers"])
        let codes = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.codeListId)))
        codes.indexMap = nil
        XCTAssertEqual(zinData.listCategoryNames(of: codes), [], "rows with no category give none")
    }

    /// commons-lang3 isNumeric: any script's decimal digits, nothing else.
    func testIsNumericIsJavas() {
        XCTAssertTrue(ZinListChooser.isNumeric("0123"))
        XCTAssertTrue(ZinListChooser.isNumeric("\u{0661}\u{0662}"), "Arabic-Indic digits")
        XCTAssertFalse(ZinListChooser.isNumeric(""))
        XCTAssertFalse(ZinListChooser.isNumeric("1 2"))
        XCTAssertFalse(ZinListChooser.isNumeric("+1"))
        XCTAssertFalse(ZinListChooser.isNumeric("1.5"))
    }

    /// ViewListItemsActivity.java:183-199: a hint only when the template has
    /// a field at the filter id; a number pad when that's the INT id.
    func testSearchHintAndKeyboard() throws {
        let zinData = try store([plantList { $0.filterFieldID = 2 }])
        let plant = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.plantListId)))
        let template = zinData.listTemplate(of: plant)
        XCTAssertEqual(ZinListChooser.searchPrompt(filterFieldId: 2, filterHint: "", template: template), "Filter by Plant Name")
        XCTAssertEqual(ZinListChooser.searchPrompt(filterFieldId: 2, filterHint: "Name or part", template: template), "Name or part")
        XCTAssertNil(ZinListChooser.searchPrompt(filterFieldId: 9, filterHint: "Name or part", template: template),
                     "no field there, no hint at all")
        XCTAssertNil(ZinListChooser.searchPrompt(filterFieldId: 0, filterHint: "", template: template))

        XCTAssertTrue(ZinListChooser.searchTakesNumber(filterFieldId: 1, identityFieldId: 1, identityType: .INT))
        XCTAssertFalse(ZinListChooser.searchTakesNumber(filterFieldId: 1, identityFieldId: 1, identityType: .STRING))
        XCTAssertFalse(ZinListChooser.searchTakesNumber(filterFieldId: 2, identityFieldId: 1, identityType: .INT))
    }

    // MARK: - Row text and the list field

    /// Html.fromHtml: tags and entities rendered, bold and italic kept, the
    /// importer's trailing newline dropped.
    func testHtmlRowTextRenders() {
        let text = ZinListHTML.attributed("<b>Pit</b> crusher &amp; <i>co</i>")
        XCTAssertEqual(String(text.characters), "Pit crusher & co")
        let bold = text.runs.first { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }
        XCTAssertEqual(bold.map { String(text[$0.range].characters) }, "Pit")
        let italic = text.runs.first { $0.inlinePresentationIntent?.contains(.emphasized) == true }
        XCTAssertEqual(italic.map { String(text[$0.range].characters) }, "co")
        XCTAssertEqual(String(ZinListHTML.attributed("").characters), "")
        let lines = String(ZinListHTML.attributed("Line<br>two").characters)
        XCTAssertTrue(lines.hasPrefix("Line") && lines.hasSuffix("two") && lines.dropFirst(4).first?.isNewline == true, lines)
    }

    /// AMSUIListField.kt:50-57, 104: Android's prompt and Clear.
    func testTheListFieldsPromptAndClear() throws {
        let zinData = try store([codeList()])
        let codes = try XCTUnwrap(zinData.getListByNumeric(numericId: Int(Self.codeListId)))
        XCTAssertEqual(ZinListFieldView.prompt(for: codes), "Select Item From List")
        codes.noSelectionMessage = "Pick a code"
        XCTAssertEqual(ZinListFieldView.prompt(for: codes), "Pick a code")
        codes.noSelectionMessage = " \t"
        XCTAssertEqual(ZinListFieldView.prompt(for: codes), "Select Item From List")

        let field = AMSListField(label: "Plant", fieldId: 1, dataId: 1, required: false, order: 1, validationType: .always,
                                 visibilityConfig: nil, fieldSetId: nil, externalLabel: "Plant", showLabel: true,
                                 listId: Int(Self.codeListId), showDetailForSelection: false, displayItems: nil,
                                 initialFilterItems: nil, selectedCategoryItems: nil)
        XCTAssertEqual(ZinListFieldView.clearTitle(for: field), "Clear Plant")
    }

    // MARK: - A row's record (AMSUIListField.kt:63-91)

    /// The list template decoded for the row alone, filled from it,
    /// read-only, its visibility rules reading the whole row.
    func testARowsRecordIsItsOwnReadOnlyTemplate() throws {
        var card = Ams_Protos_Template.FormCard()
        var note = text(3, "Site")
        var rule = Ams_Protos_Template.VisibilityConfig.Rule()
        rule.type = .value; rule.comparison = .is; rule.dataID = 5
        rule.valueType = .string; rule.stringValue = "Yes"
        var vis = Ams_Protos_Template.VisibilityConfig()
        vis.action = .show; vis.grouping = .and; vis.rule = [rule]
        note.visibility = vis
        card.textFields = [text(1, "Code"), text(2, "Name"), note]
        let data = try templateProto("CodeRow", id: 8901, card: card).serializedData()

        let shown = listItem(item(1, .STRING, string: "Z-1"), item(2, .STRING, string: "North"),
                             item(3, .STRING, string: "Pit"), item(5, .STRING, string: "Yes"))
        let hidden = listItem(item(1, .STRING, string: "Z-2"), item(2, .STRING, string: "South"),
                              item(3, .STRING, string: "Yard"))

        let first = try XCTUnwrap(ZinListChooser.record(of: shown, template: data, status: .sent, zinData: nil))
        let second = try XCTUnwrap(ZinListChooser.record(of: hidden, template: data, status: .draft, zinData: nil))
        XCTAssertFalse(first === second, "never one template for two rows")
        XCTAssertFalse(first.messageEditable)
        XCTAssertEqual(first.androidStatus, .sent)
        XCTAssertEqual(second.androidStatus, .draft)

        let root = try XCTUnwrap(first.rootCard() as? AMSFormCard)
        XCTAssertEqual(root.fields.compactMap { ($0 as? AMSTextField)?.stringValue }, ["Z-1", "North", "Pit"])
        XCTAssertFalse(root.fields[0].isEditable(in: first))
        XCTAssertTrue(root.fields[2].ownVisibility(), "column 5, which no field shows, reaches the rule")
        let otherRoot = try XCTUnwrap(second.rootCard() as? AMSFormCard)
        XCTAssertFalse(otherRoot.fields[2].ownVisibility())
        XCTAssertEqual((otherRoot.fields[1] as? AMSTextField)?.stringValue, "South")
    }

    // MARK: - Screens

    /// The chooser screens draw for each way a tap opens them, and a list
    /// field shows its record, without trapping.
    func testTheChooserScreensRender() throws {
        let zinData = try store([plantList { $0.processHtml = true; $0.filterFieldID = 2 }, codeList()])
        let loaders = try XCTUnwrap(zinData.listCategories(numericId: Self.plantListId)?.first)
        let window = try render(NavigationStack {
            VStack {
                ZinListIndexView(listId: Self.plantListId, listField: nil)
                ZinListItemsView(listId: Self.plantListId, category: "Loaders", listField: nil, initialFilter: "", popsOnPick: 2)
                ZinListIndexView(listId: Self.codeListId, listField: nil)
                ZinListDetailView(listId: Self.plantListId, listItem: loaders.rows[0], showDetail: true)
                ZinListDetailView(listId: Self.plantListId, listItem: loaders.rows[0], showDetail: true, isScreen: true)
            }
        }, zinData: zinData)
        dismiss(window)
    }

    private func render<V: View>(_ view: V, zinData: ZinData) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view.environment(zinData))
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        return window
    }

    private func dismiss(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }
}
