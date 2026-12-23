#!/bin/zsh
# ScreenRec 命令行安装器：检测已有安装，确认后删除旧版并安装新版
set -e
cd "$(dirname "$0")"

SRC="ScreenRec.app"
DST="/Applications/ScreenRec.app"
AUTO_YES=0
[[ "$1" == "-y" || "$1" == "--yes" ]] && AUTO_YES=1

if [[ ! -d "$SRC" ]]; then
  echo "未找到 $SRC，请先执行 ./build.sh"
  exit 1
fi

ver() {
  local p="${1:A}"
  defaults read "$p/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "未知"
}

if [[ -d "$DST" ]]; then
  OLD_VER="$(ver "$DST")"
  NEW_VER="$(ver "$SRC")"
  echo "检测到已安装 ScreenRec $OLD_VER"
  echo "即将替换为 $NEW_VER（将删除旧版本，录屏文件不受影响）"
  if [[ $AUTO_YES -eq 1 ]]; then
    ANSWER=y
  else
    read -r "ANSWER?是否替换？[y/N] "
  fi
  if [[ "$ANSWER" != "y" && "$ANSWER" != "Y" && "$ANSWER" != "yes" && "$ANSWER" != "YES" ]]; then
    echo "已取消安装。"
    exit 0
  fi
  # 退出正在运行的旧版
  BID="$(defaults read "$DST/Contents/Info" CFBundleIdentifier 2>/dev/null || echo 'com.workbuddy.screenrec6')"
  pkill -f "$DST/Contents/MacOS/ScreenRec" 2>/dev/null || true
  osascript -e "tell application id \"$BID\" to quit" 2>/dev/null || true
  echo "正在移除旧版本…"
  rm -rf "$DST"
fi

echo "正在安装 ScreenRec $(ver "$SRC")…"
cp -R "$SRC" "$DST"
rm -f "$DST/Contents/Resources/AppIcon.icns.b64"
echo "安装完成：$DST"
echo "打开应用：open -a ScreenRec"
