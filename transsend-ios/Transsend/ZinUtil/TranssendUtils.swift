//
//  TranssendUtils.swift
//  Transsend iOS
//
//  Created by John Bruce on 20/5/2022.
//

import Foundation
import SwiftUI


class TranssendUtils {
    
    
}

extension String {
    
    func isBlank() -> Bool {
        return self.isEmpty || self.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    func isNotBlank() -> Bool {
        return !isBlank()
    }
    
    func caseInsensitiveHasPrefix(_ prefix: String) -> Bool {
        return lowercased().hasPrefix(prefix.lowercased())
    }
    
    func caseInsensitiveHasSuffix(_ suffix: String) -> Bool {
        return lowercased().hasSuffix(suffix.lowercased())
    }
    
    func trim() -> String {
        return self.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    func localized(bundle: Bundle = .main, tableName: String = "Localizable") -> String {
        return NSLocalizedString(self, tableName: tableName, value: "**\(self)**", comment: "")
    }
    
}

extension Float {
    var clean: String {
       return self.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", self) : String(self)
    }
}

extension Binding {
//    func onChange(_ handler: @escaping (Value) -> Void) -> Binding<Value> {
//        Binding(
//            get: { self.wrappedValue },
//            set: { newValue in
//                self.wrappedValue = newValue
//                handler(newValue)
//            }
//        )
//    }
    
    func validateChange(_ handler: @escaping (Value) -> Bool) -> Binding<Value> {
        Binding(
            get: { self.wrappedValue },
            set: { newValue in
                if (handler(newValue)) {
                    self.wrappedValue = newValue
                }/* else {
                    self.wrappedValue.removeLast()
                }*/
            }
        )
    }
}
