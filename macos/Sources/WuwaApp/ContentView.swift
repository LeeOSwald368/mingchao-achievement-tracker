import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            if model.selectedScope == .enemies {
                EnemyCatalogueView()
            } else {
                DetailView()
            }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: Theme.windowMinWidth, minHeight: Theme.windowMinHeight)
    }
}
