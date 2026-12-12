import AVFoundation
import Foundation

let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let video = asset.tracks(withMediaType: .video)
precondition(video.count == 1 && asset.tracks(withMediaType: .audio).isEmpty)
precondition(video[0].naturalSize == CGSize(width: 1280, height: 720))
precondition(abs(asset.duration.seconds - 24) < 0.01)
let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: video[0], outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
])
reader.add(output)
precondition(reader.startReading())
var times: [Int] = []
var previous = Data()
while let sample = output.copyNextSampleBuffer() {
    let ms = Int((CMSampleBufferGetPresentationTimeStamp(sample).seconds * 1000).rounded())
    let pixel = CMSampleBufferGetImageBuffer(sample)!
    CVPixelBufferLockBaseAddress(pixel, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixel, .readOnly) }
    let stride = CVPixelBufferGetBytesPerRow(pixel)
    let address = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
    var mask = Data()
    for y in 240..<480 {
        for x in 0..<1280 {
            let at = y * stride + x * 4
            if address[at + 1] > 170 && address[at + 2] < 160 {
                mask.append(contentsOf: [UInt8(x % 256), UInt8(x / 256), UInt8(y - 240)])
            }
        }
    }
    precondition(mask.count > 1500, "Empty active line")
    if ms < 22000 { precondition(mask != previous, "Active line did not change") }
    previous = mask
    times.append(ms)
    print("Decoded sample at", ms, "ms, highlighted pixels", mask.count / 3)
}
for _ in 0..<100 where reader.status == .reading {
    Thread.sleep(forTimeInterval: 0.02)
}
precondition(reader.status == .completed, "Decoder status \(reader.status.rawValue), error \(String(describing: reader.error)), samples \(times)")
precondition(times == [0, 4000, 8000, 12000, 16000, 20000, 22000])
print("PASS: six distinct successive cues, 1280x720, 24 seconds, no audio")
