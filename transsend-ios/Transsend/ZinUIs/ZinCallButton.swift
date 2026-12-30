//
//  ZinCallButton.swift
//  Transsend iOS
//
//  Created on 4/09/25.
//

import SwiftUI

/// Tap target that dials a phone number, wrapping whatever label the caller
/// supplies — a phone glyph beside a form field, the number itself in a list
/// record.
///
/// Renders **nothing** when `number` isn't dialable, so a call site can hand it
/// an empty or half-typed field and simply get no affordance until there is a
/// real number there.
struct ZinCallButton<Label: View>: View {

    let number: String?
    @ViewBuilder let label: () -> Label

    @Environment(\.openURL) private var openURL
    @State private var callFailed = false

    var body: some View {

        if let url = ZinPhone.dialURL(from: number) {

            Button(action: {
                // The completion fires false where there is no phone app to
                // take the URL — iPad, simulator — which is worth saying out
                // loud rather than leaving a button that looks broken.
                openURL(url) { accepted in
                    callFailed = !accepted
                }
            }) {
                label()
            }
            // Matches the scan button: without it the whole row would light up
            // as one tap target inside a Form or List.
            .buttonStyle(.plain)
            .alert("Call failed", isPresented: $callFailed) {
                Button("OK", role: .cancel) { callFailed = false }
            } message: {
                Text("This device can't place calls.")
            }

        }

    }

}
