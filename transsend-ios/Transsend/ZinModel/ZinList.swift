//
//  ZinList.swift
//  Transsend iOS
//
//  Created on 1/07/24.
//

import Foundation
import SwiftData

@Model
class ZinList {
    
    var name: String
    var externalId: String
    var externalNumericId: Int64
    var itemLabelParts: [SummaryPart]
    var itemSelectedParts: [SummaryPart]
    var summaryParts: [SummaryPart]
    var tempItemLabelParts: [SummaryPart]
    var tempSummaryParts: [SummaryPart]
    var noSelectionMessage: String
    var template: Data?
    var identityClassType: IdentityClassType
    // The search's filter columns (0, 1, or many), each with its numeric id
    // and, when the wire has one, its name. A row's column is found by id,
    // then by name (`ZinListChooser.column`).
    var filterFields: [ListFilterField] = []
    var identityFieldId: Int32
    // Identity field by name (e.g. "PlantCode"); the numeric id is often unset
    // server-side, so the selected row's identity is matched by this key.
    var identityField: String = ""
    var serverFilterFieldId: Int32
    var indexFieldID: Int32
    var listItems: [ListItem]
    var sourceSummaryTemplate: String
    var sourceItemLabelTemplate: String

    /// Android `AMSList.isDynamic`, from `listType == DYNAMIC`
    /// (AMSList.java:161-163): a list whose field holds the whole picked row,
    /// every column with its own id and type, as a MAP rather than the row's
    /// id (EditMessage.java:552-556, CardManager.java:199-213) — the gateway's
    /// mobile-account list is one. Defaulted so it migrates implicitly.
    var isDynamic: Bool = false

    /// Whether the wire list has an item label / summary template at all
    /// (`proto.hasItemLabelTemplate`, `hasSummaryTemplate`, AMSList.java:
    /// 57-76). Android picks a row's text by presence, so one that renders
    /// blank shows blank. Defaulted so they migrate implicitly.
    var hasItemLabelTemplate: Bool = false
    var hasSummaryTemplate: Bool = false

    /// Whether a row's title comes from the item label template
    /// (ListItemsAdaptor.java:65-73). A list stored before the flag existed
    /// had one exactly when it kept parts from it; an empty one there reads
    /// as none until the next list sync.
    var usesItemLabelTemplate: Bool { hasItemLabelTemplate || !itemLabelParts.isEmpty }

    /// Whether a row's detail, and a list field's selection text, come from
    /// the list's summary template rather than its template's
    /// (ListItemsAdaptor.java:81, AMSUIListField.kt:33-43). Read as
    /// `usesItemLabelTemplate` is for lists stored before the flag.
    var usesSummaryTemplate: Bool { hasSummaryTemplate || !summaryParts.isEmpty }

    // The chooser's options, each taken only when the wire has it and
    // Android's default otherwise (AMSList.java:88-154). Defaulted so they
    // migrate implicitly; a list stored before them reads the defaults until
    // the next list sync.

    /// The column a category's rows are ordered by, -1 for download order,
    /// and whether that order is reversed (ListsManager.java:551-568).
    var orderFieldDataId: Int32 = -1
    var orderDesc: Bool = false
    /// `ListSearchType`'s raw value: how a search matches a text column.
    var searchTypeValue: Int = ListSearchType.contains.rawValue
    /// Rows show their title alone (`ItemStyle.SINGLE_LINE`,
    /// ListItemsAdaptor.java:35-48).
    var singleLine: Bool = false
    /// Row titles and details are HTML (ListItemsAdaptor.java:74-87).
    var processHtml: Bool = false
    /// The search box's hint, "" for none (ViewListItemsActivity.java:188-192).
    var filterHint: String = ""
    /// The wire's single `filterFieldId`, 0 when unset: what Android's
    /// search hint and keyboard go by whatever the multiple filter fields
    /// are (ViewListItemsActivity.java:139, 183-199).
    var filterFieldId: Int32 = 0
    /// Android's index map (DownloadListsAction.java:70-106): each category
    /// the rows give, in the order they first give it, its position being
    /// Android's category id. Nil for a list stored before it was kept, whose
    /// rows are read for it instead.
    var indexMap: [String]? = nil

    var searchType: ListSearchType { ListSearchType(rawValue: searchTypeValue) ?? .contains }

    /// The list's categories by name, in index map order.
    var categoryNames: [String] { indexMap ?? ZinListChooser.indexMap(of: listItems, indexFieldId: indexFieldID) }

    init(externalId: String, externalNumericId: Int64, name: String, noSelectionMessage: String, template: Data?, identityClassType: IdentityClassType, filterFields: [ListFilterField] = [], identityFieldId: Int32, identityField: String = "", serverFilterFieldId: Int32, sourceSummaryTemplate: String, sourceItemLabelTemplate: String, indexFieldID: Int32, isDynamic: Bool = false){
        self.isDynamic = isDynamic
        self.filterFields = filterFields
        self.identityField = identityField
        self.externalId = externalId
        self.externalNumericId = externalNumericId
        self.name = name
        self.template = template
        self.noSelectionMessage = noSelectionMessage
        self.itemLabelParts = []
        self.itemSelectedParts = []
        self.summaryParts = []
        self.identityFieldId = identityFieldId
        self.identityClassType = identityClassType
        self.serverFilterFieldId = serverFilterFieldId
        self.listItems = []
        self.sourceSummaryTemplate = sourceSummaryTemplate
        self.sourceItemLabelTemplate = sourceItemLabelTemplate
        self.indexFieldID = indexFieldID
        self.tempItemLabelParts = []
        self.tempSummaryParts = []
    }

    /// The identity value of a selected row — the value the server expects for a
    /// list field. Matched by the identity field name, then its id; falls back
    /// to the first column only if neither resolves.
    func identityValue(items: [MessageItem]) -> String {
        Self.identityValue(items: items, identityField: identityField, identityFieldId: identityFieldId)
    }

    /// `identityValue(items:)` with the list's identity settings read once
    /// by the caller rather than per column of every row: each read of a
    /// model property goes through SwiftData.
    static func identityValue(items: [MessageItem], identityField: String, identityFieldId: Int32) -> String {
        if !identityField.isEmpty, let col = items.first(where: { $0.key == identityField }) {
            return ZinText.getPartStr(item: col)
        }
        if identityFieldId != 0, let col = items.first(where: { $0.id == identityFieldId }) {
            return ZinText.getPartStr(item: col)
        }
        return items.first.map { ZinText.getPartStr(item: $0) } ?? ""
    }

    /// Type a selected row's identity value the way the list defines it.
    ///
    /// A list declares whether its identity is a string or an integer
    /// (`identityClassType`, from the wire's `identityClassType`), and the
    /// server matches a submitted message back to the list row by a *typed*
    /// comparison. Sending "11769" where the list is integer-keyed doesn't
    /// join, so the field resolves to nothing server-side even though the
    /// digits look right — which is what made Plant, Job and Job Schedule come
    /// through blank from iOS while Android worked.
    ///
    /// Android applies the same rule from `AMSList.getIdClass()`
    /// (`Integer.class` → `AMSIntDataValue` → proto INT, else a string value).
    ///
    /// An integer-keyed list whose value doesn't fit an `Int32` falls back to a
    /// string rather than being dropped: the wire's `intValue` is 32-bit, as is
    /// Android's `Integer`, and sending the digits is closer to right than
    /// sending nothing.
    func typedIdentity(items: [MessageItem]) -> ListIdentity {
        typedIdentity(forValue: identityValue(items: items))
    }

    /// Type a bare id by the same rule: what a default, a remote record or a
    /// stored message put at a list field, when the device has no row for it.
    func typedIdentity(forValue raw: String) -> ListIdentity {
        guard identityClassType == .INT, let asInt = Int32(raw) else {
            return ListIdentity(value: raw, intValue: nil)
        }
        return ListIdentity(value: raw, intValue: asInt)
    }
}

/// A list field's value as Android's data map holds it: the row's id alone,
/// typed — an INT when `intValue` is set, else a STRING
/// (`setSelectedListItem` idOnly, CardManager.java:199-208).
struct ListIdentity: Hashable {
    var value: String
    var intValue: Int32?

    /// The id a wire-shaped value (default data, a remote record) stands for,
    /// typed as it came. Nil for anything that isn't an id.
    init?(wireValue: Any) {
        if let s = wireValue as? String {
            self.init(value: s, intValue: nil)
        } else if let i = wireValue as? Int {
            self.init(value: String(i), intValue: Int32(exactly: i))
        } else {
            return nil
        }
    }

    init(value: String, intValue: Int32?) {
        self.value = value
        self.intValue = intValue
    }
}

/// A single list filter field — both its numeric id and its name/description.
struct ListFilterField: Codable, Hashable {
    var id: Int32
    var name: String
}

struct ListItem: Codable, Identifiable, Equatable, Hashable{

    var id = UUID()
    var items: [MessageItem] = []
    
    static func == (lhs: ListItem, rhs: ListItem) -> Bool {
        return lhs.id == rhs.id
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct IndexMapItem: Codable, Identifiable{
    var id: Int32
    var itemValue: String
    var listItems: [ListItem] = []
    
    /*
    func filterShow(searchStr: String, labelParts: [SummaryPart]) -> Bool {
        for lItm in self.listItems {
            if lItm.filterShow(searchStr: searchStr, labelParts: labelParts) {
                return true
            }
        }
        return false
    }
    */
}

enum IdentityClassType: Int, Codable {
    case STRING = 0
    case INT
    case UNKNOWN
}
