from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / 'lib' / 'AmitarGalleryPlayer.dart').read_text(encoding='utf-8')
PUBSPEC = (ROOT / 'pubspec.yaml').read_text(encoding='utf-8')
WEB_FULLSCREEN = (ROOT / 'lib' / 'browser_fullscreen_web.dart').read_text(encoding='utf-8')


class AlbumAndFullscreenRegressions(unittest.TestCase):
    def test_album_collection_keeps_nested_layouts_non_scrollable(self):
        body = SOURCE.split('Widget _buildAlbumCollection', 1)[1].split(
            '@override\n  Widget build(BuildContext context)', 1
        )[0]
        self.assertIn('return Wrap(', body)
        self.assertIn('SizedBox(width: itemWidth, child: buildItem(name))', body)
        self.assertIn('estimatedHeights', body)
        self.assertIn('return Row(', body)
        self.assertIn('nested', body)

    def test_album_modes_apply_to_the_whole_album_card(self):
        card = SOURCE.split('class _AlbumCollectionCard', 1)[1].split(
            'class AlbumDetailPage', 1
        )[0]
        self.assertIn('if (mode == MediaViewMode.list)', card)
        self.assertIn('GlassPanel(', card)
        self.assertIn('MediaViewMode.grid', card)
        self.assertIn('if (mode != MediaViewMode.grid)', card)
        self.assertIn('if (mode == MediaViewMode.grid)', card)
        self.assertIn("album-card:${name.toLowerCase()}", SOURCE)
        self.assertIn('final previews = items.take(4)', card)
        self.assertIn('mode == MediaViewMode.tiles', card)
        self.assertIn('MediaViewMode.masonry', card)
        self.assertIn('GlassPanel(', card.split('if (mode == MediaViewMode.list)', 1)[1])
        self.assertIn('MediaViewMode.grid', card)

    def test_album_and_media_view_modes_remain_independent(self):
        self.assertIn('MediaViewMode albumViewMode = MediaViewMode.grid;', SOURCE)
        self.assertIn('MediaViewMode mediaViewMode = MediaViewMode.grid;', SOURCE)
        detail = SOURCE.split('class AlbumDetailPage', 1)[1].split('class PlayerPage', 1)[0]
        self.assertIn('value: c.mediaViewMode', detail)
        self.assertIn('mode: c.mediaViewMode', detail)
        gallery = SOURCE.split('class AlbumsPage', 1)[1].split('Future<void> _handleAlbumAction', 1)[0]
        self.assertIn('mode: controller.albumViewMode', SOURCE)
        self.assertIn('onSelected: c.setAlbumViewMode', gallery)

    def test_group_navigation_is_separate_and_card_keys_survive_view_changes(self):
        self.assertIn('String? _activeGroupName;', SOURCE)
        self.assertIn('groupNavigationEnabled', SOURCE)
        self.assertIn('setGroupNavigationEnabled(bool value)', SOURCE)
        self.assertIn('class _AlbumGroupCollectionCard', SOURCE)
        self.assertIn('class _AlbumCollectionCard', SOURCE)
        self.assertIn("album-group-card:${groupName.toLowerCase()}", SOURCE)
        self.assertIn("album-card:${name.toLowerCase()}", SOURCE)
        self.assertNotIn("album-group-card:${groupName.toLowerCase()}:${c.albumViewMode.name}", SOURCE)
        self.assertNotIn("album-card:${name.toLowerCase()}:${controller.albumViewMode.name}", SOURCE)
        album_page = SOURCE.split('class AlbumsPage', 1)[1].split(
            'Future<void> _handleAlbumAction', 1
        )[0]
        self.assertNotIn('ExpansionTile(', album_page)
        self.assertIn('onTap: () => setState(() => _activeGroupName = groupName)', album_page)
        self.assertIn('onSelected: c.setAlbumViewMode', album_page)
        thumbnail = SOURCE.split('class _Thumbnail extends StatefulWidget', 1)[1].split(
            'class _KindBadge', 1
        )[0]
        self.assertIn('class _ThumbnailState', thumbnail)
        self.assertIn('_generateVideoThumbnail', SOURCE)

    def test_web_video_widgets_do_not_request_browser_wakelock(self):
        self.assertGreaterEqual(SOURCE.count('wakelock: !kIsWeb'), 2)
        self.assertIn('controller: c.videoController', SOURCE)
        self.assertIn('wakelock: !kIsWeb', SOURCE)
        self.assertIn("controller: _videoController", SOURCE)

    def test_mobile_shell_uses_compact_feedback_navigation_and_miniplayer(self):
        self.assertIn('isBusy: c.isBusy', SOURCE)
        self.assertIn('final compactLandscape = size.width > size.height && size.height < 720 && size.width < 1200', SOURCE)
        self.assertIn('compactLandscape ? 42 : (compact ? 50', SOURCE)
        self.assertIn('this.compactLandscape = false', SOURCE)
        self.assertIn("PopupMenuButton<String>(\n                  tooltip: c.t('عملیات رسانه'", SOURCE)

    def test_full_mobile_landscape_header_and_page_tools_collapse_together(self):
        shell = SOURCE.split("class MainShell", 1)[1].split("class SurfaceMaterialScope", 1)[0]
        self.assertIn("MediaQuery.sizeOf(context).height < 720", shell)
        self.assertIn("MediaQuery.sizeOf(context).width < 1200", shell)
        self.assertIn("_handleGalleryScroll", shell)
        gallery = SOURCE.split("class _GalleryPageState", 1)[1].split("class _MediaCard", 1)[0]
        self.assertIn("_handleGalleryCollectionScroll", gallery)
        self.assertIn("compactLandscape ? 0 : 4", gallery)
        albums = SOURCE.split("class _AlbumsPageState", 1)[1].split("class AlbumDetailPage", 1)[0]
        self.assertIn("_handleAlbumCollectionScroll", albums)
        self.assertIn("compactLandscape ? 0 : 4", albums)

    def test_gallery_phone_tools_are_collapsed_without_removing_features(self):
        gallery = SOURCE.split('class _GalleryPageState', 1)[1].split('class _MediaCard', 1)[0]
        self.assertIn('if (isMobile)', gallery)
        self.assertIn("case 'scan':", gallery)
        self.assertIn("case 'folder':", gallery)
        self.assertIn("case 'url':", gallery)
        self.assertIn('for (final mode in MediaViewMode.values)', gallery)
        self.assertIn('for (final sort in GallerySort.values)', gallery)

    def test_all_media_can_use_centered_bottom_miniplayer(self):
        shell = SOURCE.split('class MainShell', 1)[1].split('class SurfaceMaterialScope', 1)[0]
        self.assertIn('c.currentItem != null && selectedIndex != 2', shell)
        self.assertIn('Positioned(', shell)
        self.assertIn('left: 0', shell)
        self.assertIn('right: 0', shell)
        self.assertIn('bottom: isWide ? 36 : (width < 600 ? 98 : 82)', shell)
        self.assertIn('Alignment.bottomCenter', SOURCE)

    def test_video_and_audio_extra_top_tools_are_collapsible_only_in_top_bar(self):
        video = SOURCE.split('class _FloatingVideoToolbar', 1)[1].split('class _FloatingVideoControls', 1)[0]
        audio = SOURCE.split('class _FloatingAudioToolbar', 1)[1].split('class _FloatingAudioControls', 1)[0]
        self.assertIn('AnimatedSize(', video)
        self.assertIn('bool _expanded = false', video)
        self.assertIn('AnimatedSize(', audio)
        self.assertIn('bool _expanded = false', audio)
        # The complete bottom-panel classes remain independent and present.
        self.assertIn('class _FloatingVideoControls extends StatelessWidget', SOURCE)
        self.assertIn('class _FloatingAudioControls extends StatelessWidget', SOURCE)
        self.assertIn('class _FloatingImageControls extends StatelessWidget', SOURCE)

    def test_audio_cover_art_fallback_and_waveform_are_resilient(self):
        visual = SOURCE.split('class _AudioVisual extends StatefulWidget', 1)[1].split(
            'Future<void> _showAboutQuickPanel', 1
        )[0]
        self.assertIn('readEmbeddedMetadata(entry)', visual)
        self.assertIn('metadata?.imageMetadata?.data', visual)
        self.assertIn('kIsWeb', visual)
        self.assertIn('_embeddedArtwork ??', visual)
        self.assertIn('entry.extension', SOURCE.split('Future<media_meta.Metadata?> readEmbeddedMetadata', 1)[1].split('String _browserMimeType', 1)[0])
        self.assertIn("sourceUri?.scheme.toLowerCase() == 'content'", SOURCE)
        self.assertIn('maxBytes: _maxScopedPlaybackBytes', SOURCE.split('Future<media_meta.Metadata?> readEmbeddedMetadata', 1)[1].split('String _browserMimeType', 1)[0])
        self.assertIn('class _AudioWaveform extends StatefulWidget', visual)
        self.assertIn('AnimationController', visual)
        self.assertIn('class _AudioWaveformPainter extends CustomPainter', visual)
        self.assertIn('disableAnimations', visual)

    def test_first_load_normalizes_blank_titles_categories_and_extensions(self):
        entry = SOURCE.split('factory MediaEntry.fromJson', 1)[1].split('class AlbumRecord', 1)[0]
        self.assertIn('normalizedTitle', entry)
        self.assertIn('derivedTitle', entry)
        self.assertIn("restoredAlbum.contains(' / ')", entry)
        self.assertIn("_albumFolderName(restoredAlbum)", entry)
        self.assertIn('normalizedAlbumPath', entry)
        self.assertIn('albumPath: normalizedAlbumPath', entry)
        self.assertIn("'Imports'", entry)
        self.assertIn('normalizedExtension', entry)
        self.assertIn('MediaViewMode.grid);', SOURCE)

    def test_fullscreen_is_not_reset_when_player_page_is_disposed(self):
        player = SOURCE.split('class _PlayerPageState', 1)[1].split('class _PlayerPill', 1)[0]
        self.assertIn('_fullscreenTogglePending', player)
        self.assertIn('await c.setPlayerFullscreen(!_isFullscreen)', player)
        self.assertIn('void dispose()', player)
        dispose_block = player.split('void dispose()', 1)[1].split('void _setChromePinned', 1)[0]
        self.assertIn('_keepChromeVisible.dispose()', dispose_block)
        self.assertNotIn('setPlayerFullscreen(false)', dispose_block)

    def test_fullscreen_shortcuts_are_edge_triggered_not_key_repeat_triggered(self):
        player = SOURCE.split('class _PlayerPageState', 1)[1].split('class _PlayerPill', 1)[0]
        self.assertIn('event is KeyDownEvent &&', player)
        self.assertNotIn('event is KeyRepeatEvent', player)
        self.assertIn('Toggle commands are edge-triggered', player)

    def test_web_fullscreen_uses_browser_api_with_graceful_fallback(self):
        self.assertIn('browser_fullscreen_stub.dart', SOURCE)
        self.assertIn('browser_fullscreen_web.dart', SOURCE)
        self.assertIn('BrowserFullscreenBridge.setEnabled(value)', SOURCE)
        self.assertIn('requestFullscreen()', WEB_FULLSCREEN)
        self.assertIn('exitFullscreen()', WEB_FULLSCREEN)
        self.assertIn('fullscreenEnabled', WEB_FULLSCREEN)

    def test_minimize_is_separate_and_hidden_in_fullscreen_mode(self):
        self.assertIn('if (!_isFullscreen)\n                                PositionedDirectional(', SOURCE)
        self.assertIn("tooltip: c.t('کمینه‌سازی پخش‌کننده', 'Minimize player')", SOURCE)

    def test_repository_link_uses_external_url_launcher_with_error_handling(self):
        self.assertIn('url_launcher: ^6.3.2', PUBSPEC)
        self.assertIn("import 'package:url_launcher/url_launcher.dart';", SOURCE)
        about = SOURCE.split('class AboutPage', 1)[1].split('class TrashPage', 1)[0]
        self.assertIn('launchUrl(', about)
        self.assertIn('LaunchMode.externalApplication', about)
        self.assertIn('if (!opened && context.mounted)', about)

    def test_settings_and_about_have_richer_visual_surfaces(self):
        settings = SOURCE.split('class SettingsPage', 1)[1].split('class _SettingsStatusChip', 1)[0]
        about = SOURCE.split('class AboutPage', 1)[1].split('class TrashPage', 1)[0]
        self.assertIn('_SettingsStatusChip(', settings)
        self.assertIn('LinearGradient(', settings)
        self.assertIn('RadialGradient(', about)
        self.assertIn('Project repository', about)


if __name__ == '__main__':
    unittest.main()
