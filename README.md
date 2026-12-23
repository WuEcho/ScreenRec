# ScreenRec

macOS 原生录屏 + 系统内部声音 + 麦克风（ScreenCaptureKit + AVAudioEngine，macOS 13+，无需虚拟声卡或驱动）。
输出 H.264 视频 + 3 条轨（AAC 系统音、AAC 麦克风）的 `.mov`。

## 版本
- v1.2.0 (installer build 3)：新增图形化安装器 `Install ScreenRec.app` 与 `install.sh`，安装时检测已有安装并弹窗确认是否替换（替换会先退出并删除旧版，再安装新版）；主 App 未重新编译，仍为 1.1.0 (build 2)，保留已有 TCC 授权
- v1.1.0 (build 2)：麦克风支持、三轨架构（系统音与麦克风分轨写入，修复单声道麦克风崩溃）
- v1.0.0 (build 1)：屏幕 + 系统内部声音、透明背景图标

## 构建
```bash
./build.sh
```
- 仅重建安装器（复用现有已签名的 ScreenRec.app，不重编译、授权保留）：`SKIP_GUI_BUILD=1 ./build.sh`

## 安装
- **图形化**：双击 `Install ScreenRec.app`。若「应用程序」中已有 ScreenRec，会弹出提示，点「替换」即删除旧版并安装新版；安装完成后可一键打开。
- **命令行**：`./install.sh`（交互确认 y/N）或 `./install.sh -y`（自动替换）。
- 安装位置：`/Applications/ScreenRec.app`。替换时会先退出运行中的旧版，桌面录屏文件不受影响。

## 使用
- GUI：点「开始录制 / 停止录制」，可选手动 / 10 / 30 / 60 秒，可选保存目录
- CLI（系统音 + 麦克风）：`./cli_record <秒数> <输出.mov>`
- CLI（仅系统音）：`./record_screen <秒数> <输出.mov>`
- 检测音轨：`./check_audio <文件.mov>`

## 源码结构
- `CaptureEngine.swift` — 录制核心（GUI 与 CLI 共用）
- `ScreenRec.swift` — SwiftUI 界面与状态管理
- `cli_record.swift` — 命令行录制入口
- `record_screen.swift` — 仅系统音的旧版命令行工具
- `check_audio.swift` — 音轨能量检测
- `InstallScreenRec.swift` — 图形化安装器源码（检测已有安装、替换确认、删除旧版装新版）
- `install.sh` — 命令行安装脚本（同样的检测/确认/替换流程）
- `Install ScreenRec.app/Contents/Info.plist` — 安装器配置
- `ScreenRec.app/Contents/Info.plist` — 主 App 配置与版本号
- `ScreenRec.app/Contents/Resources/AppIcon.icns` — 透明背景图标

## 注意
1. 首次运行需在「系统设置 → 隐私与安全性 → 屏幕与系统录音」和「麦克风」授权
2. 授权后**不要重新编译或重签名**（ad-hoc 签名 cdhash 变化会使 TCC 授权失效，需重复授权）；安装器只拷贝已签名 App，不重签名，故替换后授权可保留
3. 录制务必点「停止录制」正常收尾，中途强退会留下缺 `moov` 索引的损坏文件
