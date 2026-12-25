import SwiftUI

/// 侧边栏底部的 iCloud 同步状态与开关。
struct ICloudSyncFooterView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sync = model.iCloudSync
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Theme.spacingS) {
                Image(systemName: syncSymbol)
                    .foregroundStyle(sync.lastError.isEmpty ? Color.secondary : Color.red)
                Toggle("iCloud 同步", isOn: Binding(
                    get: { sync.isEnabled },
                    set: { sync.setEnabled($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                if sync.isSyncing {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.7)
                        .frame(width: 14, height: 14)
                }
            }
            Text(sync.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if !sync.lastError.isEmpty {
                Text(sync.lastError)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            if sync.isEnabled {
                HStack(spacing: Theme.spacingM) {
                    Button("立即同步") { sync.syncNow() }
                        .disabled(sync.isSyncing)
                    Button("打开云文件夹") { sync.openCloudFolder() }
                }
                .font(.caption)
                .buttonStyle(.link)
            }
        }
        .padding(.horizontal, Theme.spacingL)
        .padding(.top, Theme.spacingS)
        .padding(.bottom, Theme.spacingM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .help("通过 iCloud Drive 在多台 Mac 之间同步完成状态和备注")
    }

    private var syncSymbol: String {
        model.iCloudSync.lastError.isEmpty ? "icloud" : "exclamationmark.icloud"
    }
}
