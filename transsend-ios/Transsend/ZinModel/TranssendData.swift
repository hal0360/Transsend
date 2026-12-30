//
//  TranssendData.swift
//  Transsend iOS
//
//  Created by John Bruce on 4/7/2022.
//

import Foundation

typealias TranssendDictionary = SharedDictionary<Int, Any>

typealias ProtoData = Ams_Protos_Data

class AMSListItemValue {
    
    let id: ListItemId
    let summary: String?
    let dynamic: Bool
    let data: TranssendDictionary?
    
    init(id: ListItemId, summary: String?, dynamic: Bool, data: TranssendDictionary?) {
        self.id = id
        self.summary = summary
        self.dynamic = dynamic
        self.data = data
    }
    
}

extension AMSListItemValue {
    
    static func listItemValue(_ id: ListItemId) -> AMSListItemValue {
        return AMSListItemValue(id: id, summary: nil, dynamic: false, data: nil)
    }
    
    //TODO: add serialisation to proto
}

struct SelectableString: Identifiable, Hashable {
    let string: String
    let id: Int
}
