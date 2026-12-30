//
//  ZinButtonFieldView.swift
//  Transsend iOS
//
//  Created on 29/08/25.
//

import SwiftUI

/// A button field. Android (`AMSUIButtonField.kt`) raises a named event for
/// `Action.EVENT` and does nothing for COMMAND / SEND / SAVE_DRAFT, so a tap
/// here does exactly that: the template's JS registered on that name runs.
/// In a list-card entry that is the entry's, else the nearest holder's up to
/// the form showing (`AMSTemplate.jsEventHandler`).
struct ZinButtonFieldView: View {
    
    let buttField: AMSButtonField
    @Environment(ZinData.self) private var zinData
    @Environment(\.displayedForm) private var displayedForm
    
    var body: some View {
        
        Button {
            if let eventName = buttField.firesNamedEvent {
                buttField.rootTemp?.onJSnamed(eventName: eventName, zinData: zinData, displayed: displayedForm)
            }
        } label: {
            // As wide as its row, as Android's MATCH_PARENT button is
            // (AMSUIButtonField.kt:24-28).
            Text(buttField.label)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 15))
        
    }
}
