import AppKit
import Observation

/// 敌人样貌图缓存：内存 + 磁盘（`<应用支持目录>/enemy-images/<id>.png`），下载一次后离线也能显示。
@MainActor
@Observable
final class EnemyImageStore {
    private(set) var memory: [String: NSImage] = [:]
    private(set) var failed: Set<String> = []
    private var inFlight: Set<String> = []
    private let directory: URL

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// 只读内存缓存（视图 body 里安全调用）。
    func image(for enemy: Enemy) -> NSImage? {
        memory[enemy.id]
    }

    func isFailed(_ enemy: Enemy) -> Bool {
        failed.contains(enemy.id)
    }

    /// 内存 → 磁盘 → 网络，逐级取图；同一个敌人不会重复下载。
    func load(_ enemy: Enemy) {
        let id = enemy.id
        if memory[id] != nil || inFlight.contains(id) { return }
        let file = fileURL(for: id)
        if let disk = NSImage(contentsOf: file) {
            memory[id] = disk
            failed.remove(id)
            return
        }
        guard !enemy.image.isEmpty, let url = URL(string: enemy.image) else {
            failed.insert(id)
            return
        }
        inFlight.insert(id)
        Task.detached(priority: .utility) {
            let payload: Data? = await {
                guard let (data, response) = try? await URLSession.shared.data(from: url) else {
                    return nil
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                return status < 400 ? data : nil
            }()
            let image = payload.flatMap { NSImage(data: $0) }
            await MainActor.run {
                self.inFlight.remove(id)
                if let payload, let image {
                    try? payload.write(to: file, options: .atomic)
                    self.memory[id] = image
                    self.failed.remove(id)
                } else {
                    self.failed.insert(id)
                }
            }
        }
    }

    /// 图鉴内容变化（样貌图可能有更新）时清掉本地缓存重新下载。
    func resetCache() {
        memory = [:]
        failed = []
        inFlight = []
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func fileURL(for id: String) -> URL {
        directory.appending(path: "\(id).png")
    }
}
