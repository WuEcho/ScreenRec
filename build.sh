#!/bin/zsh
set -e
cd "$(dirname "$0")"
APP=ScreenRec.app
mkdir -p "$APP/Contents/MacOS"
# 从 base64 还原图标（仓库仅存文本）
base64 -D -i "$APP/Contents/Resources/AppIcon.icns.b64" -o "$APP/Contents/Resources/AppIcon.icns"

# GUI App（CaptureEngine + ScreenRec）
swiftc -parse-as-library CaptureEngine.swift ScreenRec.swift -o "$APP/Contents/MacOS/ScreenRec"
# 命令行录制工具（复用同一 CaptureEngine）
swiftc CaptureEngine.swift cli_record.swift -o cli_record
swiftc record_screen.swift -o record_screen
swiftc check_audio.swift -o check_audio

# 仅签名一次；授权后勿再重编译/重签名（ad-hoc cdhash 变化会使 TCC 授权失效）
codesign --force --deep --sign - "$APP"
echo "BUILD OK"
echo "安装 App: cp -R $APP /Applications/ && open -a ScreenRec"
echo "命令行录制: ./cli_record <秒数> <输出.mov>   (系统音 + 麦克风)"
echo "仅系统音:   ./record_screen <秒数> <输出.mov>"
echo "音轨检测:   ./check_audio <文件.mov>"
