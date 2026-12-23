import Foundation
import AppKit
import ScreenCaptureKit
import AVFoundation
import CoreMedia

// Usage: record_screen <duration_seconds> <output.mov>

final class ScreenAudioRecorder: NSObject, SCStreamOutput, SCStreamDelegate {
    let writer: AVAssetWriter
    let videoInput: AVAssetWriterInput
    let audioInput: AVAssetWriterInput
    let stream: SCStream
    var startTime: CMTime?
    var duration: Double
    var videoCount = 0
    var audioCount = 0
    var done: (() -> Void)?

    init(display: SCDisplay, duration: Double, outputURL: URL) throws {
        self.duration = duration
        let scale = Int(NSScreen.main?.backingScaleFactor ?? 2.0)
        let width = Int(display.width) * scale
        let height = Int(display.height) * scale

        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = true
        config.sampleRate = 48000
        config.channelCount = 2
        config.showsCursor = true

        let filter = SCContentFilter(display: display, excludingWindows: [])
        self.stream = SCStream(filter: filter, configuration: config, delegate: nil)

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        self.writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        self.videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]
        ])
        self.videoInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(videoInput) else { throw NSError(domain: "rec", code: 1) }
        writer.add(videoInput)

        self.audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 128000
        ])
        self.audioInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(audioInput) else { throw NSError(domain: "rec", code: 2) }
        writer.add(audioInput)
    }

    func start() async throws {
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .global(qos: .userInteractive))
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: .global(qos: .userInteractive))
        try await stream.startCapture()
        writer.startWriting()
    }

    private func retime(_ sample: CMSampleBuffer, video: Bool) -> CMSampleBuffer? {
        return sample
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        if writer.status != .writing {
            if let e = writer.error { fputs("WRITER_ERR: \(e)\n", stderr) }
            return
        }
        if startTime == nil {
            startTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            writer.startSession(atSourceTime: startTime!)
        }
        guard let retimed = retime(sampleBuffer, video: type == .screen) else {
            fputs("RETIME_FAIL \(type)\n", stderr); return
        }
        if type == .screen {
            if videoInput.isReadyForMoreMediaData {
                let ok = videoInput.append(retimed)
                if !ok { fputs("VIDEO_APPEND_FAIL\n", stderr) }
                videoCount += 1
            }
        } else if type == .audio {
            if audioInput.isReadyForMoreMediaData {
                let ok = audioInput.append(retimed)
                if !ok { fputs("AUDIO_APPEND_FAIL\n", stderr) }
                audioCount += 1
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        fputs("Stream stopped with error: \(error)\n", stderr)
    }

    func finish() async {
        try? await stream.stopCapture()
        videoInput.markAsFinished()
        audioInput.markAsFinished()
        await withCheckedContinuation { cont in
            writer.finishWriting { cont.resume() }
        }
        fputs("STATS video=\(videoCount) audio=\(audioCount) status=\(writer.status.rawValue) err=\(String(describing: writer.error))\n", stderr)
        done?()
    }
}

struct Main {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count >= 3, let duration = Double(args[1]) else {
            fputs("Usage: record_screen <seconds> <output.mov>\n", stderr)
            exit(2)
        }
        let outputURL = URL(fileURLWithPath: args[2])
        do {
            let content = try await SCShareableContent.current
            guard let display = content.displays.first else {
                fputs("No display found\n", stderr); exit(1)
            }
            let recorder = try ScreenAudioRecorder(display: display, duration: duration, outputURL: outputURL)
            try await recorder.start()
            fputs("RECORDING_STARTED\n", stderr)
            try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            await recorder.finish()
            fputs("RECORDING_DONE \(outputURL.path)\n", stderr)
            exit(0)
        } catch {
            fputs("ERROR: \(error)\n", stderr)
            exit(1)
        }
    }
}

Task { await Main.main() }
dispatchMain()
