import Foundation

/// Which microphone a new take starts on, from Settings.
nonisolated enum MicrophonePreference: String, CaseIterable, Sendable {
    /// iOS picks, so a connected headset such as AirPods records.
    case automatic
    /// The phone's own microphone, even with a headset connected.
    case builtIn
}

/// An audio input as the recording screen lists it. AVFoundation's port
/// types come in as plain kinds so the naming can be checked without it.
nonisolated struct MicrophoneInput: Equatable, Identifiable, Sendable {
    nonisolated enum Kind: Equatable, Sendable {
        case builtInMic
        case bluetoothHFP
        case bluetoothLE
        case headsetMic
        case usbAudio
        case carAudio
        case lineIn
        case other
    }

    let id: String
    let kind: Kind
    let portName: String

    /// `device` is the model name UIKit reports, such as "iPhone" or "iPad".
    func name(on device: String) -> String {
        if kind == .builtInMic { return MicrophoneRouting.builtInName(on: device) }
        let trimmed = portName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty else { return trimmed }
        switch kind {
        case .bluetoothHFP, .bluetoothLE: return "Bluetooth Headset"
        case .headsetMic: return "Headset Microphone"
        case .usbAudio: return "USB Audio Device"
        case .carAudio: return "Car Microphone"
        case .lineIn: return "Line In"
        case .builtInMic, .other: return "Microphone"
        }
    }

    func symbol(on device: String) -> String {
        switch kind {
        case .builtInMic:
            return device.hasPrefix("iPad") ? "ipad" : "iphone"
        case .bluetoothHFP, .bluetoothLE:
            let name = portName.lowercased()
            if name.contains("airpods max") { return "airpodsmax" }
            if name.contains("airpods pro") { return "airpodspro" }
            if name.contains("airpods") { return "airpods" }
            if name.contains("beats") { return "beats.headphones" }
            return "headphones"
        case .headsetMic: return "headphones"
        case .usbAudio, .lineIn: return "cable.connector"
        case .carAudio: return "car"
        case .other: return "mic"
        }
    }
}

nonisolated enum MicrophoneRouting {
    static func builtInName(on device: String) -> String {
        "\(device.isEmpty ? "iPhone" : device) Microphone"
    }

    static func title(_ preference: MicrophonePreference, on device: String) -> String {
        switch preference {
        case .automatic: return "Automatic"
        case .builtIn: return builtInName(on: device)
        }
    }

    /// The input to ask iOS for, or nil to let iOS pick. A microphone chosen
    /// on the recording screen wins while it is connected.
    static func preferredInput(
        for preference: MicrophonePreference,
        chosen: String?,
        among inputs: [MicrophoneInput]
    ) -> MicrophoneInput? {
        if let chosen, let input = inputs.first(where: { $0.id == chosen }) { return input }
        switch preference {
        case .automatic: return nil
        case .builtIn: return inputs.first { $0.kind == .builtInMic }
        }
    }

    /// The inputs for the menu: what iOS offers, with the live one included
    /// even when iOS leaves it out.
    static func menu(current: MicrophoneInput?, available: [MicrophoneInput]) -> [MicrophoneInput] {
        guard let current, !available.contains(where: { $0.id == current.id }) else { return available }
        return [current] + available
    }
}
