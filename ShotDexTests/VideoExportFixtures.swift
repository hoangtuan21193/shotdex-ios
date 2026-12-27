import AVFoundation
import Foundation

/// Synthetic videos for tests, written with `AVAssetWriter`; PhotoKit is
/// never touched.
enum VideoExportFixtures {
    /// A scratch folder per test; the caller removes it.
    static func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShotDexVideoExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    enum Fill {
        /// One flat colour, 0…1 sRGB.
        case flat(red: Double, green: Double, blue: Double)
        /// Mid-grey with ±`amplitude` of fresh noise per channel per frame:
        /// busy like film grain, not like static. Full-range static is no
        /// use for rate tests — the simulator's encoder (the Mac's
        /// VideoToolbox) ignores the average bitrate on it and writes ~5×.
        case grain(amplitude: Int)
    }

    /// A video file, H.264 at `fps`, `seconds` long.
    static func writeVideo(
        width: Int, height: Int, seconds: Double, fps: Int = 30,
        fill: Fill = .flat(red: 0.2, green: 0.5, blue: 0.7), to url: URL
    ) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: width * height * 8],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CancellationError() }
        writer.startSession(atSourceTime: .zero)

        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        var grainPool: [UInt8] = []
        let frames = Int((seconds * Double(fps)).rounded())
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let buffer else { throw CancellationError() }
            CVPixelBufferLockBaseAddress(buffer, [])
            let base = CVPixelBufferGetBaseAddress(buffer)!
            let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
            switch fill {
            case let .flat(red, green, blue):
                let pixel = UInt32(255) << 24
                    | UInt32((red * 255).rounded()) << 16
                    | UInt32((green * 255).rounded()) << 8
                    | UInt32((blue * 255).rounded())
                for row in 0..<height {
                    let line = (base + row * bytesPerRow).assumingMemoryBound(to: UInt32.self)
                    for column in 0..<width { line[column] = pixel }
                }
            case let .grain(amplitude):
                // One pool of grain, two frames deep, copied from a fresh
                // random offset each frame: every frame is new to the
                // encoder (the shift is far past any motion search), and
                // filling 2M pixels per frame stays a memcpy.
                if grainPool.isEmpty {
                    let span = UInt64(2 * amplitude + 1)
                    grainPool = [UInt8](repeating: 255, count: bytesPerRow * height * 2)
                    for index in grainPool.indices where index % 4 != 3 {
                        state ^= state << 13
                        state ^= state >> 7
                        state ^= state << 17
                        grainPool[index] = UInt8(128 - amplitude + Int(state % span))
                    }
                }
                state ^= state << 13
                state ^= state >> 7
                state ^= state << 17
                let offset = Int(state % UInt64(bytesPerRow * height / 4)) * 4
                grainPool.withUnsafeBytes { pool in
                    base.copyMemory(from: pool.baseAddress! + offset, byteCount: bytesPerRow * height)
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(fps)))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CancellationError() }
    }
}
