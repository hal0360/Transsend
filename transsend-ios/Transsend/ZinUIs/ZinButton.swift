//
//  ZinButton.swift
//  Transsend iOS
//
//  Created on 20/05/24.
//

import SwiftUI

struct ZinButton: View {
    let label: String
    let action: (() -> Void)

    var body: some View {
        Button {
            action()
        } label: {
            Text(label).font(.title)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(10)
        }
        .buttonStyle(ZinButtonStyle())
    }
}


private struct ZinButtonStyle: ButtonStyle {

    func makeBody(configuration: Configuration) -> some View {
        let backgroundColor = Color.purple
        let pressedColor = Color.red
        let background = configuration.isPressed ? pressedColor : backgroundColor

        configuration.label
            .foregroundColor(.white)
            .background(background)
            .cornerRadius(8)
    }
}

#Preview {
    ZinButton(label: "dadaa", action: {
        
    })
}
