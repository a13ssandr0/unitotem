#!/bin/bash
# Test clips for decode-bench.py: the same high-motion picture (ffmpeg `mandelbrot`) in several codecs, sizes and rates.
#   tools/decode-bench/make-videos.sh OUTDIR [SECONDS]
# Writes OUTDIR/*.mp4|webm and OUTDIR/manifest.json (name, MIME type with codec string, size, rate, bitrate).
set -euo pipefail
OUT=${1:?usage: make-videos.sh OUTDIR [SECONDS]}
SEC=${2:-14}
mkdir -p -- "$OUT"
# name|size|fps|encoder arguments|MIME type with the codec string|bitrate (bit/s)
CLIPS=(
  "h264_720p30|1280x720|30|-c:v libx264 -preset medium -profile:v high -level 3.1 -b:v 4M -pix_fmt yuv420p|video/mp4; codecs=\"avc1.64001f\"|4000000"
  "h264_1080p30|1920x1080|30|-c:v libx264 -preset medium -profile:v high -level 4.0 -b:v 8M -pix_fmt yuv420p|video/mp4; codecs=\"avc1.640028\"|8000000"
  "h264_1080p60|1920x1080|60|-c:v libx264 -preset medium -profile:v high -level 4.2 -b:v 12M -pix_fmt yuv420p|video/mp4; codecs=\"avc1.64002a\"|12000000"
  "h264_2160p30|3840x2160|30|-c:v libx264 -preset fast -profile:v high -level 5.1 -b:v 20M -pix_fmt yuv420p|video/mp4; codecs=\"avc1.640033\"|20000000"
  "hevc_1080p30|1920x1080|30|-c:v libx265 -preset fast -b:v 6M -pix_fmt yuv420p -tag:v hvc1 -x265-params log-level=error|video/mp4; codecs=\"hvc1.1.6.L120.B0\"|6000000"
  "vp9_1080p30|1920x1080|30|-c:v libvpx-vp9 -deadline realtime -cpu-used 6 -row-mt 1 -b:v 6M -pix_fmt yuv420p|video/webm; codecs=\"vp09.00.40.08\"|6000000"
  "av1_1080p30|1920x1080|30|-c:v libsvtav1 -preset 8 -b:v 5M -pix_fmt yuv420p|video/mp4; codecs=\"av01.0.08M.08\"|5000000"
)
echo '[' > "$OUT/manifest.json"
first=1
for c in "${CLIPS[@]}"; do
  IFS='|' read -r name size fps args mime br <<<"$c"
  ext=mp4; [[ "$mime" == video/webm* ]] && ext=webm
  f="$OUT/$name.$ext"
  if [ ! -s "$f" ]; then
    # shellcheck disable=SC2086
    ffmpeg -hide_banner -loglevel error -y -f lavfi -i "mandelbrot=size=$size:rate=$fps" -t "$SEC" $args -an "$f"
  fi
  w=${size%x*}; h=${size#*x}
  [ $first = 1 ] || echo ',' >> "$OUT/manifest.json"; first=0
  printf '{"name":"%s","file":"%s","type":%s,"width":%s,"height":%s,"fps":%s,"bitrate":%s}' \
    "$name" "$(basename "$f")" "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$mime")" "$w" "$h" "$fps" "$br" >> "$OUT/manifest.json"
done
echo ']' >> "$OUT/manifest.json"
ls -la "$OUT"
