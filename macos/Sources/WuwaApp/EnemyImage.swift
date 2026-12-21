import SwiftUI

/// 敌人样貌图：内存 / 磁盘缓存命中即显示，未命中时自动下载（下载完成前留空）。
struct EnemyImage: View {
    @Environment(AppModel.self) private var model
    let enemy: Enemy
    var contentMode: ContentMode = .fit

    var body: some View {
        ZStack {
            if let image = model.imageStore.image(for: enemy) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: contentMode)
            } else if model.imageStore.isFailed(enemy) {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .help("样貌图下载失败：\(enemy.image)")
            }
        }
        .task(id: enemy.id) {
            model.imageStore.load(enemy)
        }
    }
}
