# Player zoom and input reference

## Main image viewport

- Zoom range: 1×–6×. Toolbar, pointer input and keyboard controls share one `TransformationController` and one transform matrix.
- On phones/tablets, place two fingers on the image and spread/pinch them. Scale is anchored to the two-pointer midpoint, and midpoint movement also pans the image.
- After zooming, drag with one finger to pan in both axes. If one finger is lifted after a pinch, the remaining finger continues panning; it is not reinterpreted as gallery swipe navigation.
- On Windows, Linux, macOS and Flutter Web, hold the primary/left mouse button on the image and drag. The same transform matrix is updated. Mouse drag at 1× deliberately does not pan.
- Supported trackpads use Flutter Pointer Pan/Zoom events. `Ctrl`/`Command` + mouse wheel zooms around the cursor; ordinary wheel input remains page scrolling.
- Double-tap/double-click toggles zoom around the selected point. Toolbar controls zoom around the viewport centre while retaining pan within the viewport bounds.
- At 1×, horizontal one-finger touch swipes navigate between images. When zoomed, the same movement is used only for panning.
- Translation is bounded to the viewport. `+`/`-` zoom, `0` or `Esc` resets, and `Ctrl`/`Command` + Arrow pans; Shift increases the keyboard pan step.
- Navigation is destination-scoped: on the Player destination only, the mobile bottom bar becomes compact and fades after seven seconds of inactivity; on wide desktop/Web layouts the side rail becomes a 62-logical-pixel rail and fades after five seconds. Other destinations keep their normal navigation layout. Fullscreen hides shell navigation, and interactions reveal the Player navigation again. Media-control auto-hide is a separate timer with independent panel/menu pin reasons.
- The auto-hide wrapper is an ancestor of both the media viewport and its controls. Its `Listener(behavior: HitTestBehavior.opaque)` observes the first touch anywhere on the stage while the same pointer event continues down to the media child; it is not a full-screen overlay sibling. `MouseRegion(opaque: false)` observes hover without replacing the child hit-test path.
- The fading controls are wrapped in `IgnorePointer(ignoring: !_visible)` as well as `AnimatedOpacity`. Opacity 0 alone does not disable hit testing. A tap on a completely hidden stage reveals the controls; a second tap activates a control. Active pointer IDs keep the chrome visible until all fingers/mouse drags/trackpad pan-zoom sessions end. Paused video controls stay visible; playing video controls auto-hide after seven idle seconds on compact/mobile viewports and five seconds on desktop. Expanded tool panels, open PopupMenu routes, the mobile information sheet and desktop information keep the chrome visible through independent pin reasons.

## MDI image panes

- MDI image panes use an isolated `InteractiveViewer` and `TransformationController` for touch pinch/pan.
- A primary-button Pointer Listener supports desktop/Web mouse drag when zoomed. Switching media clears the prior transform and pointer state.
- Reset image zoom restores the initial matrix.

## Audio and multi-view workspace

- The in-app MDI workspace supports up to four independent panes for images, videos and audio. These are in-app panes, not native operating-system windows.
- Each audio pane owns a separate `media_kit` Player and independent play/pause, seek, timeline, playback rate and volume. Only the pane holding explicit audio focus is audible; other panes are muted.
- Closing or minimizing the focused pane releases audio focus and its system/browser media session.

## Video and playback speed

- Video zoom range: 1×–3×. Two-finger pinch scales around the midpoint; single-finger drags pan while zoomed. At 1×, horizontal drag retains timeline seeking; the right-side vertical gesture adjusts volume.
- All playback-speed menus share these values: 0.25×, 0.5×, 0.75×, 1×, 1.25×, 1.5×, 1.75×, 2×, 2.5×, 3× and 4×.
- The shared A/V player uses `Player.setRate` as the authoritative engine clock. `media_kit` pitch-coupled mode is disabled because in that mode `setRate` changes the audio tempo filter while `setPitch` changes MPV's global speed; these two controls do not represent one synchronized A/V rate. Independent pitch shift is therefore not offered by this shared player.
- The selected rate is applied after opening each source and persisted. A late 1× event from the previously opened source is ignored until the new requested rate is confirmed. If the backend rejects the command, the previous backend rate is restored and an error is surfaced.

## Platform boundaries

- Pointer, trackpad and browser gesture delivery must be tested on real target devices/OSs.
- These transforms affect presentation only; they do not crop or rewrite the original media.
- Background playback and OS/browser media notifications remain subject to platform permissions and lifecycle policy. See [System media controls](MEDIA_SESSION_GUIDE.md).


## Samsung / KMPlayer interaction references

Samsung's official Galaxy video-player guidance documents a seek bar, previous/next controls, playback speed, aspect ratio, rotation, playback lock, pop-up playback and edge gestures for brightness/volume. The current app uses portable equivalents where available: horizontal swipe-to-seek, double-tap ±10 seconds or center play/pause, right-edge vertical volume adjustment, temporary 2× long-press, shared speed presets, and independent pinch/pan. Device-specific Samsung system surfaces are not cloned.

KMPlayer's official PC feature page describes hardware acceleration, broad codec support and advanced playback controls. AmitarGalleryPlayer uses its own media_kit/libmpv and browser playback backends; support remains bounded by bundled native codecs, browser/OS codec availability, the file profile and the device GPU/decoder. See `SUPPORTED_FORMATS.md`; KMPlayer's advertised list is not a compatibility guarantee for this project.

## Product references and parity boundary

The following official product material is used as an interaction/design reference, not as a claim that this app has feature parity:

- **Samsung Gallery / Studio:** the One UI Gallery Studio describes project timelines, multiple clips/layers, stickers/subtitles, clip-level or whole-video speed changes and saving unfinished projects. Those are Galaxy/One UI features; they are not automatically available in this Flutter app. See [Samsung One UI Gallery Studio](https://www.samsung.com/us/apps/one-ui/features/) and [Samsung Gallery support](https://www.samsung.com/us/support/answer/ANS10002535/).
- **KMPlayer:** its official mobile feature list describes Zoom & Move, 0.25×–4× speed, section repeat, playlists, subtitle settings, timer and equalizer. The app implements only the capabilities listed in its own feature/docs; KMPlayer cloud, network transfer and subscription features are not claimed. See [KMPlayer mobile](https://www.kmplayer.com/mobile).
- **PotPlayer:** the official PotPlayer site documents Windows-focused DXVA/CUDA/QuickSync hardware acceleration, subtitle formats and scene snapshots/bookmarks. This is a Windows product reference; its decoder stack and renderer are not part of this project. See [PotPlayer official site](https://potplayer.tv/).
- **VLC:** VideoLAN documents broad cross-platform playback, local and network media, multiple audio/subtitle tracks and speed control. This project does not claim VLC's full codec, disc, stream-protocol or plugin coverage. See [VideoLAN VLC features](https://images.videolan.org/vlc/download-winrt.html) and [VLC platform/download page](https://images.videolan.org/vlc/).

Project playback support remains bounded by `media_kit`/libmpv on native targets and the browser media element on Web. See [Supported formats](SUPPORTED_FORMATS.md) for the exact extension-classification lists and codec limitations.
