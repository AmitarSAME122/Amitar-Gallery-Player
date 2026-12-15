# Supported media formats and codec boundaries

Support is a combination of file extension recognition, the active playback backend, codecs packaged for the target and browser/OS capabilities. An extension match alone does not prove that a file decodes successfully.

## Media library categories

| Kind | Example extensions | Player / editor surface |
|---|---|---|
| Image | jpg, jpeg, png, webp, gif, bmp, heic/heif (platform dependent), svg | Image viewport, zoom, export, ProImageEditor |
| Video | mp4, m4v, mov, mkv, webm, avi, wmv, flv, mpeg, mpg, ts, m2ts, 3gp | media_kit/libmpv player, subtitles, tracks, frame capture, native edit/export |
| Audio | mp3, m4a, aac, wav, flac, ogg, opus, wma, aiff, alac, ac3 (backend dependent) | media_kit/libmpv player, track/output controls, native edit/export |

## Exact extension-classification lists

The following sets are read from the three classifiers in `lib/AmitarGalleryPlayer.dart`. They describe **library classification only**. They do not guarantee that an OS codec, libmpv build, browser decoder, image decoder, editor or exporter can open every file carrying the extension.

- **65 image extensions:** `jpg`, `jpeg`, `jpe`, `jfif`, `png`, `apng`, `gif`, `webp`, `bmp`, `dib`, `tif`, `tiff`, `tga`, `ico`, `psd`, `exr`, `pbm`, `pgm`, `ppm`, `pnm`, `pvr`, `svg`, `avif`, `heic`, `heif`, `jxl`, `qoi`, `cur`, `jp2`, `j2k`, `arw`, `cr2`, `cr3`, `dng`, `nef`, `nrw`, `orf`, `raf`, `rw2`, `pef`, `srw`, `3fr`, `ari`, `bay`, `cap`, `dcs`, `dcr`, `drf`, `eip`, `erf`, `fff`, `gpr`, `iiq`, `k25`, `kdc`, `mdc`, `mef`, `mos`, `mrw`, `obm`, `ptx`, `pxn`, `r3d`, `rwl`, `x3f`.
- **39 video extensions / stream-manifest or elementary-stream suffixes:** `mp4`, `m4v`, `mkv`, `webm`, `mov`, `qt`, `avi`, `mpeg`, `mpg`, `mpe`, `m2v`, `ts`, `m2ts`, `mts`, `mxf`, `3gp`, `3g2`, `ogv`, `flv`, `wmv`, `asf`, `vob`, `ifo`, `f4v`, `rm`, `rmvb`, `divx`, `m3u8`, `mpd`, `ism`, `ismv`, `isma`, `hevc`, `h264`, `h265`, `av1`, `y4m`, `ivf`, `nut`.
- **40 audio extensions / playlist or cue suffixes:** `mp3`, `aac`, `m4a`, `m4b`, `m4p`, `flac`, `wav`, `wave`, `aiff`, `aif`, `alac`, `ape`, `wv`, `mpc`, `oga`, `ogg`, `opus`, `spx`, `wma`, `amr`, `ac3`, `eac3`, `dts`, `tta`, `tak`, `dsf`, `dff`, `mid`, `midi`, `mka`, `caf`, `au`, `ra`, `ram`, `3ga`, `pls`, `cue`, `aob`, `mlp`, `thd`.
- **5 external subtitle-picker suffixes:** `.srt`, `.ass`, `.ssa`, `.vtt`, `.sub` (the picker currently accepts exactly these suffixes).

Some entries are not conventional media containers: `h264`, `h265`, `hevc`, `av1`, `y4m`, `ivf`, `pls` and `cue` are recognized for library categorization but may need a matching demuxer/stream parser and compatible elementary codec. Camera RAW extensions are recognized as image items, but actual preview/edit behavior depends on the decoder and platform. Do not infer support for every RAW maker/profile from the classifier.

### Capability layers

| Layer | What it means | What it does not mean |
|---|---|---|
| Extension recognition | An item is assigned Image / Video / Audio in the library | The bytes are valid, or the codec is installed |
| Original-file rendering | A platform image codec or player attempts to open the original | Every bit depth, RAW profile, HDR mode, damaged file or stream is supported |
| Generated thumbnail | `Image`/`flutter_svg`/`stream_thumbnail` creates a bounded preview on demand | Thumbnail generation implies full playback/edit/export support |
| Playback | Native targets use the packaged `media_kit`/libmpv binary; Web uses the browser media backend | All native libmpv codecs or all browser codecs are present on every target |
| Editing/export | The editor and the available native FFmpeg encoders accept a specific operation | The original format can always be re-encoded losslessly or on Web |

## Video export

The native editor exposes an explicit container + video encoder selector. The current UI maps only combinations that are intended for the bundled non-GPL `ffmpeg_kit_flutter_new_full` flavor:

| Container | Video encoder | Audio encoder | Notes |
|---|---|---|---|
| MP4 | H.264 via `libopenh264` or MPEG-4 Part 2 via `mpeg4` | AAC | `+faststart` is applied for progressive download |
| MKV | H.264 via `libopenh264`, HEVC via `libkvazaar`, AV1 via `libaom-av1`, or MPEG-4 Part 2 via `mpeg4` | AAC | Container supports multiple tracks; current export maps the first video and optional first audio track |
| WebM | VP9 via `libvpx-vp9` | Opus via `libopus` | WebM profile is intentionally limited to browser-friendly VP9/Opus |

The selected codec/container pair and quality level are validated by the controller before running FFmpeg. Encoder availability is still determined by the exact platform binary and architecture; a missing encoder returns a localized export error and the partial managed output is deleted. H.264 uses OpenH264 (not x264); HEVC uses Kvazaar (not x265). The full non-GPL flavor does not include GPL-only integrations such as x264, x265 or xvidcore. These profiles are lossy transcodes, not lossless compression. The three quality presets are approximate size/quality trade-offs and should not be treated as fixed output-size promises.

## Audio export

- MP3: `libmp3lame` quality mode.
- M4A: AAC at a configured bitrate.
- WAV: PCM signed 16-bit little-endian.

Trim, speed, gain and optional loudness normalization are applied before registering a new managed output.

## Platform notes

- Native FFmpeg transcoding is unavailable in Web in this build.
- Web playback uses the browser media stack; actual support varies by browser, operating system and codec licensing.
- Native media_kit/libmpv playback is broad but bounded by the packaged native libraries and device architecture.
- Container recognition, playback, thumbnail decode and export are distinct capabilities; a file can be listed even when a particular target cannot decode or transcode it.

## Browser-specific playback

Web playback uses the browser media element and is limited to codecs the active browser/OS combination can decode. Common MP4/H.264/AAC and WebM/VP8-or-VP9/Opus files are often supported, but support varies by browser version, OS build and licensing. A file being recognized by the gallery does not guarantee that the current browser can decode it. Web import persists selected file bytes (up to 256 MiB per file) and generates a temporary Blob URL only when playing. The multi-view workspace uses a separate player/media element per video pane; each pane is independently subject to the same browser codec and memory limits. Up to four panes are supported, but simultaneous decoding performance depends on device/GPU/browser capacity.


## Codec families (decoder-dependent)

The following are codec families commonly handled by the native libmpv/FFmpeg playback stack when present in the target's bundled libraries. This is a capability guide, not a promise that every file/codec/profile/bit-depth is supported on every OS or CPU:

| Media | Common codec families | Typical containers / extensions | Important constraints |
|---|---|---|---|
| Video | H.264/AVC, H.265/HEVC, AV1, VP8, VP9, MPEG-1/2/4, MJPEG, Theora, VC-1, WMV, ProRes, DNxHD/DNxHR | MP4, MOV, MKV, WebM, AVI, MPEG/MPG, TS/M2TS, 3GP, FLV, WMV, OGV, MXF | Hardware decode, profiles, HDR, bit depth, chroma subsampling and bundled demuxers vary by device. |
| Audio | AAC, MP3, Opus, Vorbis, FLAC, ALAC, PCM, AC-3/E-AC-3, DTS, WMA, AMR, APE, WavPack, DSD | MP3, M4A, AAC, WAV, AIFF, FLAC, OGG, Opus, WMA, CAF, MKA | Passthrough/output devices and sample rates depend on the target audio backend. |
| Subtitles | SRT, WebVTT, ASS/SSA, MicroDVD, SubViewer; image subtitles where decoder bundle permits | SRT, VTT, ASS, SSA, SUB/IDX, PGS (backend-dependent) | External subtitle loading is available in the native player; browser playback uses browser-supported tracks and is more limited. |
| Images | JPEG, PNG, GIF, WebP, BMP, TIFF, SVG, AVIF, HEIF/HEIC, JPEG XL, QOI, PSD and camera RAW families | JPG/JPEG, PNG, GIF, WebP, BMP, TIFF, SVG, AVIF, HEIC/HEIF, JXL, QOI, PSD, DNG/RAW variants | RAW/HEIC/AVIF/JXL previews depend on the image decoder and platform codecs; editing/export uses its own decode/encode path. |

### Browser boundary

The Web build cannot bundle libmpv or the native FFmpegKit pipeline in this project. It uses the browser's HTML media stack: MP4 with H.264/AAC and WebM with VP8/VP9/Opus are common interoperability targets, but actual decode support is determined by the browser, OS, hardware and installed codecs. An extension or MIME match is never sufficient proof of playback. The UI should report unsupported codecs as a media-specific error and keep the rest of the library usable.

### Compression and export boundary

Video export offers MP4 with H.264/OpenH264 or MPEG-4 Part 2, MKV with H.264/OpenH264, HEVC/Kvazaar, AV1/libaom or MPEG-4 Part 2, and WebM with VP9/libvpx; audio is AAC for MP4/MKV and Opus for WebM. Audio export offers M4A/AAC, MP3/libmp3lame and WAV/PCM. Actual availability depends on the FFmpeg binary shipped for each supported native architecture. Quality presets are approximate lossy bitrate/quality trade-offs, not a universal lossless compressor. Re-encoding can increase file size; the source file is retained and exports are written as new managed copies. Web does not offer this native FFmpeg export path.

Archive containers such as ZIP/7z/RAR are not playable audio/video codecs and are outside the media player's current playback/export scope.
