# Media editing guide — 1.0.0

## Editing model

Editing is media-kind guarded. The UI opens an editor only for the selected media kind; the controller re-checks the kind before every export. All edits create a new managed library item and preserve the original source.

## Images

The Player image stage uses the available viewport instead of a fixed compact card. Image navigation (previous/next) is scoped to the visible image library; zoom, rotate and Fit/Reset are bound to the active image transform. Decode recovery attempts a saved thumbnail at most once and exposes a Retry action; a corrupt thumbnail becomes a stable localized error state rather than a rebuild loop.

The basic image path provides viewport zoom/pan, fit behavior, media information and export. Advanced editing opens ProImageEditor with image bytes held in memory. The completion callback returns edited bytes; the app writes a separate output through the platform save API or the browser file picker. Large inputs and outputs are bounded to avoid unbounded memory use. Unsupported browser or platform operations report a localized status rather than silently writing to an inaccessible path.

## Video

The native export sheet provides start/end trim, playback speed, 90-degree rotation, mute, output container, video encoder and a three-level quality/compression preset. MP4 supports H.264 through OpenH264 or MPEG-4 Part 2; MKV supports H.264/OpenH264, HEVC/Kvazaar, AV1/libaom or MPEG-4 Part 2; WebM supports VP9/libvpx with Opus audio. MP4/MKV use AAC audio. These are the intended profiles for the non-GPL FFmpegKit Full flavor; they are not x264/x265. A selected encoder can still be missing from a specific architecture binary, in which case FFmpeg returns an error, the incomplete managed output is removed, and the source stays untouched. The input is resolved from a local file or supported Android content URI; remote URLs are not silently downloaded.

The player UI also provides subtitles, audio tracks, external subtitle/audio selection, frame capture, queue, volume, seek, speed and audio-device routing where supported. Playback capability does not imply that every export encoder is present.

## Audio

The native export sheet provides start/end trim, speed, gain, optional loudness normalization and MP3/libmp3lame, M4A/AAC or WAV/PCM output. These are separate lossy/lossless choices with different size and fidelity characteristics; WAV/PCM is generally much larger. The UI only offers audio editing for audio items. Export is written as a new managed item and added to the library.

## Platform limits

FFmpeg Kit Full is a native dependency; video/audio transcoding is explicitly unavailable in Web. The package's supported native targets/ABIs and deployment baselines differ; this repository targets Android API 24+, iOS 15+, macOS 12+, Windows x86_64 and Linux x86_64. Browser playback and image editing remain subject to browser capabilities. Android, iOS, macOS, Windows and Linux exports still depend on each platform binary containing the requested codecs. The application must surface a clear error when an encoder or decoder is missing; it must not claim success on a zero or failed FFmpeg return code.

## Safety and data integrity

- Never overwrite the source file during an edit.
- Validate times, speed, gain, output format and quality before starting the native job.
- Reject empty/oversized image payloads and invalid media-kind requests.
- Delete partial output only when it is known to be an incomplete managed export.
- Register completed output only after FFmpeg reports a success return code.

## Web playback source handling

Browser-selected media is persisted as bytes in the Hive browser store (256 MiB/file cap); the app creates a session `blob:` URL for playback and revokes it on source change/disposal. Empty URLs and native filesystem paths are rejected before reaching the browser media element. Browser decode support is determined by the browser and OS, not by the native libmpv/FFmpeg package.

## Player session and multi-view workspace

The Player session exposes close, minimize and restore actions. Close stops the active session without deleting its library record; minimize keeps playback alive and returns to the previous page; restore reopens the Player destination. In the multi-view workspace, up to four images/videos can be compared at once. Each video pane has an independent `Player` and `VideoController`; it opens paused and muted, and one pane at a time can receive audio focus. These are coordinated in-app MDI panes rather than separate operating-system windows. Title bars support drag/focus, corner handles resize, Tile and Cascade arrange the windows, maximize/restore changes the active window bounds, and minimized windows remain in the taskbar for restoration. New panes trigger a fresh tile arrangement. Minimizing the focused video releases audio focus so a hidden pane does not continue owning audible output. The workspace releases per-pane players and temporary browser object URLs when a pane is removed or the workspace is closed.
