# Re-shooting the home page demo

The `#demo` section plays one silent take (`public/product-demo.mp4`) under a
chapter bar and a caption line. Everything the page and the JSON-LD say about
the take comes from `lib/demo-take.ts`. Today's clip (shot 2026-11-30) is one
real-time take in TextEdit, light appearance, 14 s. This is the shot list for
the next one.

## Shot list

- **Clean target app.** A throwaway document or project: nothing personal on
  screen (no list of your own projects or notes, no plan or account line, no
  home path). Check the window title and any banner before you record.
- **Light appearance**, to match the page (System Settings → Appearance), in
  VoiceToText too (Settings → General → Appearance). Plain wallpaper; hide the
  desktop icons.
- **VoiceToText defaults:** Small HUD, review card on, ⌥Space set to
  press-to-toggle.
- **Capture:** ⌘⇧5 → Record Selected Portion, at Retina. Cover the app window
  plus the strip below it where the HUD and the review card appear. Leave some
  empty wallpaper in the bottom-right corner: the page draws its keycap badge
  there. No KeyCastr; the page draws the keycaps.
- **The take, about 14 seconds in real time:**
  1. hold about 1 s on the idle prompt with the cursor in it;
  2. press ⌥Space, wait for the HUD, say one sentence;
  3. press ⌥Space to finish; let the review card show the text;
  4. read it for about 2 s, press ⌥Space to paste;
  5. hold about 2 s on the pasted text, then stop the recording.

## Encode

```sh
cd website
scripts/encode-demo-take.sh -c W:H:X:Y -t START:END -p POSTER_SECONDS input.mov
```

- `-c` is the crop in the recording's pixels (a Retina capture is 2× the
  points you see). Find it by opening a frame in Preview and reading the
  selection size, or try a value and look at the poster.
- `-t` keeps only that stretch of the recording, in its own seconds: start
  about 1 s before the first ⌥Space, end about 2 s after the paste.
- `-p` is the poster time in seconds of the finished clip. Pick a frame where
  the review card shows the whole sentence: the page rests on the poster with
  the spoken sentence lit under it.
- `-s 2` speeds the clip up; leave it out for real time.
- `-o DIR` writes somewhere else first if you want to look before replacing
  `public/`.

It writes `public/product-demo.mp4`, `public/product-demo-poster.webp` and
`public/product-demo-poster.jpg`, and prints the width, height and duration.

## Check the frame

`components/demo.module.css` trims a little empty wallpaper off the clip:
`--demo-ar` is the frame's shape and `object-position` picks what stays. Both
are set for the current take, so look at every chapter of a new one: the window's
top and the review card's bottom should keep the same margin, and the key badge
must not touch the recording pill.

On a phone (640 px and narrower) the same file zooms in on one part of the clip per
chapter: the document, the recording pill, the review card, and the document again.
The `data-view` rules at the end of that file hold each view's `scale` and
`transform-origin`. Look at all four at 390 px: the whole review card and the pasted
sentence must be inside the frame.

## Retime `lib/demo-take.ts`

1. Paste `width`, `height`, `duration` and `speed` from the script's output.
   The copy and the JSON-LD say "played at 1.7× speed" or, with `speed: 1`,
   "in real time" on their own.
2. Set `spoken` to exactly what you said (it is also the JSON-LD transcript and
   the screen-reader caption).
3. Measure the marks from frames of the finished clip:

   ```sh
   mkdir -p /tmp/take && ffmpeg -i public/product-demo.mp4 -vf "fps=10,scale=540:-2" /tmp/take/f_%03d.png
   ```

   Frame `f_N.png` is at `(N - 1) / 10` seconds. Read off:
   - `press`: the HUD starts to fade in;
   - `recStart`: the HUD is fully in and its clock shows 0:00;
   - `speech.start` / `speech.end`: the HUD waveform's first tall bar, and where
     it falls back to dots;
   - `finish`: the HUD's ✓ turns into a spinner;
   - `reviewStart`: the review card appears;
   - `pasteAt`: the text lands in the document.
4. Optional: if you know when each word was said, set `wordTimes` (one start
   time per word of `spoken`); otherwise the words are spread across
   `speech` by length.
5. If you recorded in another app, update `app`: it feeds the lede, the
   captions, the screen-reader caption and the JSON-LD.
6. Set `uploadDate` to the re-shoot date.

Then check it: `npm run build && npx next start`, scroll to `#demo`, and watch
one loop. The keycap badge should land on each ⌥Space, and the caption should
switch as the HUD, the review card and the paste appear.

## When to re-shoot

Whenever a release changes what the take shows: the Small HUD, the review
card or the paste. The page is the first picture most visitors see of the
app, so it must not show a control the app no longer draws. The 2026-11-30
take, for one, still shows the review card's "Resu… ⌘R" that v0.3.19 fixed.

## Scripted take

`scripts/record-demo-take.sh [OUTPUT_DIR]` performs the take described below
from start to finish and prints the encode command to run next. Its header
lists what has to be set up first: the release you want on the page running
from /Applications, its settings, the permissions the terminal needs, and Do
Not Disturb.

## How the 2026-11-30 take was made

It was scripted rather than performed, so it can be repeated exactly:

- A borderless light-grey window covered the desktop behind a TextEdit
  document, "To do.rtf" (Helvetica Neue 20 pt, ruler hidden), at
  `{424, 290, 1304, 720}`. The HUD sat at its default bottom-centre anchor.
- `screencapture -v -V 24 -x take.mov` recorded the whole Retina screen.
- ⌥Space was sent with System Events (`key code 49 using {option down}`).
- The sentence was rendered first with `say -v Samantha -r 175 -o say.aiff`
  and played with `afplay`, which starts at once (`say` itself took about 2 s
  to begin). The built-in microphone heard it through the speakers, and GPT
  Transcribe returned it word for word.
- The script waited for the review card's text field through Accessibility,
  held 2.2 s, then sent ⌥Space to paste.
- Encoded with `-c 2080:1420:688:472 -t 1.05:15.25 -p 10.8`.
