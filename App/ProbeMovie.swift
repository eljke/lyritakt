import AVFoundation
import PlaybackCore
import UIKit

enum ProbeMovie {
    enum Failure: LocalizedError {
        case writer, buffer, timeout
        var errorDescription: String? {
            switch self {
            case .writer: return "Ошибка кодирования видео"
            case .buffer: return "Не удалось выделить кадр"
            case .timeout: return "Кодирование заняло слишком много времени"
            }
        }
    }

    static func make(timeline: VideoTimeline? = nil, palette: ArtworkPalette = .neutral) async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lt-video-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.movieTimeScale = 1000
        var completed = false
        defer {
            if !completed {
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: url)
            }
        }

        let width = timeline == nil ? 480 : 1280
        let height = timeline == nil ? 270 : 720
        let duration = timeline?.durationMS ?? 9000
        let times = timeline?.sampleTimes ?? (0..<90).map { $0 * 100 }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAllowFrameReorderingKey: false,
                AVVideoMaxKeyFrameIntervalKey: 1
            ]
        ])
        input.expectsMediaDataInRealTime = false
        input.mediaTimeScale = 1000
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        guard writer.canAdd(input) else { throw Failure.writer }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.writer }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Failure.buffer }

        let colors: [UInt32] = [0xFF2458A6, 0xFF26834A, 0xFFAB3D42]
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(timeline == nil ? 15 : 60))
        for (frame, time) in times.enumerated() {
            guard clock.now < deadline else { throw Failure.timeout }
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                guard writer.status == .writing else { throw writer.error ?? Failure.writer }
                guard clock.now < deadline else { throw Failure.timeout }
                try await Task.sleep(for: .milliseconds(10))
            }
            try Task.checkCancellation()
            var pixel: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixel) == kCVReturnSuccess,
                  let pixel else { throw Failure.buffer }
            CVPixelBufferLockBaseAddress(pixel, [])
            if let window = timeline?.window(at: time) {
                guard autoreleasepool(invoking: { draw(window, palette: palette, pixel: pixel, width: width, height: height) }) else {
                    CVPixelBufferUnlockBaseAddress(pixel, [])
                    throw Failure.buffer
                }
            } else if let base = CVPixelBufferGetBaseAddress(pixel) {
                let stride = CVPixelBufferGetBytesPerRow(pixel)
                let color = colors[frame / 30]
                for y in 0..<height {
                    let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt32.self)
                    for x in 0..<width {
                        // Three color sections; the white bar advances once per frame.
                        row[x] = x < (frame % 30 + 1) * width / 30 && y > height - 24
                            ? 0xFFFFFFFF : color
                    }
                }
            } else {
                CVPixelBufferUnlockBaseAddress(pixel, [])
                throw Failure.buffer
            }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            guard adaptor.append(pixel, withPresentationTime: CMTime(value: Int64(time), timescale: 1000))
            else { throw writer.error ?? Failure.writer }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: Int64(duration), timescale: 1000))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.writer }
        try Task.checkCancellation()
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        completed = true
        return url
    }

    private static func draw(_ window: LyricWindow, palette: ArtworkPalette, pixel: CVPixelBuffer, width: Int, height: Int) -> Bool {
        guard let address = CVPixelBufferGetBaseAddress(pixel),
              let ctx = CGContext(data: address, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pixel), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return false }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(red: palette.background.red, green: palette.background.green, blue: palette.background.blue, alpha: 1)
        ctx.fill(bounds)
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }

        func line(_ value: String, centerY: CGFloat, size: CGFloat, primary: Bool = false) {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byWordWrapping
            let string = String(value.prefix(200)).replacingOccurrences(of: "\n", with: " ") as NSString
            let limit: CGFloat = primary ? 240 : 90
            let color = primary ? UIColor(red: palette.highlight.red, green: palette.highlight.green, blue: palette.highlight.blue, alpha: 1) : UIColor(white: 0.79, alpha: 1)
            for point in stride(from: size, through: 28, by: -2) {
                let attributes: [NSAttributedString.Key: Any] = [
                    .paragraphStyle: style, .foregroundColor: color,
                    .font: UIFont.systemFont(ofSize: point, weight: primary ? .bold : .medium)
                ]
                let height = string.boundingRect(with: CGSize(width: 1140, height: CGFloat.greatestFiniteMagnitude),
                                                 options: .usesLineFragmentOrigin, attributes: attributes, context: nil).height.rounded(.up)
                if height > limit && point > 28 { continue }
                let rect = CGRect(x: 70, y: centerY - min(limit, height) / 2, width: 1140, height: min(limit, height))
                string.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes, context: nil)
                break
            }
        }
        line(window.previous ?? "", centerY: 145, size: 40)
        line(window.current.flatMap { $0.isEmpty ? nil : $0 } ?? "♪", centerY: 360, size: 72, primary: true)
        line(window.next ?? "", centerY: 575, size: 40)
        return true
    }
}
