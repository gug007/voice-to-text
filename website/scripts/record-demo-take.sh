#!/usr/bin/env bash
# Records the home page's #demo take the way DEMO-TAKE.md describes it,
# scripted so it can be repeated exactly: a plain backdrop, TextEdit at a
# fixed frame, a synthetic voice played through the speakers, ⌥Space sent by
# System Events, and the whole screen captured with screencapture.
#
# Before running:
#   - VoiceToText from /Applications, the release you want on the page,
#     running, with Small HUD, review card on, ⌥Space press-to-toggle, and a
#     model that transcribes the sentence word for word (Parakeet does).
#   - Light appearance, in macOS and in VoiceToText.
#   - The terminal running this has Accessibility (to send keys and read the
#     review card) and Screen Recording (for screencapture).
#   - Speakers on and audible to the built-in microphone; no headphones.
#   - Nothing else on screen worth keeping out of a recording: the backdrop
#     covers the desktop, but notifications still appear. Turn on Do Not
#     Disturb.
#
# usage: scripts/record-demo-take.sh [OUTPUT_DIR]
# Writes OUTPUT_DIR/take.mov (default: a new temporary folder) and prints the
# encode command to run next.

set -euo pipefail

out_dir="${1:-$(mktemp -d -t demo-take)}"
mkdir -p "$out_dir"
sentence="Add a dark mode toggle to the settings page and make sure it remembers the user's choice."
voice="Samantha"
rate=175
doc="$out_dir/To do.rtf"
backdrop_pid=""
capture_pid=""

cleanup() {
  [[ -n "$capture_pid" ]] && kill -INT "$capture_pid" 2>/dev/null || true
  [[ -n "$backdrop_pid" ]] && kill "$backdrop_pid" 2>/dev/null || true
}
trap cleanup EXIT

press_option_space() {
  osascript -e 'tell application "System Events" to key code 49 using {option down}'
}

# The review card's text, or nothing while it isn't up. The card is an
# NSPanel with one text view in a scroll area.
review_text() {
  osascript 2>/dev/null <<'APPLESCRIPT' || true
tell application "System Events" to tell process "VoiceToText"
  repeat with w in windows
    try
      set v to value of text area 1 of scroll area 1 of w
      if v is not "" then return v
    end try
  end repeat
end tell
return ""
APPLESCRIPT
}

pgrep -qx VoiceToText || { echo "error: VoiceToText isn't running" >&2; exit 1; }
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" /Applications/VoiceToText.app/Contents/Info.plist)
echo "Recording with VoiceToText $version"

# The sentence, rendered ahead: `say` itself takes about 2 s to start
# speaking, `afplay` starts at once.
say -v "$voice" -r "$rate" -o "$out_dir/say.aiff" "$sentence"

# A document with a heading, so the caret after it carries Helvetica Neue 20.
printf 'To do\n\n' | textutil -stdin -format txt -convert rtf \
  -font "Helvetica Neue" -fontsize 20 -output "$doc"

# A light-grey borderless window over the desktop and everything else, below
# TextEdit once TextEdit is brought forward.
cat > "$out_dir/backdrop.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let frame = NSScreen.main!.frame
let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
window.backgroundColor = NSColor(calibratedWhite: 0.93, alpha: 1)
window.level = .normal
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
app.run()
SWIFT
swift "$out_dir/backdrop.swift" &
backdrop_pid=$!
sleep 4

open -a TextEdit "$doc"
sleep 1.5
osascript <<'APPLESCRIPT'
tell application "TextEdit"
  activate
  set bounds of front window to {424, 290, 1304, 720}
end tell
tell application "System Events" to key code 125 using {command down}
APPLESCRIPT
sleep 1

screencapture -v -V 30 -x "$out_dir/take.mov" &
capture_pid=$!
sleep 2

# 1. About a second on the idle prompt. 2. ⌥Space, the HUD, the sentence.
press_option_space
sleep 0.6
afplay "$out_dir/say.aiff"
sleep 0.5
# 3. ⌥Space to finish; wait for the review card to show the text.
press_option_space
for _ in $(seq 1 60); do
  [[ -n "$(review_text)" ]] && break
  sleep 0.25
done
# 4. Read it for about two seconds, then paste.
sleep 2.2
press_option_space
# 5. Hold on the pasted text.
sleep 2.5

kill -INT "$capture_pid" 2>/dev/null || true
wait "$capture_pid" 2>/dev/null || true
capture_pid=""

echo
echo "Heard: $(review_text)"
echo "Wrote $out_dir/take.mov"
echo "Next, from website/ (see DEMO-TAKE.md for -c, -t and -p):"
echo "  scripts/encode-demo-take.sh -c W:H:X:Y -t START:END -p POSTER_SECONDS \"$out_dir/take.mov\""
echo "TextEdit still has \"$doc\" open; close it without saving."
