# UI/UX architecture guide

## Visual system

- Mica Alt: higher opacity and restrained blur for calm, readable structural panels.
- Acrylic: stronger translucency and backdrop color bleed for floating navigation and controls.
- Aero Glass: brighter rim, reflected highlights and deeper translucency for selected surfaces.
- Fluent-inspired spacing, rounded corners, Material 3 semantics and clear text contrast are used together rather than imitating a single vendor UI.
- An animated aurora background provides depth using low-contrast radial gradients, wave lines, a dot lattice and orbit traces. The reduced motion preference (MediaQuery.disableAnimations) pauses background motion and non-essential transitions.

## Theme behavior

`ThemeMode.system`, `ThemeMode.light` and `ThemeMode.dark` flow through the root `MaterialApp`. Every page and surface reads colors from the active `ColorScheme`; button states, menus, sliders, dialogs and edit sheets follow the active theme. The header appearance menu uses a Settings glyph with a sun, moon or split day/night indicator for Light, Dark and System. The language switch uses only the `FA` and `EN` short labels. Theme and palette selections are persisted; documentation and product copy refer to palettes generically rather than depending on a named accent color.

## Navigation behavior

The app header keeps the application identity, the `FA`/`EN` language switch and an appearance menu. Gallery status, last-scan time and added/updated/skipped counts are available from the Fluent navigation menu under Library status instead of occupying the Gallery or Media page header. Mobile labels and icon buttons use compact visual density; the logo/title remain the persistent application identity.

Six destinations have stable widget identity and `PageStorageKey`s: folder-oriented Gallery, flat Media, Player, Trash, Settings and About. Gallery is the single album/folder hierarchy (there is no separate Albums destination); Media is an ungrouped projection of the same controller-owned library. Gallery and Media both provide normal and advanced search; Gallery filters folders by contained image/video/audio items, while Media filters All/Image/Video/Audio/Favorites/Recent/Other. Both pages listen to the shared controller so a library mutation is reflected immediately in both views. The `IndexedStack` paints one active destination; inactive destinations are excluded from focus and have tickers paused. No transparent full-screen page layers are stacked above the active page. The player/controller lifetime is independent of tab selection so playback continues when the user opens another page. If a session is already active when `MainShell` mounts, navigation starts on the Player destination rather than leaving only the mini-player visible. The shell Scaffold is explicitly expanded to the full viewport; floating overlays are positioned against the viewport, not an intrinsic child size.

## Collection layouts

Gallery albums/groups, the flat Media collection and individual Album Detail pages expose the same four persisted view modes: List, Grid, Tiles and Masonry. View preferences are stored separately for the album hierarchy and media collection; album details reuse the media preference. Grid album cards use a dedicated 2×2 preview mosaic; column count and card geometry adapt to available width. Album titles use the containing folder name, while full source paths and item totals are shown in Album information. Empty/loading states and item actions remain available regardless of layout.

## Theme-aware controls

Player control bars use an opaque-enough, color-scheme-aware surface with an `onSurface` foreground and outline in both light and dark themes. Play buttons may retain white foreground only when rendered over their explicit accent gradient. Image editor receives the active app `ThemeData`; video/audio edit sheets and settings inherit the active app theme. Do not hard-code white text/icons on translucent `surface` panels.

## Keyboard shortcuts

Player shortcuts are shown with `F1`: Space or K play/pause; J/L seek 10 seconds backward/forward (Shift+J/L seeks 30 seconds); Left/Right seek by the configured step; Shift+Left/Right triple seek; Up/Down volume; N/P next/previous; M mute; `[`/`]` playback rate; F/F11 fullscreen; Escape exit fullscreen/reset image viewport; R rotate image; plus/minus/0 zoom; Home/End seek to start/end. For images, Left/Right and N/P navigate; double-tap zooms and swipe at fitted scale moves between images. Shortcuts are ignored while an editable text field has focus.

## Media-aware player surfaces

The player uses floating glass surfaces inside the video stage for transport and context actions. Media-scoped tools are rendered only when the active item supports that media kind; shared actions remain available across compatible items.

- Video: primary transport, seek and timeline controls float over the video; toolbar actions live in a compact acrylic menu; chrome fades after inactivity and reappears on pointer/touch activity. Touch gestures support center double-tap play/pause, side double-tap ±10 seconds, horizontal drag seeking, right-edge vertical volume control and press-and-hold temporary 2× speed.
- Image: image-specific zoom, fit, details and editor controls are shown only for images. Double-tap toggles 2× zoom; a single-finger horizontal swipe at fitted scale navigates to the next/previous image; pinch and pan remain available. The visible Reset zoom action and `Escape` keyboard shortcut return the viewport to the fitted state.
- Audio: audio-specific track, output and edit controls are shown only for audio; audio visualization occupies the available player stage. Touch horizontal drag seeks, center double-tap toggles playback, edge double-tap skips 10 seconds and right-edge vertical drag adjusts volume. Embedded cover artwork is cached when the source exposes it; otherwise a deliberate audio-format visual fallback is shown.
- Shared: queue, navigation and library information are available where contextually valid.
- Information panel: collapsed by default; desktop uses an overlay panel and compact screens use a draggable sheet.
- Session controls: close stops the active session without deleting its library item; minimize returns to the previous destination; restore returns to Player. The mini dock has an explicit restore action and a separate close action.
- Player navigation: on wide screens an optional edge-reveal rail hides the sidebar while the media stage is active; the setting can be disabled.
- Multi-view: an in-app MDI workspace displays up to four image/video panes with draggable title bars, resize handles, z-order focus, Tile/Cascade, maximize/restore, minimize-to-taskbar and independent close. On narrow screens only the active window occupies the stage while the taskbar switches between preserved panes. New panes automatically re-tile the workspace. Every video has an isolated Player/VideoController, defaults to muted playback, and shares one explicit audio-focus slot; minimizing the focused pane releases that slot. This is not a native multi-window feature.
- About: the quick information dialog and the full About navigation destination are separate, centered, width-constrained surfaces; Settings navigates to the full destination rather than stacking a duplicate route.

## Responsive behavior

Compact portrait layouts use a low-height bottom navigation strip and bottom sheets. The browsing navigation stays anchored; only Player navigation auto-hides after inactivity and reappears on touch/pointer interaction. In compact landscape, the global header and the Gallery/Media page title, search and filter controls collapse on downward scroll and return on upward scroll or at the top. Wide layouts use a side rail and a right-side information overlay. Player stage sizing is constrained by actual viewport width/height so controls do not consume most of a short landscape screen. Player controls use compact dimensions in landscape; portrait sheets collapse secondary tools and preserve the primary media viewport.

The image navigation arrows are glass controls positioned inside the left/right edges of the image viewport and share the same reveal/auto-hide interaction layer as the other player controls; a faded control can always be revealed by another touch or pointer input. The lower image toolbar is reserved for zoom, fit/reset, rotate, edit, export and details; it must not duplicate previous/next actions. Audio/video secondary options collapse in the top floating toolbar while the primary transport remains visible in the main player panel. All overlays can be revealed by pointer/touch and honor reduced-motion preferences.

Album and group cards show counts for all visible library media in that collection, independently of preview/search filters. Group navigation is a parent collection of albums; when disabled the gallery renders ordinary album cards directly. There is no synthetic “Ungrouped” group card.

## Header, palette and typography

The header appearance control is a Settings glyph overlaid with a sun, moon or split day/night indicator for Light, Dark or System. Selecting it opens the three mode choices; the language control is the explicit `FA`/`EN` switch. The visual material picker previews Mica Alt, Acrylic and Aero Glass samples before applying the selected surface. Accent palettes are selectable from Settings. Typography scales through a bounded platform-aware scale: a saved base scale is clamped so text remains usable on compact mobile screens and wide desktop surfaces; the system text scaling preference is still respected.

## Lazy media previews

Gallery and album cards first use persisted, non-empty thumbnail data. Older restored image records without a usable thumbnail request a bounded preview only when the card becomes visible, using a PhotoManager thumbnail by stable asset ID where available or a bounded local-byte read decoded off the UI isolate. Generated image/video/embedded-audio previews are cached back into the local library. Remote image URLs use a network image provider; unavailable sources show a recoverable fallback instead of blocking the collection. Video frame generation remains codec/platform dependent.

## Platform media sessions

The in-app player and mini-player remain alive when switching application pages. This source does not yet include a complete native operating-system media-session integration (Android MediaSession/foreground playback, iOS Now Playing/background audio, Windows SMTC, macOS Now Playing or Linux MPRIS); lock-screen/notification controls and guaranteed playback after the app is backgrounded are not claimed for every target. Web playback also follows browser permission and page-lifecycle rules.

## Accessibility and motion

Respect `MediaQuery.disableAnimations`, expose tooltips and semantic labels for icon buttons, preserve keyboard focus within the active tab, and ensure the auto-hidden video toolbar can be revealed by pointer or touch. Do not make essential actions available only through hover.


## Keyboard navigation and playback

The main shell supports `Ctrl/Command + Shift + 1…6` to navigate Gallery, Media, Player, Trash, Settings and About. These bindings are ignored while a text input is focused. In the Player, press `F1` for the playback shortcut reference (Space, arrows, Shift+arrows, volume, next/previous, mute, rate, fullscreen, image rotate/zoom and Home/End seeking). Shortcuts are keyboard-first desktop/Web affordances; mobile users keep the visible touch controls.


## Touch gestures

On video and audio surfaces, a centre double-tap toggles play/pause, edge double-taps skip by ten seconds, horizontal dragging seeks, and vertical dragging in the rightmost fifth adjusts volume. Press-and-hold on video temporarily increases playback speed. Image surfaces support double-tap zoom and one-finger horizontal swipe navigation while fitted; pinch and pan remain available.

## Compact landscape collections

In mobile landscape, collection and media headers collapse as the user scrolls down and return when scrolling up or reaching the top. Scan diagnostics and library status live in the navigation destination rather than consuming gallery header height. Album cards use the final containing-folder name; the full source path and collection details remain available in album information.
