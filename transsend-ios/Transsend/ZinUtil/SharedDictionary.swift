//
//  SharedDictionary.swift
//  Transsend iOS
//
//  Created by John Bruce on 12/12/2022.
//

import Foundation

class SharedDictionary<K : Hashable, V>: CustomStringConvertible {
    var dict : Dictionary<K, V> = Dictionary()
    subscript(key : K) -> V? {
        get {
            return dict[key]
        }
        set(newValue) {
            dict[key] = newValue
        }
    }
    
    func removeValue(forKey key: K) {
        dict.removeValue(forKey: key)
    }
    
    @inlinable public var isEmpty: Bool { return dict.isEmpty }
    
    var description: String { return dict.description }
}
