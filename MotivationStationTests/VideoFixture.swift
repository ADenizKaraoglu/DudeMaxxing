import AVFoundation
import UIKit

@MainActor
enum VideoFixture {
    static func make(
        title: String = "Sample clip",
        colors: (UIColor, UIColor) = (.systemIndigo, .systemTeal),
        frameCount: Int = 12,
        width: Int = 144,
        height: Int = 256
    ) async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height]
        )
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? FixtureError.encoding }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw FixtureError.encoding }

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        for frame in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, clock.now < deadline else {
                    throw writer.error ?? FixtureError.encoding
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            let buffer = try makeFrame(pool: pool, width: width, height: height, frame: frame, title: title, colors: colors)
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 15)) else {
                throw writer.error ?? FixtureError.encoding
            }
        }
        writer.endSession(atSourceTime: CMTime(value: Int64(frameCount), timescale: 15))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? FixtureError.encoding }
        return url
    }

    private static func makeFrame(
        pool: CVPixelBufferPool, width: Int, height: Int, frame: Int, title: String, colors: (UIColor, UIColor)
    ) throws -> CVPixelBuffer {
        var allocated: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &allocated) == kCVReturnSuccess,
              let buffer = allocated else { throw FixtureError.encoding }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: colorSpace, bitmapInfo: bitmapInfo
        ), let gradient = CGGradient(
            colorsSpace: colorSpace, colors: [colors.0.cgColor, colors.1.cgColor] as CFArray, locations: nil
        ) else { throw FixtureError.encoding }

        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        context.setFillColor(UIColor.white.withAlphaComponent(0.35).cgColor)
        context.fillEllipse(in: CGRect(x: 28 + frame % 12, y: 112, width: 82, height: 82))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        (title as NSString).draw(
            in: CGRect(x: 12, y: 167, width: width - 24, height: 75),
            withAttributes: [.font: UIFont.systemFont(ofSize: 16, weight: .heavy), .foregroundColor: UIColor.white]
        )
        return buffer
    }

    private enum FixtureError: Error {
        case encoding
    }
}
