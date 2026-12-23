#!/bin/zsh
# 制作标准 macOS DMG 安装包：打开后把 ScreenRec 拖进 Applications 即可
# 版式：自绘背景图 + 图标位置（dmgbuild 直接写 .DS_Store，不依赖 Finder 自动化权限）
# 注意：只打包已签名的 ScreenRec.app，不重编译、不重签名，保持 cdhash 不变（TCC 授权不失效）
set -e
cd "$(dirname "$0")"
APP=ScreenRec.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
OUT="../ScreenRec-${VERSION}.dmg"

# 校验 App 签名完整
codesign --verify --strict "$APP"

# 准备 dmgbuild（首次运行自动创建独立 venv 安装，需联网）
VENV="${SCREENREC_DMG_VENV:-$HOME/.screenrec-dmg-venv}"
if ! "$VENV/bin/python" -c "import dmgbuild" >/dev/null 2>&1; then
  echo "首次运行：准备 DMG 构建工具 dmgbuild…"
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --upgrade pip >/dev/null 2>&1 || true
  "$VENV/bin/pip" install --quiet dmgbuild
fi

# 若同名卷仍在挂载，先卸载
if [ -d /Volumes/ScreenRec ]; then
  hdiutil detach -quiet /Volumes/ScreenRec 2>/dev/null || true
fi

rm -f "$OUT"
"$VENV/bin/dmgbuild" -s dmg_settings.py -D root="$PWD" -D here="$PWD/dmg" "ScreenRec" "$OUT"
# 对 DMG 做 ad-hoc 签名
codesign --force --sign - "$OUT" >/dev/null 2>&1 || true

du -h "$OUT"
echo "DMG 已生成: $(cd .. && pwd)/ScreenRec-${VERSION}.dmg"
