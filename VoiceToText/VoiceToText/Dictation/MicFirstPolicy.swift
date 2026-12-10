import Foundation

/// Whether a take opens the microphone before its model is ready.
///
/// A local model that is on disk but not loaded — after a relaunch, or once
/// the two-model cache let it go — used to hold the take on "Preparing" for
/// the whole load, a CoreML compile included, while the user was already
/// talking. Those words were lost. Such a take now records at once and the
/// model loads alongside; Finish waits on the load if it is still going
/// (`DictationController.beginModelWait`), and a load that fails is reported
/// then, with the audio kept for Retry.
///
/// Everything else keeps the old order. A model that has to be downloaded
/// first could keep the mic open for minutes; a cloud model has nothing to
/// load; a live-streaming model needs its session open before the first
/// sample; a loaded model is ready either way.
nonisolated enum MicFirstPolicy {
    /// `isOnDisk` is asked last, and only when the rest allow it: it reads
    /// the model's folder, on the way from the shortcut to the microphone.
    static func opensMicBeforeModel(
        isCloud: Bool,
        isStreaming: Bool,
        isOnDisk: @autoclosure () -> Bool,
        isLoaded: Bool
    ) -> Bool {
        !isCloud && !isStreaming && !isLoaded && isOnDisk()
    }
}
