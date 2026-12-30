//
//  AMSList.swift
//  Transsend iOS
//
//  Created by John Bruce on 15/3/2022.
//

import SwiftUI

enum IdType {
    case string, int
}

enum ListItemId {
    case stringId(String)
    case intId(Int)
}

extension ListItemId {
    
    static func idForValue(_ value: Any) -> ListItemId? {
        var itemId: ListItemId? = nil
        if let strValue = value as? String {
            itemId = ListItemId.stringId(strValue)
        } else if let intValue = value as? Int {
            itemId = ListItemId.intId(intValue)
        }
        return itemId
    }
    
}

class AMSPartialList {
    let name: String
    let externalId: String
    let externalNumericId: Int
    let data: Data
    
    init(name: String, externalId: String, externalNumericId: Int, data: Data) {
        self.name = name
        self.externalId = externalId
        self.externalNumericId = externalNumericId
        self.data = data
    }
}

class AMSPartialListData {
    let listId: String
    let items: [ProtoData]
    
    init(listId: String, items: [ProtoData]) {
        self.listId = listId
        self.items = items
    }
}

class AMSList {
    let name: String
    let externalId: Int
    let amsTemplate: AMSTemplate
    
    let idDataId: Int
    let filterId: Int
    let indexDataId: Int
    
    let itemLabelSummaryItems: [AMSSummaryTemplateItem]?
    let itemSelectedSummaryItems: [AMSSummaryTemplateItem]?
    let summaryTemplateItems: [AMSSummaryTemplateItem]?
    
    let idType: IdType
    let indexMap: [Int: String]
    
    let noSelectionMessage: String?
    let dynamic: Bool
    
    init(name: String, externalId: Int, amsTemplate: AMSTemplate, idDataId: Int, filterId: Int, indexDataId: Int,
         itemLabelSummaryItems: [AMSSummaryTemplateItem]?, itemSelectedSummaryItems: [AMSSummaryTemplateItem]?, summaryTemplateItems: [AMSSummaryTemplateItem]?,
         idType: IdType, indexMap: [Int: String], noSelectionMessage: String?, dynamic: Bool) {
        self.name = name
        self.externalId = externalId
        self.amsTemplate = amsTemplate
        self.idDataId = idDataId
        self.filterId = filterId
        self.indexDataId = indexDataId
        self.itemLabelSummaryItems = itemLabelSummaryItems
        self.itemSelectedSummaryItems = itemSelectedSummaryItems
        self.summaryTemplateItems = summaryTemplateItems
        self.noSelectionMessage = noSelectionMessage
        self.idType = idType
        self.indexMap = indexMap
        self.dynamic = dynamic
    }

    func isIntegerId() -> Bool {
        return self.idType == .int
    }
    
    func isStringId() -> Bool {
        return self.idType == .string
    }
    
    func summaryItems(displayItems: [AMSSummaryTemplateItem]?) -> [AMSSummaryTemplateItem]? {
        if let items = displayItems, !items.isEmpty {
            return items
        } else if let items = summaryTemplateItems, !items.isEmpty {
            return items
        } else {
            return amsTemplate.summaryItems
        }
    }

}
