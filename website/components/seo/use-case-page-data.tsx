import Link from "next/link";

import { APP_LABELS, CLOUD_PROVIDERS_OR, SPEAKER_MODEL } from "@/lib/app-facts";

import type { SeoLandingConfig } from "./seo-landing";

export const offlineSpeechToTextConfig: SeoLandingConfig = {
  path: "/offline-speech-to-text-mac",
  title: "Offline Speech to Text on Mac: Free Local Transcription",
  description:
    "Free offline speech to text and local transcription on a Mac: what stays on the Mac, setup, which model to pick, and where cloud begins.",
  breadcrumb: "Offline speech to text for Mac",
  eyebrow: "Privacy guide",
  readingTime: "6 min",
  h1: "Offline speech to text on Mac, without sending your recordings away.",
  lead:
    "VoiceToText downloads a speech model to your Mac once and transcribes locally after that. With the default Parakeet model, you can dictate into any app, transcribe files and record meetings with the network off, and without uploading the audio anywhere.",
  heroPoints: [
    "Local model by default",
    "No app account",
    "Source on GitHub",
    "macOS 15+ · Apple Silicon or Intel",
  ],
  summaryTitle: "The short answer",
  summary: (
    <>
      With Parakeet, the default model, transcription runs on your Mac and works with Wi-Fi off. The app
      download, the first model download and the update check need the internet. Whisper models also
      transcribe on your Mac and work with Wi-Fi off once downloaded. Audio
      goes to a cloud provider only if you choose a cloud model from {CLOUD_PROVIDERS_OR}. Transcript text goes to
      OpenAI, on your own key, only if you use an AI feature, such as an AI action, a summary or Ask History. If
      you turn on Control from iPhone, which is off by default, your own iPhone can also read and play this Mac’s
      conversations through Tailscale.
    </>
  ),
  sections: [
    {
      id: "what-offline-means",
      eyebrow: "Define the boundary",
      title: "“Offline” should describe the audio path, not make a blanket network claim.",
      intro:
        "A useful privacy answer names every point where the network can appear. That makes it possible to choose the right workflow instead of relying on a vague badge.",
      paragraphs: [
        <>
          In local mode, microphone or file audio is processed by a downloaded model on the Mac. The
          transcript is produced on-device, and there is nothing to upload it to: VoiceToText has no account,
          no first-party server and no analytics in the app.
        </>,
        <>
          With a local model, no API keys and Control from iPhone off, the app makes two kinds of connection. It fetches models from
          Hugging Face, and it checks GitHub Releases for a new version at launch and every 24 hours. An update
          installs only when you choose to install it. Neither connection carries your audio or your
          transcripts.
        </>,
        <>
          <strong>Any local model works on a fully offline Mac.</strong> Parakeet, the default, works with the
          network off after its one-time download, and so do the Whisper models: an installed model loads from
          disk, and the app contacts Hugging Face only to download one.
        </>,
        <>
          Every cloud feature is opt-in and tied to a key you paste in. A cloud transcription model ({CLOUD_PROVIDERS_OR})
          sends the audio to that provider, whether you use it for dictation, a meeting, a
          file import or a “{APP_LABELS.transcribeAgain}” pass in History. AI actions in the review panel and AI
          summaries, action items or custom results on a recording send transcript text to OpenAI; Ask History
          sends your question and a few short excerpts. Adding a key also sends one
          verification request to that provider.
        </>,
      ],
      note: (
        <>
          Practical test: once Parakeet has downloaded, quit and reopen VoiceToText with Wi-Fi off, make a
          short dictation, and confirm that transcription still completes. You can also read the public source
          or watch outbound connections with a network monitor.
        </>
      ),
    },
    {
      id: "setup",
      eyebrow: "Set it up",
      title: "A local dictation workflow in four deliberate steps.",
      cards: [
        {
          title: "Install the signed app",
          body:
            "Download the DMG from GitHub Releases, move VoiceToText to Applications, and open it. Current builds require macOS 15 or later on an Apple Silicon or Intel Mac.",
        },
        {
          title: "Let the default model download",
          body:
            "Parakeet TDT v3, the default, starts downloading from Hugging Face on first launch. This is the one step that needs the internet. It covers English and 24 other European languages, detected automatically. The local Whisper sizes are an alternative that covers 99 languages; each also downloads once and then works offline.",
        },
        {
          title: "Grant only the needed permissions",
          body:
            "Microphone captures speech. Accessibility is needed to start a recording and to paste at the cursor. Recording a meeting also needs Screen Recording, which is how macOS hands apps the system audio. The screen itself is recorded only if you choose Screen + Audio.",
        },
        {
          title: "Run the three-check local test",
          body: (
            <>
              Before sensitive work, check three things. In Settings → Models, a local model is selected.
              In Settings → Conversations, the Transcription model is “Same as dictation” or another
              local model, because it controls meetings and file imports separately. When you transcribe a
              recording again, pick a local model from the “{APP_LABELS.transcribeAgain}” menu. For a strictly local session,
              also skip AI actions, AI summaries and Ask History.
            </>
          ),
        },
      ],
    },
    {
      id: "workflows",
      eyebrow: "Use it beyond a memo",
      title: "One local engine can serve short dictation, files, and long conversations.",
      topics: [
        {
          title: "Dictation",
          body: (
            <>
              For everyday writing, put the cursor in Mail, Notes, a browser, chat, or a code editor. Press the
              global shortcut (⌥Space by default), speak, stop, review, and paste. The review step is useful when
              names, numbers or commands must be exact. You can turn review off to paste the moment you stop.
            </>
          ),
        },
        {
          title: "Audio and video files",
          body: (
            <>
              Drop one file onto Conversations or choose {APP_LABELS.transcribeFile}. Any format macOS can read works,
              such as MP3, M4A, WAV, AIFF, FLAC, MP4 or MOV. MKV, WebM and AVI don’t open. VoiceToText extracts the
              audio, transcribes it with the Conversations transcription model (local by default), and saves the
              transcript in History with an audio-only copy. The original file stays where it was, and History
              doesn’t keep the video. This suits confidential interviews or research recordings better than a browser
              uploader when policy forbids sending recordings to a third party.
            </>
          ),
        },
        {
          title: "Meetings",
          body: (
            <>
              VoiceToText records your microphone and the Mac’s system audio together, with no bot joining the call;
              see <Link href="/meeting-recording">how meeting recording works</Link>. Local models don’t label
              speakers. Speaker labels need a cloud model, {SPEAKER_MODEL.name}, which is not an offline option. Local
              transcription keeps the recording on the machine, but consent obligations don’t go away: recording laws
              and workplace rules vary, so tell participants and follow the rules that apply to the call.
            </>
          ),
        },
      ],
    },
    {
      id: "limits",
      eyebrow: "Know the tradeoffs",
      title: "Local processing gives control, but it is not automatically the best result for every recording.",
      cards: [
        {
          title: "Hardware matters",
          body:
            "Larger Whisper models use more storage, memory and processing time. A smaller model, or Parakeet, can feel better for rapid dictation on a Mac with less memory.",
        },
        {
          title: "Audio quality still matters",
          body:
            "Distance from the microphone, overlapping speakers, room noise and domain-specific names all change the transcript. Check important output against the recording, which History keeps.",
        },
        {
          title: "Languages depend on the model",
          body: (
            <>
              On the Mac, Parakeet covers 25 European languages automatically, and the local Whisper models
              cover 99, with accuracy that varies by language. Whisper detects the language too, or you can
              set it in {APP_LABELS.languageSetting}. Cloud models also detect the language (OpenAI covers 99+, Groq’s hosted Whisper 99 and ElevenLabs 90+), but
              they are not offline. The{" "}
              <Link href="/whisper-vs-parakeet-mac">Whisper vs. Parakeet guide</Link> compares
              the local models.
            </>
          ),
        },
        {
          title: "Local is not anonymous",
          body:
            "By default VoiceToText saves every dictation’s audio and transcript in History (~/Library/Application Support/VoiceToText/History). To stop saving dictations, turn off Save New Dictations in History’s ⋯ menu; one that fails to transcribe is still kept, so you can try again. Conversations and imports are always saved. History keeps the audio of your newest 200 dictations and the text of up to 1,000 older ones; favorites, conversations and recordings with a summary or action items stay until you delete them. Protect your user account, turn on FileVault, and delete sensitive recordings you no longer need.",
        },
      ],
      note: (
        <>
          Weighing local-first apps against cloud dictation services? The{" "}
          <Link href="/compare">comparison hub</Link> sorts the Mac dictation apps by where they process
          your audio.
        </>
      ),
    },
  ],
  comparison: {
    caption: "The choices available inside VoiceToText; no universal accuracy claim is implied.",
    columns: ["Local model", "Optional cloud model"],
    rows: [
      {
        label: "Audio processing",
        cells: ["Runs on the Mac after a one-time model download.", `Runs at ${CLOUD_PROVIDERS_OR}, sent directly from your Mac.`],
      },
      {
        label: "Internet during transcription",
        cells: ["Not required.", "Required."],
      },
      {
        label: "Provider account",
        cells: ["No account or API key required.", "Your own provider API key, billed by the provider per hour of audio."],
      },
      {
        label: "Languages",
        cells: [
          "Parakeet: 25 European languages, automatic. Local Whisper: 99 languages, automatic.",
          "OpenAI 99+, Groq 99 or ElevenLabs 90+, detected automatically.",
        ],
      },
      {
        label: "Best fit",
        cells: [
          "Private or offline work, predictable control, and no usage billing.",
          "Words appearing live as you speak (in the Large recording HUD), speaker labels, or a hard recording you choose to send.",
        ],
      },
      {
        label: "AI actions and insights",
        cells: [
          "Optional either way: they send transcript text, not audio, to OpenAI on your key.",
          "Same: transcript text to OpenAI, on your key.",
        ],
      },
      {
        label: "What to verify",
        cells: [
          "The dictation model, the Conversations transcription model, History saving, and quality on your audio.",
          "Provider terms, retention controls, cost, and whether the audio is allowed to leave the device.",
        ],
      },
    ],
    note:
      "“Local” describes where transcription runs. It does not replace consent, retention, access-control or backup decisions.",
  },
  faq: [
    {
      question: "Does VoiceToText work with no internet connection?",
      answer:
        "Yes, with a local model, Parakeet (the default) or Whisper, once it has downloaded: dictation, meeting recording and file transcription then work with the network off. Cloud models, AI actions and AI insights need the internet.",
    },
    {
      question: "What does VoiceToText connect to when it runs locally?",
      answer:
        "With local models, no API keys and Control from iPhone off (the default), it downloads models from Hugging Face and checks GitHub Releases for updates at launch and every 24 hours. Updates install only when you confirm. The app has no account, analytics or first-party server.",
    },
    {
      question: "Are my dictations saved on the Mac?",
      answer:
        "Yes, by default. Each dictation's audio and transcript is saved in History on your Mac. Turn off Save New Dictations in History's ⋯ menu to stop saving them, except one that fails to transcribe. Conversations and imported files are always saved. History keeps the audio of your newest 200 dictations and the text of up to 1,000 older ones; favorites, conversations and recordings with a summary or action items are never removed automatically.",
    },
    {
      question: "Which languages work offline?",
      answer:
        `Parakeet TDT v3, the default, covers 25 European languages, detects them automatically and works fully offline. The local Whisper models cover 99 languages, also detected automatically and fully offline. Cloud models from ${CLOUD_PROVIDERS_OR} cover 90 to 99+, but they send the audio to that provider.`,
    },
    {
      question: "Can I record meetings offline?",
      answer:
        `Yes, with a local model. Conversations records your microphone and system audio and transcribes the recording on the Mac when you stop, using a local model. Speaker labels are the exception: they need a cloud model, ${SPEAKER_MODEL.name}, which sends the recording to ElevenLabs.`,
    },
  ],
  sources: [
    {
      label: "VoiceToText source repository",
      href: "https://github.com/gug007/voice-to-text",
      detail:
        "The public Swift source, installation notes, feature list and issue history for the app described on this page.",
    },
    {
      label: "VoiceToText releases",
      href: "https://github.com/gug007/voice-to-text/releases",
      detail:
        "Signed release downloads and version history. Review the current release notes before installing.",
    },
    {
      label: "NVIDIA Parakeet TDT 0.6B v3 model card",
      href: "https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3",
      detail:
        "NVIDIA’s documentation for the default local model, including its 25 supported languages and automatic language detection.",
    },
    {
      label: "OpenAI Whisper model card",
      href: "https://github.com/openai/whisper/blob/main/model-card.md",
      detail:
        "Primary documentation for Whisper’s model family, intended uses, and limitations such as uneven performance and possible hallucinations.",
    },
  ],
  related: [
    {
      href: "/whisper-vs-parakeet-mac",
      title: "Whisper vs. Parakeet on Mac",
      description: "Benchmark figures, languages and download sizes for the local models.",
    },
    {
      href: "/meeting-recording",
      title: "Record and transcribe meetings",
      description: "Capture microphone and system audio without adding a bot to the call.",
    },
    {
      href: "/compare",
      title: "Compare Mac dictation apps",
      description: "Every VoiceToText comparison in one place, including local-first and cloud products.",
    },
  ],
  ctaTitle: "Try a complete dictation with Wi-Fi off.",
  ctaBody:
    "Let the default Parakeet model download once, disconnect, and test the whole record–transcribe–review–paste loop on your own Mac.",
  analyticsPlacement: "offline_speech",
};

export const codingVoiceToTextConfig: SeoLandingConfig = {
  path: "/voice-to-text-for-coding",
  title: "Voice Coding on Mac: Voice to Text for Cursor & VS Code",
  description:
    "Dictate prompts, bug reports and review notes into Cursor, VS Code and terminals with a free, open-source Mac app, transcribed on-device by default.",
  breadcrumb: "Voice to text for coding",
  eyebrow: "Developer workflow",
  readingTime: "6 min",
  h1: "Voice to text for coding: talk through intent, keep your hands on the hard parts.",
  lead:
    "Dictation is strongest for prompts, plans, bug reports, comments and review notes, not for spelling out every brace. VoiceToText pastes your reviewed speech into whatever coding tool has the cursor.",
  heroPoints: [
    "Cursor & VS Code",
    "Terminals & chat",
    "Local transcription",
    "Review before paste",
  ],
  summaryTitle: "Use voice for the semantic layer",
  summary: (
    <>
      Speak the outcome, constraints, evidence and acceptance criteria; type exact symbols and identifiers.
      That split avoids the most frustrating part of code dictation and makes long AI-agent prompts,
      pull-request notes and debugging narratives much quicker to capture. Dictate a long prompt in several
      passes with ⌘R, and if you want it restructured, the optional Improve prompt action does that on your
      own OpenAI key.
    </>
  ),
  sections: [
    {
      id: "cursor-vs-code",
      eyebrow: "Cursor and VS Code",
      title: "How dictation works in Cursor, VS Code and the terminal.",
      intro: (
        <>
          VoiceToText is a Mac app, not an editor extension, so there is nothing to install in Cursor or VS
          Code. It types by pasting: when you confirm the text, it puts it on the clipboard, sends ⌘V to the
          app you were in, and restores your previous clipboard about a quarter of a second later.
        </>
      ),
      cards: [
        {
          title: "In Cursor",
          body:
            "Click into the chat input, or the line in the editor where the text belongs. Press ⌥Space, speak the prompt, check it in the review panel, and press Return. The text lands in the field that had focus, and you send the prompt yourself.",
        },
        {
          title: "In VS Code",
          body:
            "The same steps work in the editor, a comment, a chat panel, the commit message box, or the integrated terminal: whatever has the caret receives the paste. Dictated code comments read best when you type the comment marker first and dictate the sentence after it.",
        },
        {
          title: "In the terminal",
          body:
            "The only key VoiceToText sends is ⌘V. It never presses Return, so a dictated command or agent prompt waits at the prompt until you read it and run it yourself.",
        },
        {
          title: "In lpm",
          body: (
            <>
              <a href="https://lpm.cx" target="_blank" rel="noopener">
                lpm
              </a>
              , a free, open-source app that runs Claude Code and Codex next to a project’s dev servers, records
              through VoiceToText. Click the mic in its prompt box or press ⌥⌘V: lpm shows its own recorder, and
              the transcript goes into the prompt or the terminal you were typing in, using the model you picked
              in VoiceToText.
            </>
          ),
        },
        {
          title: "The editor keeps focus while you review",
          body:
            "The review panel floats over the editor without taking it out of the front, so the paste goes back where you started. If you switch apps before confirming, the text pastes into the one you are in now. If it can’t paste, for example because the app has quit, the text stays on your clipboard to paste by hand.",
        },
        {
          title: "The editors’ own voice input",
          body:
            "Both editors now have voice input of their own, aimed mostly at their AI chat. With AI features on, VS Code dictates into the editor with ⌥⌘V and into a chat prompt with ⌘I, on your device by default in the desktop app; on an Intel Mac it offers its Speech extension instead, which is documented for voice chat. Cursor dictates into its chat input with ⌘⇧Space and has a realtime voice chat with agents. VoiceToText is for one shortcut across every app, the terminal, browser and Slack included, with a review step and your choice of model.",
        },
      ],
      note: (
        <>
          The first time, macOS asks for Microphone access, and VoiceToText needs Accessibility permission to
          send ⌘V. The <Link href="/how-to-use-voice-to-text-on-mac">setup guide</Link> walks through both.
        </>
      ),
    },
    {
      id: "best-tasks",
      eyebrow: "Start with high-leverage text",
      title: "The best coding dictation is usually prose that controls code.",
      intro:
        "A transcript does not have to be source code to move a software task forward. Modern coding work contains a large amount of natural-language context.",
      cards: [
        {
          title: "Agent and chat prompts",
          body:
            "Describe the change, files in scope, constraints, edge cases, and how to verify it. A complete spoken brief is more useful than a terse one-line request.",
        },
        {
          title: "Bug reproduction",
          body:
            "Narrate what you did, what you expected, what actually happened, and the exact environment while the failure is still visible.",
        },
        {
          title: "Comments and documentation",
          body:
            "Explain why a decision exists, summarize a public API, or capture migration guidance, then edit the transcript for identifiers and precision.",
        },
        {
          title: "Review and handoff notes",
          body:
            "Dictate PR feedback, test findings, stand-up notes, and a session handoff without switching away from the diff, terminal, or issue form.",
        },
      ],
    },
    {
      id: "prompt-pattern",
      eyebrow: "A repeatable pattern",
      title: "Speak prompts in five passes, then review once.",
      steps: [
        { title: "Goal", body: "Say what should change: “Add keyboard navigation to the command menu.”" },
        {
          title: "Context",
          body: "The framework, the component, the current behavior, and the files you already inspected.",
        },
        {
          title: "Limits",
          body: "Preserve public APIs, avoid a new dependency, or keep the feature accessible without JavaScript.",
        },
        {
          title: "Edge cases and checks",
          body: "Empty states, focus restoration, reduced motion, error handling, and the commands or tests that should pass.",
        },
        {
          title: "What you want back",
          body: "An implementation, a diagnosis only, or a short plan before any edits.",
        },
      ],
      paragraphs: [
        <>
          You don’t have to say it in one breath. Stop after a pass, and in the review panel press ⌘R
          (Resume) to record the next pass. It is inserted at the caret, so you can also click into the
          middle of the draft and add a missed constraint there. If a resumed take fails, the earlier text
          comes back.
        </>,
        <>
          Before pasting, correct paths, function names, issue numbers and negations. Those few tokens often
          carry more technical meaning than the rest of the prompt, and a speech model can’t guess a
          project-specific spelling it has never seen.
        </>,
      ],
      note: (
        <>
          Optional: turn on <strong>Improve prompt</strong> in Settings → Actions and add an OpenAI key. In
          the review panel, press its ⌘1–⌘9 shortcut and the transcript is rewritten as a structured prompt:
          goal first, numbered steps, identifiers in written form (<code>user_id</code>, camelCase), and every
          “do not / must / keep” constraint preserved. Undo steps back if you prefer your own wording. It
          sends the transcript text to OpenAI (gpt-5.5) and bills your key, so skip it for anything that must
          stay on the Mac.
        </>
      ),
    },
    {
      id: "workflow",
      eyebrow: "Keep it in the active tool",
      title: "Use the same shortcut in an editor, terminal, browser, or native app.",
      cards: [
        {
          title: "Place the cursor deliberately",
          body:
            "Click the exact chat box, issue field, comment or document location that should receive the text. VoiceToText pastes into the field that has focus, in any app where ⌘V pastes text.",
        },
        {
          title: "Speak naturally, without dictation commands",
          body: (
            <>
              Press ⌥Space (the default), speak in full sentences, and let the model punctuate. VoiceToText
              has no voice commands: saying “comma” or “new line” types the word, unless you run the optional
              Clean transcript or Fix grammar action. Built-in cleanup adds no space after a dot, so{" "}
              <code>package.json</code> stays as the model wrote it.
            </>
          ),
        },
        {
          title: "Review technical tokens",
          body:
            "Check filenames, package names, flags, commands, URLs, versions, and words such as “not.” Edit them before they can steer an agent or a shell in the wrong direction.",
        },
        {
          title: "Paste, then type the syntax",
          body:
            "Press Return (or the dictation shortcut) to paste, and Shift+Return for a new line inside the panel. Add code fences, backticks, operators and exact snippets with the keyboard, or let the coding tool write the code from your prose.",
        },
        {
          title: "Trigger it from your tools",
          body: (
            <>
              VoiceToText answers a URL scheme: <code>open -g voicetotext://toggle</code> starts or stops
              dictation, and <code>start</code>, <code>stop</code> and <code>cancel</code> work the same way.
              Bind it to a Raycast script, a Shortcuts action or a Stream Deck key. The <code>-g</code> flag
              keeps your editor in front, so the text lands there.
            </>
          ),
        },
        {
          title: "Pick the model for the repo",
          body: (
            <>
              For private code, stay on a local model: Parakeet or Whisper. Local Whisper covers 99 languages;
              Parakeet handles English and 24 other European languages. The{" "}
              <Link href="/whisper-vs-parakeet-mac">Whisper vs. Parakeet comparison</Link> has the benchmark
              numbers.
            </>
          ),
        },
      ],
    },
    {
      id: "safety",
      eyebrow: "Accuracy and safety",
      title: "Treat a transcript as draft input, especially near a shell.",
      paragraphs: [
        <>
          Don’t paste a dictated shell command and run it straight away. A single missing “not,” changed
          path or invented flag can turn a harmless request into a destructive one. Keep review on, paste
          into an editor or prompt box first, and read the final command before it runs.
        </>,
        <>
          Voice is also a poor way to enter secrets. Never dictate API keys, passwords, recovery codes or
          private tokens. Use a password manager or another secure input that keeps the secret out of a
          transcript and out of History.
        </>,
        <>
          For private repositories, choose a local model so the recording is transcribed on the Mac; the{" "}
          <Link href="/offline-speech-to-text-mac">offline guide</Link> lists the three settings to check.
          Remember that the destination can still be in the cloud: pasting a private prompt into a hosted AI
          tool sends the text under that tool’s terms, even if speech recognition itself was local.
        </>,
      ],
    },
    {
      id: "when-keyboard-wins",
      eyebrow: "Choose the right input",
      title: "Keep typing when token-level precision dominates.",
      cards: [
        {
          title: "Exact code",
          body:
            "Dense syntax, indentation, escaping, generics, regular expressions and short identifiers are usually faster and safer to type.",
        },
        {
          title: "Sensitive values",
          body:
            "Credentials and private keys should never enter a dictation. The paste goes through the clipboard: VoiceToText saves your previous clipboard and restores it about a quarter of a second later. By default, History also keeps each dictation’s audio and transcript.",
        },
        {
          title: "Noisy shared spaces",
          body:
            "A keyboard keeps things private and accurate when colleagues are talking, or when saying project details aloud would disturb people.",
        },
        {
          title: "Small edits",
          body:
            "Renaming one symbol or flipping a boolean is not a speech task. Reach for voice when the thought is longer than the edit.",
        },
      ],
      note: (
        <>
          Choosing a dictation app for coding? See how VoiceToText compares with{" "}
          <Link href="/wispr-flow-alternative">Wispr Flow</Link>, a cloud dictation app many developers use,
          or browse <Link href="/compare">every comparison</Link>.
        </>
      ),
    },
  ],
  comparison: {
    caption: "A practical division of labor for coding on a Mac.",
    columns: ["Dictate", "Type"],
    rows: [
      {
        label: "AI prompts",
        cells: ["Goals, context, constraints, examples, and acceptance criteria.", "Exact paths, commands, and code samples."],
      },
      {
        label: "Source code",
        cells: ["Comments, docstrings, and high-level pseudocode.", "Syntax, identifiers, operators, and indentation."],
      },
      {
        label: "Debugging",
        cells: ["Reproduction narrative and observations while the bug is visible.", "Logs, stack traces, hashes, and precise values."],
      },
      {
        label: "Code review",
        cells: ["Reasoning, risks, suggested behavior, and questions.", "Inline patches and token-level corrections."],
      },
      {
        label: "Terminal",
        cells: ["Explain the task to an agent or draft a command for review.", "Inspect and run the final command yourself."],
      },
    ],
    note:
      "The safest default is reviewed paste. Instant paste is convenient for low-risk prose, but technical tokens deserve a visual check.",
  },
  faq: [
    {
      question: "Can I use voice dictation in Cursor on Mac?",
      answer:
        "Yes. Install VoiceToText, click into Cursor's chat input or the editor, press ⌥Space, speak, review the text, and press Return. VoiceToText pastes it with ⌘V into the field that has focus; Cursor needs no extension or setting. It doesn't press Return in Cursor, so you send the prompt yourself. Cursor also has its own dictation for the chat input (⌘⇧Space) and a voice chat with agents; VoiceToText is the choice when you want the same shortcut in the editor, the terminal and every other app, with a review step.",
    },
    {
      question: "How do I dictate in VS Code on Mac?",
      answer:
        "Put the caret where the text should go: the editor, a chat panel, the commit message box or the integrated terminal. Press ⌥Space, speak, check the text in the review panel, and press Return to paste it there. VoiceToText needs Accessibility permission to send the ⌘V, and nothing is installed in VS Code. VS Code also has built-in dictation when its AI features are on: ⌥⌘V in the editor and ⌘I for a chat prompt, processed on your device by default in the desktop app. On an Intel Mac, VS Code offers its Speech extension for voice chat instead.",
    },
    {
      question: "Does it work in the terminal?",
      answer:
        "Yes: in Terminal, in the integrated terminal of VS Code or Cursor, and anywhere else ⌘V pastes text. The only key VoiceToText sends is ⌘V, never Return, so a dictated command waits at the prompt until you check it and run it yourself.",
    },
    {
      question: "Can I say “new line” or “open paren” to insert symbols?",
      answer:
        "No. VoiceToText has no voice commands, so spoken symbol names are typed as words. The optional Clean transcript and Fix grammar actions turn cues like “comma” or “new line” into formatting. Type code symbols yourself.",
    },
    {
      question: "Is there an AI action for coding prompts?",
      answer:
        "Yes, Improve prompt. It is off by default. Turn it on in Settings → Actions and add an OpenAI key, then press its ⌘1–⌘9 shortcut in the review panel. It rewrites the transcript as a structured prompt and sends the text to OpenAI on your key.",
    },
    {
      question: "Can I start dictation from Raycast, Shortcuts or a script?",
      answer:
        "Yes. Run open -g voicetotext://toggle to start or stop dictation; start, stop and cancel also exist. The -g flag keeps the current app in front, so the text lands there.",
    },
    {
      question: "Does my code or prompt leave the Mac?",
      answer:
        "Not for transcription with a local model. Audio is sent out only if you pick a cloud model, and text only if you use an AI feature. The tool you paste into may still be a cloud service with its own terms.",
    },
  ],
  sources: [
    {
      label: "VoiceToText integration guide",
      href: "https://github.com/gug007/voice-to-text/blob/main/INTEGRATION.md",
      detail:
        "The project’s documentation for driving VoiceToText from other Mac apps with its voicetotext:// URL scheme.",
    },
    {
      label: "VoiceToText source repository",
      href: "https://github.com/gug007/voice-to-text",
      detail:
        "Public source for the global shortcut, review panel, AI actions, local engines and paste behavior described here.",
    },
    {
      label: "VS Code: Voice interactions",
      href: "https://code.visualstudio.com/docs/configure/accessibility/voice",
      detail:
        "Microsoft’s documentation for VS Code’s built-in dictation in the editor and chat, where its speech is processed, and the Speech extension for Intel Macs.",
    },
    {
      label: "Cursor changelog: Voice chat",
      href: "https://cursor.com/changelog/voice-chat",
      detail: "Cursor’s announcement of dictation into the chat input and realtime voice chat with agents.",
    },
    {
      label: "Apple Voice Control guide",
      href: "https://support.apple.com/guide/mac-help/use-voice-control-commands-mh40719/mac",
      detail:
        "Apple’s documentation for a different workflow: navigating the Mac and dictating or editing text with Voice Control commands.",
    },
  ],
  related: [
    {
      href: "/wispr-flow-alternative",
      title: "VoiceToText vs Wispr Flow",
      description: "A popular cloud dictation app with developers, compared with a local-first alternative.",
    },
    {
      href: "/whisper-vs-parakeet-mac",
      title: "Whisper vs. Parakeet on Mac",
      description: "Choose the local model that fits the language and responsiveness of your development workflow.",
    },
    {
      href: "/compare",
      title: "Compare Mac dictation apps",
      description: "Every VoiceToText comparison in one place, with the tradeoffs spelled out.",
    },
  ],
  ctaTitle: "Try your next coding brief out loud.",
  ctaBody:
    "Open the prompt box you already use, speak the goal and constraints, check technical tokens, and paste the reviewed transcript.",
  analyticsPlacement: "coding_voice",
};
