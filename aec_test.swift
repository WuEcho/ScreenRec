import Foundation

// 离线回归测试：合成「系统音 → 扬声器 → 空气 → 麦克风」回声，验证 AEC 收敛性与性能
// 编译：swiftc -O AECProcessor.swift aec_test.swift -o aec_test && ./aec_test

@main
struct AECTest {
    static func main() {
        let sr = 48000
        let totalFrames = sr * 12          // 12 秒
        let delaySamples = Int(0.075 * Double(sr))  // 75ms 声学延迟
        let taps: [(Int, Float)] = [(0, 0.55), (37, 0.22), (113, -0.14), (617, 0.09), (1423, 0.05)]

        var rng = SystemRandomNumberGenerator()
        func uniform() -> Float { Float.random(in: -1...1, using: &rng) }

        // 系统音（模拟音乐：多频正弦 + 缓慢包络）
        var ref = [Float](repeating: 0, count: totalFrames)
        for n in 0..<totalFrames {
            let t = Float(n) / Float(sr)
            let env: Float = 0.5 + 0.3 * sinf(2 * Float.pi * 0.4 * t)
            ref[n] = env * (0.45 * sinf(2 * Float.pi * 220 * t)
                          + 0.30 * sinf(2 * Float.pi * 440 * t)
                          + 0.20 * sinf(2 * Float.pi * 880 * t)
                          + 0.15 * uniform())
        }

        // 近端语音（2~4s、6~9s 说话，其余静音）
        var near = [Float](repeating: 0, count: totalFrames)
        for n in 0..<totalFrames {
            let t = Float(n) / Float(sr)
            let speaking = (t > 2.0 && t < 4.0) || (t > 6.0 && t < 9.0)
            if speaking {
                let env = 0.6 + 0.4 * sinf(2 * Float.pi * 3.0 * t)
                near[n] = env * (0.35 * sinf(2 * Float.pi * 150 * t)
                               + 0.25 * sinf(2 * Float.pi * 310 * t)
                               + 0.20 * uniform())
            }
        }

        // 声学卷积得到麦克风中的回声
        var echo = [Float](repeating: 0, count: totalFrames)
        for (d, g) in taps {
            let start = delaySamples + d
            if start < totalFrames {
                for n in start..<totalFrames { echo[n] += g * ref[n - start] }
            }
        }
        var mic = [Float](repeating: 0, count: totalFrames)
        for n in 0..<totalFrames { mic[n] = echo[n] + near[n] }

        func rms(_ a: [Float], _ lo: Int, _ hi: Int) -> Double {
            var s: Double = 0
            for i in lo..<hi { s += Double(a[i]) * Double(a[i]) }
            return (s / Double(hi - lo)).squareRoot()
        }

        let quietStart = Int(9.5 * Double(sr)), quietEnd = totalFrames
        let echoRMS = rms(echo, quietStart, quietEnd)
        let talkStart = Int(2.2 * Double(sr)), talkEnd = Int(3.8 * Double(sr))
        let nearRMS = rms(near, talkStart, talkEnd)

        var bestERLE = -Double.infinity
        var bestReport = ""
        let filterTaps = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2])! : 4096
        let steps: [Float] = CommandLine.arguments.count > 1
            ? [Float(CommandLine.arguments[1])!] : [0.05, 0.1, 0.2, 0.35, 0.6]
        for step in steps {
            let aec = AECProcessor(taps: filterTaps, step: step)
            let start = Date()
            var out = [Float](repeating: 0, count: totalFrames)
            let chunk = 2048
            var pos = 0
            while pos < totalFrames {
                let len = min(chunk, totalFrames - pos)
                let rL = Array(ref[pos..<(pos + len)])
                aec.pushReference(left: rL, right: rL)
                mic.withUnsafeBufferPointer { m in
                    let p = m.baseAddress!.advanced(by: pos)
                    let res = aec.processMic(left: p, right: p, frames: len)
                    for i in 0..<min(res.left.count, len) { out[pos + i] = res.left[i] }
                }
                pos += len
            }
            let elapsed = Date().timeIntervalSince(start)
            let resRMS = rms(out, quietStart, quietEnd)
            let erle = 20 * log10(max(echoRMS, 1e-9) / max(resRMS, 1e-9))
            let talkOutRMS = rms(out, talkStart, talkEnd)
            let report = String(format: "step=%.2f ERLE=%.1f dB echo=%.5f residual=%.5f talkRatio=%.2f rt=%.1fx",
                                step, erle, echoRMS, resRMS, talkOutRMS / max(nearRMS, 1e-9),
                                Double(totalFrames) / Double(sr) / elapsed)
            print(report)
            if erle.isFinite && erle > bestERLE && talkOutRMS / max(nearRMS, 1e-9) > 0.7 {
                bestERLE = erle
                bestReport = report
            }
        }
        print("BEST: \(bestReport)")
        precondition(bestERLE > 20, "AEC 回声抑制不足")
        print("AEC_TEST_PASS")
    }
}
