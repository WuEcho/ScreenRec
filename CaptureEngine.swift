import Foundation
import AppKit
import ScreenCaptureKit
import AVFoundation
import CoreMedia

// 屏幕 + 系统音 + 麦克风 录制引擎
// 三轨：H.264 视频、AAC 系统音（原生 buffer）、AAC 麦克风（独立音轨）
// 避免手工 PCM 混音与跨时间基准对齐，兼容单声道麦克风。
final class CaptureEngine: NSObject, SCStreamOutput, SCStreamDelegate {
    private let lock = NSLock()
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var sysAudioInput: AVAssetWriterInput?
    private var micAudioInput: AVAssetWriterInput?
    private var audioEngine: AVAudioEngine?
    private var aec: AECProcessor?
    private var startTime: CMTime?
    private var micFrames: Int64 = 0
    private var videoCount = 0
    private var sysAudioCount = 0
    private var micAudioCount = 0
    private var micAvailable = false
    private var lastVideoBuffer: CMSampleBuffer?
    private var onInterrupt: ((String) -> Void)?

    // 麦克风 tap 统一为 48kHz 2ch 非交错 Float32；单声道硬件由 AVAudioEngine 自动上混
    private let micFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000,
                                          channels: 2, interleaved: false)!

    func start(duration: TimeInterval?, to url: URL, captureMic: Bool = true,
               onInterrupt: @escaping (String) -> Void) async throws {
        self.onInterrupt = onInterrupt
        let content = try await SCShareableContent.current
        guard let display = content.displays.first else {
            throw NSError(domain: "ScreenRec", code: 1, userInfo: [NSLocalizedDescriptionKey: "未找到显示器"])
        }
        let scale = Int(NSScreen.main?.backingScaleFactor ?? 2.0)
        let width = Int(display.width) * scale
        let height = Int(display.height) * scale

        let cfg = SCStreamConfiguration()
        cfg.width = width
        cfg.height = height
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.capturesAudio = true
        cfg.sampleRate = 48000
        cfg.channelCount = 2
        cfg.showsCursor = true

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let st = SCStream(filter: filter, configuration: cfg, delegate: nil)

        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }

        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let vi = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]
        ])
        vi.expectsMediaDataInRealTime = true
        guard w.canAdd(vi) else { throw NSError(domain: "ScreenRec", code: 2) }
        w.add(vi)

        let aac: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 128000
        ]
        let sysAI = AVAssetWriterInput(mediaType: .audio, outputSettings: aac)
        sysAI.expectsMediaDataInRealTime = true
        guard w.canAdd(sysAI) else { throw NSError(domain: "ScreenRec", code: 3) }
        w.add(sysAI)

        // 仅系统音模式不创建麦克风轨道、不启动麦克风采集
        var micAI: AVAssetWriterInput?
        if captureMic {
            let m = AVAssetWriterInput(mediaType: .audio, outputSettings: aac)
            m.expectsMediaDataInRealTime = true
            guard w.canAdd(m) else { throw NSError(domain: "ScreenRec", code: 4) }
            w.add(m)
            micAI = m
        }

        lock.lock()
        self.stream = st
        self.writer = w
        self.videoInput = vi
        self.sysAudioInput = sysAI
        self.micAudioInput = micAI
        self.aec = captureMic ? AECProcessor() : nil
        self.startTime = nil
        self.micFrames = 0
        self.videoCount = 0
        self.sysAudioCount = 0
        self.micAudioCount = 0
        self.micAvailable = false
        self.lastVideoBuffer = nil
        lock.unlock()

        try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: .global(qos: .userInteractive))
        try st.addStreamOutput(self, type: .audio, sampleHandlerQueue: .global(qos: .userInteractive))
        try await st.startCapture()
        w.startWriting()

        // 麦克风采集（仅系统音模式跳过；开启时失败则降级为仅系统音）
        if captureMic {
            let engine = AVAudioEngine()
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 4096, format: micFormat) { [weak self] pcm, _ in
                self?.handleMic(pcm)
            }
            do {
                engine.prepare()
                try engine.start()
                lock.lock(); self.audioEngine = engine; self.micAvailable = true; lock.unlock()
            } catch {
                input.removeTap(onBus: 0)
                fputs("MIC_UNAVAILABLE: \(error)\n", stderr)
            }
        }

        if let duration = duration {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                if !Task.isCancelled { _ = await self?.stop() }
            }
        }
    }

    func stop() async -> (url: URL?, video: Int, sysAudio: Int, micAudio: Int, error: String?) {
        lock.lock()
        let st = stream
        let w = writer
        let vi = videoInput
        let sysAI = sysAudioInput
        let micAI = micAudioInput
        let eng = audioEngine
        let vCount = videoCount
        let sCount = sysAudioCount
        let mCount = micAudioCount
        stream = nil
        writer = nil
        videoInput = nil
        sysAudioInput = nil
        micAudioInput = nil
        audioEngine = nil
        aec?.reset()
        aec = nil
        micAvailable = false
        startTime = nil
        lastVideoBuffer = nil
        lock.unlock()

        eng?.inputNode.removeTap(onBus: 0)
        eng?.stop()
        do { try await st?.stopCapture() } catch {}
        // 录制过短、未捕获到任何完整画面：取消并删除残缺文件，避免留下无法播放的半截 .mov
        if let w = w, vCount == 0 {
            w.cancelWriting()
            try? FileManager.default.removeItem(at: w.outputURL)
            return (nil, 0, sCount, mCount, "录制时间过短，未捕获到画面")
        }
        vi?.markAsFinished()
        sysAI?.markAsFinished()
        micAI?.markAsFinished()
        if let w = w {
            await withCheckedContinuation { cont in w.finishWriting { cont.resume() } }
            if w.status == .completed {
                return (w.outputURL, vCount, sCount, mCount, nil)
            }
            let e = w.error as NSError?
            let detail = e.map { "\($0.localizedDescription) [\($0.domain) \($0.code)] \($0.userInfo)" } ?? "未知错误"
            return (nil, vCount, sCount, mCount, detail)
        }
        return (nil, vCount, sCount, mCount, "无写入器")
    }

    // 麦克风 PCM → 交错 Float32 CMSampleBuffer，PTS 按帧累加并对齐到视频起点
    private func handleMic(_ pcm: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let w = writer, w.status == .writing,
              let ai = micAudioInput, ai.isReadyForMoreMediaData,
              let start = startTime else { return }
        let frames = Int(pcm.frameLength)
        guard frames > 0, let ch = pcm.floatChannelData else { return }
        let rawLeft = ch[0]
        let rawRight = pcm.format.channelCount > 1 ? ch[1] : ch[0]
        // 用系统音参考消除麦克风采集到的外放回声
        let cleaned = aec?.processMic(left: rawLeft, right: rawRight, frames: frames)
        let left = (cleaned?.left.count == frames) ? cleaned!.left : nil
        let right = (cleaned?.right.count == frames) ? cleaned!.right : nil

        var asbd = AudioStreamBasicDescription(
            mSampleRate: 48000,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
            mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var fmt: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
                                             magicCookieSize: 0, magicCookie: nil, extensions: nil,
                                             formatDescriptionOut: &fmt) == noErr, let fmt = fmt else { return }

        let byteCount = frames * 8
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: byteCount,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                                                 offsetToData: 0, dataLength: byteCount, flags: 0,
                                                 blockBufferOut: &block) == noErr, let block = block else { return }
        let data = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 4)
        let f = data.assumingMemoryBound(to: Float.self)
        for i in 0..<frames {
            f[i*2] = left?[i] ?? rawLeft[i]
            f[i*2+1] = right?[i] ?? rawRight[i]
        }
        let r = CMBlockBufferReplaceDataBytes(with: data, blockBuffer: block,
                                              offsetIntoDestination: 0, dataLength: byteCount)
        data.deallocate()
        guard r == noErr else { return }

        let pts = CMTimeAdd(start, CMTime(value: micFrames, timescale: 48000))
        micFrames += Int64(frames)
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: Int64(frames), timescale: 48000),
            presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        guard CMSampleBufferCreate(allocator: nil, dataBuffer: block, dataReady: true,
                                   makeDataReadyCallback: nil, refcon: nil, formatDescription: fmt,
                                   sampleCount: CMItemCount(frames), sampleTimingEntryCount: 1,
                                   sampleTimingArray: &timing, sampleSizeEntryCount: 0,
                                   sampleSizeArray: nil, sampleBufferOut: &sb) == noErr, let sb = sb else { return }
        if ai.append(sb) { micAudioCount += 1 }
    }

    // 读取 ScreenCaptureKit 帧状态：complete=有新画面，idle=画面静止未生成新帧
    private func frameStatus(of sb: CMSampleBuffer) -> SCFrameStatus? {
        guard let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let d = arr.first,
              let raw = d[SCStreamFrameInfo.status] as? Int else { return nil }
        return SCFrameStatus(rawValue: raw)
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                            of type: SCStreamOutputType) {
        lock.lock()
        defer { lock.unlock() }
        guard let w = writer, w.status == .writing else { return }
        if type == .screen {
            let status = frameStatus(of: sampleBuffer)
            if status == .idle {
                // 画面静止时 SCK 不生成新帧（idle 帧无画面数据，直接送编码器会导致
                // AVAssetWriter 失败并留下缺 moov 的半截文件）。
                // 处理：用上一帧画面按当前 idle 帧的时间戳复填，保持视频时间轴连续。
                guard let last = lastVideoBuffer, let vi = videoInput, vi.isReadyForMoreMediaData else { return }
                if startTime == nil {
                    startTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                    w.startSession(atSourceTime: startTime!)
                }
                var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 60),
                                                presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer),
                                                decodeTimeStamp: .invalid)
                var copy: CMSampleBuffer?
                guard CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: last,
                                                            sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                                            sampleBufferOut: &copy) == noErr, let c = copy else { return }
                if vi.append(c) { videoCount += 1 }
                return
            }
            // 仅处理有新画面的帧（complete / started）；blank / suspended / stopped 跳过
            guard status == .complete || status == .started else { return }
            if startTime == nil {
                startTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                w.startSession(atSourceTime: startTime!)
            }
            if let vi = videoInput, vi.isReadyForMoreMediaData, vi.append(sampleBuffer) {
                videoCount += 1
                lastVideoBuffer = sampleBuffer
            }
        } else if type == .audio {
            if startTime == nil {
                startTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                w.startSession(atSourceTime: startTime!)
            }
            // 系统音数字信号作为 AEC 参考；系统音轨本身保持原始写入
            if let aec = aec, let ref = floatStereo(from: sampleBuffer) {
                aec.pushReference(left: ref.left, right: ref.right)
            }
            if let ai = sysAudioInput, ai.isReadyForMoreMediaData, ai.append(sampleBuffer) { sysAudioCount += 1 }
        }
    }

    // 将 SCK 系统音 CMSampleBuffer 统一转为 48kHz 双声道非交错 Float32
    private func floatStereo(from sb: CMSampleBuffer) -> (left: [Float], right: [Float])? {
        guard let fmt = CMSampleBufferGetFormatDescription(sb),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fmt) else { return nil }
        let asbd = asbdPtr.pointee
        guard asbd.mSampleRate == 48000, asbd.mChannelsPerFrame == 2,
              asbd.mFormatID == kAudioFormatLinearPCM else { return nil }
        let frames = CMSampleBufferGetNumSamples(sb)
        guard frames > 0, let block = CMSampleBufferGetDataBuffer(sb) else { return nil }
        var ptr: UnsafeMutablePointer<CChar>?
        var total = 0
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                          totalLengthOut: &total, dataPointerOut: &ptr) == noErr,
              let p = ptr else { return nil }
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isInt = (asbd.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0
        let bps = Int(asbd.mBitsPerChannel / 8)
        guard (isFloat && bps == 4) || (isInt && (bps == 2 || bps == 4)) else { return nil }
        let nonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        guard total >= frames * bps * 2 else { return nil }
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        let raw = UnsafeRawPointer(p)
        let li = 0
        let ri = nonInterleaved ? frames : 1
        let step = nonInterleaved ? 1 : 2
        if isFloat {
            raw.withMemoryRebound(to: Float.self, capacity: frames * 2) { f in
                for i in 0..<frames { left[i] = f[li + i * step]; right[i] = f[ri + i * step] }
            }
        } else if bps == 2 {
            raw.withMemoryRebound(to: Int16.self, capacity: frames * 2) { s in
                for i in 0..<frames {
                    left[i] = Float(s[li + i * step]) / 32768
                    right[i] = Float(s[ri + i * step]) / 32768
                }
            }
        } else {
            raw.withMemoryRebound(to: Int32.self, capacity: frames * 2) { s in
                for i in 0..<frames {
                    left[i] = Float(s[li + i * step]) / 2147483648
                    right[i] = Float(s[ri + i * step]) / 2147483648
                }
            }
        }
        return (left, right)
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let cb = onInterrupt
        DispatchQueue.main.async { cb?(error.localizedDescription) }
    }
}
