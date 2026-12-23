import Foundation
import AVFoundation
import CoreMedia

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let asset = AVURLAsset(url: url)
guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
    fputs("NO_AUDIO_TRACK\n", stderr); exit(1)
}
let reader = try AVAssetReader(asset: asset)
let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
    AVFormatIDKey: kAudioFormatLinearPCM,
    AVLinearPCMIsFloatKey: true,
    AVLinearPCMBitDepthKey: 32,
    AVLinearPCMIsNonInterleaved: false
])
reader.add(out)
try reader.startReading()
var peak: Float = 0
var sumSq: Double = 0
var samples = 0
while let buf = out.copyNextSampleBuffer() {
    let block = CMSampleBufferGetDataBuffer(buf)!
    var ptr: UnsafeMutablePointer<CChar>?
    var total = 0
    let st = CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                         totalLengthOut: &total, dataPointerOut: &ptr)
    guard st == noErr, let p = ptr else { continue }
    p.withMemoryRebound(to: Float.self, capacity: total / 4) { floats in
        for i in 0..<(total / 4) {
            let v = abs(floats[i])
            if v > peak { peak = v }
            sumSq += Double(v) * Double(v)
            samples += 1
        }
    }
}
let mean = samples > 0 ? sumSq / Double(samples) : 0
let rms = mean.squareRoot()
print(String(format: "samples=%d peak=%.5f rms=%.5f", samples, peak, rms))
