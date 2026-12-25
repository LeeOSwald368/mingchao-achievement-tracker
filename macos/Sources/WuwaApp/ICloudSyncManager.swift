import AppKit
import Foundation
import Observation

/// 通过 iCloud Drive 目录同步成就进度与备注（无需开发者签名或 CloudKit entitlement）。
/// 云文件格式与本地 progress.json 完全一致，方便排查和手动备份。
@MainActor
@Observable
final class ICloudSyncManager {
    private(set) var isEnabled: Bool
    private(set) var isSyncing = false
    private(set) var statusText = "未开启"
    private(set) var lastError = ""
    private(set) var lastSyncedAt: Date?

    /// 由 AppModel 注入：读取本地进度 / 把合并结果写回本地（内存 + progress.json）。
    var loadLocalEntries: (() -> [String: ProgressEntry])?
    var applyMergedEntries: (([String: ProgressEntry]) -> Void)?

    private let defaultsKey = "iCloudSyncEnabled"
    private var syncTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var pollTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        isEnabled = UserDefaults.standard.bool(forKey: defaultsKey)
    }

    /// iCloud Drive 中的同步目录（非沙盒应用可直接读写该目录）。
    var cloudFolderURL: URL {
        URL.homeDirectory
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
            .appending(path: "WuwaAchievements", directoryHint: .isDirectory)
    }

    var cloudFileURL: URL {
        cloudFolderURL.appending(path: "progress.json")
    }

    var isICloudDriveAvailable: Bool {
        FileManager.default.fileExists(
            atPath: URL.homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs").path(percentEncoded: false)
        )
    }

    /// App 启动时调用：若已开启同步则立即跑一次，并开启定时与激活监听。
    func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.syncNow() }
        })
        pollTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.syncNow(silent: true) }
        }
        if isEnabled {
            statusText = "准备同步…"
            syncNow()
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: defaultsKey)
        lastError = ""
        debounceTask?.cancel()
        if enabled {
            statusText = "正在开启同步…"
            syncNow()
        } else {
            syncTask?.cancel()
            statusText = "未开启"
        }
    }

    /// 本地进度发生修改后调用：稍作防抖再同步，避免连续点击时频繁写 iCloud 文件。
    func scheduleSync() {
        guard isEnabled else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.syncNow(silent: true)
        }
    }

    func syncNow(silent: Bool = false) {
        guard isEnabled else { return }
        guard !isSyncing else { return }
        guard isICloudDriveAvailable else {
            lastError = "未检测到 iCloud Drive，请在系统设置中登录 Apple 账户并开启 iCloud Drive。"
            statusText = "iCloud Drive 不可用"
            return
        }
        isSyncing = true
        if !silent { statusText = "正在同步…" }
        syncTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await performSync()
                self.lastError = ""
                self.lastSyncedAt = .now
                self.statusText = "已同步 · " + Date.now.formatted(date: .omitted, time: .shortened)
            } catch is CancellationError {
                self.statusText = self.isEnabled ? "已取消" : "未开启"
            } catch {
                self.lastError = error.localizedDescription
                self.statusText = "同步失败"
            }
            self.isSyncing = false
        }
    }

    func openCloudFolder() {
        do {
            try FileManager.default.createDirectory(at: cloudFolderURL, withIntermediateDirectories: true)
            NSWorkspace.shared.open(cloudFolderURL)
        } catch {
            lastError = "无法打开 iCloud 目录：\(error.localizedDescription)"
        }
    }

    // MARK: - 核心读写

    private struct ProgressPayload: Codable {
        let schema: Int
        let updatedAt: String
        let entries: [String: ProgressEntry]
    }

    private func performSync() async throws {
        guard let loadLocalEntries, let applyMergedEntries else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: cloudFolderURL, withIntermediateDirectories: true)

        // 若云端文件被 iCloud 优化存储逐出，先触发下载。
        if fm.fileExists(atPath: cloudFileURL.path(percentEncoded: false)) {
            try? fm.startDownloadingUbiquitousItem(at: cloudFileURL)
        }

        let remote = try await readCloudEntries(from: cloudFileURL)
        try Task.checkCancellation()
        let local = loadLocalEntries()
        let merged = ProgressMerger.merge(local: local, remote: remote)

        if merged != local {
            applyMergedEntries(merged)
        }

        // 仅在合并结果与云端不一致时写云端，避免无意义地刷新文件修改时间。
        if merged != remote || !fm.fileExists(atPath: cloudFileURL.path(percentEncoded: false)) {
            try await writeCloudEntries(merged, to: cloudFileURL)
        }
    }

    private nonisolated func readCloudEntries(from url: URL) async throws -> [String: ProgressEntry] {
        try await Task.detached {
            if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                return [:]
            }
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            var result: Result<[String: ProgressEntry], Error>?
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
                do {
                    let data = try Data(contentsOf: coordinatedURL)
                    let file = try JSONDecoder().decode(ProgressFile.self, from: data)
                    result = .success(file.entries)
                } catch {
                    result = .failure(error)
                }
            }
            if let result { return try result.get() }
            throw coordinationError ?? CocoaError(.fileReadUnknown)
        }.value
    }

    private nonisolated func writeCloudEntries(_ entries: [String: ProgressEntry], to url: URL) async throws {
        let payload = ProgressPayload(schema: 1, updatedAt: Self.isoNow(), entries: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)

        try await Task.detached {
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            var writeError: Error?
            coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { coordinatedURL in
                do {
                    try data.write(to: coordinatedURL, options: .atomic)
                } catch {
                    writeError = error
                }
            }
            if let error = writeError ?? coordinationError { throw error }
        }.value
    }

    private nonisolated static func isoNow() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date.now)
    }
}
