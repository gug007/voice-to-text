import AVFoundation
import CoreGraphics
import Foundation

/// Which frame of a screen video stands for it, and how big to decode it.
nonisolated enum ScreenVideoFrame {
    /// Seconds into the video to try, best first: past the start, where the
    /// call app is still opening, and nearer to it if there is nothing there.
    static func candidates(duration: Double) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [0] }
        let best = min(duration * 0.1, 30)
        return [best, best / 4, 0]
    }

    /// The size of a frame of `video` that just covers `pixels`, never
    /// upscaled. A sliver is held to eight times the longer side.
    static func size(of video: CGSize, covering pixels: CGSize) -> CGSize {
        guard video.width > 0, video.height > 0 else { return pixels }
        let ceiling = max(pixels.width, pixels.height) * 8
        let factor = min(
            1,
            max(pixels.width / video.width, pixels.height / video.height),
            ceiling / max(video.width, video.height)
        )
        return CGSize(width: (video.width * factor).rounded(.up), height: (video.height * factor).rounded(.up))
    }
}

/// One frame of each screen video, for History's rows. Kept in memory only, and
/// only while there is room; the files are opened off the main thread, two at
/// a time.
actor ScreenVideoThumbnails {
    static let shared = ScreenVideoThumbnails()

    enum Thumbnail: Sendable {
        case image(CGImage)
        /// There is a file, and no picture to be had from it.
        case unreadable
        case missing
    }

    private final class Cached {
        let image: CGImage
        let modified: Date
        init(image: CGImage, modified: Date) {
            self.image = image
            self.modified = modified
        }
    }

    /// `NSCache` does its own locking.
    private nonisolated(unsafe) let cache = NSCache<NSURL, Cached>()
    private static let maximumConcurrent = 2
    private var running = 0
    private var waiting: [(id: UUID, resume: CheckedContinuation<Void, Never>)] = []

    init() {
        cache.countLimit = 200
        cache.totalCostLimit = 24_000_000
    }

    /// The frame already in memory, for a row to appear with. Doesn't touch
    /// the file; `thumbnail` checks it is still the same one.
    nonisolated func cached(_ url: URL) -> CGImage? {
        cache.object(forKey: url as NSURL)?.image
    }

    nonisolated func forget(_ url: URL) {
        cache.removeObject(forKey: url as NSURL)
    }

    /// A frame of the video at `url` that covers `pixels`. Nil when the task
    /// was cancelled first.
    func thumbnail(of url: URL, covering pixels: CGSize) async -> Thumbnail? {
        // A fresh URL: resource values are cached on the instance.
        let file = URL(fileURLWithPath: url.path)
        guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else {
            forget(url)
            return .missing
        }
        if let cached = cache.object(forKey: url as NSURL), cached.modified == modified {
            return .image(cached.image)
        }
        await waitForTurn()
        defer { finishTurn() }
        guard !Task.isCancelled else { return nil }
        let image = await Self.frame(of: file, covering: pixels)
        guard !Task.isCancelled else { return nil }
        guard let image else { return .unreadable }
        cache.setObject(
            Cached(image: image, modified: modified),
            forKey: url as NSURL,
            cost: image.bytesPerRow * image.height
        )
        return .image(image)
    }

    private static func frame(of url: URL, covering pixels: CGSize) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let size = try? await track.load(.naturalSize) else { return nil }
        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = ScreenVideoFrame.size(of: size, covering: pixels)
        // Any frame thereabouts does, and a key frame is far quicker to reach.
        generator.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)
        for seconds in ScreenVideoFrame.candidates(duration: duration) {
            guard !Task.isCancelled else { return nil }
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            if let image = try? await generator.image(at: time).image { return image }
        }
        return nil
    }

    // MARK: - Turns

    private func waitForTurn() async {
        guard running >= Self.maximumConcurrent else {
            running += 1
            return
        }
        let id = UUID()
        // Whoever is woken takes over the turn of the one that finished, a
        // cancelled task included: it hands it straight on.
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    running += 1
                    continuation.resume()
                } else {
                    waiting.append((id, continuation))
                }
            }
        } onCancel: {
            Task { await self.stopWaiting(id) }
        }
    }

    private func stopWaiting(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        running += 1
        waiting.remove(at: index).resume.resume()
    }

    private func finishTurn() {
        running -= 1
        while running < Self.maximumConcurrent, !waiting.isEmpty {
            running += 1
            waiting.removeFirst().resume.resume()
        }
    }
}
