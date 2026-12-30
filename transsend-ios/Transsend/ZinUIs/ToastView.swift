//
//  ToastView.swift
//  Transsend iOS
//
//  Created on 20/05/24.
//

import SwiftUI

struct ToastView: View {
    
    var body: some View {
        NavigationStack {
            List {
                NavigationLink(destination: DetailView(title: "Courses")) {
                    Label("Courses", systemImage: "book.closed")
                }
                NavigationLink(destination: DetailView(title: "Tutorials")) {
                    Label("Tutorials", systemImage: "square.grid.2x2")
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Learn")
        }
    }
}

struct DetailView: View {
    let title: String
    
    var body: some View {
        Text("You selected \(title)")
            .navigationTitle(title)
    }
}
