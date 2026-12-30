//
//  SuperList.swift
//  Transsend iOS
//
//  Created on 19/08/25.
//

import Foundation

struct SuperList: Identifiable, Hashable {
    let id = UUID()
    var zinList: ZinList
    var mapItemId: Int32
}
