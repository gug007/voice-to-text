# Changelog

What changed in each version of VoiceToText for Mac, newest first. When a
version is released, the release workflow publishes its section here as the
GitHub release notes, which the app shows in Settings → Updates.
`scripts/release.sh` makes that section out of the notes under Unreleased.

<!--
How to keep this file:
- Add notes under "## Unreleased" as changes land, grouped under "### New",
  "### Improved" and "### Fixed" (leave out empty groups). Write for people who
  use the app: what they can do now, or what no longer goes wrong. Leave out
  CI, refactors and dev scripts.
- To release, run scripts/release.sh, or press Release in lpm. It puts the
  version and the date over the notes under "## Unreleased", commits that to
  main and pushes it with the tag. With nothing under it, it stops.
- scripts/changelog-section.sh <version> prints what will be published. HTML
  comments like this one are left out.
- 0.3.11 and 0.3.12 were tagged but never published; their changes are under
  0.3.13.
-->

## Unreleased

## 0.3.26 — 2026-12-31

### New
- **Scribe v3 from ElevenLabs labels who said what** in conversations and files, and has the best accuracy score of any model in the app. It costs $0.20 an hour with your ElevenLabs key. Choose it for Conversations in Settings → Models, or use Transcribe Again With… on one recording. It's only used where you pick it.
- **Scribe v3 Live** shows your words as you speak and makes fewer mistakes than Scribe v2 Realtime, for the same $0.22 an hour. Both new models follow your Language setting.

### Improved
- If you use GPT-4o Transcribe Diarize, which OpenAI closes on 26 February 2027, Models now offers Scribe v3 to keep your speaker labels.
- Scribe v2 Realtime now shows ElevenLabs' current price, $0.22 an hour instead of $0.39.
- Accuracy scores in Models now use the benchmark figures published in December 2026. A few models moved by 0.1 or 0.2.

### Fixed
- When you used a cloud model or an AI action, macOS could keep a copy of what was sent (your audio or text), the answer and your API key, unencrypted, in the app's cache folder on your Mac. The app now prevents that, and clears out what earlier versions left there.
- On Macs with Apple silicon, "Whisper Large v3" was really Whisper Large v3 Turbo under another name, with an accuracy score it hadn't earned. It's gone from the list. If you used it you're now on Whisper Large v3 Turbo, which is the same model you were running, with nothing to download again. Intel Macs keep Whisper Large v3, which is the real one there.
- A Whisper model whose download stopped in its last big file no longer shows as Installed.
- An ElevenLabs key limited to Speech to Text can now be added. The app used to turn it down as a bad key.

## 0.3.25 — 2026-12-25

### New
- History shows which app each dictation was pasted into. Click it to see only takes from that app, or choose Pasted Into in the Show menu. The app's name stays on this Mac.
- Searching History now shows how many matches an open transcript has. Step through them with the arrows, ⌘G or ⇧⌘G.
- Jump to a day: the calendar button in History marks the days with recordings and takes you to the one you pick.
- Export several recordings at once from Select…: one Markdown file, a file for each, their audio, or their screen videos.
- Choose what Screen + Audio records: the display you start on, a particular display, or a single window. Live previews show what is on each.
- Recordings with screen video now show a picture from the video in the list. Click it to watch.
- While a conversation records, the sidebar shows its clock and level with Stop & Transcribe, whichever pane you're on.
- "Never for Slack" on the call prompt stops suggestions for that app. Recording Options lists your call apps so you can change your mind.
- You can ask for an update during a conversation: it installs and reopens the app once the conversation is saved and transcribed.
- You can switch microphone from the menu bar, right under Dictation Model.
- **Record the next call right away.** Stop & Transcribe puts the conversation in History and transcribes it there, so you can start the next recording while it works.
- **Stop a transcription.** Cancel drops a file you're importing. Stop Transcribing keeps the conversation, marked "Not transcribed yet", so you can transcribe it later.
- Files you transcribe keep their name in History. Search finds it, and text exports use it.
- History keeps the text you actually pasted or copied from the review card, with the original transcript under it.
- Recordings of three minutes or more resume where you stopped listening.
- Removing a summary, action items, an Ask AI result or a transcript version can be undone for 5 seconds with ⌘Z.
- If you open VoiceToText from the disk image, it offers to move itself to Applications, or to open the copy already there.

### Improved
- Cancel now sits at the left end of the Small and Medium dictation HUD and Finish at the right, so a slip can't throw a take away.
- Actions that don't fit on the review card are now in a menu, such as "3 more", with their shortcuts, instead of scrolling out of sight.
- API keys now live in Models: each provider's key, test and models are in one place, and the Cloud pane is gone. When Test finds a rejected key, Replace Key… is right beside it.
- Transcribing a long recording now says about how much time is left, in Conversations, in History and on the floating card.
- History shows how many recordings are still waiting for a transcript.
- When a search finds nothing, you can hand the same words to Ask, and it says what will be sent before you click.
- An empty History now shows your dictation shortcut, plus buttons to record a conversation or transcribe a file.
- Setting a shortcut shows the keys as you hold them. If macOS already uses the combination, it says so and suggests a free one when it can.
- The Microphone setting warns when recording from a Bluetooth headset will muffle the sound playing in it, and offers the Mac's own microphone in one click.
- Choose what counts as a long take for "Review before pasting": 10, 15, 30 or 60 seconds.
- The Language setting says "Detected automatically" when your model picks the language itself. The picker returns with a model that uses it.
- New transcripts of conversations and imported files come in short paragraphs, in the app, when you copy and when you export. Use Transcribe Again to get them for an older recording.
- OpenAI closes five of its older models on 26 February 2027. Models shows the date if you use one, with a one-click switch and the new price. After that day VoiceToText moves you to GPT Transcribe and tells you. Speaker labels end with GPT-4o Transcribe Diarize.
- An available update now shows on a small card that leaves your typing and shortcut alone. Later is remembered for a few days.
- If your microphone stops during a conversation, the floating card says "No microphone" within seconds, and Conversations shows which one stopped and when. The other side keeps recording, and the voices stay lined up if your microphone comes back.
- Dictations past the latest 200 now keep their text, up to 1,000 of them. Only their audio is removed.
- The built-in Tailscale no longer sends its logs to Tailscale. A network that requires them now says why it can't be used.
- With Parakeet, words in your Vocabulary now get their capitals, spaces and hyphens right, like "chat GPT" to "ChatGPT". Ordinary words are left alone.

### Fixed
- Pressing Esc to close a menu while you dictate no longer cancels the recording.
- Importing a file with separate microphone and computer sound tracks now transcribes both sides. A film with several languages still uses its first one.
- Whisper on this Mac no longer drops the end of a dense half minute of speech, most often in languages like Hindi, and the Large models now use your Vocabulary.
- A recording whose audio file is missing keeps its transcript in History, and plays again if you put the file back.
- A recording you delete stays deleted if you quit right after, and its iPhone playback copy is deleted too.

## 0.3.24 — 2026-12-22

### Fixed
- VoiceToText no longer crashes every time it opens after a conversation was left recording for more than 37 hours. The recording is recovered to History instead. If the app already crashes on opening, download this version and replace the old one.
- A conversation that reaches 37 hours, the most one recording can hold, now stops and is saved instead of crashing the app.
- Transcribing a file no longer passes off only its beginning as the whole when the disk fills up partway through. It says what went wrong instead.

## 0.3.23 — 2026-12-21

### Fixed
- A dictation shorter than a second, like a quick "Yes", is now transcribed by Parakeet instead of failing with "Invalid audio data provided".
- A local model whose download was cut off by quitting no longer shows as Installed after the next launch. It offers Download again, which finishes it.
- Undo after deleting a correction or a vocabulary word puts back only that one. It used to throw away anything you had added in the meantime.
- Quitting while a conversation records now offers Stop & Transcribe, which is what the button does. It was labelled Stop & Save, which everywhere else keeps the audio without a transcript.
- "Saved … to History. Not transcribed yet." in Conversations goes away once you transcribe or delete that recording.
- After Discard in a narrow window, the Undo notice sits under Start Conversation and Transcribe File… instead of squeezing their names onto two lines.
- The sidebar status shows "Recording conversation…" in full, and General no longer reads as if the dictation shortcut records the conversation.

## 0.3.22 — 2026-12-13

### Improved
- Apps that dictate through VoiceToText, such as lpm, can now hint the names a take is likely to hear, like your project names, so Whisper and the OpenAI and Groq models spell them right. Your own Vocabulary is unchanged, and turning hints off turns these off too.

## 0.3.21 — 2026-12-11

### Fixed
- Typing in Ask AI… or Rename Speakers in History no longer loses spaces, F and Return, and those keys no longer play, star or close the recording behind the box. This came in with History's keyboard shortcuts in 0.3.19.

## 0.3.20 — 2026-12-10

### New
- Report a Problem…, in Settings → Updates and the menu bar menu, opens a GitHub issue with a report of your setup attached: app and macOS version, models, permissions and recent errors, and the app's log if you choose. You see the whole report first, and it never includes transcripts, audio or keys.
- Ask History: ask a question across all your recordings and get an answer with numbered links to the recordings it came from. Only the few passages that match are sent to your OpenAI model, and you can see exactly which.
- History has a player on each open recording: a waveform you can click or drag, 15-second skips, and speeds from 0.75× to 3×.
- Filter History by date, length, model and status, sort it by oldest or longest, and combine any of them with Favorites. Active filters show as tokens you can remove one by one.
- When a call ends, VoiceToText offers to stop the conversation recording: once the call app leaves the microphone and the room goes quiet, a card asks, and stops and transcribes after a minute unless you keep it going or people start talking again. Turn it off under "Suggest recording when a call starts".
- Search Settings from the top of its sidebar (⌘F): type "silence", "api key" or "hotkey" and pick a result to jump straight to that setting, even inside a section that was folded away.
- Make the review card's text larger or smaller with ⌘+, ⌘− and ⌘0. The size is remembered, and the card widens at the larger sizes.

### Improved
- Release notes in Settings → Updates are now formatted, with a link to the full notes on GitHub.
- Discarding a recording conversation can be undone for 10 seconds, and recordings over five minutes ask before they go. Cancel is now called Discard.
- Dictation starts recording straight away while your model loads, instead of waiting for it, and the model now loads shortly after launch.
- On the small and medium HUD, a clipping microphone shows "Too loud" as well as turning amber, and VoiceOver reads the input level and says when it's too loud.
- Space in History now pauses and resumes, instead of stopping.

## 0.3.19 — 2026-12-08

### New
- Conversations can record your screen as well as audio (Screen + Audio). The video stays on your Mac, and you can watch, export or delete it from the recording's row.
- Turn on "Suggest recording when a call starts" in Conversations → Recording Options, and VoiceToText offers to record when Zoom, Teams, FaceTime, Webex, Slack, Discord or a browser call starts using the microphone. Nothing records until you click Record.
- Test your microphone from Settings → General → Microphone: it listens for up to ten seconds and tells you whether the level is good, too loud or silent.
- Choose the language you speak in Settings → General instead of Auto-detect, for models that take one.
- Corrections adds a Vocabulary of names and terms that Whisper and most cloud models get as a hint, and shows how often each correction has fixed a transcript.
- Export a recording's transcript as Markdown or plain text, or its audio, from the Export menu on its row.
- Use History from the keyboard: ↑ and ↓ select a recording, Space plays it, Return opens it, F favorites it, Delete removes it and ⌘F jumps to search.
- New installs get a short guided setup: allow Accessibility, try a first dictation, and see a checklist of anything still missing.

### Improved
- The review card fits its height to the transcript, so a short take no longer sits above empty lines.

## 0.3.18 — 2026-11-30

### New
- The iPhone pane links to Voice to Text for iPhone, free on the App Store.
- Star on GitHub is in the menu bar menu and under Open source in Settings → Updates.
- After 50 pasted dictations, a small card in the sidebar asks for a GitHub star once; close it and it won't come back.

## 0.3.17 — 2026-11-23

### Improved
- When a cloud provider rate-limits a dictation, the failure card retries it by itself once the provider's wait is over, for waits of up to a minute.
- A rate-limited take can also be transcribed right away with a model on your Mac, from the same card.

## 0.3.16 — 2026-11-20

### New
- VoiceToText learns your terms: fix a misheard name on the review card, click Remember, and later dictations and conversations get the same fix.
- The new Corrections pane in Settings lists your corrections to add, edit or delete them, and has a switch for Learn from my edits.
- A correction you just remembered can be undone for a few seconds, and typing the original words back over one offers to forget it.

## 0.3.15 — 2026-11-19

### New
- Stop & Save ends a conversation without transcribing it, from the Conversations pane, the HUD or the menu bar. The recording waits in History, marked "Not transcribed yet", until you transcribe it.
- Control from iPhone can Stop & Save a conversation on this Mac too.

## 0.3.14 — 2026-11-17

### Improved
- Control from iPhone has its own iPhone pane in Settings, which shows a dot while an iPhone is listening live.

## 0.3.13 — 2026-11-16

### New
- Control from iPhone, in the Conversations pane, lets the VoiceToText iPhone app start and stop conversations on this Mac and read and play them back, through Tailscale built into the app. It stays off until you turn it on.
- With Let iPhone listen live on, an iPhone can hear a conversation while this Mac records it, and the conversation HUD shows when one is listening.
- Remove silence, in Conversations → Recording Options, cuts the stretches without speech out of a recording before it's transcribed.
- Keep original saves the full recording next to the trimmed one; play it, show it in Finder or delete it from the recording's menu.

### Improved
- VoiceToText has a new app icon.

## 0.3.10 — 2026-11-16

### New
- The bottom of the sidebar shows whether dictation is ready and which model it uses; click it to switch the dictation model.
- The menu bar menu opens with the same status, and a one-click fix when dictation can't run, and adds Copy Last Transcript, Open Conversations and Open History.
- The Models pane has an In Use section for choosing the dictation, conversation and second-shortcut models in one place.
- Filter History to Dictations, Conversations or Favorites, and show a recording in Finder from its menu.

### Improved
- Every Settings pane has a cleaner, more consistent layout.
- Recordings in History and Conversations are more compact, with a one-line preview that opens on click.
- The Shortcut pane lists the review card's own shortcuts: Paste, Resume, Copy, Actions and Cancel.
- Each action in the Actions pane shows a one-line summary, and an edited built-in action can go back to its default with Restore Default.

## 0.3.9 — 2026-11-13

### New
- Set a second shortcut in the Shortcut pane to dictate with a different model without switching your main one.
- Review before pasting can be Always, Long takes (over 15 seconds) or Never.
- The review card has a Copy button that copies the text and closes the card.
- Select… in History picks several recordings to copy, favorite or delete at once.
- The menu bar menu adds History…, Settings…, Transcribe File… and a Model submenu for switching the dictation model.
- Drag actions to reorder them in the Actions pane; ⌘1–⌘9 on the review card follow that order.

### Improved
- The dictation HUD says "Too loud. Move back a little." when your microphone is clipping.
- Model downloads can be cancelled, and a failed one says why in plain words, such as being offline, a busy server or not enough disk space.
- Undo notices show a countdown and wait while the pointer is on them, and removing an API key in Cloud can be undone.
- When text can't be pasted because Accessibility is off, the failure card offers Copy so you can paste it yourself.
