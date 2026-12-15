"""Static contracts for the Fluent surface UI and bilingual controls."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")


class UiSurfaceContractTests(unittest.TestCase):
    def test_materials_are_distinct_and_persisted(self) -> None:
        self.assertIn("enum SurfaceMaterial { auto, micaAlt, acrylic, aeroGlass }", SOURCE)
        self.assertIn("_prefs.getString('agp.surface')", SOURCE)
        self.assertIn("_prefs.setString('agp.surface', surfaceMaterial.name)", SOURCE)
        self.assertIn("void setSurfaceMaterial(SurfaceMaterial value)", SOURCE)
        for name in ("auto", "micaAlt", "acrylic", "aeroGlass"):
            self.assertIn(f"SurfaceMaterial.{name}", SOURCE)

    def test_surface_scope_and_ambient_layers_are_wired_into_main_shell(self) -> None:
        self.assertIn("child: SurfaceMaterialScope(", SOURCE)
        self.assertIn("_handleShellShortcut(event)", SOURCE)
        self.assertIn("_AmbientBackground(material: c.surfaceMaterial)", SOURCE)
        self.assertIn("class SurfaceMaterialScope extends InheritedWidget", SOURCE)
        self.assertIn("class _AmbientVeilPainter extends CustomPainter", SOURCE)
        self.assertIn("BackdropFilter(", SOURCE)

    def test_reduced_motion_and_compact_blur_limits_are_present(self) -> None:
        self.assertIn("MediaQuery.maybeOf(context)?.disableAnimations", SOURCE)
        self.assertIn("animation.stop()", SOURCE)
        self.assertIn("math.min(preferredBlur, 12.0).toDouble()", SOURCE)
        self.assertIn("animation.value = 0.18", SOURCE)

    def test_floating_mini_player_uses_existing_controller_and_queue(self) -> None:
        self.assertIn("class _MiniPlayerDock extends StatelessWidget", SOURCE)
        self.assertIn("c.positionNotifier", SOURCE)
        self.assertIn("c.togglePlayback()", SOURCE)
        self.assertIn("c.previous()", SOURCE)
        self.assertIn("c.next()", SOURCE)
        self.assertIn("!playerFullscreen &&", SOURCE)
        self.assertIn("c.currentItem != null && selectedIndex != 2", SOURCE)
        self.assertIn("MediaControlPolicy.isPlayable(entry.kind)", SOURCE)
        self.assertIn("selectedIndex != 2", SOURCE)


    def test_media_player_has_full_viewport_and_retryable_audio_error_surface(self) -> None:
        self.assertIn("fit: StackFit.expand", SOURCE)
        self.assertIn("current?.kind == MediaKind.audio && c.lastError != null", SOURCE)
        self.assertIn("recordHistory: false, updatePlayStats: false", SOURCE)
        self.assertIn("availableWidth * 0.90", SOURCE)
        self.assertIn("availableHeight - 160.0", SOURCE)
        audio_visual = SOURCE.split("class _AudioVisual", 1)[1].split("class _AudioWaveform", 1)[0]
        self.assertIn("fit: BoxFit.scaleDown", audio_visual)
        self.assertIn("Media is ready. Press Play in the player controls", SOURCE)
        self.assertNotIn("Video is ready. Press the on-video Play", SOURCE)

    def test_audio_controls_include_seek_steps_speed_queue_and_audio_tools(self) -> None:
        audio = SOURCE.split("class _FloatingAudioControls", 1)[1].split("class _OverlayActionButton", 1)[0]
        for required in (
            "Icons.replay_10_rounded",
            "Icons.forward_10_rounded",
            "Playback speed",
            "c.setSpeed(value)",
            "_showQueue(context, c)",
            "_showAudioTracks(context, c)",
            "_showAudioDevices(context, c)",
        ):
            self.assertIn(required, audio)

    def test_window_actions_and_separate_minimize_slot_are_exposed(self) -> None:
        actions = SOURCE.split("class _PlayerWindowActions", 1)[1].split("Future<void> _openMultiMediaWorkspace", 1)[0]
        player = SOURCE.split("class _PlayerPageState", 1)[1].split("class _PlayerPill", 1)[0]
        for required in (
            "FluentIcons.full_screen_maximize_24_regular",
            "FluentIcons.full_screen_minimize_24_regular",
            "FluentIcons.dismiss_24_regular",
            "closeCurrentMedia",
        ):
            self.assertIn(required, actions)
        self.assertIn("FluentIcons.arrow_minimize_24_regular", player)
        self.assertIn("minimizePlayer", player)
        self.assertIn("if (!_isFullscreen)\n                                PositionedDirectional(", player)

    def test_mini_player_shows_all_media_but_only_playable_kinds_get_transport_controls(self) -> None:
        policy = SOURCE.split("class MediaControlPolicy", 1)[1].split("enum RepeatMode", 1)[0]
        self.assertIn("static bool isPlayable(MediaKind? kind)", policy)
        self.assertIn("kind == MediaKind.audio || kind == MediaKind.video", policy)
        dock = SOURCE.split("class _MiniPlayerDock", 1)[1].split("class _TopHeader", 1)[0]
        self.assertIn("MediaControlPolicy.isPlayable(entry.kind)", dock)
        self.assertIn("c.currentItem != null && selectedIndex != 2", SOURCE)

    def test_language_switch_and_creator_metadata_are_direction_aware(self) -> None:
        self.assertIn("const Locale('en', 'US')", SOURCE)
        self.assertIn("const Locale('fa', 'IR')", SOURCE)
        self.assertIn("final nextLocale = value.languageCode.toLowerCase() == 'en'", SOURCE)
        self.assertIn("${c.creatorDisplayName}", SOURCE)
        header = SOURCE.split("class _TopHeader", 1)[1].split("class _FeedbackStrip", 1)[0]
        self.assertIn("Tooltip(\n            message: c.isPersian ? 'تغییر زبان به انگلیسی' : 'Switch language to Persian'", header)
        self.assertIn("c.isPersian ? 'FA' : 'EN'", header)

    def test_material_options_have_persian_and_english_names_and_descriptions(self) -> None:
        for fa, en in (
            ("میکا آلترناتیو", "Mica Alt"),
            ("آکریلیک", "Acrylic"),
            ("شیشهٔ آئرو", "Aero Glass"),
            ("شفافیت بیشتر و عبور رنگ پس‌زمینه از پنل.", "Higher translucency with more background color bleed."),
        ):
            self.assertIn(fa, SOURCE)
            self.assertIn(en, SOURCE)


    def test_navigation_icon_colours_are_color_scheme_aware_in_all_theme_modes(self):
        theme = SOURCE.split("ThemeData buildTheme(Brightness brightness)", 1)[1].split("return ThemeData(", 1)[1].split("home: activeController.isReady", 1)[0]
        self.assertIn("navigationRailTheme: NavigationRailThemeData(", theme)
        self.assertIn("colorScheme.onSecondaryContainer", theme)
        self.assertIn("colorScheme.onSurfaceVariant", theme)
        self.assertIn("navigationBarTheme: NavigationBarThemeData(", theme)
        self.assertIn("applyTextScaling: true", theme)
        navigation = SOURCE.split("class _SideNavigation", 1)[1].split("class _BottomNavigation", 1)[0]
        self.assertIn("selectedIcon: Icon(_navIcons[i], size: compact ? 19 : 24)", navigation)
        self.assertNotIn("color: controller.accent", navigation)
        self.assertIn("applyTextScaling: true", theme)
        self.assertIn("color: colorScheme.onSurfaceVariant", theme)
        self.assertIn("colorScheme.onSurface", theme)
        self.assertIn("iconColor: colorScheme.onSurface", theme)

    def test_popup_menu_button_icons_follow_light_dark_and_system_color_scheme(self):
        theme = SOURCE.split("return ThemeData(", 1)[1].split("dropdownMenuTheme:", 1)[0]
        self.assertIn("popupMenuTheme: PopupMenuThemeData(", theme)
        self.assertIn("iconColor: colorScheme.onSurface", theme)
        self.assertIn("iconColor: foreground", SOURCE.split("class _MediaControlSurface", 1)[1].split("class _PlayerTouchGestureLayer", 1)[0])
        header = SOURCE.split("class _TopHeader", 1)[1].split("class _FeedbackStrip", 1)[0]
        self.assertIn("iconColor: Theme.of(context).colorScheme.onSurface", header)
        self.assertIn("style: IconButton.styleFrom(", header)
        self.assertIn("FluentIcons.navigation_24_regular", header)
        self.assertIn("color: Theme.of(context).colorScheme.onSurface", header)

    def test_image_interactions_share_one_pointer_router_across_platforms(self):
        viewport = SOURCE.split("class _ImageViewportState", 1)[1].split("class _ImageNavigationButton", 1)[0]
        for required in (
            "onPointerDown: _onPointerDown",
            "onPointerMove: _onPointerMove",
            "onPointerUp: _onPointerUp",
            "onPointerPanZoomStart: _onTrackpadStart",
            "onPointerPanZoomUpdate: _onTrackpadUpdate",
            "onPointerPanZoomEnd: _onTrackpadEnd",
            "_startPinch()",
            "_updatePinch()",
            "_panBy(event.localPosition - previous)",
            "PointerDeviceKind.mouse",
            "PointerDeviceKind.touch",
            "ValueListenableBuilder<Matrix4>",
        ):
            self.assertIn(required, viewport)
        self.assertNotIn("InteractiveViewer(", viewport)
        chrome = SOURCE.split("class _AutoHidePlayerChromeState", 1)[1].split("class _FloatingVideoToolbar", 1)[0]
        self.assertIn("opaque: false", chrome)
        self.assertIn("behavior: HitTestBehavior.opaque", chrome)
        self.assertIn("children: [widget.mediaChild!, chrome]", chrome)
        self.assertIn("IgnorePointer(", chrome)
        self.assertIn("ignoring: !_visible", chrome)
        self.assertNotIn("behavior: HitTestBehavior.translucent", chrome)
        self.assertIn("Ctrl`/`Command` + mouse wheel", (ROOT / "PLAYER_ZOOM_AND_INPUT_GUIDE.md").read_text(encoding="utf-8"))

    def test_navigation_keeps_every_page_mounted_and_player_chrome_auto_hides(self) -> None:
        main_shell = SOURCE.split("class _MainShellState", 1)[1].split("class _AmbientBackground", 1)[0]
        self.assertIn("for (var index = 0; index < _pages.length; index++)", main_shell)
        self.assertIn("late List<Widget> _pages", main_shell)
        self.assertIn("PageStorageKey<String>('gallery-page')", main_shell)
        self.assertIn("PageStorageKey<String>('player-page')", main_shell)
        self.assertIn("child: IndexedStack(", main_shell)
        self.assertIn("AnimatedOpacity(", main_shell)
        self.assertIn("TickerMode(", main_shell)
        self.assertIn("ExcludeFocus(", main_shell)
        self.assertIn("AboutPage(", main_shell)
        self.assertIn("IgnorePointer(", main_shell)
        self.assertNotIn("ValueKey(selectedIndex)", main_shell)
        self.assertIn("class _AutoHidePlayerChrome extends StatefulWidget", SOURCE)
        self.assertIn("static const Duration _fadeDuration = Duration(milliseconds: 220)", SOURCE)
        self.assertIn("idleDelay: Duration(seconds: compactControls ? 7 : 5)", SOURCE)
        self.assertIn("widget.controller.addListener(_handlePlaybackChange)", SOURCE)
        self.assertIn("widget.controller.removeListener(_handlePlaybackChange)", SOURCE)
        self.assertIn("widget.keepVisible?.addListener(_handleKeepVisibleChanged)", SOURCE)
        chrome = SOURCE.split("class _AutoHidePlayerChromeState", 1)[1].split("class _FloatingVideoToolbar", 1)[0]
        self.assertIn("widget.keepVisible?.value == true", chrome)
        self.assertIn("_playerChromeKey.currentState?.revealForInteraction()", SOURCE)
        self.assertIn("_setChromePinned('video-tools', value)", SOURCE)
        self.assertIn("_setChromePinned('audio-tools', value)", SOURCE)
        self.assertIn("MediaKind.video)", SOURCE)

    def test_mobile_bottom_navigation_is_stable_except_on_player_page(self) -> None:
        shell = SOURCE.split("Widget? _buildBottomBar", 1)[1].split("bool _handleGalleryScroll", 1)[0]
        self.assertNotIn("_AutoHidePlayerChrome(", shell)
        self.assertIn("final shouldAutoHide = selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen", shell)
        self.assertIn("return SafeArea(top: false, child: navigation)", shell)
        self.assertIn("height: visible ? navHeight : 9", shell)
        self.assertIn("AnimatedOpacity(", shell)
        self.assertIn("IgnorePointer(", shell)
        self.assertIn("onPointerDown: _onPointerDown", SOURCE)
        self.assertIn("onHover: (_) => _reveal()", SOURCE)

    def test_player_controls_are_scoped_by_media_kind(self) -> None:
        self.assertIn("enum MediaControlAction", SOURCE)
        self.assertIn("class MediaControlPolicy", SOURCE)
        self.assertIn("MediaKind.unknown => const <MediaControlAction>{}", SOURCE)
        self.assertIn("class _FloatingVideoToolbar", SOURCE)
        self.assertIn("class _FloatingVideoControls", SOURCE)
        self.assertIn("class _FloatingImageControls", SOURCE)
        self.assertIn("class _ImageViewportState", SOURCE)
        image_viewport = SOURCE.split("class _ImageViewportState", 1)[1].split("class _ImageNavigationButton", 1)[0]
        for required in (
            "onPointerDown: _onPointerDown",
            "onPointerMove: _onPointerMove",
            "onPointerUp: _onPointerUp",
            "_startPinch()",
            "_updatePinch()",
            "_panBy(event.localPosition - previous)",
            "ValueListenableBuilder<Matrix4>",
        ):
            self.assertIn(required, image_viewport)
        self.assertNotIn("InteractiveViewer(", image_viewport)
        chrome = SOURCE.split("class _AutoHidePlayerChromeState", 1)[1].split("class _FloatingVideoToolbar", 1)[0]
        self.assertIn("MouseRegion(", chrome)
        self.assertIn("opaque: false", chrome)
        self.assertIn("class _FloatingAudioControls", SOURCE)
        self.assertIn("MediaControlPolicy.supports(kind, MediaControlAction.videoSubtitles)", SOURCE)
        self.assertIn("MediaControlPolicy.supports(kind, MediaControlAction.audioPitch)", SOURCE)
        self.assertIn("MediaControlPolicy.supports(kind, MediaControlAction.imageEffects)", SOURCE)
        self.assertIn("else if (current.kind == MediaKind.video)", SOURCE)
        self.assertIn("Unsupported media type", SOURCE)
        self.assertNotIn("final controls = _PlayerControls(controller: c)", SOURCE)
    def test_timeline_clamps_values_and_disables_unknown_duration(self) -> None:
        self.assertIn("static double timelineMax(int durationMs)", SOURCE)
        self.assertIn("static double timelineValue(int positionMs, int durationMs)", SOURCE)
        self.assertIn("static bool canSeek(int durationMs)", SOURCE)
        self.assertIn("MediaControlPolicy.timelineValue(", SOURCE)
        self.assertIn("!MediaControlPolicy.canSeek(totalMs)", SOURCE)

    def test_docs_describe_per_media_floating_control_contract(self) -> None:
        ui = (ROOT / "UI_UX_GUIDE.md").read_text(encoding="utf-8")
        en = (ROOT / "LOCALIZATION_GUIDE.md").read_text(encoding="utf-8")
        fa = (ROOT / "LOCALIZATION_GUIDE_FA.md").read_text(encoding="utf-8")
        self.assertIn("Media-aware player surfaces", ui)
        self.assertIn("floating glass surfaces inside the video stage", ui)
        self.assertIn("Media-scoped player strings", en)
        self.assertIn("کنترل پخش رسانه", fa)

    def test_documentation_describes_surfaces_and_localization(self) -> None:
        ui = (ROOT / "UI_UX_GUIDE.md").read_text(encoding="utf-8")
        en = (ROOT / "LOCALIZATION_GUIDE.md").read_text(encoding="utf-8")
        fa = (ROOT / "LOCALIZATION_GUIDE_FA.md").read_text(encoding="utf-8")
        self.assertIn("Mica Alt", ui)
        self.assertIn("reduced motion", ui)
        self.assertIn("agp.surface", en)
        self.assertIn("agp.surface", fa)

    def test_mdi_windows_retile_existing_windows_and_have_independent_controls(self) -> None:
        start = SOURCE.index('class _MultiMediaWorkspaceDialogState')
        end = SOURCE.index('class _WorkspaceGridPainter', start)
        workspace = SOURCE[start:end]
        window_start = SOURCE.index('class _WorkspaceMediaWindow extends StatelessWidget')
        window_end = SOURCE.index('class _MultiMediaPaneContent', window_start)
        window = SOURCE[window_start:window_end]
        self.assertIn('WorkspaceWindowLayout.tile(index, ids.length)', workspace)
        self.assertIn('GestureDetector(', window)
        self.assertIn('onPanUpdate: compact ? null : (details) => onMove(details.delta)', window)
        self.assertIn('onPanUpdate: (details) => onResize(details.delta)', window)
        self.assertIn('onMinimize', window)
        self.assertIn('onMaximize', window)
        self.assertIn('onClose', window)
        self.assertIn('Offstage(\n                          offstage: minimized || isCovered', workspace)
        self.assertIn('audioFocused: _audioFocusId == entry.id', workspace)
        self.assertIn('if (_audioFocusId == id) _audioFocusId = null', workspace)
        self.assertIn('final compact = MediaQuery.sizeOf(context).width < 620', workspace)
        self.assertIn('offstage: minimized || isCovered || (compact && _activeId != entry.id)', workspace)
        self.assertIn('_buildWorkspaceTaskbar(context, selected, compact: width < 620)', workspace)

    def test_mdi_pauses_primary_before_showing_isolated_panes(self) -> None:
        start = SOURCE.index('Future<void> _openMultiMediaWorkspace(')
        end = SOURCE.index('/// Normalized geometry', start)
        opener = SOURCE[start:end]
        self.assertLess(opener.index('await controller.pausePrimaryForMultiView()'), opener.index('await showDialog<void>'))
        self.assertIn('if (!context.mounted) return', opener)

    def test_mdi_workspace_is_reachable_from_player_window_actions(self) -> None:
        start = SOURCE.index('class _PlayerWindowActions extends StatelessWidget')
        end = SOURCE.index('Future<void> _openMultiMediaWorkspace(', start)
        actions = SOURCE[start:end]
        self.assertIn('final canOpenWorkspace = current != null', actions)
        self.assertIn('current.kind == MediaKind.image || current.kind == MediaKind.video || current.kind == MediaKind.audio', actions)
        self.assertIn('_openMultiMediaWorkspace(context, c)', actions)
        self.assertIn('FluentIcons.window_apps_24_regular', actions)
        self.assertIn("fluentui_system_icons: ^1.1.273", (ROOT / 'pubspec.yaml').read_text(encoding='utf-8'))

    def test_mdi_images_support_zoom_for_memory_and_remote_sources(self) -> None:
        start = SOURCE.index('class _IndependentImagePaneState')
        end = SOURCE.index('class _IndependentVideoPane', start)
        pane = SOURCE[start:end]
        self.assertIn('Widget _interactiveImage(Widget image)', pane)
        self.assertIn('InteractiveViewer(', pane)
        self.assertIn('Image.network(', pane)
        self.assertIn('Image.memory(', pane)
        self.assertIn('Reset image zoom', pane)

    def test_mdi_audio_panes_have_independent_transport_and_single_audible_focus(self) -> None:
        content_start = SOURCE.index('class _MultiMediaPaneContent')
        content_end = SOURCE.index('class _IndependentImagePane', content_start)
        content = SOURCE[content_start:content_end]
        self.assertIn('MediaKind.audio => _IndependentAudioPane(', content)

        audio_start = SOURCE.index('class _IndependentAudioPaneState')
        audio_end = SOURCE.index('class _ImageViewportState', audio_start)
        audio = SOURCE[audio_start:audio_end]
        for required in (
            'late final Player _player',
            'createIndependentPlaybackMedia(',
            'ownerKey: ownerKey',
            'releaseIndependentPlaybackSource(ownerKey)',
            'await _player.setVolume(widget.audioFocused ? _paneVolume : 0)',
            'Future<void> _seekTo(Duration requested)',
            'Future<void> _setRate(double rate)',
            'replay_10_rounded',
            'forward_10_rounded',
            'PopupMenuButton<double>(',
        ):
            self.assertIn(required, audio)

        workspace_start = SOURCE.index('class _MultiMediaWorkspaceDialogState')
        workspace_end = SOURCE.index('class _WorkspaceMediaWindow', workspace_start)
        workspace = SOURCE[workspace_start:workspace_end]
        self.assertIn('String? _audioFocusId', workspace)
        self.assertIn('audioFocused: _audioFocusId == entry.id', workspace)
        self.assertIn('_audioFocusId = _audioFocusId == entry.id ? null : entry.id', workspace)

    def test_mdi_keeps_audio_muted_when_a_focused_video_is_minimized(self) -> None:
        start = SOURCE.index('void _minimizeWindow(String id)')
        end = SOURCE.index('void _restoreWindow', start)
        minimize = SOURCE[start:end]
        self.assertIn('_minimizedIds.add(id)', minimize)
        self.assertIn('if (_audioFocusId == id) _audioFocusId = null', minimize)

    def test_about_quick_panel_and_full_destination_are_distinct_and_centered(self) -> None:
        self.assertIn('Future<void> _showAboutQuickPanel(', SOURCE)
        self.assertIn('class AboutPage extends StatelessWidget', SOURCE)
        about_start = SOURCE.index('class AboutPage extends StatelessWidget')
        about_end = SOURCE.index('class SettingsPage extends StatelessWidget', about_start)
        about = SOURCE[about_start:about_end]
        self.assertIn('return Center(', about)
        self.assertIn('BoxConstraints(maxWidth: 1100)', about)
        self.assertIn('textAlign: TextAlign.center', about)
        repository_start = about.index('https://github.com/AmitarSAME122/Amitar-Gallery-Player')
        repository_widget_start = about.index('child: Container(', repository_start)
        repository_widget = about[repository_widget_start:repository_widget_start + 1500]
        self.assertIn('fontSize: 9.5', repository_widget)
        self.assertIn('height: 1.12', repository_widget)
        self.assertIn('padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11)', repository_widget)
        self.assertIn('onAboutSelected: () => navigate(5)', SOURCE)

    def test_controller_dependent_pages_subscribe_to_controller_changes(self) -> None:
        for page_name, end_marker in [
            ('class GalleryPage extends StatefulWidget', 'class _MediaCard'),
            ('class AlbumsPage extends StatefulWidget', 'Future<String?> _askName'),
            ('class AlbumDetailPage extends StatelessWidget', 'class PlayerPage'),
            ('class PlayerPage extends StatefulWidget', 'class _PlayerWindowActions'),
            ('class AboutPage extends StatelessWidget', 'class TrashPage'),
            ('class TrashPage extends StatelessWidget', 'class SettingsPage'),
            ('class SettingsPage extends StatelessWidget', 'class _SettingsSection'),
        ]:
            start = SOURCE.index(page_name)
            end = SOURCE.index(end_marker, start)
            page = SOURCE[start:end]
            self.assertIn('AnimatedBuilder(', page, page_name)
            self.assertIn('animation: c', page, page_name)

    def test_gallery_and_media_are_distinct_views_over_one_library(self) -> None:
        shell_start = SOURCE.index('void _createPages()')
        shell_end = SOURCE.index('void didUpdateWidget', shell_start)
        pages = SOURCE[shell_start:shell_end]
        self.assertIn("GalleryPage(", pages)
        self.assertIn("AlbumsPage(", pages)
        self.assertIn("PageStorageKey<String>('gallery-page')", pages)
        self.assertIn("PageStorageKey<String>('media-page')", pages)
        media_start = SOURCE.index('class GalleryPage extends StatefulWidget')
        media_end = SOURCE.index('class _MediaCard', media_start)
        media = SOURCE[media_start:media_end]
        for value in ['MediaFilter.all', 'MediaFilter.image', 'MediaFilter.video', 'MediaFilter.audio', 'advancedCriteria.matches']:
            self.assertIn(value, media)
        self.assertIn('c.sortedLibrary.where', media)
        self.assertIn('Search title, album or format', media)

    def test_trash_destination_has_restore_and_confirmed_delete_actions(self) -> None:
        shell_start = SOURCE.index('void _createPages()')
        shell_end = SOURCE.index('void didUpdateWidget', shell_start)
        self.assertIn('TrashPage(', SOURCE[shell_start:shell_end])
        trash_start = SOURCE.index('class TrashPage')
        trash_end = SOURCE.index('class SettingsPage', trash_start)
        trash = SOURCE[trash_start:trash_end]
        self.assertIn('restoreFromTrash(entry.id)', trash)
        self.assertIn('permanentlyDeleteTrashEntry(entry.id)', trash)
        self.assertIn('clearTrashRecords()', trash)
        self.assertIn('showDialog<bool>', trash)

    def test_startup_failure_root_uses_legacy_material_localization_bridge(self) -> None:
        start = SOURCE.index('class _StartupFailureApp')
        end = SOURCE.index('class _', start + 10)
        fallback = SOURCE[start:end]
        self.assertIn('GlobalMaterialLocalizations.delegates', fallback)
        self.assertIn('MaterialUiCompatibilityBridge(', fallback)


    def test_folder_gallery_has_normal_and_advanced_search_and_kind_filters(self) -> None:
        start = SOURCE.index('class AlbumsPage extends StatefulWidget')
        end = SOURCE.index('Future<String?> _askName', start)
        gallery = SOURCE[start:end]
        self.assertIn('String query =', gallery)
        self.assertIn('MediaKind? kindFilter', gallery)
        self.assertIn('MediaSearchCriteria advancedCriteria', gallery)
        self.assertIn('Search groups, albums or media', gallery)
        self.assertIn('_showAdvancedMediaSearch', gallery)
        self.assertIn('_matchesAlbumEntry', gallery)
        self.assertIn('_albumMatches', gallery)
        for kind in ('MediaKind.image', 'MediaKind.video', 'MediaKind.audio'):
            self.assertIn(kind, gallery)

    def test_gallery_and_media_tabs_share_one_library_but_differ_in_browsing_model(self) -> None:
        shell_start = SOURCE.index('void _createPages()')
        shell_end = SOURCE.index('void didUpdateWidget', shell_start)
        pages = SOURCE[shell_start:shell_end]
        self.assertIn('AlbumsPage(', pages)  # folder/album hierarchy
        self.assertIn('GalleryPage(', pages)  # flat Media list
        self.assertIn('controller: c', pages)
        folder_start = SOURCE.index('class AlbumsPage extends StatefulWidget')
        folder_end = SOURCE.index('Future<String?> _askName', folder_start)
        folder_page = SOURCE[folder_start:folder_end]
        flat_start = SOURCE.index('class GalleryPage extends StatefulWidget')
        flat_end = SOURCE.index('class _MediaCard', flat_start)
        flat_page = SOURCE[flat_start:flat_end]
        self.assertIn('c.albums.keys', folder_page)
        self.assertIn('c.sortedLibrary.where', flat_page)
        self.assertIn('Search title, album or format', flat_page)
        self.assertIn('advancedCriteria.matches', flat_page)


    def test_material_localization_regression_test_covers_both_apis_and_locales(self) -> None:
        test_source = (ROOT / 'test/material_localizations_test.dart').read_text(encoding='utf-8')
        self.assertIn("import 'package:flutter/material.dart' as legacy_material", test_source)
        self.assertIn("import 'package:material_ui/material_ui.dart' as modern_material", test_source)
        self.assertIn("ui.Locale('fa', 'IR')", test_source)
        self.assertIn("ui.Locale('en', 'US')", test_source)
        self.assertIn('MaterialUiCompatibilityBridge(', test_source)
        self.assertIn('legacy_material.PopupMenuButton<int>', test_source)
        self.assertIn('modern_material.PopupMenuButton<int>', test_source)
        self.assertIn('Directionality.of(menuContext)', test_source)


    def test_image_player_controls_are_connected_to_the_active_image_controller(self) -> None:
        start = SOURCE.index('class _FloatingImageControls')
        end = SOURCE.index('class _FloatingAudioControls', start)
        controls = SOURCE[start:end]
        for action in ('c.setZoom(', 'c.rotateImageBy(-1)', 'c.rotateImageBy(1)', 'c.resetImageTransform', '_openAdvancedImageEditor'):
            self.assertIn(action, controls)
        player = SOURCE.split('class PlayerPage extends StatefulWidget', 1)[1].split('class _PlayerWindowActions', 1)[0]
        nav_buttons = SOURCE.split('class _ImageNavigationButton', 1)[1].split('class _PlayerImage', 1)[0]
        shared_chrome = SOURCE.split('class _AutoHidePlayerChromeState', 1)[1].split('class _FloatingVideoToolbar', 1)[0]
        self.assertIn('_ImageNavigationButton(controller: c, previous: true', player)
        self.assertIn('_ImageNavigationButton(controller: c, previous: false', player)
        self.assertIn('unawaited(previous ? c.previous() : c.next())', nav_buttons)
        self.assertIn('onPointerHover: (_) => _reveal()', shared_chrome)
        self.assertIn('onPointerDown: _onPointerDown', shared_chrome)
        controller_start = SOURCE.index('Future<void> next({bool fromCompletion = false})')
        controller_end = SOURCE.index('void toggleShuffle()', controller_start)
        navigation = SOURCE[controller_start:controller_end]
        self.assertIn('currentItem?.kind == MediaKind.image', navigation)
        self.assertIn('entry.kind == MediaKind.image', navigation)
        self.assertIn('await playAt(libraryIndex)', navigation)

    def test_player_header_and_image_toolbar_do_not_overlap(self) -> None:
        player = SOURCE.split('class PlayerPage extends StatefulWidget', 1)[1].split('class _PlayerWindowActions', 1)[0]
        self.assertIn('PositionedDirectional(\n                                start: 8,\n                                top: 8,', player)
        self.assertIn('_PlayerPill(', player)
        self.assertIn('_PlayerWindowActions(', player)
        self.assertIn('isFullscreen: _isFullscreen', player)
        self.assertIn('onToggleFullscreen: _toggleFullscreen', player)
        self.assertIn('FluentIcons.full_screen_maximize_24_regular', SOURCE)
        self.assertIn('FluentIcons.full_screen_minimize_24_regular', SOURCE)
        self.assertIn('FluentIcons.arrow_minimize_24_regular', SOURCE)
        self.assertIn('FluentIcons.dismiss_24_regular', SOURCE)
        self.assertIn('FluentIcons.window_apps_24_regular', SOURCE)
        self.assertIn('c.minimizePlayer', SOURCE)
        self.assertIn('c.closeCurrentMedia()', SOURCE)
        self.assertIn('bottom: compactLandscape ? 5 : 12,', player)
        self.assertIn('bottom: compactControls ? 5 : 10,', player)
        self.assertIn('_FloatingImageControls(', player)
        self.assertNotIn('right: 12,\n                      child: _PlayerWindowActions', player)

    def test_fullscreen_expands_player_to_the_entire_application_viewport(self) -> None:
        shell_start = SOURCE.index('class _MainShellState extends State<MainShell>')
        shell_end = SOURCE.index('class SurfaceMaterialScope', shell_start)
        shell = SOURCE[shell_start:shell_end]
        self.assertIn('final playerFullscreen = selectedIndex == 2 && _playerFullscreen', shell)
        self.assertIn('top: !playerFullscreen', shell)
        self.assertIn('bottom: !playerFullscreen', shell)
        self.assertIn('if (!playerFullscreen)\n                    AnimatedSize(', shell)
        self.assertIn('_TopHeader(controller: c, onNavigate: navigate)', shell)
        self.assertIn('bottomNavigationBar: playerFullscreen ? null', shell)
        self.assertIn('if (!playerFullscreen &&', shell)
        player_start = SOURCE.index('class _PlayerPageState extends State<PlayerPage>')
        player_end = SOURCE.index('class _PlayerPill', player_start)
        player = SOURCE[player_start:player_end]
        self.assertIn('bool get _isFullscreen => c.isPlayerFullscreen', player)
        self.assertIn('LogicalKeyboardKey.f11', player)
        self.assertIn('LogicalKeyboardKey.escape', player)
        self.assertIn('padding: _isFullscreen\n            ? EdgeInsets.zero', player)
        self.assertIn('final stageRadius = _isFullscreen ? 0.0 : 22.0', player)
        self.assertIn('availableHeight - 160.0', SOURCE)

    def test_media_search_is_token_based_and_persian_normalized(self) -> None:
        self.assertIn(".replaceAll('ي', 'ی')", SOURCE)
        self.assertIn(".replaceAll('ك', 'ک')", SOURCE)
        self.assertIn(".replaceAll('\\u200c', '')", SOURCE)
        self.assertIn('return terms.every((term) => searchable.contains(term));', SOURCE)
        self.assertIn('_matchesMediaSearchQuery(', SOURCE)

    def test_album_detail_rebuilds_after_shared_library_mutations(self) -> None:
        start = SOURCE.index('class AlbumDetailPage extends StatelessWidget')
        end = SOURCE.index('class PlayerPage', start)
        detail = SOURCE[start:end]
        self.assertIn('AnimatedBuilder(', detail)
        self.assertIn('animation: c', detail)
        self.assertIn('final items = c.sortedLibrary.where', detail)


if __name__ == "__main__":
    unittest.main()
