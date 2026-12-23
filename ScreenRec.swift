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

    private let engine = CaptureEngine()
    private let durations: [TimeInterval?] = [nil, 10, 30, 60]
    private var recordStart: Date?

    init() {
        status = captureMic ? "就绪 · 系统音 + 麦克风" : "就绪 · 仅系统音"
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
        .defaultSize(width: 340, height: 460)
    }
}
