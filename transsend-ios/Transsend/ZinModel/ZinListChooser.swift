//
//  ZinListChooser.swift
//  Transsend iOS
//
//  The list chooser's rules as Android applies them: which rows a list
//  offers and under which category (DownloadListsAction.java:70-106), which
//  screen a tap opens (ListCardFragment.kt:485-529), the category screen
//  (ViewListActivity.java), and the order and search of a category's rows
//  (ListsManager.java:551-568, ViewListItemsActivity.java).
//

import Foundation

/// How a search matches a text column (AMSList.java:130-140).
enum ListSearchType: Int, Codable {
    case contains = 0
    case startsWith
    case endsWith
}

/// One of a list's categories and the rows it offers.
struct ZinListCategory: Identifiable {
    /// Android's category id: where the name first appears in the rows.
    let key: Int
    let name: String
    /// In the order the chooser shows them.
    var rows: [ListItem]
    var id: Int { key }
}

enum ZinListChooser {

    // MARK: - Categories

    /// A row's category: the STRING at the list's index field, unless it is
    /// blank (DownloadListsAction.java:73-76, 119-128). A row without one is
    /// offered nowhere.
    static func indexValue(of items: [MessageItem], indexFieldId: Int32) -> String? {
        guard let value = items.first(where: { $0.id == indexFieldId && $0.type == .STRING })?.stringValue,
              !AMSTextField.stripped(value).isEmpty else { return nil }
        return value
    }

    /// Android's index map for these rows: each category in the order the
    /// rows first give it. A category counts whether or not any of its rows
    /// is offered, since Android keys it before it checks the row's id
    /// (DownloadListsAction.java:76-92).
    static func indexMap(of rows: [ListItem], indexFieldId: Int32) -> [String] {
        var names: [String] = []
        // Keyed unit for unit, as a Java HashMap of strings is: Swift's own
        // string equality would merge canonically equivalent names.
        var seen = Set<[UInt16]>()
        for row in rows {
            guard let name = indexValue(of: row.items, indexFieldId: indexFieldId) else { continue }
            if seen.insert(Array(name.utf16)).inserted { names.append(name) }
        }
        return names
    }

    /// Whether a row has an id of the type the list declares: an INT for an
    /// integer list, a STRING for a string one (DownloadListsAction.java:
    /// 83-92, 130-139). A row without one is never offered. Found by the
    /// identity field's id, or by its name when the list has one, as this app
    /// reads a row's id elsewhere.
    static func hasTypedIdentity(_ items: [MessageItem], identityFieldId: Int32, identityField: String,
                                 type: IdentityClassType) -> Bool {
        let wanted: MessageItemType
        switch type {
        case .INT:     wanted = .INT
        case .STRING:  wanted = .STRING
        case .UNKNOWN: return false
        }
        return items.contains { $0.type == wanted && ($0.id == identityFieldId || (!identityField.isEmpty && $0.key == identityField)) }
    }

    /// The list's categories in index map order, each with the rows it
    /// offers, ordered (`ListsManager.itemsForListAndCategory`).
    static func categories(of list: ZinList) -> [ZinListCategory] {
        categories(rows: list.listItems, indexFieldId: list.indexFieldID, identityFieldId: list.identityFieldId,
                   identityField: list.identityField, identityType: list.identityClassType,
                   orderFieldDataId: list.orderFieldDataId, descending: list.orderDesc)
    }

    static func categories(rows: [ListItem], indexFieldId: Int32, identityFieldId: Int32, identityField: String,
                           identityType: IdentityClassType, orderFieldDataId: Int32, descending: Bool) -> [ZinListCategory] {
        var categories: [ZinListCategory] = []
        var keys: [[UInt16]: Int] = [:]
        for row in rows {
            guard let name = indexValue(of: row.items, indexFieldId: indexFieldId) else { continue }
            let units = Array(name.utf16)
            let key: Int
            if let known = keys[units] {
                key = known
            } else {
                key = categories.count
                keys[units] = key
                categories.append(ZinListCategory(key: key, name: name, rows: []))
            }
            if hasTypedIdentity(row.items, identityFieldId: identityFieldId, identityField: identityField, type: identityType) {
                categories[key].rows.append(row)
            }
        }
        for index in categories.indices {
            categories[index].rows = ordered(categories[index].rows, by: orderFieldDataId, descending: descending)
        }
        return categories
    }

    /// What the category screen lists (ViewListActivity.java:143-165,
    /// 298-320): the categories with a row to offer, by name as Java's
    /// `compareTo` orders strings, and for a search that isn't blank only
    /// those whose name contains it, ignoring case.
    static func listed(_ categories: [ZinListCategory], matching query: String) -> [ZinListCategory] {
        let offered = categories.filter { !$0.rows.isEmpty }
            .sorted { $0.name.utf16.lexicographicallyPrecedes($1.name.utf16) }
        guard !AMSTextField.stripped(query).isEmpty else { return offered }
        return offered.filter { $0.name.range(of: query, options: .caseInsensitive) != nil }
    }

    // MARK: - Opening

    /// The lists screen's order (ListsActivity's cursor, `list_name ASC`,
    /// AMSDatabase.java:93, ListsManager.listsQuery): SQLite's BINARY
    /// collation, byte by byte of the UTF-8, so upper case first. Stable, so
    /// two lists of one name keep the order they were stored in.
    static func listsScreenOrder(_ lists: [ZinList]) -> [ZinList] {
        lists.enumerated()
            .map { (offset: $0.offset, list: $0.element, name: Array($0.element.name.utf8)) }
            .sorted { $0.name == $1.name ? $0.offset < $1.offset : $0.name.lexicographicallyPrecedes($1.name) }
            .map(\.list)
    }

    /// Which screen a tap on a list opens (ListCardFragment.kt:485-529).
    enum Opening: Equatable {
        /// Nothing: Android's "List contains no items" alert.
        case noItems
        /// The category screen.
        case categories
        /// This category's rows.
        case items(String)
    }

    /// A category picked in advance opens its rows; otherwise more than one
    /// category opens the category screen and exactly one its rows. A list
    /// with none opens nothing. Counted from the index map, so a category
    /// with no row to offer still counts.
    static func opening(categoryNames names: [String], preselected: String?) -> Opening {
        if let preselected { return .items(preselected) }
        if names.count > 1 { return .categories }
        if let only = names.first { return .items(only) }
        return .noItems
    }

    /// `AMSList.getIndexForCategory` (AMSList.java:245-257): the category
    /// whose name is `rendered` exactly, unit for unit and case included.
    /// None for a blank one.
    static func category(named rendered: String, in names: [String]) -> String? {
        guard !AMSTextField.stripped(rendered).isEmpty else { return nil }
        return names.first { $0.utf16.elementsEqual(rendered.utf16) }
    }

    /// The category a list field's Selected Category Template picks
    /// (AMSUIListField.kt:181-194): ParserUtils over the form the field is
    /// on and its data as it stands, as the Initial Filter Template is
    /// rendered. None without a template, or when it names no category.
    @MainActor
    static func preselectedCategory(for listField: AMSListField, names: [String], zinData: ZinData?) -> String? {
        guard let items = listField.selectedCategoryItems, let form = listField.rootTemp else { return nil }
        let data = ZinSummaryData(items: ZinMessage.remoteLoadItems(of: form, zinData: zinData))
        return category(named: ZinSummary.render(items, template: form, data: data, zinData: zinData), in: names)
    }

    // MARK: - Order

    /// A category's rows in the list's order (ListsManager.java:551-568): by
    /// the column at `dataId`, reversed for DESC; -1 keeps download order.
    /// `AMSAbstractDataValue.compareTo` orders two STRINGs or two INTs only;
    /// any other pair, and a row without the column, compares equal. That is
    /// no strict order, so where such rows sit is whatever
    /// `Collections.sort` leaves: sorted with Java's own TimSort, which
    /// carries on where Java would throw.
    static func ordered(_ rows: [ListItem], by dataId: Int32, descending: Bool) -> [ListItem] {
        guard dataId != -1 else { return rows }
        let sign = descending ? -1 : 1
        // The value a map read gives: the last item at the id that the map
        // can hold.
        var keyed = rows.map { ($0, $0.items.last(where: { $0.id == dataId && $0.isAndroidDataValue })) }
        ZinJavaSort.sort(&keyed) { compare($0.1, $1.1) * sign }
        return keyed.map(\.0)
    }

    /// `AMSAbstractDataValue.compareTo` (AMSAbstractDataValue.java:26-40):
    /// STRINGs as Java's `String.compareTo`, UTF-16 unit by unit; INTs by
    /// value; anything else equal. Android subtracts the INTs, which wraps
    /// for values more than Int32.max apart; these are compared outright.
    static func compare(_ lhs: MessageItem?, _ rhs: MessageItem?) -> Int {
        guard let lhs, let rhs else { return 0 }
        switch (lhs.type, rhs.type) {
        case (.STRING, .STRING):
            if lhs.stringValue.utf16.elementsEqual(rhs.stringValue.utf16) { return 0 }
            return lhs.stringValue.utf16.lexicographicallyPrecedes(rhs.stringValue.utf16) ? -1 : 1
        case (.INT, .INT):
            return lhs.intValue == rhs.intValue ? 0 : (lhs.intValue < rhs.intValue ? -1 : 1)
        default:
            return 0
        }
    }

    // MARK: - Search

    /// What a list's search reads: its filter columns and how a text column
    /// is matched. Read from the list once, not per row.
    struct Search {
        let fields: [ListFilterField]
        let type: ListSearchType

        init(fields: [ListFilterField], type: ListSearchType) {
            self.fields = fields
            self.type = type
        }

        init(_ list: ZinList) {
            self.init(fields: list.filterFields, type: list.searchType)
        }
    }

    /// Whether a row stays in the chooser for `query` (ViewListItemsActivity.
    /// java:245-285): every row for a blank query, otherwise a row one of
    /// whose filter columns matches it.
    ///
    /// A list with no filter column at all matches the row's title, as this
    /// app always has. Android's filter id is 0 there, which no column has,
    /// so its search keeps nothing.
    static func matches(_ query: String, items: [MessageItem], search: Search, title: String) -> Bool {
        guard !AMSTextField.stripped(query).isEmpty else { return true }
        guard !search.fields.isEmpty else {
            return title.lowercased().contains(query.lowercased())
        }
        return search.fields.contains { matches(query, value: column(for: $0, in: items), type: search.type) }
    }

    /// A filter column's value in a row: the item at its id, the last one
    /// there as a map read gives it, or for a filter known only by name the
    /// column of that name. Only a value Android's data map can hold: a
    /// DOUBLE or BOOLEAN an older build stored is no value there
    /// (`isAndroidDataValue`), so it never matches rather than always.
    static func column(for field: ListFilterField, in items: [MessageItem]) -> MessageItem? {
        if field.id != 0 || field.name.isEmpty,
           let byId = items.last(where: { $0.id == field.id && $0.isAndroidDataValue }) {
            return byId
        }
        guard !field.name.isEmpty else { return nil }
        return items.last(where: { $0.key == field.name && $0.isAndroidDataValue })
    }

    /// `itemIsAMatchForFilter` (ViewListItemsActivity.java:366-416): no
    /// value never matches; a STRING must be non-blank and match by the
    /// list's search type, ignoring case; an INT only for a query of digits,
    /// matched the same way against its digits; any other type always.
    static func matches(_ query: String, value: MessageItem?, type: ListSearchType) -> Bool {
        guard let value else { return false }
        switch value.type {
        case .STRING:
            return !AMSTextField.stripped(value.stringValue).isEmpty && matches(query, text: value.stringValue, type: type)
        case .INT:
            return isNumeric(query) && matches(query, text: String(value.intValue), type: type)
        default:
            return true
        }
    }

    private static func matches(_ query: String, text: String, type: ListSearchType) -> Bool {
        switch type {
        case .contains:   return text.range(of: query, options: .caseInsensitive) != nil
        case .startsWith: return text.caseInsensitiveHasPrefix(query)
        case .endsWith:   return text.caseInsensitiveHasSuffix(query)
        }
    }

    /// commons-lang3 `StringUtils.isNumeric`: not empty, and every UTF-16
    /// unit a decimal digit as `Character.isDigit` has it — any script's,
    /// with no sign or point.
    static func isNumeric(_ text: String) -> Bool {
        !text.isEmpty && text.utf16.allSatisfy { Unicode.Scalar($0)?.properties.generalCategory == .decimalNumber }
    }

    /// The search box's hint (ViewListItemsActivity.java:183-194): only when
    /// the list's template has a field at the list's filter id, and then the
    /// list's filter hint, or "Filter by" and that field's label.
    static func searchPrompt(filterFieldId: Int32, filterHint: String, template: AMSTemplate?) -> String? {
        guard let field = template?.fieldWithDataId(Int(filterFieldId)) else { return nil }
        return filterHint.isEmpty ? SystemEnums.DefaultStrings.ListFilterBy + " " + field.label : filterHint
    }

    /// Whether the search takes a number (ViewListItemsActivity.java:
    /// 196-198): the filter column is the list's id, and the id an INT.
    static func searchTakesNumber(filterFieldId: Int32, identityFieldId: Int32, identityType: IdentityClassType) -> Bool {
        filterFieldId == identityFieldId && identityType == .INT
    }

    // MARK: - A row's record

    /// A list row as its list's template shows it, read-only
    /// (AMSUIListField.kt:63-91, ViewListItem.java:79): a template decoded
    /// for this row alone — never the list's shared formatter, since showing
    /// the row fills its fields — holding the row as its data, with `status`
    /// for the status rules and every field's visibility primed.
    @MainActor
    static func record(of row: ListItem, template data: Data?, status: AMSTemplate.AndroidMessageStatus,
                       zinData: ZinData?) -> AMSTemplate? {
        guard let template = TranssendSwiftProtoIO.template(fromData: data) else { return nil }
        template.messageEditable = false
        template.androidStatus = status
        // The whole row, as Android's data map holds it: a column no field
        // shows still reaches the visibility rules.
        template.repopulate(mssItems: row.items, zinData: zinData)
        template.popolateMeta(mssItems: row.items)
        template.primeVisibilityState()
        return template
    }
}

// MARK: - Adding entries from the list (showListSelection)

/// A list card's Insert New when the card adds by picking list rows
/// (showListSelection): the chooser in Android's ADD mode
/// (`ListMode.ADD`). Its screens share this one add: every row tapped, on
/// the items screen or on one opened from the category screen, joins
/// `picks`, the same row again included, and nothing reaches the card
/// until the chooser is left. Then every pick becomes an entry
/// (`AMSListCard.addListItems`) — Android's result, which the items screen
/// hands back to the category screen and that one on to the form
/// (ViewListItemsActivity.java:89-105, ViewListActivity.java:86-106,
/// 168-181).
final class ZinListAddition: Hashable {

    let listId: Int64
    /// The child's list field the rows go to.
    let fieldDataId: Int
    /// The card the entries go to. Weak, as the form's screen owns the
    /// message: a message closed under the chooser takes its add with it.
    private(set) weak var listCard: AMSListCard?
    /// The form whose screen the add started from, which the entries'
    /// events walk up to (`AMSTemplate.jsEventHandler`).
    private(set) weak var displayed: AMSTemplate?
    /// Shown inside a form card rather than on the card's own screen, which
    /// decides how the new entries are shown (`addListItems`).
    let embedded: Bool
    private(set) var picks: [AMSListCard.ListPick] = []
    /// How deep the navigation stack is with the chooser's first screen on
    /// top: it is left when the stack is shallower (`ZinData.path`).
    var depth = 0

    init(listId: Int64, fieldDataId: Int, listCard: AMSListCard, displayed: AMSTemplate?, embedded: Bool) {
        self.listId = listId
        self.fieldDataId = fieldDataId
        self.listCard = listCard
        self.displayed = displayed
        self.embedded = embedded
    }

    /// A row tapped: Android's `itemsToAdd.add(data)`, and what its "Added
    /// Item" alert says (ViewListItemsActivity.java:322-345). What the entry
    /// will take from the row is read now, while the list is here to type
    /// its id.
    @MainActor
    func pick(_ row: ListItem, in list: ZinList?, zinData: ZinData?) -> String {
        picks.append(AMSListCard.ListPick(row: row, identity: list?.typedIdentity(items: row.items),
                                          isDynamic: list?.isDynamic ?? false))
        return Self.addedMessage(for: row, in: list, zinData: zinData)
    }

    /// The alert's message: the list's item selected template rendered over
    /// the row as ParserUtils renders it, or with none, "Item <id> added."
    /// with the row's id as Java prints it — nothing there for a row that
    /// has none.
    @MainActor
    static func addedMessage(for row: ListItem, in list: ZinList?, zinData: ZinData?) -> String {
        let data = ZinSummaryData(items: row.items)
        if let list, !list.itemSelectedParts.isEmpty {
            return ZinSummary.render(list.itemSelectedParts, template: zinData?.listTemplate(of: list), data: data,
                                     zinData: zinData)
        }
        let identity = list.flatMap { data[Int($0.identityFieldId)] }.map(ZinSummary.javaString) ?? ""
        return SystemEnums.DefaultStrings.ListItemAddedPrefix + identity + SystemEnums.DefaultStrings.ListItemAddedSuffix
    }

    /// The chooser was left for the form it was opened from: every pick, in
    /// order, becomes an entry of the card. Once only.
    @MainActor
    @discardableResult
    func finish(zinData: ZinData) -> [AMSTemplate] {
        let taken = picks
        picks = []
        guard let listCard else { return [] }
        return listCard.addListItems(taken, fieldDataId: fieldDataId, embedded: embedded, displayed: displayed,
                                     zinData: zinData)
    }

    static func == (lhs: ZinListAddition, rhs: ZinListAddition) -> Bool { lhs === rhs }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}
