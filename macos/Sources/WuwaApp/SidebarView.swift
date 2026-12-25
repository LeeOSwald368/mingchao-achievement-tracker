import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List(model.sidebarNodes, children: \.children, selection: $model.selectedScope) { node in
            Label(node.title, systemImage: node.symbol)
                .badge(node.badge)
                .tag(node.scope)
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 240, ideal: 280)
        .safeAreaInset(edge: .bottom) {
            ICloudSyncFooterView()
        }
    }
}
