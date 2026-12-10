import Foundation

struct MicrophoneInputHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw MicrophoneInputHarnessFailure(description: message)
    }
}

private let builtIn = MicrophoneInput(id: "Built-In Microphone", kind: .builtInMic, portName: "iPhone Microphone")
private let airPods = MicrophoneInput(id: "AA:BB:CC:DD:EE:FF-tsco", kind: .bluetoothHFP, portName: "AirPods Pro")
private let usb = MicrophoneInput(id: "AppleUSBAudioEngine:1", kind: .usbAudio, portName: "USB Audio Device")

@main
struct MicrophoneInputHarness {
    static func main() throws {
        try namesTheBuiltInMicAfterTheDevice()
        try keepsTheNameIOSGives()
        try fallsBackWhenIOSGivesNoName()
        try picksASymbolPerPort()
        try automaticLetsIOSPick()
        try builtInPrefersThePhone()
        try aPickDuringTheTakeWins()
        try menuAlwaysListsTheLiveInput()
        try settingTitles()
        print("Microphone input harness passed")
    }

    private static func namesTheBuiltInMicAfterTheDevice() throws {
        try expect(builtIn.name(on: "iPhone") == "iPhone Microphone", "iPhone")
        try expect(builtIn.name(on: "iPad") == "iPad Microphone", "iPad")
        try expect(builtIn.name(on: "") == "iPhone Microphone", "unknown device reads as iPhone")
        let renamed = MicrophoneInput(id: "x", kind: .builtInMic, portName: "Bottom")
        try expect(renamed.name(on: "iPhone") == "iPhone Microphone", "the built-in mic's port name is ignored")
    }

    private static func keepsTheNameIOSGives() throws {
        try expect(airPods.name(on: "iPhone") == "AirPods Pro", "AirPods")
        try expect(usb.name(on: "iPhone") == "USB Audio Device", "USB")
        let padded = MicrophoneInput(id: "x", kind: .bluetoothHFP, portName: "  Jabra Evolve  ")
        try expect(padded.name(on: "iPhone") == "Jabra Evolve", "trims the name")
    }

    private static func fallsBackWhenIOSGivesNoName() throws {
        let cases: [(MicrophoneInput.Kind, String)] = [
            (.bluetoothHFP, "Bluetooth Headset"),
            (.bluetoothLE, "Bluetooth Headset"),
            (.headsetMic, "Headset Microphone"),
            (.usbAudio, "USB Audio Device"),
            (.carAudio, "Car Microphone"),
            (.lineIn, "Line In"),
            (.other, "Microphone"),
        ]
        for (kind, expected) in cases {
            let name = MicrophoneInput(id: "x", kind: kind, portName: " ").name(on: "iPhone")
            try expect(name == expected, "\(kind) falls back to \(expected), got \(name)")
        }
    }

    private static func picksASymbolPerPort() throws {
        let symbol = { (kind: MicrophoneInput.Kind, name: String) in
            MicrophoneInput(id: "x", kind: kind, portName: name).symbol(on: "iPhone")
        }
        try expect(builtIn.symbol(on: "iPhone") == "iphone", "iPhone symbol")
        try expect(builtIn.symbol(on: "iPad") == "ipad", "iPad symbol")
        try expect(symbol(.bluetoothHFP, "AirPods Pro") == "airpodspro", "AirPods Pro")
        try expect(symbol(.bluetoothHFP, "Gug's AirPods Max") == "airpodsmax", "AirPods Max")
        try expect(symbol(.bluetoothHFP, "AirPods") == "airpods", "AirPods")
        try expect(symbol(.bluetoothLE, "Beats Studio Buds") == "beats.headphones", "Beats")
        try expect(symbol(.bluetoothHFP, "Jabra Evolve") == "headphones", "other Bluetooth")
        try expect(symbol(.headsetMic, "Headset Microphone") == "headphones", "wired headset")
        try expect(symbol(.usbAudio, "Shure MV88") == "cable.connector", "USB")
        try expect(symbol(.lineIn, "Line In") == "cable.connector", "line in")
        try expect(symbol(.carAudio, "CarPlay") == "car", "car")
        try expect(symbol(.other, "Something") == "mic", "other")
    }

    private static func automaticLetsIOSPick() throws {
        try expect(
            MicrophoneRouting.preferredInput(for: .automatic, chosen: nil, among: [builtIn, airPods]) == nil,
            "Automatic hands the choice to iOS"
        )
    }

    private static func builtInPrefersThePhone() throws {
        try expect(
            MicrophoneRouting.preferredInput(for: .builtIn, chosen: nil, among: [airPods, builtIn]) == builtIn,
            "iPhone Microphone asks for the built-in mic with AirPods connected"
        )
        try expect(
            MicrophoneRouting.preferredInput(for: .builtIn, chosen: nil, among: [airPods]) == nil,
            "no built-in mic listed: let iOS pick"
        )
    }

    private static func aPickDuringTheTakeWins() throws {
        try expect(
            MicrophoneRouting.preferredInput(for: .builtIn, chosen: airPods.id, among: [builtIn, airPods]) == airPods,
            "a pick on the recording screen beats the setting"
        )
        try expect(
            MicrophoneRouting.preferredInput(for: .automatic, chosen: builtIn.id, among: [builtIn, airPods]) == builtIn,
            "picking the iPhone mic with AirPods in sticks"
        )
        try expect(
            MicrophoneRouting.preferredInput(for: .builtIn, chosen: airPods.id, among: [builtIn]) == builtIn,
            "a picked headset that disconnected falls back to the setting"
        )
        try expect(
            MicrophoneRouting.preferredInput(for: .automatic, chosen: airPods.id, among: [builtIn]) == nil,
            "a picked headset that disconnected under Automatic lets iOS pick"
        )
    }

    private static func menuAlwaysListsTheLiveInput() throws {
        try expect(
            MicrophoneRouting.menu(current: airPods, available: [builtIn, airPods]) == [builtIn, airPods],
            "keeps iOS's order"
        )
        try expect(
            MicrophoneRouting.menu(current: usb, available: [builtIn]) == [usb, builtIn],
            "adds the live input iOS left out"
        )
        try expect(MicrophoneRouting.menu(current: nil, available: [builtIn]) == [builtIn], "no live input")
    }

    private static func settingTitles() throws {
        try expect(MicrophoneRouting.title(.automatic, on: "iPhone") == "Automatic", "Automatic")
        try expect(MicrophoneRouting.title(.builtIn, on: "iPhone") == "iPhone Microphone", "iPhone Microphone")
        try expect(MicrophoneRouting.title(.builtIn, on: "iPad") == "iPad Microphone", "iPad Microphone")
        try expect(MicrophonePreference(rawValue: "automatic") == .automatic, "stored raw value automatic")
        try expect(MicrophonePreference(rawValue: "builtIn") == .builtIn, "stored raw value builtIn")
        try expect(MicrophonePreference.allCases == [.automatic, .builtIn], "Settings lists Automatic first")
    }
}
