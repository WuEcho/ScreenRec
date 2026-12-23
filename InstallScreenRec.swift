import SwiftUI
import AppKit

// MARK: - 安装器模型

@MainActor
final class InstallerModel: ObservableObject {
    @Published var status = "正在检测…"
    @Published var installedVersion: String?
    @Published var newVersion = "未知"
    @Published var busy = false
    @Published var installed = false
    @Published var errorMessage: String?

    private let appBundleID = "com.workbuddy.screenrec6"
    private let targetURL = URL(fileURLWithPath: "/Applications/ScreenRec.app")

    init() {
        refresh()
    }

    func refresh() {
        installedVersion = versionOf(targetURL)
        if let bundled = bundledAppURL {
            newVersion = versionOf(bundled) ?? "未知"
        } else {
            newVersion = "未知"
            status = "未找到内置安装包（ScreenRec.app）"
            return
        }
        if let old = installedVersion {
            status = "检测到已安装 ScreenRec \(old)，可替换为 \(newVersion)"
        } else {
            status = "可将 ScreenRec \(newVersion) 安装到「应用程序」"
        }
    }

    private var bundledAppURL: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("ScreenRec.app")
    }

    private func versionOf(_ url: URL) -> String? {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: plist) as? [String: Any] else { return nil }
        let short = dict["CFBundleShortVersionString"] as? String ?? "?"
        let build = dict["CFBundleVersion"] as? String ?? "?"
        return "\(short) (build \(build))"
    }

    /// 点击主按钮：有旧版时先弹确认，无旧版直接安装
    func requestInstall() {
        guard !busy, bundledAppURL != nil else { return }
        if let old = installedVersion {
            let alert = NSAlert()
            alert.messageText = "已安装 ScreenRec"
            alert.informativeText = "本机已安装 ScreenRec \(old)。\n\n点击「替换」将删除旧版本并安装 \(newVersion)，原有录屏文件不受影响。\n若已授权过屏幕录制与麦克风，替换后权限通常仍然有效。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "替换")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertFirstButtonReturn {
                Task { await performInstall(replace: true) }
            }
        } else {
            Task { await performInstall(replace: false) }
        }
    }

    private func performInstall(replace: Bool) async {
        guard let source = bundledAppURL else { return }
        busy = true
        errorMessage = nil
        defer { busy = false }

        let fm = FileManager.default
        do {
            // 1. 退出正在运行的旧版
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID)
            for app in running { app.terminate() }
            for _ in 0..<20 {
                if NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).isEmpty { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID) {
                app.forceTerminate()
            }

            // 2. 删除旧版本（仅在明确替换/已存在时）
            if fm.fileExists(atPath: targetURL.path) {
                status = "正在移除旧版本…"
                try fm.removeItem(at: targetURL)
            }

            // 3. 安装新版本（直接拷贝已签名 App，不重签名以保留 TCC 授权）
            status = "正在安装 ScreenRec \(newVersion)…"
            try fm.copyItem(at: source, to: targetURL)

            installed = true
            installedVersion = versionOf(targetURL)
            status = "安装完成 · ScreenRec \(newVersion) 已就绪"
        } catch {
            installed = false
            errorMessage = error.localizedDescription
            status = "安装失败：\(error.localizedDescription)"
        }
    }

    func openApp() {
        NSWorkspace.shared.open(targetURL)
    }

    func quitInstaller() {
        NSApp.terminate(nil)
    }
}

// MARK: - 界面

struct ContentView: View {
    @StateObject private var model = InstallerModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "app.badge.checkmark")
                    .font(.system(size: 28))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("ScreenRec 安装器").font(.title3).fontWeight(.semibold)
                    Text("录屏 + 系统内部声音 + 麦克风").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text(model.status)
                .font(.caption)
                .foregroundStyle(model.errorMessage != nil ? .red : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                Text("安装位置").font(.caption).foregroundStyle(.secondary)
                Text("/Applications/ScreenRec.app").font(.caption2).monospaced()
            }

            if let old = model.installedVersion, !model.installed {
                Label("当前版本 \(old)", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if model.installed {
                HStack(spacing: 10) {
                    Button("打开 ScreenRec") { model.openApp() }
                        .buttonStyle(.borderedProminent)
                    Button("完成") { model.quitInstaller() }
                        .buttonStyle(.bordered)
                }
            } else {
                Button {
                    model.requestInstall()
                } label: {
                    HStack {
                        if model.busy { ProgressView().controlSize(.small) }
                        Text(model.busy ? "处理中…" : (model.installedVersion != nil ? "替换已安装版本" : "安装 ScreenRec"))
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.busy || model.newVersion == "未知")
            }

            Text("替换时会先退出旧版并删除，再安装新版本；桌面录屏文件不受影响。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .frame(width: 360)
    }
}

@main
struct InstallScreenRecApp: App {
    var body: some Scene {
        WindowGroup("ScreenRec 安装器") {
            ContentView()
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 360, height: 300)
    }
}
