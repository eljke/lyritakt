import AVFoundation
import Foundation

setbuf(stdout, nil)

func verify(_ condition: Bool, _ message: String) {
    guard condition else {
        print("FAIL:", message)
        exit(1)
    }
}

let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let video = asset.tracks(withMediaType: .video)
verify(video.count == 1 && asset.tracks(withMediaType: .audio).isEmpty, "Expected one video track and no audio")
verify(video[0].naturalSize == CGSize(width: 1280, height: 720), "Incorrect dimensions")
verify(abs(asset.duration.seconds - 24) < 0.01, "Incorrect duration")
let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: video[0], outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
])
reader.add(output)
verify(reader.startReading(), "Cannot start AVAssetReader")
var times: [Int] = []
var previous = Data()
while let sample = output.copyNextSampleBuffer() {
    let ms = Int((CMSampleBufferGetPresentationTimeStamp(sample).seconds * 1000).rounded())
    guard let pixel = CMSampleBufferGetImageBuffer(sample) else {
        print("FAIL: missing decoded frame at", ms)
        exit(1)
    }
    CVPixelBufferLockBaseAddress(pixel, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixel, .readOnly) }
    let stride = CVPixelBufferGetBytesPerRow(pixel)
    guard let base = CVPixelBufferGetBaseAddress(pixel) else {
        print("FAIL: inaccessible pixel buffer at", ms)
        exit(1)
    }
    let address = base.assumingMemoryBound(to: UInt8.self)
    var mask = Data()
    for y in 240..<480 {
        for x in 0..<1280 {
            let at = y * stride + x * 4
            if address[at + 1] > 170 && address[at + 2] < 160 {
                mask.append(contentsOf: [UInt8(x % 256), UInt8(x / 256), UInt8(y - 240)])
            }
        }
    }
    verify(mask.count > 1500, "Empty active line")
    if ms < 22000 { verify(mask != previous, "Active line did not change") }
    previous = mask
    times.append(ms)
    print("Decoded sample at", ms, "ms, highlighted pixels", mask.count / 3)
}
for _ in 0..<500 where reader.status == .reading {
    Thread.sleep(forTimeInterval: 0.02)
}
verify(reader.status == .completed, "Decoder status \(reader.status.rawValue), error \(String(describing: reader.error)), samples \(times)")
verify(times == [0, 4000, 8000, 12000, 16000, 20000, 22000], "Unexpected timestamps: \(times)")
print("PASS: six distinct successive cues, 1280x720, 24 seconds, no audio")
