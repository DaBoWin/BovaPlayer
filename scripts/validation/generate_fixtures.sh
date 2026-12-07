#!/usr/bin/env bash
# Deterministic, locally generated SDR test media; no external media downloads.
set -euo pipefail
OUTPUT="${1:?Usage: bash scripts/validation/generate_fixtures.sh FIXTURE_DIRECTORY}"
mkdir -p "$OUTPUT"
OUTPUT="$(python3 -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve())' "$OUTPUT")"
command -v ffmpeg >/dev/null
command -v ffprobe >/dev/null

h264() {
  local name="$1" size="$2"
  if [[ ! -e "$OUTPUT/$name" ]]; then
    ffmpeg -hide_banner -loglevel warning -n \
      -f lavfi -i "testsrc2=size=$size:rate=30" \
      -f lavfi -i 'sine=frequency=440:sample_rate=48000' -t 12 \
      -c:v libx264 -preset ultrafast -crf 25 -pix_fmt yuv420p \
      -c:a aac -b:a 96k -movflags +faststart "$OUTPUT/$name"
  fi
}
h264 h264-720p.mp4 1280x720
h264 h264-1080p.mp4 1920x1080
if [[ ! -e "$OUTPUT/hevc-4k.mp4" ]]; then
  ffmpeg -hide_banner -loglevel warning -n \
    -f lavfi -i 'testsrc2=size=3840x2160:rate=24' \
    -f lavfi -i 'sine=frequency=660:sample_rate=48000' -t 12 \
    -c:v libx265 -preset ultrafast -crf 30 -pix_fmt yuv420p -tag:v hvc1 \
    -x265-params 'pools=4:frame-threads=2:log-level=error' \
    -c:a aac -b:a 96k -movflags +faststart "$OUTPUT/hevc-4k.mp4"
fi
if [[ ! -e "$OUTPUT/fallback.mkv" ]]; then
  ffmpeg -hide_banner -loglevel warning -n -i "$OUTPUT/h264-720p.mp4" \
    -map 0 -c copy "$OUTPUT/fallback.mkv"
fi
# Same valid Matroska bytes, misleading extension: native open should genuinely
# fail and MDK should identify the contents. No injected native-error test hook.
if [[ ! -e "$OUTPUT/misleading.mp4" ]]; then
  cp "$OUTPUT/fallback.mkv" "$OUTPUT/misleading.mp4"
fi
if [[ ! -e "$OUTPUT/corrupt.mp4" ]]; then
  printf 'BovaPlayer deliberately invalid media fixture\n' > "$OUTPUT/corrupt.mp4"
fi
if [[ ! -e "$OUTPUT/captions.srt" ]]; then
  printf '1\n00:00:01,000 --> 00:00:05,000\nBovaPlayer subtitle validation\n\n2\n00:00:06,000 --> 00:00:11,000\n字幕测试：真实外部 SRT\n' > "$OUTPUT/captions.srt"
fi
python3 - "$OUTPUT" <<'PY'
import hashlib, json, pathlib, subprocess, sys
root = pathlib.Path(sys.argv[1])
items = []
for name in ['h264-720p.mp4', 'h264-1080p.mp4', 'hevc-4k.mp4', 'fallback.mkv', 'misleading.mp4']:
    path = root / name
    probe = subprocess.run(['ffprobe', '-v', 'error', '-show_streams', '-show_format', '-of', 'json', str(path)], capture_output=True, text=True, check=True)
    data = json.loads(probe.stdout)
    video = next(s for s in data['streams'] if s['codec_type'] == 'video')
    assert video['width'] > 0 and video['height'] > 0
    assert float(data['format']['duration']) >= 11.9
    if name == 'hevc-4k.mp4':
        assert (video['codec_name'], video['width'], video['height']) == ('hevc', 3840, 2160)
    items.append({'file': name, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest(), 'bytes': path.stat().st_size,
                  'codec': video['codec_name'], 'width': video['width'], 'height': video['height'],
                  'frame_rate': video['r_frame_rate'], 'pixel_format': video['pix_fmt'],
                  'duration_seconds': float(data['format']['duration']), 'container': data['format']['format_name']})
manifest = {'source': 'FFmpeg lavfi testsrc2 and sine, generated locally', 'dynamic_range': 'SDR, not HDR or Dolby Vision verification', 'fixtures': items}
(root / 'manifest.json').write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + '\n')
print(json.dumps(manifest, indent=2, ensure_ascii=False))
PY
