import SwiftUI
import SwiftData

struct ZinListView: View {
    
    @Query private var zinLists: [ZinList]
    @Environment(ZinData.self) var zinData
    @State private var alertStr: String = ""
    @State private var showingAlert = false
    @State private var isButtonDisabled = false
    
    var body: some View {
        VStack{
            
            if isButtonDisabled{
                
                ProgressView("Downloading…")
            
            }else{
                
                Spacer()
                // By name, as Android's lists screen (ListsActivity).
                List(ZinListChooser.listsScreenOrder(zinLists)) { list in
         
                   // NavigationLink(destination: ZinListIndexView(list: list, listField: nil)) {
                   //     Text(list.name).padding(.vertical, 8)
                   // }
                    if zinData.listCategoryNames(of: list).isEmpty {
                        // No category to open: Android alerts rather than
                        // opening an empty chooser (ListsActivity.java:222,
                        // ListCardFragment.kt:526-528).
                        Button {
                            alertStr = SystemEnums.DefaultStrings.ListNoItems
                            showingAlert = true
                        } label: {
                            Text(list.name).padding(.vertical, 8)
                                .foregroundStyle(.primary)
                        }
                    } else {
                        NavigationLink(value: Route.listsIndex(listId: list.externalNumericId, nil)) {
                            Text(list.name).padding(.vertical, 8)
                        }
                    }
                    
                }
                .refreshable {
                    syncLists()
                }
                .frame( maxWidth: .infinity)
                .edgesIgnoringSafeArea(.all)
                .listStyle(.plain)
                
            }
            
        }
        .alert(SystemEnums.DefaultStrings.ErrorTitle, isPresented: $showingAlert) {} message: {
            Text(alertStr)
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("Lists")
        //.toolbarBackground(.visible, for: .navigationBar, .tabBar)
        //.toolbarBackground(ZinColors.blue, for: .navigationBar, .tabBar)
        //.toolbarColorScheme(.dark, for: .navigationBar, .tabBar)
        .toolbar{
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: {
                    syncLists()
                }) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .disabled(isButtonDisabled)
            }
        }
    }
    
    
    private func syncLists(){
        isButtonDisabled = true
        Task{
            if let listErr = await zinData.getLists(){
                showingAlert = true
                alertStr = listErr
            }
            //zinData.resetZinList(lists: zinLists)
            isButtonDisabled = false
        }
    }
    
    
}
