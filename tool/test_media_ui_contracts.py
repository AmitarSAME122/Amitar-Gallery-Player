from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / 'lib' / 'AmitarGalleryPlayer.dart').read_text(encoding='utf-8')
PUBSPEC = (ROOT / 'pubspec.yaml').read_text(encoding='utf-8')

class MediaUiContracts(unittest.TestCase):
    def test_four_view_modes_are_connected_to_media_and_albums(self):
        for mode in ('list', 'grid', 'tiles', 'masonry'):
            self.assertIn(f'MediaViewMode.{mode}', SOURCE)
        self.assertIn('onSelected: c.setMediaViewMode', SOURCE)
        self.assertIn('onSelected: c.setAlbumViewMode', SOURCE)
        self.assertIn('MediaViewMode albumViewMode', SOURCE)

    def test_masonry_dependency_is_declared_for_all_flutter_platforms(self):
        self.assertIn('masonry_kit: ^0.4.0', PUBSPEC)
        self.assertIn("import 'package:masonry_kit/masonry_kit.dart';", SOURCE)

    def test_controls_use_theme_aware_surface_and_editor_theme(self):
        self.assertIn('class _MediaControlSurface', SOURCE)
        self.assertIn('final controlTheme = theme.copyWith(', SOURCE)
        self.assertIn('scheme.surfaceContainer.withValues(', SOURCE)
        self.assertIn('final EdgeInsetsGeometry? margin;', SOURCE)
        self.assertIn("Container(\n      margin: margin,", SOURCE)
        self.assertIn('colorScheme.onSurface', SOURCE)
        self.assertIn('ProImageEditorConfigs(theme: Theme.of(context))', SOURCE)

    def test_global_theme_covers_common_controls_in_both_brightness_modes(self):
        for token in (
            'filledButtonTheme:', 'elevatedButtonTheme:', 'segmentedButtonTheme:',
            'checkboxTheme:', 'radioTheme:', 'buttonTheme:', 'chipTheme:',
            'tooltipTheme:', 'snackBarTheme:', 'bottomSheetTheme:', 'switchTheme:',
        ):
            self.assertIn(token, SOURCE)
        self.assertIn('colorScheme.onSecondaryContainer', SOURCE)
        self.assertIn('colorScheme.surfaceContainerHighest', SOURCE)

    def test_audio_player_metadata_uses_semantic_theme_colors(self):
        audio = SOURCE.split('class _AudioVisual', 1)[1].split('class _AudioWaveform', 1)[0]
        self.assertIn('color: scheme.onSurface', audio)
        self.assertIn('color: scheme.onSurfaceVariant', audio)
        self.assertNotIn('color: Colors.white, fontWeight: FontWeight.w800', audio)
        self.assertNotIn('color: Colors.white70', audio)

    def test_player_overlays_do_not_force_white_text_on_theme_surfaces(self):
        pill = SOURCE.split('class _PlayerPill', 1)[1].split('class _PlayerControls', 1)[0]
        self.assertIn('return _MediaControlSurface(', pill)
        self.assertIn('color: scheme.onSurface', pill)
        audio_error = SOURCE.split("if (current?.kind == MediaKind.audio && c.lastError != null)", 1)[1].split('if (wide)', 1)[0]
        self.assertIn('child: _MediaControlSurface(', audio_error)
        self.assertIn('color: Theme.of(context).colorScheme.onSurface', audio_error)

    def test_idle_empty_src_policy_does_not_suppress_active_source_errors(self):
        self.assertIn('MediaErrorPolicy.isIgnorableIdleSourceError', SOURCE)
        self.assertIn('hasActiveSource: isCurrentMediaOpened || isOpeningCurrentMedia', SOURCE)

    def test_about_cards_use_real_available_width_and_centered_content(self):
        about = SOURCE.split('class AboutPage', 1)[1].split('class TrashPage', 1)[0]
        self.assertIn('constraints.maxWidth - pageHorizontalInset * 2', about)
        self.assertIn('maxWidth: 1100', about)
        self.assertIn('final twoColumns = contentWidth >= 760;', about)
        self.assertIn('contentWidth - gap - 12', about)
        self.assertIn('featureInnerWidth', about)
        self.assertIn('crossAxisAlignment: CrossAxisAlignment.center', about)
        self.assertIn('textAlign: TextAlign.center', about)
        self.assertIn('final techColumns = techConstraints.maxWidth >= 360 ? 2 : 1;', about)
        self.assertEqual(about.count('Icon(Icons.auto_awesome_rounded, size: 30, color: scheme.primary)'), 1)

    def test_shortcut_help_and_text_field_guard_are_wired(self):
        self.assertIn('LogicalKeyboardKey.f1', SOURCE)
        self.assertIn('_handleShellShortcut(event)', SOURCE)
        self.assertIn('LogicalKeyboardKey.digit6 => 5', SOURCE)
        self.assertIn('_showPlayerShortcutHelp(context, c)', SOURCE)
        self.assertIn('findAncestorWidgetOfExactType<EditableText>()', SOURCE)

if __name__ == '__main__':
    unittest.main()

