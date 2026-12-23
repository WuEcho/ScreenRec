#!/bin/zsh
set -e
cd "$(dirname "$0")"
APP=ScreenRec.app
INSTALLER="Install ScreenRec.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# SKIP_GUI_BUILD=1 时复用现有已授权的 ScreenRec.app，仅重建安装器（授权无缝保留）
if [[ "${SKIP_GUI_BUILD:-0}" != "1" ]]; then
  # 从 base64 还原图标（仓库仅存文本，放在 App 包外避免被 codesign 封入资源清单）
  base64 -D -i AppIcon.icns.b64 -o "$APP/Contents/Resources/AppIcon.icns"

  # GUI App（CaptureEngine + AECProcessor + ScreenRec）
  swiftc -O -parse-as-library CaptureEngine.swift AECProcessor.swift UpdateChecker.swift ScreenRec.swift -o "$APP/Contents/MacOS/ScreenRec"
  # 命令行录制工具（复用同一 CaptureEngine）
  swiftc -O CaptureEngine.swift AECProcessor.swift cli_record.swift -o cli_record
  swiftc record_screen.swift -o record_screen
  swiftc check_audio.swift -o check_audio

  # 仅签名一次；授权后勿再重编译/重签名（ad-hoc cdhash 变化会使 TCC 授权失效）
  codesign --force --deep --sign - "$APP"
fi

# 构建图形化安装器（内置已签名的 ScreenRec.app）
mkdir -p "$INSTALLER/Contents/MacOS" "$INSTALLER/Contents/Resources"
cp "$APP/Contents/Resources/AppIcon.icns" "$INSTALLER/Contents/Resources/AppIcon.icns"
rm -rf "$INSTALLER/Contents/Resources/ScreenRec.app"
cp -R "$APP" "$INSTALLER/Contents/Resources/ScreenRec.app"
swiftc -parse-as-library InstallScreenRec.swift -o "$INSTALLER/Contents/MacOS/Install ScreenRec"
# 只签安装器外层，切勿 --deep，否则会改写内置 ScreenRec.app 的签名导致授权失效
codesign --force --sign - "$INSTALLER"

echo "BUILD OK"
echo "图形化安装: 双击 \"$INSTALLER\"（或 open \"$INSTALLER\"）"
echo "命令行安装: ./install.sh        （已有安装时提示是否替换）"
echo "命令行录制: ./cli_record <秒数> <输出.mov> [mic|sys]   (默认系统音 + 麦克风；sys 仅系统音)"
echo "仅系统音:   ./record_screen <秒数> <输出.mov>"
echo "音轨检测:   ./check_audio <文件.mov>"
