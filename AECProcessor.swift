import Foundation
import Accelerate

// 声学回声消除（AEC）：以系统内部音（ScreenCaptureKit 数字输出）为参考，
// 用归一化最小均方自适应滤波（NLMS）估计「扬声器 → 空气 → 麦克风」回声路径，
// 从麦克风信号中减去回声，避免系统音被二次录入造成「一个声音响两次」。
//
// 时域实现 + Accelerate vDSP 加速，无驱动/虚拟声卡依赖，双声道独立滤波。

private final class ChannelAEC {
    let taps: Int
    let step: Float
    private let frame = 128

    // xBuf 长度 taps + frame：前段为历史参考，尾部为当前帧参考
    private var xBuf = [Float]()
    // 逆序权重 wRev[j] = w[taps-1-j]，使 xBuf 连续切片可直接参与 vDSP 运算
    private var wRev = [Float]()
    private var refFIFO = [Float]()
    private var pendingMic = [Float]()
    private var refReady = 0
    private var refEma: Float = 0
    private var micEma: Float = 0

    init(taps: Int, step: Float) {
        self.taps = taps
        self.step = step
        xBuf = [Float](repeating: 0, count: taps + frame)
        wRev = [Float](repeating: 0, count: taps)
    }

    func reset() {
        for i in 0..<xBuf.count { xBuf[i] = 0 }
        for i in 0..<wRev.count { wRev[i] = 0 }
        refFIFO.removeAll(keepingCapacity: true)
        pendingMic.removeAll(keepingCapacity: true)
        refReady = 0
        refEma = 0
        micEma = 0
    }

    func pushReference(_ samples: [Float]) {
        refFIFO.append(contentsOf: samples)
        let maxLen = taps * 2
        let dropped = max(0, refFIFO.count - maxLen)
        if dropped > 0 { refFIFO.removeFirst(dropped) }
        refReady += samples.count - dropped
    }

    func processMic(_ samples: UnsafePointer<Float>, frames: Int) -> [Float] {
        for i in 0..<frames { pendingMic.append(samples[i]) }
        var out = [Float]()
        out.reserveCapacity(frames)
        var cursor = 0
        while pendingMic.count - cursor >= frame {
            guard refReady >= frame else { break }
            let ref = Array(refFIFO.prefix(frame))
            refFIFO.removeFirst(frame)
            refReady -= frame
            let mic = Array(pendingMic[cursor..<(cursor + frame)])
            cursor += frame
            out.append(contentsOf: processFrame(ref: ref, mic: mic))
        }
        if cursor > 0 { pendingMic.removeFirst(cursor) }
        // 参考尚未就绪（启动瞬间）时直通，避免积压造成的音画/音轨错位
        if !pendingMic.isEmpty && refReady < frame {
            out.append(contentsOf: pendingMic)
            pendingMic.removeAll(keepingCapacity: true)
        }
        return out
    }

    private func processFrame(ref: [Float], mic: [Float]) -> [Float] {
        let t = taps
        let f = frame
        // 参考窗口前进一帧，xBuf[t + m] 对应第 m 个参考样本
        xBuf.removeFirst(f)
        xBuf.append(contentsOf: ref)

        var err = [Float](repeating: 0, count: f)
        var micFramePower: Float = 0
        var refFramePower: Float = 0
        xBuf.withUnsafeBufferPointer { xb in
            let base = xb.baseAddress!
            wRev.withUnsafeMutableBufferPointer { wb in
                let w = wb.baseAddress!
                for m in 0..<f {
                    let xp = base.advanced(by: m + 1)
                    var pred: Float = 0
                    var x2: Float = 0
                    vDSP_dotpr(w, 1, xp, 1, &pred, vDSP_Length(t))
                    vDSP_dotpr(xp, 1, xp, 1, &x2, vDSP_Length(t))
                    let e = mic[m] - pred
                    err[m] = e
                    micFramePower += mic[m] * mic[m]
                    refFramePower += x2 / Float(t)

                    // 系统音静音时不更新；近端语音占主导（双讲）时冻结权重，避免把人声当回声学进去
                    let refRMS = sqrt(x2 / Float(t))
                    if refRMS >= 1e-4 && micEma <= 2.2 * refEma {
                        var s = step * e / (x2 + 1e-6)
                        vDSP_vsma(xp, 1, &s, w, 1, w, 1, vDSP_Length(t))
                    }
                }
            }
        }
        let a: Float = 0.85
        refEma = a * refEma + (1 - a) * (refFramePower / Float(f))
        micEma = a * micEma + (1 - a) * (micFramePower / Float(f))
        return err
    }
}

final class AECProcessor {
    private let left: ChannelAEC
    private let right: ChannelAEC
    private let lock = NSLock()

    // 48kHz 下 taps=6144 ≈ 128ms 延迟与混响覆盖，实测 ERLE≈24dB 且约 14x 实时
    init(sampleRate: Double = 48000, taps: Int = 6144, step: Float = 0.4) {
        _ = sampleRate
        self.left = ChannelAEC(taps: taps, step: step)
        self.right = ChannelAEC(taps: taps, step: step)
    }

    func pushReference(left: [Float], right: [Float]) {
        lock.lock()
        self.left.pushReference(left)
        self.right.pushReference(right)
        lock.unlock()
    }

    func processMic(left: UnsafePointer<Float>, right: UnsafePointer<Float>, frames: Int) -> (left: [Float], right: [Float]) {
        lock.lock()
        defer { lock.unlock() }
        let l = self.left.processMic(left, frames: frames)
        let r = self.right.processMic(right, frames: frames)
        let count = min(l.count, r.count)
        return (count == l.count ? l : Array(l.prefix(count)),
                count == r.count ? r : Array(r.prefix(count)))
    }

    func reset() {
        lock.lock()
        left.reset()
        right.reset()
        lock.unlock()
    }
}
