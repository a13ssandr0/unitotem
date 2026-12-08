#!/bin/bash
# Image format matrix for the native viewer: one detailed picture (ffmpeg `mandelbrot` frame) in many formats and sizes.
#   tools/decode-bench/make-images.sh OUTDIR
# Writes OUTDIR/<name>.<ext>; failures are listed in OUTDIR/failed.txt. Run under
# `systemd-run --user --collect --wait -q -p MemoryMax=3G -p MemorySwapMax=0 -p RuntimeMaxSec=900`.
set -uo pipefail
OUT=${1:?usage: make-images.sh OUTDIR}
mkdir -p -- "$OUT"
: > "$OUT/failed.txt"
T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT
ff() { ffmpeg -hide_banner -loglevel error -nostdin -y "$@" 2>>"$OUT/failed.txt" || echo "FAILED ffmpeg $*" >> "$OUT/failed.txt"; }
im() { magick -limit memory 1GiB -limit map 1GiB "$@" 2>>"$OUT/failed.txt" || echo "FAILED magick $*" >> "$OUT/failed.txt"; }
ff -f lavfi -i "mandelbrot=size=1920x1080:rate=1" -frames:v 1 "$T/base.png"
im "$T/base.png" -filter Lanczos -resize 8000x6000! -attenuate 0.4 +noise Gaussian "$T/big.png"
ff -f lavfi -i "mandelbrot=size=1920x1080:rate=10" -t 2 "$T/anim_%02d.png"
B="$T/base.png"
im "$B" -quality 85 "$OUT/jpeg_baseline_1080p.jpg"
im "$B" -interlace Plane -quality 85 "$OUT/jpeg_progressive_1080p.jpg"
im "$B" -colorspace CMYK -quality 85 "$OUT/jpeg_cmyk_1080p.jpg"
im "$B" -colorspace Gray -quality 85 "$OUT/jpeg_gray_1080p.jpg"
im "$T/big.png" -quality 85 "$OUT/jpeg_8000x6000.jpg"
im "$T/big.png" -interlace Plane -quality 85 "$OUT/jpeg_progressive_8000x6000.jpg"
im "$B" "$OUT/png_1080p.png"
im "$B" -depth 16 "$OUT/png16_1080p.png"
im "$B" -alpha set -channel A -evaluate set 70% +channel "$OUT/png_alpha_1080p.png"
im "$B" -colors 256 "PNG8:$OUT/png8_palette_1080p.png"
im "$B" -interlace PNG "$OUT/png_interlaced_1080p.png"
im "$T/big.png" "$OUT/png_8000x6000.png"
im "$B" -resize 3840x2160 "$OUT/png_2160p.png"
im "$B" -quality 80 "$OUT/webp_lossy_1080p.webp"
im "$B" -define webp:lossless=true "$OUT/webp_lossless_1080p.webp"
im "$B" -alpha set -channel A -evaluate set 70% +channel -quality 80 "$OUT/webp_alpha_1080p.webp"
im "$T/big.png" -quality 80 "$OUT/webp_8000x6000.webp"
ff -framerate 10 -i "$T/anim_%02d.png" -c:v libwebp_anim -lossless 0 -q:v 70 -loop 0 "$OUT/webp_animated_1080p.webp"
ff -framerate 10 -i "$T/anim_%02d.png" -vf "scale=640:360,split[a][b];[a]palettegen[p];[b][p]paletteuse" -loop 0 "$OUT/gif_animated_360p.gif"
ff -framerate 10 -i "$T/anim_%02d.png" -vf "scale=1280:720,split[a][b];[a]palettegen[p];[b][p]paletteuse" -loop 0 "$OUT/gif_animated_720p.gif"
im "$B" -resize 640x360 -colors 256 "$OUT/gif_static_360p.gif"
ff -framerate 10 -i "$T/anim_%02d.png" -vf scale=1280:720 -plays 0 -f apng "$OUT/apng_animated_720p.png"
im "$B" -quality 60 "$OUT/avif_1080p.avif"
im "$T/big.png" -resize 4000x3000 -quality 60 "$OUT/avif_4000x3000.avif"
im "$B" -quality 60 "$OUT/heic_1080p.heic"
im "$B" "$OUT/bmp_1080p.bmp"
im "$B" "BMP3:$OUT/bmp24_1080p.bmp"
im "$B" -compress lzw "$OUT/tiff_lzw_1080p.tiff"
im "$B" -compress none "$OUT/tiff_raw_1080p.tiff"
im "$B" -compress jpeg "$OUT/tiff_jpeg_1080p.tiff"
im "$B" -resize 256x256 -define icon:auto-resize=256,64,32,16 "$OUT/ico_256.ico"
im "$B" -quality 60 "$OUT/jxl_1080p.jxl"
cat > "$OUT/svg_simple.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 1920 1080"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#0a5"/><stop offset="1" stop-color="#05a"/></linearGradient></defs><rect width="1920" height="1080" fill="url(#g)"/><circle cx="960" cy="540" r="400" fill="#fff" fill-opacity=".4"/><text x="960" y="560" font-size="120" text-anchor="middle" fill="#fff" font-family="DejaVu Sans">SVG test</text></svg>
SVG
python3 -I - "$OUT/svg_complex.svg" <<'PY'
import random, sys
random.seed(1)
parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 1920 1080"><rect width="1920" height="1080" fill="#123"/>']
for _ in range(4000):
    parts.append('<circle cx="%d" cy="%d" r="%d" fill="rgb(%d,%d,%d)" fill-opacity="0.5" stroke="#fff" stroke-width="1"/>' % (
        random.randrange(1920), random.randrange(1080), random.randrange(5, 120), *(random.randrange(256) for _ in range(3))))
parts.append('</svg>')
open(sys.argv[1], 'w').write(''.join(parts))
PY
ls -la -- "$OUT"
cat "$OUT/failed.txt"
