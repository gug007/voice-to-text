import Foundation

struct MicrophoneCheckHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw MicrophoneCheckHarnessFailure(description: message)
    }
}

/// `LevelBars.overloadThreshold`, which the app passes in.
private let overload = 0.75
/// `AudioRecorder` emits a level at about 30 Hz.
private let tick: TimeInterval = 1.0 / 30

/// A 20 ms buffer at 16 kHz, as `AudioRecorder` measures it.
private func buffer(_ sample: (Int) -> Float) -> [Float] {
    (0..<320).map(sample)
}

/// Levels on the app's own scale, from audio rather than from made-up numbers.
private let silence = AudioLevel.perceptual(buffer { _ in 0 })
/// Room tone at about -60 dBFS: below `AudioLevel`'s noise gate.
private let roomTone = AudioLevel.perceptual(buffer { $0 % 2 == 0 ? 0.001 : -0.001 })
/// A voice at about -36 dBFS RMS: mid-meter.
private let voice = AudioLevel.perceptual(buffer { Float(0.0224 * sin(Double($0) * 2 * .pi * 220 / 16_000)) })
/// Full scale.
private let clipped = AudioLevel.perceptual(buffer { $0 % 2 == 0 ? 1 : -1 })

/// Feeds `level` for `seconds` from `start`; returns the time after the last.
@discardableResult
private func feed(
    _ meter: inout MicrophoneCheckMeter,
    _ level: Double,
    from start: TimeInterval,
    for seconds: TimeInterval
) -> (end: TimeInterval, verdicts: [MicrophoneCheckMeter.Verdict]) {
    var time = start
    var verdicts: [MicrophoneCheckMeter.Verdict] = []
    while time < start + seconds - tick / 2 {
        verdicts.append(meter.update(level: level, at: time))
        time += tick
    }
    return (time, verdicts)
}

private let builtIn = InputDevice(uid: "BuiltInMicrophoneDevice", name: "MacBook Pro Microphone", caption: "Built-in")
private let usb = InputDevice(uid: "AppleUSBAudioEngine:NB:NB-104:1:1", name: "NB-104", caption: "USB")
private let snapshot = InputDeviceSnapshot(devices: [builtIn, usb], defaultInputName: "MacBook Pro Microphone")

@main
struct MicrophoneCheckHarness {
    static func main() throws {
        try theLevelsComeFromTheAppsOwnScale()
        try aMutedInputSaysNoSignalAfterThreeSeconds()
        try roomToneAloneIsNoSignal()
        try anInputThatDeliversNothingStillSaysNoSignal()
        try aVoiceIsGoodAtOnce()
        try speakingAfterNoSignalTurnsItGood()
        try aPauseAfterSpeakingStaysGood()
        try sustainedClippingIsTooLoudAndRecovers()
        try aLoudSyllableIsNotTooLoud()
        try theStripIsTheHUDsSmoothedHistory()
        try theDeviceIsNamedAsCaptureResolvesIt()
        try theCaptionSaysWhatToDo()
        try theVerdictsReadAsSpecified()
        try aSilentStartShowsAfterFiveSeconds()
        try aTakeWithNoLevelsAtAllIsSilentToo()
        try aSoundEndsTheSilentStartForGood()
        try aTakeThatBeganWithASoundIsNeverSilent()
        try theNextTakeIsJudgedAfresh()
        print("Microphone check harness passed")
    }

    private static func theLevelsComeFromTheAppsOwnScale() throws {
        try expect(silence == 0, "digital silence is 0")
        try expect(roomTone == 0, "-60 dBFS is under the noise gate")
        try expect(voice > MicrophoneCheckMeter.signalFloor && voice < overload, "a voice sits mid-meter (\(voice))")
        try expect(clipped == 1, "full scale is the top of the meter")
    }

    private static func aMutedInputSaysNoSignalAfterThreeSeconds() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 100)
        let early = feed(&meter, silence, from: 100, for: 2.9)
        try expect(early.verdicts.allSatisfy { $0 == .listening }, "under three seconds of silence is still listening")
        let crossing = feed(&meter, silence, from: early.end, for: 0.2)
        try expect(meter.verdict == .noSignal, "three seconds of silence is no signal")
        let late = feed(&meter, silence, from: crossing.end, for: 7)
        try expect(late.verdicts.allSatisfy { $0 == .noSignal }, "and it stays no signal")
    }

    private static func roomToneAloneIsNoSignal() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 0)
        feed(&meter, roomTone, from: 0, for: 4)
        try expect(meter.verdict == .noSignal, "room tone under the gate does not count as signal")
    }

    private static func anInputThatDeliversNothingStillSaysNoSignal() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 50)
        try expect(meter.advance(to: 52) == .listening, "two seconds without a buffer is still listening")
        try expect(meter.advance(to: 53) == .noSignal, "three seconds without a buffer is no signal")
    }

    private static func aVoiceIsGoodAtOnce() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 0)
        try expect(meter.update(level: voice, at: 0) == .good, "the first voiced buffer is enough")
    }

    private static func speakingAfterNoSignalTurnsItGood() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 0)
        let quiet = feed(&meter, silence, from: 0, for: 4)
        try expect(meter.verdict == .noSignal, "silent first")
        feed(&meter, voice, from: quiet.end, for: 0.1)
        try expect(meter.verdict == .good, "then a voice")
    }

    private static func aPauseAfterSpeakingStaysGood() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 0)
        let spoken = feed(&meter, voice, from: 0, for: 2)
        let pause = feed(&meter, silence, from: spoken.end, for: 6)
        try expect(pause.verdicts.allSatisfy { $0 == .good }, "stopping talking is not the microphone failing")
        try expect(meter.advance(to: pause.end + 5) == .good, "nor is the clock running on")
    }

    private static func sustainedClippingIsTooLoudAndRecovers() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 0)
        let loud = feed(&meter, clipped, from: 0, for: 0.8)
        try expect(!loud.verdicts.contains(.tooLoud), "under a second of clipping is not yet too loud")
        let more = feed(&meter, clipped, from: loud.end, for: 0.6)
        try expect(meter.verdict == .tooLoud, "over a second of clipping is too loud")
        let calmer = feed(&meter, voice, from: more.end, for: 1.5)
        try expect(calmer.verdicts.allSatisfy { $0 == .tooLoud }, "the warning holds through a short clean stretch")
        feed(&meter, voice, from: calmer.end, for: 1)
        try expect(meter.verdict == .good, "and clears after the detector's clean time")
    }

    private static func aLoudSyllableIsNotTooLoud() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 0)
        var run = feed(&meter, voice, from: 0, for: 1)
        run = feed(&meter, clipped, from: run.end, for: 0.25)
        run = feed(&meter, voice, from: run.end, for: 2)
        try expect(!run.verdicts.contains(.tooLoud), "a quarter second of clipping says nothing")
        try expect(meter.verdict == .good, "the level is good")
    }

    private static func theStripIsTheHUDsSmoothedHistory() throws {
        var meter = MicrophoneCheckMeter(overloadThreshold: overload, startedAt: 0)
        try expect(meter.history.count == 140 && meter.history.allSatisfy { $0 == 0 }, "starts flat at the HUD's length")
        meter.update(level: 1, at: 0)
        try expect(abs(meter.level - 0.4) < 1e-9, "smoothed as the HUD smooths: 0.6 old + 0.4 new")
        meter.update(level: 1, at: tick)
        try expect(abs(meter.level - 0.64) < 1e-9, "and again")
        try expect(meter.history.count == 140, "the strip keeps its length")
        try expect(meter.history.suffix(2) == [0.4, meter.level], "newest last")
    }

    private static func theDeviceIsNamedAsCaptureResolvesIt() throws {
        try expect(
            MicrophoneCheckMeter.deviceName(storedUID: nil, lastKnownName: nil, snapshot: snapshot) == "MacBook Pro Microphone",
            "nothing pinned names the system default"
        )
        try expect(
            MicrophoneCheckMeter.deviceName(storedUID: usb.uid, lastKnownName: "NB-104", snapshot: snapshot) == "NB-104",
            "a connected pin names itself"
        )
        try expect(
            MicrophoneCheckMeter.deviceName(storedUID: "gone", lastKnownName: "AirPods", snapshot: snapshot) == "MacBook Pro Microphone",
            "an unplugged pin records from the default, so the default is named"
        )
        try expect(
            MicrophoneCheckMeter.deviceName(storedUID: nil, lastKnownName: nil, snapshot: nil) == nil,
            "nothing is claimed before the first enumeration"
        )
        let unnamed = InputDevice(uid: "x", name: "  ", caption: nil)
        try expect(
            MicrophoneCheckMeter.deviceName(
                storedUID: "x",
                lastKnownName: nil,
                snapshot: InputDeviceSnapshot(devices: [unnamed], defaultInputName: nil)
            ) == MicrophoneMenu.unnamedDeviceTitle,
            "a nameless pin gets the picker's placeholder"
        )
    }

    private static func theCaptionSaysWhatToDo() throws {
        try expect(
            MicrophoneCheckMeter.caption(deviceName: "MacBook Pro Microphone", verdict: .good, isRunning: true)
                == "MacBook Pro Microphone · stops after 10 seconds",
            "running: the device and when it ends"
        )
        try expect(
            MicrophoneCheckMeter.caption(deviceName: nil, verdict: .listening, isRunning: true) == "Stops after 10 seconds",
            "no name yet: the sentence still starts with a capital"
        )
        try expect(
            MicrophoneCheckMeter.caption(deviceName: "NB-104", verdict: .noSignal, isRunning: true)
                == "NB-104 · nothing heard — check it isn't muted, or choose another microphone",
            "no signal says what to check"
        )
        try expect(
            MicrophoneCheckMeter.caption(deviceName: "NB-104", verdict: .tooLoud, isRunning: false)
                == "NB-104 · move back a little, or turn its input level down",
            "too loud says what to change, after the check too"
        )
        try expect(
            MicrophoneCheckMeter.caption(deviceName: "NB-104", verdict: .good, isRunning: false) == "NB-104",
            "a finished good check just names the device"
        )
        try expect(
            MicrophoneCheckMeter.caption(deviceName: nil, verdict: .good, isRunning: false) == nil,
            "and with no name there is no line"
        )
    }

    private static func theVerdictsReadAsSpecified() throws {
        try expect(MicrophoneCheckMeter.Verdict.good.title == "Level good", "Level good")
        try expect(MicrophoneCheckMeter.Verdict.tooLoud.title == "Too loud", "Too loud")
        try expect(MicrophoneCheckMeter.Verdict.noSignal.title == "No signal", "No signal")
    }

    // MARK: - A dictation take's silent start

    /// Feeds levels smoothed as the card's meter smooths them; returns what
    /// was said last.
    private static func feedTake(
        _ silence: inout SilentStartDetector,
        _ level: Double,
        from start: TimeInterval,
        for seconds: TimeInterval
    ) -> Bool {
        var smoothed = 0.0
        var time = start
        var isSilent = silence.isSilent
        while time < start + seconds - tick / 2 {
            smoothed = AudioLevel.smoothed(previous: smoothed, raw: level)
            isSilent = silence.update(level: smoothed, at: time)
            time += tick
        }
        return isSilent
    }

    private static func aSilentStartShowsAfterFiveSeconds() throws {
        for level in [silence, roomTone] {
            var take = SilentStartDetector()
            take.begin(at: 100)
            try expect(!feedTake(&take, level, from: 100, for: 4.9), "someone may still be thinking")
            try expect(feedTake(&take, level, from: 104.9, for: 0.3), "five seconds of nothing is said")
        }
    }

    private static func aTakeWithNoLevelsAtAllIsSilentToo() throws {
        var take = SilentStartDetector()
        try expect(!take.advance(to: 500), "nothing is judged before a take begins")
        take.begin(at: 500)
        try expect(!take.advance(to: 504.75), "not yet")
        try expect(take.advance(to: 505), "the clock alone finds it")
    }

    private static func aSoundEndsTheSilentStartForGood() throws {
        var take = SilentStartDetector()
        take.begin(at: 0)
        try expect(feedTake(&take, silence, from: 0, for: 6), "silent")
        try expect(!feedTake(&take, voice, from: 6, for: 0.5), "the first sound clears it")
        try expect(!feedTake(&take, silence, from: 6.5, for: 60), "a pause doesn't bring it back")
        try expect(!take.advance(to: 200), "nor does the clock")
    }

    private static func aTakeThatBeganWithASoundIsNeverSilent() throws {
        var take = SilentStartDetector()
        take.begin(at: 0)
        try expect(!feedTake(&take, voice, from: 0, for: 0.5), "heard")
        try expect(!feedTake(&take, silence, from: 0.5, for: 30), "a long pause is a pause")
    }

    private static func theNextTakeIsJudgedAfresh() throws {
        var take = SilentStartDetector()
        take.begin(at: 0)
        _ = feedTake(&take, voice, from: 0, for: 1)
        take.begin(at: 50)
        try expect(!take.isSilent, "it starts clean")
        try expect(feedTake(&take, silence, from: 50, for: 6), "and is listened for again")
    }
}
