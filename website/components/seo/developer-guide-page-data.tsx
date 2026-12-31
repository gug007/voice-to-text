import { APP_REQUIREMENTS } from "@/lib/app-facts";
import { REPO_URL } from "@/lib/constants";
import { RECORDING_MB_PER_HOUR } from "@/lib/seo-meeting";

import type { SeoLandingConfig } from "./seo-landing";

// Every VoiceToText claim here was checked against the app source on 2026-11-29:
//   Meetings/MeetingRecorder.swift        SCStream setup, own audio excluded, per-source AVAudioConverter, mix, 3 s stall guard
//   Meetings/MeetingController.swift      permission order and error text, interruption salvage, sleep assertion
//   Meetings/MeetingInterruption.swift    SCStreamError codes mapped to reasons, 1 s salvage floor
//   Audio/StreamingWAVWriter.swift        16-bit mono WAV, header patched + synchronize() every 5 s, launch repair
//   Meetings/MeetingTranscriber.swift     chunked transcription, 200-character context, empty-chunk retry
//   Audio/AudioChunker.swift              600 s chunks, 720 s split threshold, 15 s silence search
// Apple API availability is from the macOS 27.2 SDK headers (SCStream.h, SCRecordingOutput.h, SCError.h,
// AudioHardwareTapping.h, CGWindow.h, AVAudioEngine.h) and the Apple pages listed in `sources`.

const FILE = (path: string) => `${REPO_URL}/blob/main/VoiceToText/VoiceToText/${path}`;
const RECORDER = FILE("Meetings/MeetingRecorder.swift");
const CONTROLLER = FILE("Meetings/MeetingController.swift");
const INTERRUPTION = FILE("Meetings/MeetingInterruption.swift");
const WAV_WRITER = FILE("Audio/StreamingWAVWriter.swift");
const TRANSCRIBER = FILE("Meetings/MeetingTranscriber.swift");

export const meetingRecordingSdkConfig: SeoLandingConfig = {
  path: "/macos-meeting-recording-sdk",
  title: "Meeting Recording SDK for macOS? Use ScreenCaptureKit",
  description:
    "You don’t need a third-party SDK to record meetings on a Mac. ScreenCaptureKit captures call audio and the mic. Swift from an open-source app.",
  breadcrumb: "Meeting recording SDK",
  eyebrow: "Developer guide",
  readingTime: "12 min",
  h1: "Looking for a meeting recording SDK for macOS? The Mac already ships one.",
  lead:
    "To capture a meeting on the Mac it runs on, you don’t need a third-party SDK. Apple’s ScreenCaptureKit records the audio other apps play and, on macOS 15 and later, the microphone in the same stream. This guide shows how VoiceToText, a free and open-source Mac app, uses it to record and transcribe calls, with excerpts from its Swift source.",
  heroPoints: [
    "Built into macOS",
    "System audio + microphone",
    "Real Swift from a shipping app",
    "Open source, MIT",
  ],
  summaryTitle: "The short answer",
  summary: (
    <>
      For recording a meeting on the local Mac, macOS has the pieces built in. ScreenCaptureKit captures system
      or per-app audio from macOS 13, and from macOS 15 it can also capture the microphone in the same
      stream. Core Audio process taps, from macOS 14.2, are a lower-level route to the audio other processes
      play, and <code>AVAudioEngine</code> records a microphone on any recent macOS. All of them are part of the
      OS, with no license fee or per-minute charge. What you write yourself is the rest: asking for two
      permissions, converting and mixing two sources, writing to disk as you go, surviving interruptions and
      handing the file to a speech model. VoiceToText does all of that in its own Swift code, excerpted
      below. A commercial SDK or meeting bot earns its price when you need recordings without a Mac in the
      loop, on other platforms, or with each participant on a separate track.
    </>
  ),
  atAGlance: {
    title: "The macOS capture APIs, at a glance.",
    caption:
      "Availability is from the macOS 27.2 SDK headers. Each API is part of macOS and costs nothing to use.",
    rowHeader: "API",
    columns: ["What it captures", "Needs", "Permission the user grants"],
    rows: [
      {
        label: "ScreenCaptureKit audio",
        cells: [
          "Audio played by apps on a display, filterable per app",
          "macOS 13.0 (capturesAudio)",
          "Screen Recording (Screen & System Audio Recording)",
        ],
      },
      {
        label: "ScreenCaptureKit microphone",
        cells: [
          "A microphone, delivered as a second output of the same stream",
          "macOS 15.0 (captureMicrophone)",
          "Microphone, plus Screen Recording for the stream itself",
        ],
      },
      {
        label: "Core Audio process tap",
        cells: [
          "The output of chosen processes, or all but chosen ones, as an input device",
          "macOS 14.2 (AudioHardwareCreateProcessTap)",
          "System audio recording, prompted on first use",
        ],
      },
      {
        label: "AVAudioEngine input",
        cells: ["A microphone, on its own", "macOS 10.10", "Microphone"],
      },
    ],
  },
  sections: [
    {
      id: "building-blocks",
      eyebrow: "What macOS ships",
      title: "Three Apple APIs cover meeting capture on a Mac.",
      intro:
        "A meeting on a Mac is two sounds: what the call app plays (the other people) and what the microphone hears (you). These are the system APIs that capture them, with the macOS version each one needs.",
      cards: [
        {
          title: "ScreenCaptureKit system audio (macOS 13)",
          body: (
            <>
              Set <code>SCStreamConfiguration.capturesAudio</code> and add an <code>.audio</code> output to an{" "}
              <code>SCStream</code>. Audio arrives as <code>CMSampleBuffer</code>s at the stream’s{" "}
              <code>sampleRate</code> and <code>channelCount</code> (48 kHz stereo by default). Apple’s WWDC22
              session notes that audio can only be filtered at the application level, so you can record one app
              but not one window.
            </>
          ),
        },
        {
          title: "ScreenCaptureKit microphone (macOS 15)",
          body: (
            <>
              <code>captureMicrophone</code> and <code>microphoneCaptureDeviceID</code> add the mic to the same
              stream as a separate <code>.microphone</code> output. Per the header, those buffers come in the
              microphone’s native format rather than the stream’s sample rate, so plan to convert them.
            </>
          ),
        },
        {
          title: "Core Audio process taps (macOS 14.2)",
          body: (
            <>
              <code>AudioHardwareCreateProcessTap</code> with a <code>CATapDescription</code> captures what chosen
              processes play. You add the tap to an aggregate device and read it like an input. It needs an{" "}
              <code>NSAudioCaptureUsageDescription</code> string, and the system asks the user the first time you
              record from it. No display or video settings are involved.
            </>
          ),
        },
        {
          title: "AVAudioEngine for the microphone",
          body: (
            <>
              Before macOS 15, ScreenCaptureKit has no microphone output, so you record the mic separately, for
              example from <code>AVAudioEngine</code>’s <code>inputNode</code> (macOS 10.10), and mix the two
              yourself. The rest of this guide applies the same way.
            </>
          ),
        },
      ],
      note: (
        <>
          If you want a finished movie file rather than raw buffers, macOS 15 added <code>SCRecordingOutput</code>,
          which writes the stream to disk itself (H.264 in MPEG-4 by default, per the header). VoiceToText doesn’t
          use it: speech models want 16 kHz mono, so it writes its own WAV in that format.
        </>
      ),
    },
    {
      id: "permissions",
      eyebrow: "Permissions",
      title: "Two permissions, asked in order, with a way back after a no.",
      paragraphs: [
        <>
          ScreenCaptureKit needs Screen Recording permission even when you only take audio. In current System
          Settings the list is called Screen & System Audio Recording, under Privacy & Security. The microphone is
          a separate permission, which needs an <code>NSMicrophoneUsageDescription</code> string in your
          Info.plist. Many users are surprised that an audio app asks to record the screen, so VoiceToText’s
          permission card says so directly: it captures other participants’ audio through Screen Recording, and
          records the screen itself only when the user chooses Screen + Audio.
        </>,
        <>
          VoiceToText checks both before every recording, microphone first. <code>CGPreflightScreenCaptureAccess()</code>{" "}
          reads the current state without prompting, so it is safe to poll from the UI.{" "}
          <code>CGRequestScreenCaptureAccess()</code> shows the system prompt once; per Apple’s header, a process the
          user already denied is not asked again, and the user has to turn access on in System Settings. That is
          why the app’s error text names the exact setting, and its Settings card has a button that opens that
          pane.
        </>,
      ],
      code: [
        {
          caption: "MeetingController.start(): both permissions before any capture (simplified)",
          language: "Swift",
          href: CONTROLLER,
          source: `
// Microphone: AVCaptureDevice.requestAccess(for: .audio) when undetermined.
guard await MicPermission.request() else {
    state = .error("Microphone access is required. Enable it in System Settings → Privacy & Security → Microphone.")
    return
}

// Screen Recording: CGPreflightScreenCaptureAccess() never prompts;
// CGRequestScreenCaptureAccess() prompts once, then only reports.
guard ScreenCapturePermission.isGranted || ScreenCapturePermission.request() else {
    state = .error("Screen Recording permission is required to capture other participants' audio. Enable VoiceToText in System Settings → Privacy & Security → Screen Recording, then try again.")
    return
}

try await recorder.start(outputURL: Self.makeWorkingURL())`,
        },
      ],
    },
    {
      id: "configure-stream",
      eyebrow: "Capture",
      title: "One ScreenCaptureKit stream carries both sources.",
      paragraphs: [
        <>
          On macOS 15 and later, a single <code>SCStream</code> delivers system audio and the microphone as two
          outputs. A content filter still needs a display, even for audio only, so VoiceToText takes the first
          display from <code>SCShareableContent</code> and keeps the video settings tiny (128 × 128 at one frame a
          second). This stream never registers a screen output; only the two audio outputs are consumed. When the
          user chooses Screen + Audio, a second stream films the chosen display or window, so a video that fails
          can’t take the audio down with it.
        </>,
        <>
          Two settings matter for meetings. <code>excludesCurrentProcessAudio</code> keeps the app’s own sound
          out of the recording; VoiceToText plays recordings back in its History, and without this a playback
          during a call would be recorded too. <code>microphoneCaptureDeviceID</code> picks the microphone: the app
          passes the one chosen in its Settings if it is connected, and <code>nil</code> (the system default)
          otherwise, so an unplugged USB mic never stops a meeting from starting.
        </>,
      ],
      code: [
        {
          caption: "MeetingRecorder.start(): one stream for system audio and the microphone (simplified)",
          language: "Swift",
          href: RECORDER,
          source: `
let content = try await SCShareableContent.current
guard let display = content.displays.first else {
    throw MeetingRecorderError.noDisplayAvailable
}
let filter = SCContentFilter(display: display, excludingWindows: [])

let config = SCStreamConfiguration()
config.capturesAudio = true
config.sampleRate = 16_000
config.channelCount = 1
config.excludesCurrentProcessAudio = true     // never record our own playback
config.width = 128                            // audio only: keep the unused
config.height = 128                           // video path tiny and slow
config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
config.captureMicrophone = true               // macOS 15+
config.microphoneCaptureDeviceID = pinnedMicrophoneUID  // nil = system default

let stream = SCStream(filter: filter, configuration: config, delegate: self)
try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: processingQueue)
try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: processingQueue)
try await stream.startCapture()`,
        },
      ],
      note: (
        <>
          To record a single app instead of everything the Mac plays, build the filter with{" "}
          <code>SCContentFilter(display:includingApplications:exceptingWindows:)</code> and the app’s{" "}
          <code>SCRunningApplication</code>. For a call in a browser that means the whole browser, every tab
          included. VoiceToText records all system audio so it works with any call app without setup.
        </>
      ),
    },
    {
      id: "convert-and-mix",
      eyebrow: "Mixing",
      title: "Convert each source to one format, then mix them.",
      paragraphs: [
        <>
          The two outputs don’t arrive in the same format: system audio follows the stream’s configuration, while
          the microphone arrives in the device’s native format. VoiceToText gives each source its own{" "}
          <code>AVAudioConverter</code> to 16 kHz mono Float32, and rebuilds a converter whenever its source format
          changes, which can happen when the audio route changes mid-call. All of this runs on one serial queue,
          the one passed to <code>addStreamOutput</code>, so the buffers need no locks.
        </>,
        <>
          Converted samples go into two queues. Whatever both queues hold is summed and clipped to the −1…1 range,
          then written. If the microphone delivers nothing for three seconds, its side is filled with silence, so
          the voices stay lined up if it comes back. If system audio stops while the microphone backs up that long, the microphone is
          written on its own. Neither can grow memory without limit or freeze the recording.
        </>,
        <>
          Two honest limits of this approach. Samples are paired by arrival order, not by presentation timestamp;
          for a speech transcript that has been good enough, but use the buffers’ timestamps if you need
          sample-accurate alignment. And a mono mix no longer knows who spoke. If you want “you” and “them” apart,
          keep the microphone and system audio as separate channels or files.
        </>,
      ],
      code: [
        {
          caption: "MeetingRecorder: the sample callback and the mix (simplified)",
          language: "Swift",
          href: RECORDER,
          source: `
func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
            of type: SCStreamOutputType) {
    guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
    switch type {
    case .audio:
        if let samples = convertToTarget(sampleBuffer, isMic: false) {
            systemQueue.append(contentsOf: samples)
            drainMix()
        }
    case .microphone:
        if let samples = convertToTarget(sampleBuffer, isMic: true) {
            micQueue.append(contentsOf: samples)
            drainMix()
        }
    default:
        break
    }
}

private func drainMix() {
    let paired = min(micQueue.count, systemQueue.count)
    guard paired > 0 else { return }  // plus the 3-second stall guard, in the file
    var mixed = [Float](repeating: 0, count: paired)
    for index in 0..<paired {
        mixed[index] = max(-1.0, min(1.0, micQueue[index] + systemQueue[index]))
    }
    micQueue.removeFirst(paired)
    systemQueue.removeFirst(paired)
    emit(mixed)  // to the WAV writer, the level meter and live listeners
}`,
        },
      ],
    },
    {
      id: "write-to-disk",
      eyebrow: "Storage",
      title: "Write to disk while recording, so a long call never sits in memory.",
      paragraphs: [
        <>
          VoiceToText streams the mix straight into a 16-bit mono WAV at 16 kHz, about {RECORDING_MB_PER_HOUR} MB an
          hour. The 44-byte header is written first with zero sizes and patched when the recording ends. Left at
          that, a crash or power cut would leave a file whose header says it is empty, so every five seconds the
          writer also patches the sizes and calls <code>synchronize()</code>, which makes the header and the samples
          it counts durable together.
        </>,
        <>
          Recordings are written to a temporary folder first. When the app opens, it looks there for anything
          a crash left behind, repairs the header from the file’s actual length and files it into History,
          marked as not yet transcribed. A failed write, usually a full disk, ends the recording through the same
          path as a stream error, rather than letting the clock run on over audio that is being dropped.
        </>,
      ],
      code: [
        {
          caption: "StreamingWAVWriter.append(_:) (simplified)",
          language: "Swift",
          href: WAV_WRITER,
          source: `
func append(_ samples: [Float]) {
    guard !finalized, !didFail, !samples.isEmpty else { return }
    do {
        try handle.write(contentsOf: WAVEncoder.int16LEData(from: samples))
        totalSamples += samples.count
        samplesSinceHeaderSync += samples.count
        // Every 5 seconds: make the header describe what's on disk, then flush,
        // so a crash or power cut costs seconds instead of the whole file.
        if samplesSinceHeaderSync >= sampleRate * 5 {
            samplesSinceHeaderSync = 0
            try patchSizes()
            try handle.seek(toOffset: UInt64(headerSize + totalSamples * bytesPerSample))
            try handle.synchronize()
        }
    } catch {
        failure = error  // the recorder sees this and stops the recording
    }
}`,
        },
      ],
    },
    {
      id: "interruptions",
      eyebrow: "Interruptions",
      title: "Expect the stream to stop without you, and keep what it caught.",
      paragraphs: [
        <>
          A stream can end on its own: the user stops sharing from the macOS menu bar, the display it was
          attached to disconnects, Screen Recording is turned off mid-call, or macOS stops the capture.
          ScreenCaptureKit reports each through <code>stream(_:didStopWithError:)</code> on your{" "}
          <code>SCStreamDelegate</code>, with an <code>SCStreamError</code> code. VoiceToText treats that like a
          press of Stop: it finalizes the file, saves anything longer than a second to History, starts transcribing it
          there, and opens its window with a card saying when and why the recording stopped, since the user is
          probably in another app and believes it is still recording.
        </>,
        <>
          Two smaller things keep long recordings alive. While a meeting records or transcribes, the app holds a{" "}
          <code>ProcessInfo</code> activity with <code>.idleSystemSleepDisabled</code>, so idle sleep can’t cut a
          call short. And the converter rebuild and stall guard above cover a microphone that changes format or
          stops delivering audio mid-call.
        </>,
      ],
      code: [
        {
          caption: "MeetingInterruption.reason(for:): what the user is told (excerpt)",
          language: "Swift",
          href: INTERRUPTION,
          source: `
let nsError = error as NSError
if nsError.domain == "com.apple.ScreenCaptureKit.SCStreamErrorDomain" {
    switch nsError.code {
    case -3817:  // SCStreamErrorUserStopped
        return "capture was stopped from the macOS screen-sharing indicator"
    case -3821:  // SCStreamErrorSystemStoppedStream (macOS 15+)
        return "macOS stopped the audio capture"
    case -3815, -3814:  // NoCaptureSource, NoDisplayList
        return "the display it was capturing from was disconnected"
    case -3801:  // SCStreamErrorUserDeclined
        return "Screen Recording permission was turned off"
    case -3804, -3805:  // the capture service's connection failed
        return "macOS's screen capture service stopped unexpectedly"
    default:
        break
    }
}
return trimmedDescription(of: error)`,
        },
      ],
    },
    {
      id: "transcription",
      eyebrow: "Transcription",
      title: "Hand the finished file to a speech model in chunks.",
      paragraphs: [
        <>
          VoiceToText transcribes after the recording stops, not while it runs. A recording longer than 12 minutes
          is read off disk in chunks of about 10 minutes, each cut at the quietest point within 15 seconds of the
          target, so cuts fall in pauses where it can. Only the current chunk and its search window are in memory,
          however long the meeting ran.
        </>,
        <>
          Each chunk after the first is given the last 200 characters of the previous chunk’s text as a context
          prompt, which keeps names and punctuation consistent across the cut on Whisper-style models. A chunk that
          comes back empty over speech is tried once more without the prompt; if it is still empty, the transcript
          says so with a marker like <code>[untranscribed 12:30–14:10]</code> instead of silently skipping ahead.
          Cloud engines that split long audio themselves, like the app’s OpenAI models, get the whole recording
          instead.
          The default model runs on the Mac, so audio leaves it only if the user picks a cloud model.
        </>,
      ],
      note: (
        <>
          The chunking loop is in{" "}
          <a href={TRANSCRIBER} target="_blank" rel="noopener noreferrer">
            MeetingTranscriber.swift
          </a>
          . It is written against the app’s own <code>TranscriptionEngine</code> protocol, which takes 16 kHz mono
          samples, so the capture side can feed any speech model you choose.
        </>
      ),
    },
    {
      id: "when-to-buy",
      eyebrow: "Build or buy",
      title: "When a commercial meeting SDK or bot service makes sense.",
      intro:
        "Local capture records what one Mac hears. Some products need more than that, and that is where paid meeting SDKs and recording bots come in. They differ, so check each vendor’s own documentation; these are the usual reasons teams choose one.",
      cards: [
        {
          title: "No Mac in the loop",
          body:
            "A bot joins the call from a server, so recordings happen even when nobody on your side has your app open. Local capture needs your app running on a participant’s Mac for the whole call.",
        },
        {
          title: "Every platform",
          body:
            "ScreenCaptureKit and Core Audio taps are Apple APIs. If the same feature has to work on Windows, Linux or the web, a cross-platform SDK or a bot saves you writing and maintaining a capture layer per platform.",
        },
        {
          title: "One track per participant",
          body:
            "Locally you get the call app’s audio as one mixed stream, plus your own microphone. Separating the remote speakers takes a diarization model. A service with access to the meeting platform may offer per-participant audio or speaker names.",
        },
        {
          title: "Hosted transcription and storage",
          body:
            "If you want transcripts, storage, retention and search handled for you, a hosted service bundles them. On the Mac you choose the model and where files live, which is more work and more control.",
        },
      ],
    },
    {
      id: "costs-and-limits",
      eyebrow: "Costs and limits",
      title: "What it costs, and what to plan for.",
      paragraphs: [
        <>
          <strong>Cost.</strong> ScreenCaptureKit, Core Audio and AVFAudio are part of macOS and its SDK, with no
          license fee and no per-minute charge for capture. Your running cost is transcription: nothing for a model
          on the Mac, or a cloud provider’s per-minute price if you send the audio out.
        </>,
        <>
          <strong>macOS version.</strong> System audio through ScreenCaptureKit needs macOS 13. The microphone in
          the same stream needs macOS 15, and Core Audio process taps need macOS 14.2. VoiceToText requires{" "}
          {APP_REQUIREMENTS.os}, so it uses ScreenCaptureKit for both sources with no fallback path. Its capture
          code is the same on Apple Silicon and Intel; only local transcription speed differs.
        </>,
        <>
          <strong>Prompts and policies.</strong> Users see two system prompts on first use, and a no can only be
          undone in System Settings. On a work Mac, the organization’s policy may decide whether these permissions
          can be granted at all, so test on a managed Mac if you sell to companies.
        </>,
        <>
          <strong>Consent.</strong> Local capture adds no participant and sends no notice to the other people on
          the call. Telling them is up to your users, and recording laws vary by place; some require everyone’s
          consent. Put that in your onboarding rather than leaving it to chance.
        </>,
      ],
    },
  ],
  faq: [
    {
      question: "Is there a free SDK for recording meetings on macOS?",
      answer:
        "Yes, in the sense that macOS includes one. ScreenCaptureKit captures the audio other apps play (macOS 13 and later) and the microphone (macOS 15 and later), and Core Audio process taps (macOS 14.2 and later) are another route to app audio. They ship with macOS and Xcode, with no license fee or usage charge. You write the permission handling, mixing, file writing and transcription yourself, or reuse an open-source implementation such as VoiceToText’s.",
    },
    {
      question: "Which macOS version do I need?",
      answer: `macOS 13 for system audio through ScreenCaptureKit, macOS 14.2 for Core Audio process taps, and macOS 15 to capture the microphone in the same ScreenCaptureKit stream. On macOS 13 and 14 you can record the microphone separately with AVAudioEngine and mix the two yourself. VoiceToText itself requires ${APP_REQUIREMENTS.os}.`,
    },
    {
      question: "Do I need Screen Recording permission just to record audio?",
      answer:
        "With ScreenCaptureKit, yes. Audio capture goes through the same consent as screen capture, which System Settings lists under Privacy & Security as Screen & System Audio Recording. The microphone needs its own Microphone permission. Core Audio process taps instead ask for system audio recording permission the first time you record from the tap, and need an NSAudioCaptureUsageDescription string in the app’s Info.plist.",
    },
    {
      question: "Can I capture audio from only one app, such as Zoom?",
      answer:
        "Yes. ScreenCaptureKit filters audio by application, so a content filter built with SCContentFilter(display:includingApplications:exceptingWindows:) and the app’s SCRunningApplication records only that app’s sound. It can’t filter audio to a single window or browser tab, so a call in a browser means recording the whole browser. A Core Audio process tap can likewise include only chosen processes.",
    },
    {
      question: "How do Mac apps record meetings without a bot?",
      answer:
        "They record on the Mac instead of joining the call. The app captures the audio the call app plays, which is the other participants, through ScreenCaptureKit or a Core Audio tap, captures the microphone for your side, and mixes or stores the two. Nothing is added to the meeting, so it works with any call app, but only while the app runs on a participant’s Mac.",
    },
    {
      question: "Does ScreenCaptureKit separate the speakers?",
      answer:
        "No. It gives you the apps’ audio as one stream and the microphone as another, so you can tell your side from everyone else’s if you keep them apart. Telling the remote speakers apart takes a diarization model. VoiceToText mixes both sources into one file and labels speakers only when you transcribe a recording again with an optional cloud model, which OpenAI closes on February 26, 2027.",
    },
    {
      question: "Can I reuse VoiceToText’s code?",
      answer:
        "Yes. VoiceToText is open source under the MIT license, so you can copy, modify and ship its capture, mixing and WAV-writing code in your own app, commercial or not, as long as you keep the copyright and license notice. The meeting code is in the Meetings and Audio folders of the GitHub repository.",
    },
  ],
  faqTitle: "Questions developers ask.",
  sources: [
    {
      label: "Apple Developer: ScreenCaptureKit",
      href: "https://developer.apple.com/documentation/screencapturekit",
      detail: "The framework reference for SCStream, SCStreamConfiguration, SCContentFilter and SCShareableContent.",
    },
    {
      label: "Apple Developer: Capturing screen content in macOS",
      href: "https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos",
      detail:
        "Apple’s sample app, which configures capturesAudio, excludesCurrentProcessAudio and captureMicrophone and adds .audio and .microphone outputs.",
    },
    {
      label: "Apple Developer: captureMicrophone",
      href: "https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/capturemicrophone",
      detail: "The stream property that adds the microphone to a ScreenCaptureKit stream, available from macOS 15.0.",
    },
    {
      label: "Apple Developer: excludesCurrentProcessAudio",
      href: "https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/excludescurrentprocessaudio",
      detail: "Leaves your own app’s audio out of the capture. Available from macOS 13.0.",
    },
    {
      label: "Apple WWDC22: Meet ScreenCaptureKit",
      href: "https://developer.apple.com/videos/play/wwdc2022/10156/",
      detail:
        "The introduction session. It states that audio capture can only be filtered at the application level and that consent is stored in the Screen Recording privacy setting.",
    },
    {
      label: "Apple Developer: Capturing system audio with Core Audio taps",
      href: "https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps",
      detail:
        "Sample code for process taps and aggregate devices, the NSAudioCaptureUsageDescription requirement and the first-use permission prompt.",
    },
    {
      label: "Apple Support: Control access to screen and system audio recording on Mac",
      href: "https://support.apple.com/guide/mac-help/control-access-screen-system-audio-recording-mchld6aa7d23/mac",
      detail: "What users see: System Settings → Privacy & Security → Screen & System Audio Recording.",
    },
    {
      label: "VoiceToText: MeetingRecorder.swift",
      href: RECORDER,
      detail: "The capture class: stream setup, own-audio exclusion, per-source conversion, the mix and the stall guard.",
    },
    {
      label: "VoiceToText: MeetingController.swift",
      href: CONTROLLER,
      detail: "Permission checks, start and stop, saving an interrupted recording, and the sleep assertion.",
    },
    {
      label: "VoiceToText: StreamingWAVWriter.swift",
      href: WAV_WRITER,
      detail: "The streaming WAV writer, with the five-second header sync and the launch-time header repair.",
    },
    {
      label: "VoiceToText: MeetingInterruption.swift",
      href: INTERRUPTION,
      detail: "How each SCStreamError code is explained to the user, and the one-second floor for saving.",
    },
    {
      label: "VoiceToText: MeetingTranscriber.swift",
      href: TRANSCRIBER,
      detail: "Chunked transcription of the finished file, with context carried across chunks.",
    },
  ],
  related: [
    {
      href: "/meeting-recording",
      title: "Record and transcribe meetings",
      description: "What the finished app does with these recordings: transcripts, speaker labels, summaries and History.",
    },
    {
      href: "/record-meetings-without-a-bot-mac",
      title: "Record calls without a bot",
      description: "The user’s side of local capture, app by app: Zoom, Google Meet, Teams and FaceTime.",
    },
    {
      href: "/free-meeting-recorder-mac",
      title: "Free meeting recorder for Mac",
      description: "What costs nothing, what can cost money, and who sends the bill.",
    },
  ],
  midCta: {
    title: "Rather not build it? The app does this for free.",
    body: "VoiceToText records your microphone and the call’s audio, then transcribes on your Mac. Free, open source, no account.",
  },
  ctaTitle: "Read the code, or just use the app.",
  ctaBody:
    "VoiceToText is free and open source under the MIT license. Download it to record and transcribe your calls, or open MeetingRecorder.swift and take what you need.",
  analyticsPlacement: "dev_meeting_sdk",
};
