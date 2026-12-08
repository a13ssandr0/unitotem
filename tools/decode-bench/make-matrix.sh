#!/bin/bash
# Format matrix clips for the native viewer: the same high-motion picture (ffmpeg `mandelbrot`) in many codecs,
# profiles, bit depths, chroma formats, sizes and rates, plus audio-only files and video with each audio codec.
#   tools/decode-bench/make-matrix.sh OUTDIR [SECONDS]
# Writes OUTDIR/<name>.<ext> and OUTDIR/manifest.json: a list of {name, file, kind video|audio, vcodec, acodec, width, height, fps}.
# Run it as `systemd-run --user --collect --wait -q -p MemoryMax=3G -p MemorySwapMax=0 -p RuntimeMaxSec=3000`.
# A clip that exists is kept (idempotent); a failed encode is logged to OUTDIR/failed.txt and skipped.
set -uo pipefail
OUT=${1:?usage: make-matrix.sh OUTDIR [SECONDS]}
SEC=${2:-5}
mkdir -p -- "$OUT"
: > "$OUT/failed.txt"
X264="-c:v libx264 -preset veryfast -threads 2"
X265="-c:v libx265 -preset veryfast -x265-params log-level=error:pools=2:frame-threads=1"
VP9="-c:v libvpx-vp9 -deadline realtime -cpu-used 6 -row-mt 1 -threads 2"
AV1="-c:v libsvtav1 -preset 10 -svtav1-params lp=2"
# name|ext|size|fps|video args|audio args ("" = none)
V=(
 "h264_base_720p30|mp4|1280x720|30|$X264 -profile:v baseline -level 3.1 -b:v 4M -pix_fmt yuv420p|"
 "h264_base_1080p30|mp4|1920x1080|30|$X264 -profile:v baseline -level 4.0 -b:v 8M -pix_fmt yuv420p|"
 "h264_main_1080p30|mp4|1920x1080|30|$X264 -profile:v main -level 4.0 -b:v 8M -pix_fmt yuv420p|"
 "h264_high_720p30|mp4|1280x720|30|$X264 -profile:v high -level 3.1 -b:v 4M -pix_fmt yuv420p|"
 "h264_high_1080p30|mp4|1920x1080|30|$X264 -profile:v high -level 4.0 -b:v 8M -pix_fmt yuv420p|"
 "h264_high_1080p60|mp4|1920x1080|60|$X264 -profile:v high -level 4.2 -b:v 12M -pix_fmt yuv420p|"
 "h264_high_2160p30|mp4|3840x2160|30|$X264 -profile:v high -level 5.1 -b:v 20M -pix_fmt yuv420p|"
 "h264_high_1080p24|mp4|1920x1080|24|$X264 -profile:v high -level 4.0 -b:v 8M -pix_fmt yuv420p|"
 "h264_high_1080p25|mp4|1920x1080|25|$X264 -profile:v high -level 4.0 -b:v 8M -pix_fmt yuv420p|"
 "h264_high_1080p50|mp4|1920x1080|50|$X264 -profile:v high -level 4.2 -b:v 12M -pix_fmt yuv420p|"
 "h264_high_portrait_1080x1920|mp4|1080x1920|30|$X264 -profile:v high -level 4.0 -b:v 8M -pix_fmt yuv420p|"
 "h264_high_1366x768|mp4|1366x768|30|$X264 -profile:v high -level 4.0 -b:v 5M -pix_fmt yuv420p|"
 "h264_high_854x480|mp4|854x480|30|$X264 -profile:v high -level 3.1 -b:v 2M -pix_fmt yuv420p|"
 "h264_high_1918x1078|mp4|1918x1078|30|$X264 -profile:v high -level 4.0 -b:v 8M -pix_fmt yuv420p|"
 "h264_high10_1080p30|mp4|1920x1080|30|$X264 -profile:v high10 -level 4.0 -b:v 8M -pix_fmt yuv420p10le|"
 "h264_high422_1080p30|mp4|1920x1080|30|$X264 -profile:v high422 -level 4.0 -b:v 10M -pix_fmt yuv422p|"
 "h264_high422_10_1080p30|mp4|1920x1080|30|$X264 -profile:v high422 -level 4.0 -b:v 10M -pix_fmt yuv422p10le|"
 "h264_high444_1080p30|mp4|1920x1080|30|$X264 -profile:v high444 -level 4.0 -b:v 12M -pix_fmt yuv444p|"
 "h264_high_720p30_ts|ts|1280x720|30|$X264 -profile:v high -level 3.1 -b:v 4M -pix_fmt yuv420p|"
 "h264_high_720p30_mkv|mkv|1280x720|30|$X264 -profile:v high -level 3.1 -b:v 4M -pix_fmt yuv420p|"
 "h264_high_720p30_mov|mov|1280x720|30|$X264 -profile:v high -level 3.1 -b:v 4M -pix_fmt yuv420p|"
 "h264_high_720p30_flv|flv|1280x720|30|$X264 -profile:v high -level 3.1 -b:v 4M -pix_fmt yuv420p|"
 "hevc_main_720p30|mp4|1280x720|30|$X265 -b:v 3M -pix_fmt yuv420p -tag:v hvc1|"
 "hevc_main_1080p30|mp4|1920x1080|30|$X265 -b:v 6M -pix_fmt yuv420p -tag:v hvc1|"
 "hevc_main_1080p60|mp4|1920x1080|60|$X265 -b:v 8M -pix_fmt yuv420p -tag:v hvc1|"
 "hevc_main_2160p30|mp4|3840x2160|30|$X265 -b:v 15M -pix_fmt yuv420p -tag:v hvc1|"
 "hevc_main10_1080p30|mp4|1920x1080|30|$X265 -b:v 6M -pix_fmt yuv420p10le -tag:v hvc1|"
 "hevc_main12_1080p30|mp4|1920x1080|30|$X265 -b:v 8M -pix_fmt yuv420p12le -tag:v hvc1|"
 "hevc_422_10_1080p30|mp4|1920x1080|30|$X265 -b:v 8M -pix_fmt yuv422p10le -tag:v hvc1|"
 "hevc_444_1080p30|mp4|1920x1080|30|$X265 -b:v 8M -pix_fmt yuv444p -tag:v hvc1|"
 "hevc_main_portrait_1080x1920|mp4|1080x1920|30|$X265 -b:v 6M -pix_fmt yuv420p -tag:v hvc1|"
 "vp8_720p30|webm|1280x720|30|-c:v libvpx -deadline realtime -cpu-used 6 -b:v 4M -pix_fmt yuv420p|"
 "vp9_p0_720p30|webm|1280x720|30|$VP9 -b:v 3M -pix_fmt yuv420p|"
 "vp9_p0_1080p30|webm|1920x1080|30|$VP9 -b:v 6M -pix_fmt yuv420p|"
 "vp9_p0_1080p60|webm|1920x1080|60|$VP9 -b:v 8M -pix_fmt yuv420p|"
 "vp9_p0_2160p30|webm|3840x2160|30|$VP9 -b:v 15M -pix_fmt yuv420p|"
 "vp9_p2_10_1080p30|webm|1920x1080|30|$VP9 -b:v 6M -pix_fmt yuv420p10le|"
 "vp9_p1_444_1080p30|webm|1920x1080|30|$VP9 -b:v 8M -pix_fmt yuv444p|"
 "av1_720p30|mp4|1280x720|30|$AV1 -b:v 3M -pix_fmt yuv420p|"
 "av1_1080p30|mp4|1920x1080|30|$AV1 -b:v 5M -pix_fmt yuv420p|"
 "av1_1080p60|mp4|1920x1080|60|$AV1 -b:v 8M -pix_fmt yuv420p|"
 "av1_2160p30|mp4|3840x2160|30|$AV1 -b:v 12M -pix_fmt yuv420p|"
 "av1_10_1080p30|mp4|1920x1080|30|$AV1 -b:v 5M -pix_fmt yuv420p10le|"
 "mpeg1_720p30|mpg|1280x720|30|-c:v mpeg1video -b:v 8M -pix_fmt yuv420p|"
 "mpeg2_720p30_ts|ts|1280x720|30|-c:v mpeg2video -b:v 8M -pix_fmt yuv420p|"
 "mpeg2_1080p30_mpg|mpg|1920x1080|30|-c:v mpeg2video -b:v 15M -pix_fmt yuv420p|"
 "mpeg2_1080p30_ts|ts|1920x1080|30|-c:v mpeg2video -b:v 15M -pix_fmt yuv420p|"
 "mpeg4_xvid_720p30_avi|avi|1280x720|30|-c:v libxvid -b:v 4M -vtag XVID -pix_fmt yuv420p|"
 "mpeg4_xvid_1080p30_avi|avi|1920x1080|30|-c:v libxvid -b:v 8M -vtag XVID -pix_fmt yuv420p|"
 "mpeg4_divx_720p30_avi|avi|1280x720|30|-c:v mpeg4 -b:v 4M -vtag DIVX -pix_fmt yuv420p|"
 "mpeg4_720p30_mp4|mp4|1280x720|30|-c:v mpeg4 -b:v 4M -pix_fmt yuv420p|"
 "msmpeg4v2_480p30_avi|avi|854x480|30|-c:v msmpeg4v2 -b:v 2M -pix_fmt yuv420p|"
 "wmv1_720p30_wmv|wmv|1280x720|30|-c:v wmv1 -b:v 4M -pix_fmt yuv420p|"
 "wmv2_720p30_wmv|wmv|1280x720|30|-c:v wmv2 -b:v 4M -pix_fmt yuv420p|"
 "wmv2_1080p30_asf|asf|1920x1080|30|-c:v wmv2 -b:v 8M -pix_fmt yuv420p|"
 "mjpeg_720p30_avi|avi|1280x720|30|-c:v mjpeg -q:v 5 -pix_fmt yuvj420p|"
 "mjpeg_1080p30_mov|mov|1920x1080|30|-c:v mjpeg -q:v 5 -pix_fmt yuvj422p -strict -1|"
 "prores_720p30_mov|mov|1280x720|30|-c:v prores_ks -profile:v 2 -pix_fmt yuv422p10le|"
 "prores_1080p30_mov|mov|1920x1080|30|-c:v prores_ks -profile:v 2 -pix_fmt yuv422p10le|"
 "dnxhd_1080p30_mov|mov|1920x1080|30|-c:v dnxhd -b:v 120M -pix_fmt yuv422p|"
 "theora_720p30_ogv|ogv|1280x720|30|-c:v libtheora -b:v 4M -pix_fmt yuv420p|"
 "h263_cif_flv|flv|352x288|30|-c:v flv -b:v 1M -pix_fmt yuv420p|"
)
# video with an audio track: name|ext|audio args (H.264 High 720p30 picture)
A=(
 "h264_aac_mp4|mp4|-c:a aac -b:a 128k"
 "h264_mp3_mp4|mp4|-c:a libmp3lame -b:a 128k"
 "h264_opus_mkv|mkv|-c:a libopus -b:a 96k"
 "h264_vorbis_mkv|mkv|-c:a libvorbis -b:a 128k"
 "h264_flac_mkv|mkv|-c:a flac"
 "h264_ac3_mp4|mp4|-c:a ac3 -b:a 192k"
 "h264_eac3_mp4|mp4|-c:a eac3 -b:a 192k"
 "h264_pcm_mov|mov|-c:a pcm_s16le"
 "h264_mp2_ts|ts|-c:a mp2 -b:a 192k"
 "h264_aac_5.1_mp4|mp4|-c:a aac -b:a 256k -ac 6"
 "h264_aac_48k_8ch_mkv|mkv|-c:a aac -b:a 384k -ac 8"
 "vp9_opus_webm|webm|-c:a libopus -b:a 96k"
 "vp9_vorbis_webm|webm|-c:a libvorbis -b:a 128k"
 "wmv2_wmav2_wmv|wmv|-c:a wmav2 -b:a 128k"
)
# audio-only: name|ext|audio args
O=(
 "audio_aac_m4a|m4a|-c:a aac -b:a 128k"
 "audio_mp3|mp3|-c:a libmp3lame -b:a 192k"
 "audio_opus_ogg|opus|-c:a libopus -b:a 96k"
 "audio_vorbis_ogg|ogg|-c:a libvorbis -b:a 128k"
 "audio_flac|flac|-c:a flac"
 "audio_ac3|ac3|-c:a ac3 -b:a 192k"
 "audio_wav|wav|-c:a pcm_s16le"
 "audio_alac_m4a|m4a|-c:a alac"
 "audio_wma_wma|wma|-c:a wmav2 -b:a 128k"
 "audio_mp2|mp2|-c:a mp2 -b:a 192k"
)
for c in "${V[@]}"; do
  IFS='|' read -r name ext size fps vargs aargs <<<"$c"
  f="$OUT/$name.$ext"
  [ -s "$f" ] && continue
  # shellcheck disable=SC2086
  ffmpeg -hide_banner -loglevel error -nostdin -y -f lavfi -i "mandelbrot=size=$size:rate=$fps" -t "$SEC" $vargs -an "$f" 2>>"$OUT/failed.txt" || { echo "FAILED $name" >> "$OUT/failed.txt"; rm -f -- "$f"; }
done
for c in "${A[@]}"; do
  IFS='|' read -r name ext aargs <<<"$c"
  f="$OUT/$name.$ext"
  [ -s "$f" ] && continue
  case $name in
    vp9*) venc="$VP9 -b:v 3M -pix_fmt yuv420p" ;;
    wmv2*) venc="-c:v wmv2 -b:v 4M -pix_fmt yuv420p" ;;
    *) venc="$X264 -profile:v high -level 3.1 -b:v 4M -pix_fmt yuv420p" ;;
  esac
  # shellcheck disable=SC2086
  ffmpeg -hide_banner -loglevel error -nostdin -y -f lavfi -i "mandelbrot=size=1280x720:rate=30" -f lavfi -i "sine=frequency=440:sample_rate=48000" -t "$SEC" $venc $aargs "$f" 2>>"$OUT/failed.txt" || { echo "FAILED $name" >> "$OUT/failed.txt"; rm -f -- "$f"; }
done
for c in "${O[@]}"; do
  IFS='|' read -r name ext aargs <<<"$c"
  f="$OUT/$name.$ext"
  [ -s "$f" ] && continue
  # shellcheck disable=SC2086
  ffmpeg -hide_banner -loglevel error -nostdin -y -f lavfi -i "sine=frequency=440:sample_rate=48000" -t "$SEC" $aargs "$f" 2>>"$OUT/failed.txt" || { echo "FAILED $name" >> "$OUT/failed.txt"; rm -f -- "$f"; }
done
# Manifest from ffprobe (argument lists, no shell)
python3 -I - "$OUT" <<'PY'
import json, os, subprocess, sys
out = sys.argv[1]
entries = []
for fname in sorted(os.listdir(out)):
    path = os.path.join(out, fname)
    if fname in ('manifest.json', 'failed.txt') or fname.startswith('.'):
        continue
    info = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", "--", path],
                                     capture_output=True, text=True).stdout or '{}')
    v = next((s for s in info.get('streams', []) if s['codec_type'] == 'video'), None)
    a = next((s for s in info.get('streams', []) if s['codec_type'] == 'audio'), None)
    fps = 0
    if v and v.get('avg_frame_rate', '0/0') not in ('0/0', '0/1'):
        n, d = v['avg_frame_rate'].split('/'); fps = round(int(n) / int(d), 3)
    entries.append({"name": os.path.splitext(fname)[0], "file": fname, "kind": "video" if v else "audio",
                    "vcodec": v and v['codec_name'], "profile": v and v.get('profile'), "pix_fmt": v and v.get('pix_fmt'),
                    "acodec": a and a['codec_name'], "width": v and v['width'], "height": v and v['height'], "fps": fps,
                    "bytes": os.path.getsize(path)})
with open(os.path.join(out, "manifest.json"), "w", encoding="utf-8") as f:
    json.dump(entries, f, indent=1)
print(len(entries), "files")
PY
cat "$OUT/failed.txt"
