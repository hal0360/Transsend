//
//  ZinTextField.swift
//  Transsend iOS
//
//  Created on 10/05/24.
//

import SwiftUI

struct ZinTextField: View {
    
    let icon: String
    let title: String
    @Binding var text: String
    @FocusState private var editing
    @State private var width = CGFloat.zero
    @State private var labelWidth = CGFloat.zero
    var isSecure: Bool = false

    var body: some View {
        HStack {
            Group{
                if self.isSecure{
                    SecureField("", text: $text)
                    
                }else{
                    TextField("", text: $text)
                }
            }
            .focused($editing)
            .disableAutocorrection(true)
            .frame(height: 50)
            .foregroundColor(.primary)
            .padding(EdgeInsets(top: 1, leading: 60, bottom: 1, trailing: 60))
            .overlay {
                GeometryReader { geo in
                    Color.clear.onAppear {
                        width = geo.size.width
                    }
                }
            }
        }
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .trim(from: 0, to: 0.55)
                    .stroke(self.editing ? ZinColors.orange : ZinColors.blue, lineWidth: 2)
                
                RoundedRectangle(cornerRadius: 5)
                    .trim(from: 0.565 + (0.44 * (labelWidth / width)), to: 1)
                    .stroke(self.editing ? ZinColors.orange : ZinColors.blue, lineWidth: 2)
                
                HStack {
                    Image(systemName: self.icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .foregroundColor(self.editing ? ZinColors.orange : ZinColors.blue)
                        .frame(width: 25, height: 25)
                    
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding()
                
                Text(self.title)
                    .foregroundColor(self.editing ? ZinColors.orange : ZinColors.blue)
                    .overlay {
                        GeometryReader { geo in
                            Color.clear.onAppear {
                                labelWidth = geo.size.width
                            }
                        }
                    }
                    .padding(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(x: 20, y: -13)
            }
        }
    }
}
