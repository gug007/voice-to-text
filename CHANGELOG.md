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

### New
- **Say it again to replace it.** Select words on the review card and Resume turns into Replace, with the same ⌘R. The words stay crossed out while you speak and make way once the new ones are transcribed. If you cancel, or nothing is heard, your text stays as it was.
- **Go back to an earlier version.** After Transcribe Again With…, every version that isn't current has a Use This Version button. It becomes the one that Copy, Export and new summaries use. The other version stays below it, and nothing is deleted.
- **Transcribe Again With… shows the price.** Each model says what this recording would cost, such as "about $0.31", or "Free" for models on your Mac. For a conversation, the models that label speakers say so.
- **Try an action before you save it.** The action editor has a Try It button that runs the instruction, as you've typed it, on your last dictation and shows the result. Nothing is saved or pasted. The text goes to OpenAI with your key, as when you run the action.
- **Clear All can keep your favorites.** It now asks with the number of recordings and how much space they take, says when your filters are hiding some of them, and offers "Delete All Except 8 Favorites".
- The dictation HUD says "No sound" when it hears nothing at all in the first 5 seconds, so you find out about a muted microphone, or AirPods still in their case, before you've talked for a minute. Point at it to see which microphone is in use.
- When no speech was heard, the card names the microphone it listened to, and Check Microphone takes you to that setting.
- Choose the microphone right where you start a conversation: click its name under "Ready".
- Quitting while a conversation records now offers Stop & Save, which puts the audio in History to transcribe later and then quits. The message also says how long the recording is.
- With Screen + Audio set to one window, Choose Another Window… under the pictures lets you pick a different one.
- When a cloud provider says you're out of credit, Settings → Models has an Add Credit button that opens its billing page. Test now answers "Key works", so it no longer reads as if everything were fine while the account is empty.
- General → Language warns you when your dictation model doesn't know your language, for example Parakeet on a Mac set to Japanese, and takes you to Models to choose another.
- Adding a correction for an ordinary word, such as "cloud", now warns you that every one you say will change, and suggests a phrase instead. You can still add it.
- Settings → iPhone has a QR code for the iPhone app. Scan it with your iPhone's camera to open the app's App Store page on the phone.

### Improved
- If you tap the dictation shortcut by accident, or tap it instead of holding it, one line says so and goes away by itself. It used to open a large card that took the keyboard from the app you were typing in.
- When OpenAI or another cloud service is having trouble, the card now offers to transcribe the recording with a model on your Mac, if you have one installed.
- The review card shows that Return pastes and ⇧Return starts a new line.
- When an action such as Fix grammar has nothing to change, the review card says "no changes", so you don't run it again.
- Cancel now sits at the left end of the Large dictation HUD too, away from Finish.
- The card for a failed dictation is a little over half as tall and covers less of what you were writing.
- While a model downloads, the Small and Medium dictation HUD say "Downloading 42%", then "Loading", behind a crossed-out microphone, so you can see it isn't listening yet. General shows a progress bar, and the sidebar and menu bar show the percentage.
- When dictation can't start because Accessibility is off, the model isn't downloaded or its API key is missing, General, the sidebar and the menu bar now say so instead of "Ready". General puts the button that fixes it where Start was.
- Conversations tells you before you record that the chosen model can't transcribe because its API key is missing. Add the key from there, or switch to the model already on your Mac.
- Without Screen Recording access, Conversations shows one card that says why it's needed, with Open Settings… where Start was. Before, it said "Ready" and explained the same thing three times.
- When a call ends, the card counts down the seconds until the recording stops. It used to say "in a minute" the whole time.
- You can change the transcription model while a conversation records, in Recording Options or in Models. The one chosen when you stop is used, and the row says whether the audio will be uploaded.
- When a search finds a recording by its summary, action items, another result or an earlier version, the row shows the sentence that matched and where it is. A click opens the recording there.
- Transcripts with speaker labels are easier to read: names stand out, and an empty line separates the turns. Copy and Export give the same text as before.
- Name Speakers quotes something each speaker said, so you can tell who is who.
- A recording being transcribed, or waiting to be, has a Stop button beside its progress.
- When Transcribe Again fails, the note says why in a few words and offers the way out: Add API Key…, or Try Again with the same model.
- The Summary tab shows the whole summary, without Show More.
- After you delete a recording, the notice says which one it was, so you know what Undo brings back.
- Conversations in Settings → Models names the model it uses when it's set to Same as dictation, and says why when your dictation model is a live one.
- Downloads in Models and Updates read "Downloading, 25%", without a warning sign or a count of files. Once a model has downloaded, it says "Loading…" until it's ready. In the list of models a download has its own line.
- Models that need an API key show a small lock after their name instead of a line each asking for the key.
- Accuracy scores that are estimates now carry "≈", such as Whisper Small's ≈7.4.
- Settings → Actions tells you when Review before pasting is set to Never, because your actions are only on the review card. Turn On brings the card back.
- When the menu bar icon turns into a warning triangle because of a conversation, the menu now says so: "Conversation Not Transcribed…", or "Conversation Needs Attention…" for anything else, such as a recording that couldn't start. Click it to open Conversations.
- If an update can't be installed, Updates says which version and why on one line, and Try Again installs it again. Before, you had to check for updates first.
- Setup's last step tells you when the speech model is still downloading, and puts its progress at the top of the list.
- After your first dictation, setup says you're done and what happens next: your shortcut works in every app, VoiceToText stays in the menu bar, and it opens when you log in if that's on.
- Setup's first microphone screen no longer asks "Already allowed?" before you've been asked for anything.

### Fixed
- When screen video fails during a conversation, the floating card says "No video" at every size. The large one used to say "Audio Only", and the smaller ones showed only a triangle.
- The sidebar recorder now says "No microphone" when your microphone stops during a conversation, and "No video" when screen video fails. It used to keep its red dot when your side was missing.
- After a long recording, the "Saved" line in Conversations no longer runs off the edge and pushes the page aside. It wraps, you can close it, and it goes when you leave the page.
- An API key the provider refused during a dictation no longer shows as Connected in Settings → Models. You see that it was rejected, with Replace Key… beside it, until it works again or you change it.
- When a warning comes up on the review card, such as after an action fails, the card grows to fit it. The top of the warning and the buttons at the bottom used to be cut off.
- An OpenAI key limited to some permissions is no longer turned down as a bad key when you add or test it. If it isn't allowed to transcribe or to run actions, the message says so.
- A shortcut that doesn't work now says so in Settings → Shortcut, with Try Again beside it. That includes the second dictation shortcut, which used to fail without a word. If you use Right Control and Input Monitoring is off, it says that and opens the right settings.
- Settings → iPhone remembers the last iPhone that connected after you quit the app, instead of going back to "Waiting for your iPhone". Signing out or turning the switch off still clears it.
- An update whose download broke off could stay on "Downloading…" until you reopened the app.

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
