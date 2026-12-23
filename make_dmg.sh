#!/bin/zsh
# 制作标准 macOS DMG 安装包：打开后把 ScreenRec 拖进 Applications 即可
# 注意：只打包已签名的 ScreenRec.app，不重编译、不重签名，保持 cdhash 不变（TCC 授权不失效）
set -e
cd "$(dirname "$0")"
APP=ScreenRec.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
OUT="../ScreenRec-${VERSION}.dmg"

# 校验 App 签名完整
codesign --verify --strict "$APP"

STAGE=$(mktemp -d /tmp/screenrec-dmg.XXXXXX)
RW=/tmp/ScreenRec-rw.dmg
MNT=/tmp/ScreenRec-dmg-mnt
trap 'hdiutil detach -quiet "$MNT" 2>/dev/null || true; rm -rf "$STAGE" "$RW" "$MNT"' EXIT

cp -R "$APP" "$STAGE/ScreenRec.app"
ln -s /Applications "$STAGE/Applications"
# 卷图标
cp "$APP/Contents/Resources/AppIcon.icns" "$STAGE/.VolumeIcon.icns"

rm -rf "$RW" "$OUT" "$MNT"
mkdir -p "$MNT"
hdiutil create -quiet -volname "ScreenRec" -srcfolder "$STAGE" -fs HFS+ -format UDRW "$RW"
hdiutil attach -quiet -nobrowse -readwrite -noautoopen -mountpoint "$MNT" "$RW"
SetFile -a C "$MNT" 2>/dev/null || true
sync
hdiutil detach -quiet "$MNT"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT"
# 对 DMG 做 ad-hoc 签名
codesign --force --sign - "$OUT" >/dev/null 2>&1 || true

du -h "$OUT"
echo "DMG 已生成: $(cd .. && pwd)/ScreenRec-${VERSION}.dmg"
