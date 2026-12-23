import Foundation

// 命令行测试/录制入口：cli_record <秒数> <输出.mov> [mic|sys]
// 复用与 GUI App 完全相同的 CaptureEngine，便于无 GUI 授权循环地验证功能。
// 第三个参数：mic（默认，系统音 + 麦克风）/ sys（仅系统音）
@main
struct CLIRecord {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count >= 3, let duration = Double(args[1]), duration > 0 else {
            fputs("Usage: cli_record <seconds> <output.mov> [mic|sys]\n", stderr)
            exit(2)
        }
        let mode = args.count >= 4 ? args[3].lowercased() : "mic"
        guard mode == "mic" || mode == "sys" else {
            fputs("Usage: cli_record <seconds> <output.mov> [mic|sys]\n", stderr)
            exit(2)
        }
        let captureMic = (mode == "mic")
        let outputURL = URL(fileURLWithPath: args[2])
        let engine = CaptureEngine()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            Task {
                do {
                    try await engine.start(duration: nil, to: outputURL, captureMic: captureMic) { msg in
                        fputs("INTERRUPT: \(msg)\n", stderr)
                    }
                    fputs("STARTED mode=\(captureMic ? "mic" : "sys")\n", stderr)
                } catch {
                    fputs("START_ERR: \(error)\n", stderr)
                    exit(1)
                }
                cont.resume()
            }
        }
        try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
        let result = await engine.stop()
        fputs("RESULT video=\(result.video) sysAudio=\(result.sysAudio) micAudio=\(result.micAudio) err=\(String(describing: result.error))\n", stderr)
        if result.error != nil { exit(1) }
    }
}
