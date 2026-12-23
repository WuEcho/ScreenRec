import SwiftUI
import AppKit

// MARK: - View Model

@MainActor
final class RecorderModel: ObservableObject {
    @Published var isRecording = false
    @Published var status = "就绪 · 系统音 + 麦克风"
    @Published var lastFile: URL?
    @Published var durationIndex = 0
    @Published var captureMic: Bool = (UserDefaults.standard.object(forKey: "captureMic") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(captureMic, forKey: "captureMic") }
    }
    @Published var saveDir: URL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
    @Published var updateInfo: UpdateInfo?
    @Published var updateMessage: String?
    @Published var checkingUpdate = false

    private let engine = CaptureEngine()
    private let durations: [TimeInterval?] = [nil, 10, 30, 60]
    private var recordStart: Date?

    init() {
        status = captureMic ? "就绪 · 系统音 + 麦克风" : "就绪 · 仅系统音"
        if UpdateChecker.shouldCheckOnLaunch() {
            checkForUpdates(silent: true)
        }
    }

    func checkForUpdates(silent: Bool = false) {
        guard !checkingUpdate else { return }
        checkingUpdate = true
        if !silent { updateMessage = "正在检查更新…" }
        UpdateChecker.check { [weak self] info in
            guard let self = self else { return }
            self.checkingUpdate = false
            UpdateChecker.markChecked()
            if let info, UpdateChecker.isNewer(info.version, than: UpdateChecker.currentVersion) {
                self.updateInfo = info
                self.updateMessage = nil
                // 手动检查总是弹窗；启动静默检查每个版本只主动提示一次
                if !silent {
                    self.presentUpdateAlert(info)
                } else if !UpdateChecker.hasNotified(info.version) {
                    UpdateChecker.markNotified(info.version)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                        self?.presentUpdateAlert(info)
                    }
                }
            } else {
                self.updateInfo = nil
                self.updateMessage = silent ? nil : (info == nil ? "检查更新失败，请稍后重试" : "已是最新版本")
            }
        }
    }

    /// 系统原生弹窗：展示新版本号与更新内容，可直接前往下载
    func presentUpdateAlert(_ info: UpdateInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "发现新版本 v\(info.version)"
        let notes = info.notes.isEmpty
            ? "暂无更新说明，可前往 Release 页面查看。"
            : String(info.notes.prefix(1500))
        alert.informativeText = "当前版本 v\(UpdateChecker.currentVersion)\n\n更新内容：\n\(notes)"
        alert.addButton(withTitle: "立即下载")
        alert.addButton(withTitle: "稍后再说")
        if alert.runModal() == .alertFirstButtonReturn {
            openUpdate(info)
        }
    }

    func openUpdate(_ info: UpdateInfo) {
        NSWorkspace.shared.open(info.downloadURL ?? info.releaseURL)
    }

    func chooseSaveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "选择"
        panel.directoryURL = saveDir
        if panel.runModal() == .OK, let url = panel.url { saveDir = url }
    }

    func toggleRecording() {
        if isRecording { Task { await stop() } }
        else { Task { await start() } }
    }

    private func start() async {
        guard !isRecording else { return }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd_HHmmss"
        let url = saveDir.appendingPathComponent("录屏_\(fmt.string(from: Date())).mov")
        recordStart = Date()
        do {
            try await engine.start(duration: durations[durationIndex], to: url, captureMic: captureMic) { [weak self] msg in
                self?.status = "录制中断：\(msg)"
                self?.isRecording = false
            }
            isRecording = true
            status = captureMic ? "录制中 · 画面 + 系统音 + 麦克风（回声消除）" : "录制中 · 画面 + 系统音"
        } catch {
            isRecording = false
            status = "启动失败：\(error.localizedDescription)"
        }
    }

    private func stop() async {
        guard isRecording else { return }
        isRecording = false
        status = "正在保存…"
        let elapsed = recordStart.map { Date().timeIntervalSince($0) } ?? 0
        let result = await engine.stop()
        if let err = result.error {
            status = "保存失败：\(err)"
        } else if let file = result.url {
            lastFile = file
            if captureMic {
                status = String(format: "已保存 · %.1f 秒 · 视频 %d 帧 / 系统音 %d / 麦克风 %d",
                                elapsed, result.video, result.sysAudio, result.micAudio)
            } else {
                status = String(format: "已保存 · %.1f 秒 · 视频 %d 帧 / 系统音 %d",
                                elapsed, result.video, result.sysAudio)
            }
        }
    }
}

// MARK: - App Delegate (menu bar item)

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "ScreenRec")
            button.action = #selector(showWindow)
            button.target = self
        }
    }

    @objc private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - UI

struct ContentView: View {
    @StateObject private var model = RecorderModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: model.isRecording ? "record.circle.fill" : "record.circle")
                    .font(.system(size: 26))
                    .foregroundStyle(model.isRecording ? .red : .primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("ScreenRec").font(.title3).fontWeight(.semibold)
                    Text("录屏 + 系统内部声音 + 麦克风").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text(model.status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 6) {
                Text("录音来源").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $model.captureMic) {
                    Text("系统音 + 麦克风").tag(true)
                    Text("仅系统音").tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(model.isRecording)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("录制时长").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $model.durationIndex) {
                    Text("手动").tag(0)
                    Text("10 秒").tag(1)
                    Text("30 秒").tag(2)
                    Text("60 秒").tag(3)
                }
                .pickerStyle(.segmented)
                .disabled(model.isRecording)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("保存位置").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(model.saveDir.path).font(.caption2).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("更改…") { model.chooseSaveDirectory() }
                        .disabled(model.isRecording)
                }
            }

            Button { model.toggleRecording() } label: {
                HStack {
                    Image(systemName: model.isRecording ? "stop.fill" : "record.circle.fill")
                    Text(model.isRecording ? "停止录制" : "开始录制")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(model.isRecording ? .red : .blue)

            if let file = model.lastFile {
                HStack {
                    Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        .font(.caption)
                    Spacer()
                    Button("播放") { NSWorkspace.shared.open(file) }
                        .font(.caption)
                }
            }

            if let info = model.updateInfo {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("发现新版本 v\(info.version)").font(.caption).fontWeight(.semibold)
                        Text("当前 v\(UpdateChecker.currentVersion)，点击下载 DMG 覆盖安装")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("下载") { model.openUpdate(info) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(10)
                .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 8) {
                Text("v\(UpdateChecker.currentVersion)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                if let msg = model.updateMessage {
                    Text("· \(msg)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(model.checkingUpdate ? "检查中…" : "检查更新") {
                    model.checkForUpdates()
                }
                .font(.caption2)
                .buttonStyle(.link)
                .disabled(model.checkingUpdate)
            }

            Text("系统音与麦克风分轨写入，内置声学回声消除（AEC）：外放时自动去除麦克风二次采集的系统音，避免声音重复。可选仅录系统音，无需虚拟声卡或驱动；录制结束请点「停止录制」正常收尾。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .frame(width: 340)
    }
}

@main
struct ScreenRecApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        WindowGroup("ScreenRec") {
            ContentView()
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 340, height: 520)
    }
}
