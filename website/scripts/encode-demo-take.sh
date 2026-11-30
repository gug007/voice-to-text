#!/usr/bin/env bash
# Encodes a screen recording into the home page's #demo take: the H.264 clip
# plus its WebP and JPEG posters. See DEMO-TAKE.md for the shot list.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/encode-demo-take.sh -c W:H:X:Y -p SECONDS [-t START:END] [-s SPEED] [-o DIR] input.mov

  -c W:H:X:Y   crop rectangle in the recording's own pixels (a Retina
               capture is at 2x, so double the points you measured)
  -p SECONDS   poster time, in seconds of the finished clip (after -t and
               -s); pick a frame where the review card shows the whole sentence
  -t START:END keep only this part of the recording, in seconds of the
               recording itself (e.g. 1.05:15.25)
  -s SPEED     speed factor, e.g. 2 for double speed (default 1, real time)
  -o DIR       output directory (default: the site's public/)
  -h           show this help

Writes DIR/product-demo.mp4 (H.264, yuv420p, no audio, at most 1920 wide,
faststart), DIR/product-demo-poster.webp and DIR/product-demo-poster.jpg, then
prints the width, height and duration to copy into lib/demo-take.ts.
EOF
}

crop=""
trim=""
poster=""
speed="1"
out_dir="$(cd "$(dirname "$0")/.." && pwd)/public"

while getopts ":c:p:t:s:o:h" opt; do
  case "$opt" in
    c) crop="$OPTARG" ;;
    p) poster="$OPTARG" ;;
    t) trim="$OPTARG" ;;
    s) speed="$OPTARG" ;;
    o) out_dir="$OPTARG" ;;
    h) usage; exit 0 ;;
    :) echo "error: -$OPTARG needs a value" >&2; usage >&2; exit 2 ;;
    \?) echo "error: unknown option -$OPTARG" >&2; usage >&2; exit 2 ;;
  esac
done
shift $((OPTIND - 1))

if [[ $# -ne 1 || -z "$crop" || -z "$poster" ]]; then
  usage >&2
  exit 2
fi
input="$1"

[[ -f "$input" ]] || { echo "error: no such file: $input" >&2; exit 1; }
[[ "$crop" =~ ^[0-9]+:[0-9]+:[0-9]+:[0-9]+$ ]] || { echo "error: crop must be W:H:X:Y, got $crop" >&2; exit 2; }
[[ "$speed" =~ ^[0-9]+([.][0-9]+)?$ ]] || { echo "error: speed must be a number, got $speed" >&2; exit 2; }
[[ "$poster" =~ ^[0-9]+([.][0-9]+)?$ ]] || { echo "error: poster time must be seconds, got $poster" >&2; exit 2; }
trim_filter=""
if [[ -n "$trim" ]]; then
  [[ "$trim" =~ ^([0-9]+([.][0-9]+)?):([0-9]+([.][0-9]+)?)$ ]] || { echo "error: trim must be START:END in seconds, got $trim" >&2; exit 2; }
  trim_filter="trim=start=${BASH_REMATCH[1]}:end=${BASH_REMATCH[3]},setpts=PTS-STARTPTS,"
fi

for tool in ffmpeg ffprobe; do
  command -v "$tool" >/dev/null || { echo "error: $tool not found (brew install ffmpeg)" >&2; exit 1; }
done

webp_with=""
encoders="$(ffmpeg -hide_banner -encoders 2>/dev/null || true)"
if [[ "$encoders" == *libwebp* ]]; then
  webp_with="ffmpeg"
elif command -v cwebp >/dev/null; then
  webp_with="cwebp"
else
  echo "error: no WebP encoder: install cwebp (brew install webp) or an ffmpeg built with libwebp" >&2
  exit 1
fi

mkdir -p "$out_dir"
video="$out_dir/product-demo.mp4"
webp="$out_dir/product-demo-poster.webp"
jpg="$out_dir/product-demo-poster.jpg"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Trim, crop, speed up, cap at 1920 wide with even dimensions, 30 fps.
ffmpeg -hide_banner -loglevel error -y -i "$input" \
  -vf "${trim_filter}crop=$crop,setpts=PTS/$speed,scale='min(1920,trunc(iw/2)*2)':-2:flags=lanczos,fps=30" \
  -an -c:v libx264 -preset slow -crf 24 -profile:v high -pix_fmt yuv420p \
  -tag:v avc1 -movflags +faststart "$video"

# The poster comes from the finished clip, so it matches the frame exactly.
ffmpeg -hide_banner -loglevel error -y -ss "$poster" -i "$video" -frames:v 1 "$tmp/poster.png"
[[ -s "$tmp/poster.png" ]] || { echo "error: no frame at ${poster}s; is it past the end of the clip?" >&2; exit 1; }
ffmpeg -hide_banner -loglevel error -y -i "$tmp/poster.png" -q:v 3 "$jpg"
if [[ "$webp_with" == "ffmpeg" ]]; then
  ffmpeg -hide_banner -loglevel error -y -i "$tmp/poster.png" -c:v libwebp -quality 80 "$webp"
else
  cwebp -quiet -q 80 "$tmp/poster.png" -o "$webp"
fi

dims="$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$video")"
duration="$(ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$video")"
width="${dims%x*}"
height="${dims#*x}"

cat <<EOF
Wrote:
  $video ($(du -h "$video" | cut -f1 | tr -d ' '))
  $webp
  $jpg

For lib/demo-take.ts:
  width: $width,
  height: $height,
  duration: $(printf '%.2f' "$duration"),
  speed: $speed,
EOF
