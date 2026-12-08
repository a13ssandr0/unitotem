# Format matrix of the native viewer

Measured 2026-12-08 on a Pi 3 (1 GB, dummy 1280x800 output), a Pi 4 and a Pi 5 (1920x1080) and an amd64 PC (Intel Iris Xe, VA-API), all with own Qt 6.12.1 and the real viewer window.

## Method
- `tools/decode-bench/make-matrix.sh OUT [SECONDS]` writes 76 video and 10 audio-only files (H.264 baseline, main, high, 10-bit, 4:2:2, 4:4:4; HEVC Main, Main10, Main12, 4:2:2, 4:4:4; VP8; VP9 profiles 0 to 2; AV1 8 and 10-bit; MPEG-1, MPEG-2, MPEG-4 part 2, MS-MPEG4, WMV1, WMV2, MJPEG, ProRes, DNxHD, Theora, H.263; mp4, mkv, mov, ts, flv, avi, wmv, asf, webm; 14 videos with AAC, AAC 5.1 and 8 channels, MP3, Opus, Vorbis, FLAC, AC-3, E-AC-3, PCM, MP2, WMA). `make-images.sh OUT` writes 34 images (JPEG baseline, progressive, CMYK, gray, 8000x6000; PNG 8 and 16-bit, alpha, palette, interlaced; WebP; GIF; APNG; AVIF; HEIC; BMP; TIFF; ICO; JPEG XL; SVG). All 5 s clips of ffmpeg's `mandelbrot` picture. Not generated: WMV3, VC-1 (no encoder), 12-bit H.264.
- A measurement-only driver subclasses the product `BenchRunner` (real window, panes, `VideoView`, `AudioView`, `ImageView`, manager stopped) and plays each clip looped for 12 s after a 1.5 s warm-up: frames at the sink, dropped frames, busy cores of 4 from `/proc/stat`, decoder path from the Qt log, time to first frame, mean luma and spread of the window picture (a flat or black picture is reported). Videos with audio and audio-only files play unmuted at volume 0.02. Images: load time, process RSS growth, 3 s of CPU.
- Verdict: ok = at least 95 % of the clip's fps; marginal = 75-95 %; no = below 75 %; FAIL = the viewer reported an error or died. Cells read `verdict fps cores path` (`hw` V4L2, `va` VA-API, `sw` software, `?` not classified). One run per clip: differences of a few tenths of a core are noise, and the loop restart adds 1-3 dropped frames to every H.264 figure.

## Findings
- Every video codec and container tried plays on the four boards; limits are CPU, memory on a Pi 3 and CMA on a Pi 5. The earlier statement that HEVC does not play on a Pi no longer holds.
- Pi 3: H.264 in hardware with zero copy (1080p30 0.45 cores, 1080p50 0.42, 1080p60 55 fps); HEVC, VP9, AV1 in software, 720p30 only (1.9-2.3 cores); 10-bit, 4:2:2, 4:4:4 and 2160p drop or fail; software 4:2:2 10-bit 1080p H.264 and a 48 MP progressive JPEG kill the viewer (1 GB RAM); the board was unreachable for minutes during software HEVC 2160p.
- Pi 4: H.264 and HEVC (Main, Main10) in hardware, H.264 1080p60 0.69 cores, HEVC 2160p30 1.21; VP9 1080p60 2.24 and AV1 1080p30 1.37 in software; H.264 2160p30 23 fps (software); 4:2:2, 4:4:4 and 10-bit H.264 in software at 2.0-2.7 cores.
- Pi 5: HEVC 8-bit in hardware (1080p60 0.28); H.264, VP9, AV1 in software, 2160p30 at 1.7 cores; HEVC Main10 and 1080x1920 HEVC fail with "Failed to alloc from dma-heap: Cannot allocate memory" (CMA 64 MB, also in a fresh process) and HEVC 2160p30 stopped the viewer twice.
- PC: VA-API for H.264 (1080p60 0.12 cores, 2160p30 0.09), HEVC (also 4:2:2, 4:4:4, 12-bit), VP9, AV1, MPEG-2, VP8, MJPEG; software for ProRes, DNxHD, MS-MPEG4, WMV, Theora, H.263.
- Looped short MPEG-TS clips play 8.6-9 fps with H.264 (30 fps in a 40 s file) and MPEG-1/2 28 fps: the loop restart stalls; avoid short looped TS files.
- Audio: all ten audio-only codecs and the audio of every video clip play on the four boards. A Pi 3 and a Pi 4 without a display have only the dummy sink; a Pi 5 and the PC have an HDMI sink (sound was not heard or recorded). Sync is in native-viewer.md (Audio/video sync).
- Images: AVIF and HEIC do not decode (no plugin in the own Qt image-format set); everything else does, including JPEG XL, CMYK JPEG, 16-bit PNG, ICO, SVG, animated GIF, WebP and APNG. A 48 MP image costs +310 to +640 MB RSS: 8000x6000 baseline JPEG loads in 3.0 s on a Pi 3, 1.2 s on a Pi 4, 0.6 s on a Pi 5, 0.19 s on the PC (PNG 11, 4.2, 2.2, 0.64 s; WebP 9.5, 3.7, 1.7, 0.41 s); the progressive one killed a Pi 3. A 4000-circle SVG loads in 4.0 s on a Pi 3, 1.7 s on a Pi 4, 0.8 s on a Pi 5, 0.24 s on the PC.

## Native against the retired viewer (CEF numbers from the earlier phases, not rerun)
| Clip | CEF Pi 3 | Native Pi 3 | CEF Pi 4 | Native Pi 4 | CEF Pi 5 | Native Pi 5 |
|---|---|---|---|---|---|---|
| H.264 720p30 | 28.7 fps, 14/357 dropped, 3.4 cores | 30 fps, 0.67 hw | 0.87 cores sw | 30 fps, 0.29 hw | 0.40 | 30 fps, 0.26 sw |
| H.264 1080p30 | 11.4 fps, 133/266 dropped, 3.7 | 30 fps, 0.45 hw | 1.53 sw | 30 fps, 0.25 hw | 0.67 | 30 fps, 0.61 sw |
| H.264 1080p60 | not run | 55 fps, 0.58 | 44.3 fps, 35/600 dropped, 3.5 | 60 fps, 0.69 hw | 59 fps, 1.48 | 60 fps, 0.87 |
| H.264 2160p30 | not run | 9 fps | not run | 23 fps, 3.83 sw | 30 fps, 2.37 | 30 fps, 1.72 |
| HEVC 1080p30 | unplayable | 25 fps, 3.83 sw | unplayable | 30 fps, 0.38 hw | unplayable | 30 fps, 0.22 hw |
| VP9 1080p30 | 12.4 fps, 138/277 dropped, 3.5 | 30 fps, 2.79 sw | 1.82 | 30 fps, 1.07 | 0.75 | 30 fps, 0.46 |
| AV1 1080p30 | not run | 22 fps, 3.15 | 2.02 | 30 fps, 1.37 | 0.76 | 30 fps, 0.58 |

CEF counted cores net of idle and native counts the whole board from `/proc/stat`: differences of a few tenths of a core are not significant. Nothing plays slower than with CEF. The native player also plays avi, wmv, asf, mpeg-ts, mov, mkv and ogv with MPEG-4, WMV, MPEG-2, MJPEG, ProRes, DNxHD and Theora, which CEF did not, and the PC decodes on VA-API where CEF was software.

## Recommended formats
- All boards: MP4 or MKV, H.264 High 8-bit 4:2:0 with AAC audio, constant frame rate (24, 25, 30, 50 or 60). Pi 3: 720p30, or 1080p up to 50 fps (zero copy). Pi 4: up to 1080p60. Pi 5: up to 2160p30 (software, 1.7 cores) or 1080p60. PC: any (VA-API).
- HEVC 8-bit: a Pi 4 up to 2160p30 and 1080p60 in hardware; a Pi 5 up to 1080p60 in hardware (CMA caveat); not on a Pi 3 above 720p30.
- Images: JPEG, PNG, WebP, GIF, APNG, BMP, TIFF, SVG, ICO and JPEG XL work; convert AVIF and HEIC to WebP or JPEG. Keep stills at screen size or smaller (a Pi 3 has 1 GB of RAM).
- Avoid: short looped MPEG-TS and MPEG-1/2 files, 10-bit, 4:2:2 and 4:4:4 on a Pi 3, video above 1080p30 on a Pi 3, AV1 above 720p on a Pi 3, ProRes and MJPEG 1080p on a Pi 3.

## Upload check
`manager/utils/system/media_limits.py` holds the (pixels, fps) steps measured clean (95 % of the clip fps and under 2.5 cores) per codec and board class; no codec is refused (`fail` is empty); the recommendation stays H.264 at 720p30 on a Pi 3 and 1080p30 on a Pi 4 and Pi 5. The big-output rules (output above 1080p) were measured with the retired viewer and the native viewer was not measured on such an output. The upload check reads codec, size and rate, not bit depth or chroma format, so it cannot warn about 10-bit, 4:2:2 or 4:4:4 on a Pi 3.

## Tables per clip
### video
| clip | Pi 3 | Pi 4 | Pi 5 | PC |
|---|---|---|---|---|
| av1_1080p30 | no 22fps 3.15c sw | ok 30fps 1.37c sw | ok 30fps 0.58c sw | ok 30fps 0.04c va |
| av1_1080p60 | no 27fps 2.56c sw | ok 61fps 2.49c sw | ok 60fps 1.04c sw | ok 60fps 0.09c va |
| av1_10_1080p30 | no 18fps 2.42c sw | ok 30fps 1.89c sw | ok 30fps 0.78c sw | ok 30fps 0.17c va |
| av1_2160p30 | no 8fps 3.08c sw | no 20fps 2.59c sw | ok 30fps 1.68c sw | ok 30fps 0.11c va |
| av1_720p30 | ok 30fps 1.86c sw | ok 30fps 0.73c sw | ok 30fps 0.3c sw | ok 30fps 0.06c va |
| dnxhd_1080p30_mov | ok 30fps 2.22c sw | ok 30fps 1.35c sw | ok 30fps 0.46c sw | ok 30fps 0.32c sw |
| h263_cif_flv | ok 30fps 0.23c sw | ok 30fps 0.16c sw | ok 30fps 0.02c sw | ok 30fps 0.15c sw |
| h264_base_1080p30 | ok 30fps 1.26c hw | ok 30fps 0.46c hw | ok 30fps 0.35c sw | ok 30fps 0.08c va |
| h264_base_720p30 | ok 30fps 0.7c hw | ok 30fps 0.23c hw | ok 30fps 0.32c sw | ok 30fps 0.03c va |
| h264_high10_1080p30 | no 22fps 3.85c sw | ok 30fps 2.38c sw | ok 30fps 0.8c sw | ok 30fps 0.29c ? |
| h264_high422_1080p30 | marginal 24fps 3.84c sw | ok 30fps 1.64c sw | ok 30fps 0.61c sw | ok 30fps 0.29c ? |
| h264_high422_10_1080p30 | FAIL viewer process killed by the k | no 13fps 2.08c sw | ok 30fps 1.8c sw | ok 30fps 0.58c ? |
| h264_high444_1080p30 | no 11fps 3.5c sw | ok 30fps 2.69c sw | ok 30fps 0.97c sw | ok 30fps 0.37c ? |
| h264_high_1080p24 | ok 24fps 0.9c hw | ok 24fps 0.17c hw | ok 24fps 0.44c sw | ok 24fps 0.06c va |
| h264_high_1080p25 | ok 25fps 0.57c hw | ok 25fps 0.24c hw | ok 25fps 0.34c sw | ok 25fps 0.24c va |
| h264_high_1080p30 | ok 30fps 0.45c hw | ok 30fps 0.25c hw | ok 30fps 0.61c sw | ok 30fps 0.1c va |
| h264_high_1080p50 | ok 50fps 0.42c hw | ok 50fps 1.15c hw | ok 50fps 0.89c sw | ok 50fps 0.29c va |
| h264_high_1080p60 | marginal 55fps 0.58c hw | ok 60fps 0.69c hw | ok 60fps 0.87c sw | ok 60fps 0.12c va |
| h264_high_1366x768 | ok 30fps 0.37c hw | ok 30fps 0.26c hw | ok 30fps 0.3c sw | ok 30fps 0.16c va |
| h264_high_1918x1078 | ok 30fps 0.43c hw | ok 30fps 0.28c hw | ok 30fps 0.5c sw | ok 30fps 0.1c va |
| h264_high_2160p30 | no 9fps 3.91c sw | marginal 23fps 3.83c sw | ok 30fps 1.72c sw | ok 30fps 0.09c va |
| h264_high_720p30 | ok 30fps 0.67c hw | ok 30fps 0.29c hw | ok 30fps 0.26c sw | ok 30fps 0.12c va |
| h264_high_720p30_flv | ok 30fps 0.73c hw | ok 30fps 0.3c hw | ok 30fps 0.23c sw | ok 30fps 0.05c va |
| h264_high_720p30_mkv | ok 30fps 0.67c hw | ok 30fps 0.34c hw | ok 30fps 0.26c sw | ok 30fps 0.14c va |
| h264_high_720p30_mov | ok 30fps 0.68c hw | ok 30fps 0.47c hw | ok 30fps 0.26c sw | ok 30fps 0.07c va |
| h264_high_720p30_ts | no 10fps 0.33c hw | no 9fps 0.39c hw | no 9fps 2.62c sw | no 9fps 0.46c va |
| h264_high_854x480 | ok 30fps 0.42c hw | ok 30fps 0.59c hw | ok 30fps 0.16c sw | ok 30fps 0.05c va |
| h264_high_portrait_1080x1920 | ok 30fps 1.37c hw | ok 30fps 0.32c hw | ok 30fps 0.48c sw | ok 30fps 0.14c va |
| h264_main_1080p30 | ok 30fps 1.97c hw | ok 30fps 0.29c hw | ok 30fps 0.49c sw | ok 30fps 0.1c va |
| hevc_422_10_1080p30 | no 5fps 3.14c ? | no 13fps 2.77c ? | ok 30fps 3.0c ? | ok 30fps 0.36c va |
| hevc_444_1080p30 | no 12fps 3.68c ? | marginal 27fps 3.8c ? | ok 30fps 1.24c ? | ok 30fps 0.3c va |
| hevc_main10_1080p30 | no 13fps 3.84c ? | ok 30fps 0.74c hw | FAIL Cannot allocate memory | ok 30fps 0.13c va |
| hevc_main12_1080p30 | no 11fps 3.93c ? | marginal 28fps 3.77c ? | ok 30fps 2.04c ? | ok 30fps 0.26c va |
| hevc_main_1080p30 | marginal 25fps 3.83c ? | ok 30fps 0.38c hw | ok 30fps 0.22c hw | ok 30fps 0.1c va |
| hevc_main_1080p60 | no 21fps 3.93c ? | ok 60fps 0.8c hw | ok 60fps 0.28c hw | ok 60fps 0.13c va |
| hevc_main_2160p30 | no 8fps 3.94c ? | ok 30fps 1.21c hw | FAIL viewer stopped responding or w | ok 30fps 0.07c va |
| hevc_main_720p30 | ok 30fps 2.0c ? | ok 30fps 0.24c hw | ok 30fps 0.11c hw | ok 30fps 0.14c va |
| hevc_main_portrait_1080x1920 | marginal 25fps 3.81c ? | ok 30fps 0.42c hw | FAIL Cannot allocate memory | ok 30fps 0.04c va |
| mjpeg_1080p30_mov | no 18fps 2.05c sw | ok 30fps 1.29c sw | ok 30fps 0.61c sw | ok 30fps 0.08c va |
| mjpeg_720p30_avi | ok 30fps 1.26c sw | ok 30fps 0.53c sw | ok 30fps 0.25c sw | ok 30fps 0.06c va |
| mpeg1_720p30 | marginal 28fps 0.69c sw | marginal 28fps 0.3c sw | marginal 28fps 0.11c sw | marginal 28fps 0.17c sw |
| mpeg2_1080p30_mpg | marginal 28fps 2.21c sw | marginal 28fps 0.56c sw | marginal 28fps 0.25c sw | marginal 28fps 0.09c va |
| mpeg2_1080p30_ts | marginal 28fps 1.34c sw | marginal 28fps 0.61c sw | marginal 28fps 0.27c sw | marginal 28fps 0.08c va |
| mpeg2_720p30_ts | marginal 28fps 0.67c sw | marginal 28fps 0.3c sw | marginal 28fps 0.13c sw | marginal 28fps 0.09c va |
| mpeg4_720p30_mp4 | ok 30fps 0.3c hw | ok 30fps 0.33c sw | ok 30fps 0.13c sw | ok 30fps 0.13c ? |
| mpeg4_divx_720p30_avi | ok 30fps 0.31c hw | ok 30fps 0.3c sw | ok 30fps 0.13c sw | ok 30fps 0.13c ? |
| mpeg4_xvid_1080p30_avi | ok 30fps 0.6c hw | ok 30fps 0.59c sw | ok 30fps 0.27c sw | ok 30fps 0.13c ? |
| mpeg4_xvid_720p30_avi | ok 30fps 0.4c hw | ok 30fps 0.37c sw | ok 30fps 0.14c sw | ok 30fps 0.11c ? |
| msmpeg4v2_480p30_avi | ok 30fps 0.38c sw | ok 30fps 0.2c sw | ok 30fps 0.23c sw | ok 30fps 0.1c sw |
| prores_1080p30_mov | no 5fps 2.69c sw | no 14fps 1.85c sw | ok 30fps 1.75c sw | ok 30fps 0.52c sw |
| prores_720p30_mov | no 13fps 2.06c sw | ok 30fps 1.9c sw | ok 30fps 0.82c sw | ok 30fps 0.29c sw |
| theora_720p30_ogv | ok 30fps 2.03c sw | ok 30fps 0.44c sw | ok 30fps 0.21c sw | ok 30fps 0.12c sw |
| vp8_720p30 | ok 30fps 0.84c sw | ok 30fps 0.39c sw | ok 30fps 0.2c sw | ok 30fps 0.09c va |
| vp9_p0_1080p30 | ok 30fps 2.79c sw | ok 30fps 1.07c sw | ok 30fps 0.46c sw | ok 30fps 0.09c va |
| vp9_p0_1080p60 | no 38fps 3.73c sw | ok 60fps 2.24c sw | ok 60fps 0.87c sw | ok 60fps 0.15c va |
| vp9_p0_2160p30 | no 12fps 3.78c sw | marginal 26fps 3.75c sw | ok 30fps 1.7c sw | ok 30fps 0.1c va |
| vp9_p0_720p30 | ok 30fps 2.33c sw | ok 30fps 0.59c sw | ok 30fps 0.21c sw | ok 30fps 0.06c va |
| vp9_p1_444_1080p30 | no 13fps 2.89c sw | ok 30fps 2.26c sw | ok 30fps 1.07c sw | ok 30fps 0.37c va |
| vp9_p2_10_1080p30 | marginal 25fps 3.65c sw | ok 30fps 1.91c sw | ok 30fps 0.74c sw | ok 30fps 0.06c va |
| wmv1_720p30_wmv | ok 30fps 0.71c sw | ok 30fps 0.29c sw | ok 30fps 0.17c sw | ok 30fps 0.12c sw |
| wmv2_1080p30_asf | marginal 28fps 1.46c sw | ok 30fps 0.71c sw | ok 30fps 0.26c sw | ok 30fps 0.25c sw |
| wmv2_720p30_wmv | ok 30fps 0.75c sw | ok 30fps 0.36c sw | ok 30fps 0.3c sw | ok 30fps 0.06c sw |

### video with audio
| clip | Pi 3 | Pi 4 | Pi 5 | PC |
|---|---|---|---|---|
| h264_aac_48k_8ch_mkv | ok 30fps 0.77c hw | ok 30fps 0.32c hw | ok 30fps 0.29c sw | ok 30fps 0.14c va |
| h264_aac_5_1_mp4 | ok 30fps 0.71c hw | ok 30fps 0.32c hw | ok 30fps 0.28c sw | ok 30fps 0.36c va |
| h264_aac_mp4 | ok 30fps 0.71c hw | ok 30fps 0.29c hw | ok 30fps 0.27c sw | ok 30fps 0.18c va |
| h264_ac3_mp4 | ok 30fps 0.8c hw | ok 30fps 0.28c hw | ok 30fps 0.39c sw | ok 30fps 0.19c va |
| h264_eac3_mp4 | ok 30fps 1.43c hw | ok 30fps 0.33c hw | ok 30fps 0.3c sw | ok 30fps 0.06c va |
| h264_flac_mkv | ok 30fps 0.98c hw | ok 30fps 0.75c hw | ok 30fps 0.25c sw | ok 30fps 0.09c va |
| h264_mp2_ts | no 9fps 0.74c hw | no 9fps 0.09c hw | no 9fps 0.27c sw | no 9fps 0.07c va |
| h264_mp3_mp4 | ok 30fps 1.02c hw | ok 30fps 0.4c hw | ok 30fps 0.25c sw | ok 30fps 0.11c va |
| h264_opus_mkv | ok 30fps 0.74c hw | ok 30fps 0.3c hw | ok 30fps 0.26c sw | ok 30fps 0.1c va |
| h264_pcm_mov | ok 30fps 0.71c hw | ok 30fps 0.36c hw | ok 30fps 0.26c sw | ok 30fps 0.14c va |
| h264_vorbis_mkv | ok 30fps 0.67c hw | ok 30fps 0.29c hw | ok 30fps 0.26c sw | ok 30fps 0.11c va |
| vp9_opus_webm | ok 30fps 1.37c sw | ok 30fps 0.58c sw | ok 30fps 0.26c sw | ok 30fps 0.14c va |
| vp9_vorbis_webm | ok 30fps 1.31c sw | ok 30fps 0.56c sw | ok 30fps 0.28c sw | ok 30fps 0.12c va |
| wmv2_wmav2_wmv | ok 30fps 0.81c sw | ok 30fps 0.4c sw | ok 30fps 0.3c sw | ok 30fps 0.14c sw |

### audio
| clip | Pi 3 | Pi 4 | Pi 5 | PC |
|---|---|---|---|---|
| audio_aac_m4a | 0.05c | 0.01c | 0.02c | 0.11c |
| audio_ac3 | 0.12c | 0.11c | 0.04c | 0.14c |
| audio_alac_m4a | 0.17c | 0.01c | 0.01c | 0.01c |
| audio_flac | 0.04c | 0.07c | 0.03c | 0.19c |
| audio_mp2 | 0.04c | 0.02c | 0.0c | 0.01c |
| audio_mp3 | 0.05c | 0.0c | 0.03c | 0.01c |
| audio_opus_ogg | 0.13c | 0.05c | 0.03c | 0.15c |
| audio_vorbis_ogg | 0.05c | 0.0c | 0.05c | 0.03c |
| audio_wav | 0.05c | 0.0c | 0.48c | 0.05c |
| audio_wma_wma | 0.04c | 0.01c | 0.01c | 0.04c |

### images (load ms / RSS growth MB)
| image | Pi 3 | Pi 4 | Pi 5 | PC |
|---|---|---|---|---|
| apng_animated_720p | 574 ms / +7 | 110 ms / +0 | 49 ms / +11 | 29 ms / +8 |
| avif_1080p | FAIL | FAIL | FAIL | FAIL |
| avif_4000x3000 | FAIL | FAIL | FAIL | FAIL |
| bmp24_1080p | 352 ms / +20 | 39 ms / +0 | 31 ms / +8 | 9 ms / +12 |
| bmp_1080p | 383 ms / +24 | 43 ms / +0 | 23 ms / +24 | 8 ms / +0 |
| gif_animated_360p | 167 ms / +2 | 31 ms / +0 | 16 ms / +6 | 6 ms / +4 |
| gif_animated_720p | 546 ms / +11 | 81 ms / +0 | 42 ms / +18 | 17 ms / +17 |
| gif_static_360p | 56 ms / +1 | 16 ms / +0 | 8 ms / +2 | 4 ms / +0 |
| heic_1080p | FAIL | FAIL | FAIL | FAIL |
| ico_256 | 30 ms / +0 | 8 ms / +0 | 8 ms / +1 | 1 ms / +0 |
| jpeg_8000x6000 | 3029 ms / +309 | 1217 ms / +366 | 585 ms / +372 | 186 ms / +373 |
| jpeg_baseline_1080p | 140 ms / +19 | 35 ms / +0 | 20 ms / +18 | 11 ms / +7 |
| jpeg_cmyk_1080p | 381 ms / +24 | 128 ms / +4 | 80 ms / +24 | 29 ms / +8 |
| jpeg_gray_1080p | 76 ms / +20 | 25 ms / +0 | 14 ms / +10 | 5 ms / +0 |
| jpeg_progressive_1080p | 163 ms / +8 | 60 ms / +0 | 33 ms / +22 | 12 ms / +0 |
| jpeg_progressive_8000x6000 | FAIL | 2921 ms / +542 | 1406 ms / +638 | 358 ms / +368 |
| jxl_1080p | 220 ms / +23 | 84 ms / +0 | 47 ms / +16 | 22 ms / +0 |
| png16_1080p | 213 ms / +24 | 82 ms / +0 | 46 ms / +16 | 24 ms / +0 |
| png8_palette_1080p | 89 ms / +8 | 31 ms / +0 | 17 ms / +10 | 7 ms / +0 |
| png_1080p | 181 ms / +0 | 83 ms / +0 | 46 ms / +16 | 22 ms / +0 |
| png_2160p | 1150 ms / +64 | 609 ms / +28 | 302 ms / +64 | 73 ms / +49 |
| png_8000x6000 | 11156 ms / +258 | 4165 ms / +391 | 2212 ms / +384 | 644 ms / +363 |
| png_alpha_1080p | 205 ms / +24 | 91 ms / +0 | 48 ms / +32 | 24 ms / +8 |
| png_interlaced_1080p | 337 ms / +24 | 140 ms / +0 | 77 ms / +16 | 28 ms / +0 |
| svg_complex | 4020 ms / +29 | 1736 ms / +0 | 819 ms / +22 | 242 ms / +9 |
| svg_simple | 96 ms / +1 | 51 ms / +0 | 25 ms / +9 | 6 ms / +1 |
| tiff_jpeg_1080p | 139 ms / +1 | 56 ms / +0 | 31 ms / +16 | 11 ms / +0 |
| tiff_lzw_1080p | 167 ms / +3 | 77 ms / +3 | 43 ms / +10 | 14 ms / +0 |
| tiff_raw_1080p | 356 ms / +28 | 43 ms / +1 | 26 ms / +24 | 6 ms / +1 |
| webp_8000x6000 | 9452 ms / +323 | 3651 ms / +398 | 1665 ms / +397 | 408 ms / +344 |
| webp_alpha_1080p | 226 ms / +23 | 63 ms / +0 | 35 ms / +18 | 13 ms / +8 |
| webp_animated_1080p | 489 ms / +38 | 129 ms / +11 | 74 ms / +28 | 26 ms / +40 |
| webp_lossless_1080p | 234 ms / +26 | 66 ms / +0 | 40 ms / +9 | 13 ms / +0 |
| webp_lossy_1080p | 145 ms / +16 | 52 ms / +0 | 33 ms / +9 | 10 ms / +0 |
