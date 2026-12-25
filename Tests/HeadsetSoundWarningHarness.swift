import Foundation

struct HeadsetSoundWarningHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw HeadsetSoundWarningHarnessFailure(description: message) }
}

private let airPodsMic = InputDevice(uid: "9C-F3-AC-31-D0-6E:input", name: "AirPods Pro", caption: "Bluetooth", transport: .bluetooth)
private let airPods = OutputDevice(uid: "9C-F3-AC-31-D0-6E:output", name: "AirPods Pro", transport: .bluetooth)
private let macBookMic = InputDevice(uid: "BuiltInMicrophoneDevice", name: "MacBook Pro Microphone", caption: "Built-in", transport: .builtIn)
private let macBookSpeakers = OutputDevice(uid: "BuiltInSpeakerDevice", name: "MacBook Pro Speakers", transport: .builtIn)
private let usbMic = InputDevice(uid: "AppleUSBAudioEngine:NB:NB-104:1:1", name: "NB-104", caption: "USB")

private func warning(
    pinned: String? = nil,
    devices: [InputDevice] = [airPodsMic, macBookMic, usbMic],
    defaultInput: InputDevice? = airPodsMic,
    output: OutputDevice? = airPods
) -> HeadsetSoundWarning? {
    HeadsetSoundWarning(storedUID: pinned, snapshot: InputDeviceSnapshot(
        devices: devices,
        defaultInputName: defaultInput?.name,
        defaultInputUID: defaultInput?.uid,
        defaultOutput: output
    ))
}

@main
struct HeadsetSoundWarningHarness {
    static func main() throws {
        // The microphone a take would use: the pin, else the system default.
        try expect(warning() != nil, "default input and output are the same AirPods")
        try expect(warning(pinned: airPodsMic.uid, defaultInput: macBookMic) != nil, "pinned AirPods, whatever the default is")
        try expect(warning(pinned: macBookMic.uid) == nil, "pinned to the Mac, AirPods only listen")
        try expect(warning(pinned: usbMic.uid) == nil, "pinned to a USB microphone")
        try expect(warning(defaultInput: macBookMic) == nil, "the default input is the Mac's")
        try expect(warning(pinned: "gone:input") == nil, "an unplugged pin has its own explanation")
        try expect(warning(defaultInput: nil) == nil, "no default input at all")
        try expect(HeadsetSoundWarning(storedUID: nil, snapshot: nil) == nil, "nothing read yet, nothing claimed")

        // Sound has to be in that same headset.
        try expect(warning(output: macBookSpeakers) == nil, "sound comes from the Mac")
        try expect(warning(output: nil) == nil, "no output")
        let otherPair = OutputDevice(uid: "11-22-33-44-55-66:output", name: "AirPods Pro", transport: .bluetooth)
        try expect(warning(output: otherPair) == nil, "another pair with the same name")
        let speaker = OutputDevice(uid: "11-22-33-44-55-66:output", name: "Kitchen", transport: .bluetooth)
        try expect(warning(output: speaker) == nil, "a Bluetooth speaker")

        // UIDs of another shape: the name, or one device for both directions.
        let oddMic = InputDevice(uid: "headset-in", name: "WH-1000XM5", caption: "Bluetooth", transport: .bluetooth)
        try expect(
            warning(devices: [oddMic], defaultInput: oddMic, output: OutputDevice(uid: "headset-out", name: "WH-1000XM5", transport: .bluetooth)) != nil,
            "matched by name"
        )
        try expect(
            warning(devices: [oddMic], defaultInput: oddMic, output: OutputDevice(uid: "headset-in", name: "", transport: .bluetooth)) != nil,
            "one device for both"
        )
        try expect(
            warning(devices: [oddMic], defaultInput: oddMic, output: OutputDevice(uid: "headset-out", name: "Other", transport: .bluetooth)) == nil,
            "two names, two devices"
        )
        let usbHeadset = InputDevice(uid: "usb", name: "Jabra", caption: "USB")
        try expect(
            warning(devices: [usbHeadset], defaultInput: usbHeadset, output: OutputDevice(uid: "usb", name: "Jabra")) == nil,
            "a USB headset keeps its quality"
        )

        // What it says and offers.
        let shown = warning()
        try expect(shown?.message == "Music in AirPods Pro will sound muffled while you dictate.", "names the headset: \(shown?.message ?? "nil")")
        try expect(shown?.builtInMicrophone == macBookMic, "offers the Mac's microphone")
        try expect(shown?.actionTitle == "Use MacBook Mic", "short name on a MacBook")
        let iMacMic = InputDevice(uid: "BuiltInMicrophoneDevice", name: "iMac Microphone", caption: "Built-in", transport: .builtIn)
        try expect(warning(devices: [airPodsMic, iMacMic])?.actionTitle == "Use Built-in Mic", "any other Mac")
        let jack = InputDevice(uid: "BuiltInHeadphoneInputDevice", name: "External Microphone", caption: "Built-in", transport: .builtIn)
        try expect(warning(devices: [airPodsMic, jack, macBookMic])?.builtInMicrophone == macBookMic, "not the headphone jack")
        let mini = warning(devices: [airPodsMic, jack, usbMic])
        try expect(mini != nil && mini?.builtInMicrophone == nil && mini?.actionTitle == nil, "a Mac without a microphone: the line alone")
        let unnamed = InputDevice(uid: "aa:input", name: " ", caption: nil, transport: .bluetooth)
        try expect(
            warning(devices: [unnamed], defaultInput: unnamed, output: OutputDevice(uid: "AA:output", name: "", transport: .bluetooth))?.message
                == "Music in your headset will sound muffled while you dictate.",
            "a headset without a name"
        )
        print("HeadsetSoundWarningHarness: all checks passed")
    }
}
