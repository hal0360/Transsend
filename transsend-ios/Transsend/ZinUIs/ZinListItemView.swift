import SwiftUI

struct ZinListItemView: View {
    
    let mapItem: IndexMapItem
    let list: ZinList
    
    var body: some View {
        
        VStack{
            
            Spacer()
            
            List(mapItem.listItems) { listItem in
                /*
                NavigationLink(destination: ZinListDetailView(template: TranssendSwiftProtoIO.template(fromData: list.template!)!, listItem: listItem, showDetail: true)) {
                    VStack(alignment: .leading){
                        Text(ZinText.getSumPartText(parts: list.itemLabelParts, items: listItem.items))
                        Text(ZinText.getSumPartText(parts: list.summaryParts, items: listItem.items)).foregroundStyle(.gray)
                    }
                }
                */
            }
            .frame( maxWidth: .infinity)
            .edgesIgnoringSafeArea(.all)
            .listStyle(.plain)
            
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(list.name)
        .toolbarBackground(.visible, for: .navigationBar, .tabBar)
        .toolbarBackground(ZinColors.blue, for: .navigationBar, .tabBar)
        .toolbarColorScheme(.dark, for: .navigationBar, .tabBar)
        .toolbar{
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    
                  
                    
                }) {
                    Label("filter item", systemImage: "magnifyingglass")
                }
            }
        }
    }
}
