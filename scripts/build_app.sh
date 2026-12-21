#!/bin/bash
# 构建 macOS 原生 App：Rust 引擎 (wuwa) + SwiftUI 界面，打包成 dist/鸣朝成就标注系统.app
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/鸣朝成就标注系统.app"

echo "==> 1/3 构建 Rust 引擎 (wuwa)"
cd "$ROOT"
cargo build --release

echo "==> 2/3 构建 SwiftUI 界面"
cd "$ROOT/macos"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "==> 3/3 组装 App Bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
cp "$BIN_DIR/WuwaApp" "$APP/Contents/MacOS/WuwaAchievements"
cp "$ROOT/target/release/wuwa" "$APP/Contents/Resources/bin/wuwa"
cp "$ROOT/macos/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/macos/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "完成：$APP"
echo "运行：open \"$APP\""
