import SwiftUI

@main
struct WuwaApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("鸣朝成就标注系统") {
            ContentView()
                .environment(model)
        }
        .defaultSize(width: 1100, height: 720)
        .commands {
            CommandGroup(after: .newItem) {
                Divider()
                Button("拉取最新成就合集") { model.update() }
                    .keyboardShortcut("u", modifiers: .command)
                Button("拉取敌人图鉴") { model.updateEnemies() }
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                Button("重新读取本地数据") { model.reloadFromDisk() }
                    .keyboardShortcut("r", modifiers: .command)
                Divider()
                Button("立即同步 iCloud 进度") { model.iCloudSync.syncNow() }
                    .disabled(!model.iCloudSync.isEnabled || model.iCloudSync.isSyncing)
            }
        }
    }
}
