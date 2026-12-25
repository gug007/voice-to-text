import AVFoundation
import Foundation

struct ScreenVideoThumbnailsHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw ScreenVideoThumbnailsHarnessFailure(description: message) }
}

@main
struct ScreenVideoThumbnailsHarness {
    private static let pixels = CGSize(width: 192, height: 116)

    static func main() async throws {
        try framesAreATenthOfTheWayIn()
        try sizesCoverTheTile()
        try await aVideoGivesItsFrame()
        try await filesWithoutAPictureSaySo()
        try await rowsThatLeaveGiveUp()
        print("Screen video thumbnails harness: PASS")
    }

    private static func framesAreATenthOfTheWayIn() throws {
        try expect(ScreenVideoFrame.candidates(duration: 100) == [10, 2.5, 0], "a tenth of the way in, then earlier")
        try expect(ScreenVideoFrame.candidates(duration: 7200).first == 30, "at most half a minute")
        try expect(ScreenVideoFrame.candidates(duration: 0) == [0], "nothing to go by: the start")
        try expect(ScreenVideoFrame.candidates(duration: .nan) == [0], "not a number either")
    }

    private static func sizesCoverTheTile() throws {
        let shapes = [CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1080), CGSize(width: 900, height: 1600)]
        for shape in shapes {
            let size = ScreenVideoFrame.size(of: shape, covering: pixels)
            try expect(size.width >= pixels.width && size.height >= pixels.height, "\(shape) leaves a gap: \(size)")
            try expect(size.width <= pixels.width + 90 || size.height <= pixels.height + 1, "\(shape) is no bigger than needed: \(size)")
        }
        let small = CGSize(width: 128, height: 128)
        try expect(ScreenVideoFrame.size(of: small, covering: pixels) == small, "never upscaled")
        let sliver = ScreenVideoFrame.size(of: CGSize(width: 2560, height: 2), covering: pixels)
        try expect(sliver.width <= pixels.width * 8, "a sliver isn't decoded whole: \(sliver)")
    }

    private static func aVideoGivesItsFrame() async throws {
        let url = try await makeVideo(seconds: 20)
        defer { try? FileManager.default.removeItem(at: url) }
        let thumbnails = ScreenVideoThumbnails()
        guard case .image(let image)? = await thumbnails.thumbnail(of: url, covering: pixels) else {
            throw ScreenVideoThumbnailsHarnessFailure(description: "no frame of a video")
        }
        try expect(image.width >= 192 && image.width < 260, "about the tile's size, not \(image.width)")
        try expect(thumbnails.cached(url) != nil, "and it is kept")

        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: url.path)
        guard case .image(let again)? = await thumbnails.thumbnail(of: url, covering: pixels) else {
            throw ScreenVideoThumbnailsHarnessFailure(description: "no frame of a changed video")
        }
        try expect(again !== image, "a file that changed is read again")

        try FileManager.default.removeItem(at: url)
        guard case .missing? = await thumbnails.thumbnail(of: url, covering: pixels) else {
            throw ScreenVideoThumbnailsHarnessFailure(description: "a deleted video isn't missing")
        }
        try expect(thumbnails.cached(url) == nil, "and its frame goes with it")
    }

    private static func filesWithoutAPictureSaySo() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("thumbnail-\(UUID().uuidString).mp4")
        try Data("not a video".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        guard case .unreadable? = await ScreenVideoThumbnails().thumbnail(of: url, covering: pixels) else {
            throw ScreenVideoThumbnailsHarnessFailure(description: "junk isn't unreadable")
        }
    }

    /// Fast scrolling: most rows are gone before their turn, and none of them
    /// may keep a turn from the ones that stay.
    private static func rowsThatLeaveGiveUp() async throws {
        let url = try await makeVideo(seconds: 4)
        defer { try? FileManager.default.removeItem(at: url) }
        let copies = try (0..<40).map { index in
            let copy = url.deletingPathExtension().appendingPathExtension("\(index).mp4")
            try FileManager.default.copyItem(at: url, to: copy)
            return copy
        }
        defer { copies.forEach { try? FileManager.default.removeItem(at: $0) } }
        let thumbnails = ScreenVideoThumbnails()
        let rows = copies.map { copy in Task { await thumbnails.thumbnail(of: copy, covering: pixels) } }
        for (index, row) in rows.enumerated() where !index.isMultiple(of: 8) { row.cancel() }
        for (index, row) in rows.enumerated() where index.isMultiple(of: 8) {
            guard case .image? = await row.value else {
                throw ScreenVideoThumbnailsHarnessFailure(description: "row \(index) got no frame")
            }
        }
        for row in rows { _ = await row.value }
    }

    private static func makeVideo(seconds: Int) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("thumbnail-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for second in 0...seconds {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &buffer)
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(second), timescale: 1))
        }
        input.markAsFinished()
        await writer.finishWriting()
        try expect(writer.status == .completed, "the test's video: \(String(describing: writer.error))")
        return url
    }
}
