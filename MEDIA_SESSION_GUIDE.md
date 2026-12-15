# System media controls and background playback

## Enablement and ownership

The **System media controls** setting enables or disables the operating-system/browser media session. It is enabled by default. This switch does not select popup/banner placement; the platform's notification policy, Android notification-channel settings, desktop shell or browser decides how to present the session.

Only one system session is published at a time. It follows the primary player or the MDI pane that currently owns audio focus. When focus changes, metadata and transport actions follow the newly focused player. Other audio panes retain their own Player, timeline, playback rate and preferred volume but remain muted while unfocused. Play, Pause, Stop, Seek and primary-player Next/Previous commands are routed to the owner. Stop is mapped to Pause to retain the current position and queue.

## Platform surfaces and boundaries

The table distinguishes the plugin minimum from this project's generated deployment targets: this project currently targets iOS 15.0 and macOS 12.0. Actual installability also depends on the Flutter, Xcode and SDK versions used for the build.

| Platform | System surface | Requirements and boundaries |
|---|---|---|
| Android 7+ (API 24+) | Foreground media-playback service and MediaStyle notification; lock-screen/media buttons | Plugin manifest permissions are merged by Gradle. On Android 13+, activation requests notification permission; denial can hide the notification while in-app playback remains available. Channel importance/banner style belongs to Android notification settings. |
| iOS 15.0+ (plugin minimum: 12+) | Lock Screen, Control Center and Now Playing | `UIBackgroundModes` includes `audio`; activation configures AVAudioSession for playback. Background execution depends on active audio playback; a user Force Quit can terminate the app. |
| macOS 12.0+ (plugin minimum: 10.15+) | Now Playing and system media commands | Presentation depends on OS version, host app and system policy. |
| Windows 10 1809+ | System Media Transport Controls (SMTC), commonly surfaced in the media/volume flyout | Windows decides where and when to display the controls. MSIX packaging or application identity can affect the displayed name and icon. |
| Linux | MPRIS 2 over the session D-Bus | The desktop environment decides how to show media controls; the D-Bus session and native build prerequisites must be available. |
| Web | `navigator.mediaSession` in supported browsers | Browser and OS decide the surface; this does not guarantee a separate notification or banner. Tab/browser lifecycle and autoplay policy apply; closing the tab/browser may end playback. |

## Popup vs notification choice

The app publishes standard metadata and transport actions, but there is no universal cross-platform API to force a popup, top banner, persistent notification or taskbar flyout. Android, iOS, Windows, macOS, Linux and browsers have different system rules and user settings. The app therefore exposes a session enable/disable setting and leaves placement/style to the host platform; an in-app popup is not a replacement for an OS notification.

## Manual device validation

1. Enable **System media controls** in app Settings and play an audio or video item.
2. Switch to the home screen or another app and verify that the system media surface shows the current item and transport buttons.
3. Test Pause, Play and Seek from the system surface and confirm that commands return to the same player.
4. Open two audio items in the MDI workspace, start both, switch audio focus and confirm that only the focused pane is audible and owns system controls.
5. Toggle the setting off and on; the currently focused, still-playing pane should be restored when re-enabled.
6. On Android, test both granted and denied notification permission. Change banner/channel behavior in Android's own notification settings.

## Validation boundary

This integration synchronizes the app's session state and command callbacks. It cannot guarantee playback after Force Quit, OS process termination, battery restrictions, audio-route interruptions or browser shutdown. Native builds and lifecycle behavior must be tested separately on Windows, Linux, Android, Web, iOS and macOS. The source-contract tests can run in the portable project bundle; final target build claims require each platform's actual SDK/host CI run.

## API reference

The app uses `flutter_media_session` for session activation, metadata/playback-state synchronization and remote transport commands. Resolve the dependency lock with the supported Flutter SDK on the development host. See [flutter_media_session](https://pub.dev/packages/flutter_media_session) and its [usage guide](https://github.com/wyrindev/flutter-media-session/blob/main/doc/usage.md).
