import Foundation

/// Recording from a Bluetooth headset's microphone drops the headset to call
/// quality, so whatever plays in it goes muffled for as long as the take
/// lasts. This decides when that is about to happen, and what the Microphone
/// row says and offers.
nonisolated struct HeadsetSoundWarning: Equatable, Sendable {
    let message: String
    /// The Mac's own microphone, to record from instead. Nil on a Mac without
    /// one, where there is nothing to offer.
    let builtInMicrophone: InputDevice?
    /// What the headset is called, for the button's tooltip.
    let headsetName: String

    /// "Use MacBook Mic": the choice, short enough to sit beside the message.
    var actionTitle: String? {
        builtInMicrophone.map {
            $0.name.localizedCaseInsensitiveContains("MacBook") ? "Use MacBook Mic" : "Use Built-in Mic"
        }
    }

    /// Nil unless the microphone a take would use and the sound that is
    /// playing are the same Bluetooth headset. Nil for a pin that is
    /// unplugged, too: that row already explains itself.
    init?(storedUID: String?, snapshot: InputDeviceSnapshot?) {
        guard let snapshot,
              let microphone = Self.microphone(storedUID: storedUID, in: snapshot),
              let output = snapshot.defaultOutput,
              microphone.transport == .bluetooth,
              output.transport == .bluetooth,
              Self.isSameHeadset(microphone, output)
        else { return nil }
        headsetName = MicrophonePreference.normalized(output.name)
            ?? MicrophonePreference.normalized(microphone.name)
            ?? "your headset"
        message = "Music in \(headsetName) will sound muffled while you dictate."
        builtInMicrophone = Self.builtInMicrophone(in: snapshot.devices)
    }

    private static func microphone(storedUID: String?, in snapshot: InputDeviceSnapshot) -> InputDevice? {
        let uid = MicrophonePreference.normalized(storedUID) ?? snapshot.defaultInputUID
        return snapshot.devices.first { $0.uid == uid }
    }

    /// macOS lists a headset twice, as "<address>:input" and
    /// "<address>:output". The name settles it only where the UIDs aren't of
    /// that form: two pairs of the same AirPods can share a name.
    private static func isSameHeadset(_ input: InputDevice, _ output: OutputDevice) -> Bool {
        if let inputAddress = address(input.uid, suffix: ":input"),
           let outputAddress = address(output.uid, suffix: ":output") {
            return inputAddress == outputAddress
        }
        if input.uid == output.uid { return true }
        guard let name = MicrophonePreference.normalized(input.name) else { return false }
        return name == MicrophonePreference.normalized(output.name)
    }

    private static func address(_ uid: String, suffix: String) -> String? {
        guard uid.lowercased().hasSuffix(suffix) else { return nil }
        return uid.dropLast(suffix.count).lowercased()
    }

    /// The headphone jack's input is "built-in" to CoreAudio as well, and is
    /// not the microphone the button promises.
    private static func builtInMicrophone(in devices: [InputDevice]) -> InputDevice? {
        let builtIn = devices.filter { $0.transport == .builtIn && $0.uid != "BuiltInHeadphoneInputDevice" }
        return builtIn.first { $0.uid == "BuiltInMicrophoneDevice" } ?? builtIn.first
    }
}
