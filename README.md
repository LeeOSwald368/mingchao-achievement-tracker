# 鸣潮成就合集 · 自动拉取 + 进度标注

从库街区 wiki 的[「成就合集」词条](https://wiki.kurobbs.com/mc/item/1220879855033786368)自动拉取最新成就数据，
提供命令行标注、统计、报告导出，以及一个 macOS 原生 App（SwiftUI）。

- **引擎**：Rust（`wuwa`，std-only 零第三方依赖，自带 JSON 解析 / HTML 表格解析 / curl 拉取）
- **界面**：SwiftUI macOS App（`dist/鸣潮成就合集.app`，启动时自动拉取最新数据）
- **数据**：当前 1296 条成就 / 23 个版本 / 37 个合集 / 241 个隐藏成就 / 星声合计 8730

## 为什么是 Rust 而不是 Rattle

最初想用 Rattle（Anthropic 的验证式语言）写。实际约束让它在本机不可行：

1. 只支持 x86-64 Linux（无 glibc），本机是 arm64 macOS；
2. 需要从源码 bootstrap 4–6 小时，且要 32 GiB 内存（本机 16 GiB）和 ~10 GB 磁盘；
3. 无官方预编译包，无包注册表，标准库不完整，也没有 HTTPS/JSON 库——拉取 wiki 仍需外部工具。

因此先用 Rust（std-only）实现全部逻辑；核心数据结构与解析逻辑都可以后续平移到 Rattle。

## 目录

```
Cargo.toml            Rust 引擎（bin: wuwa）
src/
  main.rs             命令分发
  commands.rs         update / list / done / note / stats / export / dashboard
  fetch.rs            kurobbs API 拉取 + HTML 表格解析（curl 子进程发 HTTPS）
  model.rs            Achievement / Dataset / Progress 模型与 JSON 读写
  json.rs             手写 JSON 解析与输出
  util.rs             HTML 实体、标签剥离、FNV 指纹、UTC 时间
  dashboard.rs        可选：生成离线 HTML 仪表盘
templates/dashboard.html   可选仪表盘模板
macos/                SwiftUI App（SwiftPM，无 Xcode 工程）
  Sources/WuwaApp/    Models / AppModel / ContentView / WuwaApp
  Resources/Info.plist
scripts/build_app.sh  一键构建 App Bundle
data/                 运行后生成：achievements.json、progress.json、report.md
```

## 快速开始（命令行）

```sh
cd ~/Documents/鸣朝成就系统
cargo build --release
W=./target/release/wuwa

# 拉取 / 更新最新成就合集（自动与本地对比，列出新增/移除/改动）
$W update
$W update --check        # 只比对不写；有更新时退出码 2，可配合 cron/launchd 做提醒

# 浏览与筛选
$W list --version 3.8 --limit 5
$W list --section 索拉漫行 --status todo --search 声匣
$W list --hidden --collection 潮汐万象

# 进度标注（参数可以是成就 id，也可以是唯一的标题关键词）
$W done a606363e22298
$W doing "迎接更美好的明天"
$W todo  a606363e22298
$W note a606363e22298 "主线交付声匣时顺手做"   # 传空串清除备注

# 统计与报告
$W stats                 # 总进度、星声、按分组 / 按版本
$W stats --json          # 机器可读
$W export --out data/report.md [--all]
```

通用参数：`--data <path>`（默认 `data/achievements.json`）、`--progress <path>`（默认 `data/progress.json`）。

## macOS App（原生 SwiftUI）

```sh
bash scripts/build_app.sh        # 需要 Xcode 27+（SwiftUI 宏插件）
open "dist/鸣潮成就合集.app"
```

界面为原生 macOS 应用结构（SwiftUI）：
- `NavigationSplitView`：左侧 `.sidebar` 列表（全部成就 / 有备注 / 隐藏成就），
  下面是树形「分组 → 合集」两级：4 个分组（索拉漫行 / 长路留迹 / 铿锵刃鸣 / 诸音声轨）可展开出各自 37 个合集（`List(children:)`），均带计数 badge；
  右侧为 `.inset` 风格 `List`（隔行底色），按 (分组, 合集) 分节并显示二级标题（小字分组名 + 合集名 + 条数），
  工具栏内置 `.searchable` 搜索框（⌘F）、状态筛选分段控件（全部 / 已完成 / 进行中，可叠加在分组/合集/搜索/版本之上）、版本筛选、重新读取、拉取最新；
- 顶部 `.bar` 材质的统计条（进度条、完成数、完成率、星声、拉取状态）；
- 选中某行后在右侧 `.inspector` 面板（`.formStyle(.grouped)`）查看详情：状态分段选择、版本/分组/合集/奖励/ID、备注编辑与保存；
- 成就只有两种状态：**进行中 ↔ 已完成**（未记录的默认算进行中）；行内左侧状态按钮点击切换（SF Symbol + 弹簧/弹跳动效），右键菜单可直接改状态或清除备注；检查器里是「进行中 / 已完成」分段选择。

- 数据存放在 `~/Library/Application Support/WuwaAchievements/`（`achievements.json`、`progress.json`），
  App 与 CLI 共用同一份数据格式；`wuwa` 已打包在 App 内（`Contents/Resources/bin/wuwa`）。
- **启动时自动拉取** wiki 最新成就合集；右上角「拉取最新」也可手动触发（⌘U），「重新读取」重载本地数据（⌘R）。
- 代码按 swiftui-pro 规则组织：`@MainActor @Observable AppModel` + `@State` 拥有 + `.environment(model)` 注入 +
  `@Environment(AppModel.self)` / `@Bindable` 读取；每个视图/类型独立文件；颜色、间距、圆角统一在 `Theme.swift`。
- App 图标：`macos/Resources/AppIcon.icns`（深靛蓝底 + 金色奖杯 + 星徽，成就主题）；矢量源在 `AppIcon.html`（内嵌 SVG），
  1024 母版 `AppIcon-1024.png`；`Info.plist` 用 `CFBundleIconFile = AppIcon` 引用，`scripts/build_app.sh` 负责拷进 Bundle。

## 数据来源与解析规则

- 接口：`POST https://api.kurobbs.com/wiki/core/catalogue/item/getEntryDetail`，表单 `id=<wiki词条id>`，请求头 `wiki_type: 9`。
- 词条 `content.modules[].components[].content` 是 HTML，含 4 个 `<details>` 分组（索拉漫行 / 长路留迹 / 铿锵刃鸣 / 诸音声轨），
  每组一张表格：成就名称、版本、合集、成就描述、奖励、标签。
- 解析：剥标签 → 解码实体 → 标题前缀 `「隐藏成就」` 记为 `hidden`；`星声*5` → `{item, amount}`；
  `id = "a" + FNV1a("section|collection|title")[:12]`（重复时加 `-2`、`-3`），保证 wiki 顺序变化或新增条目时旧标注不失效。
- `source.wikiUpdatedAt` 取接口的 `lastUpdateTime`，`fingerprint` 是成就集合的 FNV 指纹，用于判断是否有变化。

## 测试

```sh
cargo test     # 7 个单测：JSON 往返与 Unicode、HTML 实体、表格解析、奖励解析、版本排序、时间格式
```

## 可选：离线 HTML 仪表盘

`$W dashboard [--out web/index.html]` 仍然保留：把数据与进度内嵌成单文件网页（离线可用、localStorage 存进度）。
不用可以忽略。
