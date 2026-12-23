# ScreenRec

macOS 原生录屏 + 系统内部声音 + 麦克风（ScreenCaptureKit + AVAudioEngine，macOS 13+，无需虚拟声卡或驱动）。
输出 H.264 视频 + 最多 3 条轨（AAC 系统音、AAC 麦克风）的 `.mov`。

## 版本
- v1.2.0 (build 3)：全新红橙渐变录制图标；新增「录音来源」选择（系统音 + 麦克风 / 仅系统音），仅系统音时不创建麦克风轨也不请求麦克风；新增图形化安装器 `Install ScreenRec.app` 与 `install.sh`（检测已有安装并确认替换，替换先删除旧版再装新版）；CLI 支持 `[mic|sys]` 参数
- v1.1.0 (build 2)：麦克风支持、三轨架构（系统音与麦克风分轨写入，修复单声道麦克风崩溃）
- v1.0.0 (build 1)：屏幕 + 系统内部声音、透明背景图标

## 构建
```bash
./build.sh
```
- 仅重建安装器（复用现有已签名的 ScreenRec.app，不重编译、授权保留）：`SKIP_GUI_BUILD=1 ./build.sh`
- 图标以 `AppIcon.icns.b64` 存放在仓库根目录，构建时还原到 `ScreenRec.app/Contents/Resources/AppIcon.icns`

## 安装
- **DMG 安装包（推荐）**：打开 `ScreenRec-1.2.1.dmg`，把 `ScreenRec` 拖进 `Applications` 文件夹即可。若已装过旧版，在 Finder 中选择「替换」。
- **图形化安装器**：双击 `Install ScreenRec.app`。若「应用程序」中已有 ScreenRec，会弹出提示，点「替换」即删除旧版并安装新版；安装完成后可一键打开。
- **命令行**：`./install.sh`（交互确认 y/N）或 `./install.sh -y`（自动替换）。
- 安装位置：`/Applications/ScreenRec.app`。替换时会先退出运行中的旧版，桌面录屏文件不受影响。
- 制作 DMG：`./make_dmg.sh`（用已签名的 ScreenRec.app 打包，不重编译、cdhash 不变，生成在工作区根目录 `ScreenRec-<版本>.dmg`）。DMG 带自绘背景图与拖拽版式（`dmg/background*.png` + `dmg_settings.py`），由 dmgbuild 直接写入 `.DS_Store` 布局，不依赖 Finder 自动化权限；首次运行会在 `~/.screenrec-dmg-venv` 自动安装 dmgbuild。

## 使用
- GUI：选择「录音来源」（系统音 + 麦克风 / 仅系统音）和录制时长（手动 / 10 / 30 / 60 秒），可选保存目录，点「开始录制 / 停止录制」
- CLI（系统音 + 麦克风）：`./cli_record <秒数> <输出.mov>` 或 `./cli_record <秒数> <输出.mov> mic`
- CLI（仅系统音）：`./cli_record <秒数> <输出.mov> sys`（旧工具 `./record_screen <秒数> <输出.mov>` 同样仅录系统音）
- 检测音轨：`./check_audio <文件.mov>`

## 源码结构
- `CaptureEngine.swift` — 录制核心（GUI 与 CLI 共用，支持 captureMic 开关）
- `ScreenRec.swift` — SwiftUI 界面与状态管理（录音来源选择、持久化偏好）
- `cli_record.swift` — 命令行录制入口（`mic` / `sys` 模式）
- `record_screen.swift` — 仅系统音的旧版命令行工具
- `check_audio.swift` — 音轨能量检测
- `InstallScreenRec.swift` — 图形化安装器源码（检测已有安装、替换确认、删除旧版装新版）
- `install.sh` — 命令行安装脚本（同样的检测/确认/替换流程）
- `make_dmg.sh` — 制作标准 DMG 安装包（背景图 + 拖拽版式 + 卷图标）
- `dmg_settings.py` / `dmg/` — DMG 版式配置与背景图（1x/2x）
- `AppIcon.icns.b64` — 图标资源（base64），构建时还原
- `Install ScreenRec.app/Contents/Info.plist` — 安装器配置
- `ScreenRec.app/Contents/Info.plist` — 主 App 配置与版本号

## 更新记录
- **1.2.1 (build 4)**：修复手动停止后视频无法播放（文件缺 `moov`）。原因：屏幕静止时 ScreenCaptureKit 发送无画面的 `SCFrameStatusIdle` 帧，直接送入编码器导致 `AVAssetWriter` 收尾失败（-16122）。现跳过 idle/blank 帧，并用上一帧画面按 idle 帧时间戳复填，视频时间轴与画面保持连续；未捕获到任何画面时自动清理残缺文件并提示。
- **1.2.0 (build 3)**：新图标；新增「仅系统音 / 系统音 + 麦克风」录音来源选择。
- **1.1.0 (build 2)**：支持麦克风，重构为三轨架构。

## 注意
1. 首次运行或重签名后需在「系统设置 → 隐私与安全性 → 屏幕与系统录音」和「麦克风」授权（ad-hoc 签名 cdhash 变化会使 TCC 授权失效）
2. 安装器只拷贝已签名 App、不重签名，同一构建版本替换后授权可保留
3. 录制务必点「停止录制」正常收尾，中途强退会留下缺 `moov` 索引的损坏文件
