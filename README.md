<p align="center">
  <img src="icon.png" width="128" alt="ScreenRec">
</p>

<h1 align="center">ScreenRec</h1>

<p align="center">macOS 原生录屏，同时录制系统内部声音与麦克风<br>无需虚拟声卡、驱动或第三方组件</p>

<p align="center">
  <a href="https://github.com/WuEcho/ScreenRec/releases/tag/v1.2.4"><img src="https://img.shields.io/badge/version-1.2.4-blue" alt="version"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-lightgrey" alt="macOS 13+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT License"></a>
</p>

## 功能

- 录制屏幕画面（H.264，含鼠标指针，保持原生分辨率）
- 录制系统内部声音（AAC 48 kHz 立体声），无需虚拟声卡
- 可选麦克风录音（独立 AAC 音轨，与系统音分轨）
- **内置声学回声消除（AEC）**：以系统音数字信号为参考，自动消除外放时被麦克风二次采集的系统音，避免「一个声音响两次」；无需虚拟声卡或驱动（覆盖约 128ms 延迟，蓝牙耳机等延迟较大的设备建议用有线耳机或「仅系统音」）
- 录音来源：`系统音 + 麦克风` / `仅系统音`（仅系统音不会请求麦克风权限）
- 录制时长：手动 / 10 秒 / 30 秒 / 60 秒
- 自定义保存目录，输出标准 `.mov`，可直接用 QuickTime 播放
- **应用内检查更新**：启动时静默检查（每 24 小时最多一次），发现新版本自动**弹窗**展示新版本号与更新内容（取自 Release 说明），可一键下载；同一版本只主动提醒一次，窗口顶部同时保留下载横幅；也可点底部「检查更新」手动查询

## 支持情况

| 项目 | 支持 |
|---|---|
| 系统版本 | macOS 13 Ventura 及以上 |
| 芯片 | Apple Silicon（M 系列）支持；Intel 理论支持，未实测 |
| 显示器 | 内建或外接显示器均可（录制主显示器，保持原生分辨率） |
| 额外依赖 | 无，不需要驱动或虚拟声卡 |

实测环境：macOS 26.6.2 · Apple M5 Pro · 内建 Liquid Retina XDR（3024×1964）。

## 下载安装

**[下载 ScreenRec-1.2.4.dmg](https://github.com/WuEcho/ScreenRec/releases/download/v1.2.4/ScreenRec-1.2.4.dmg)**　·　[全部版本](https://github.com/WuEcho/ScreenRec/releases)

1. 打开 DMG，把 `ScreenRec` 拖入 `Applications`
2. 若已装过旧版，Finder 提示时选择「替换」

备用方式：下载源码包，双击 `Install ScreenRec.app`（自动检测旧版并确认替换），或执行 `./install.sh`。

### 更新

应用窗口底部会显示当前版本号与「检查更新」按钮；发现新版本时弹出系统提示框，展示新版本号与更新内容（取自 GitHub Release 说明），可选择「立即下载」或「稍后再说」，窗口顶部同时显示下载横幅。应用每次启动也会在后台静默检查一次（每 24 小时最多一次，失败不打扰），同一版本只自动弹窗提醒一次。下载 DMG 后拖入 `Applications` 覆盖旧版即可（已授权的旧版可能需重新授权屏幕录制/麦克风）。

## 首次使用

- 首次录制需在 `系统设置 → 隐私与安全性 → 屏幕与系统录音` 授权；使用麦克风时还需授权「麦克风」
- 录制结束请点「停止录制」正常收尾，中途强退会留下无法播放的 `.mov`

## 从源码构建

```bash
./build.sh        # 构建 ScreenRec.app、安装器与命令行工具
./make_dmg.sh     # 生成 ScreenRec-<版本>.dmg（带背景图的拖拽安装版式）
```

AEC 离线回归测试（合成 75ms 声学回声路径，校验抑制量与双讲保真度）：

```bash
swiftc -O AECProcessor.swift aec_test.swift -o aec_test && ./aec_test
```

> 注意：重新编译/签名会改变 ad-hoc cdhash，若此前已授权过旧版，首次录制需重新授权屏幕与系统录音、麦克风权限。

命令行录制：`./cli_record <秒数> <输出.mov> [mic|sys]`（默认 `mic`，`sys` 为仅系统音）。

## 版本记录

- **1.2.4** — 发现新版本时弹窗提醒，展示版本号与 Release 更新内容（立即下载 / 稍后再说）；同一版本只自动提醒一次
- **1.2.3** — 新增应用内检查更新（启动静默检查 + 手动检查 + 新版下载横幅），基于 GitHub Releases API
- **1.2.2** — 新增 AEC 声学回声消除，解决外放系统音被麦克风二次采集导致的声音重复；修复全新 clone 首次构建缺少 Resources 目录
- **1.2.1** — 修复静止画面停止录制后视频无法播放；未捕获画面时自动清理残缺文件
- **1.2.0** — 新图标；新增「系统音 + 麦克风 / 仅系统音」选择；新增图形化安装器
- **1.1.0** — 支持麦克风，系统音与麦克风分轨写入
- **1.0.0** — 屏幕 + 系统内部声音录制

## 许可证

本项目基于 [MIT License](LICENSE) 开源。

Copyright © 2026 WuEcho
