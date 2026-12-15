// ignore_for_file: file_names
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import 'package:material_ui/material_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:media_kit/media_kit.dart';
import 'package:hive_ce/hive.dart' as hive;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path_provider/path_provider.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:universal_io/universal_io.dart' as uio;
import 'package:photo_manager/photo_manager.dart' as pm;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'security/app_lock_service.dart';
import 'services/media_session_coordinator.dart';
import 'services/playback_diagnostics_stub.dart'
    if (dart.library.io) 'services/playback_diagnostics_io.dart'
    as playback_diagnostics;
import 'package:pro_image_editor/pro_image_editor.dart' hide AudioTrack;
import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:media_metadata/media_metadata.dart' as media_meta;
import 'package:stream_thumbnail/stream_thumbnail.dart';
import 'package:masonry_kit/masonry_kit.dart';
import 'web_media_source_stub.dart'
    if (dart.library.js_interop) 'web_media_source_web.dart' as browser_media;
import 'browser_fullscreen_stub.dart'
    if (dart.library.js_interop) 'browser_fullscreen_web.dart' as browser_fullscreen;

// ============================================================================
// AmitarGalleryPlayer 1.0.0 — single-file Flutter application
// Creator: سید امیر محمد امامی
// License: MIT (application source; see third-party package licenses)
//
// Product architecture:
// - One Dart source file; package/native configuration remains in pubspec.yaml
//   and the platform projects, as required by Flutter.
// - media_kit/libmpv for native playback; browser playback is bounded by the
//   browser's media pipeline and codecs.
// - file_picker for user-mediated imports and exports.
// - image for additional raster decoders and compact gallery previews.
// - flutter_svg for SVG rendering.
// - Hive CE for durable library, album, group and trash records.
// - shared_preferences for compact app/player settings.
//
// Unknown extensions are classified separately; playback is attempted only when explicitly opened.
// ============================================================================


/// One canonical set of playback-rate presets for every audio/video surface.
const List<double> _playbackRatePresets = <double>[
  0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0, 4.0,
];

List<double> _playbackRateOptions([double currentRate = 1.0]) {
  final current = currentRate.isFinite
      ? currentRate.clamp(0.25, 4.0).toDouble()
      : 1.0;
  final values = <double>{..._playbackRatePresets, current}.toList()..sort();
  return values;
}

String _formatPlaybackRate(double rate) {
  final safe = rate.clamp(0.25, 4.0).toDouble();
  final whole = (safe - safe.roundToDouble()).abs() < 0.001;
  return '${safe.toStringAsFixed(whole ? 0 : 2)}×';
}

/// Render-output scale for mobile video surfaces. Hardware decoding remains
/// enabled; this only reduces the size of the rendered video output to lower
/// GPU/texture bandwidth on mobile. Desktop and browser output stay native.
double _videoOutputRenderScaleForPlatform() {
  if (kIsWeb) return 1.0;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 0.86,
    TargetPlatform.iOS => 0.92,
    _ => 1.0,
  };
}

const String appName = 'AmitarGalleryPlayer';
const String appCreator = 'سید امیر محمد امامی';
const String appVersion = '1.0.0';

/// Locales supported by both the normal application shell and startup errors.
const List<Locale> _supportedAppLocales = <Locale>[
  Locale('fa', 'IR'),
  Locale('en', 'US'),
];

/// Combines the platform's (possibly nonlinear) accessibility scaler with the
/// user's application-wide typography preference. The operating-system scale
/// is applied first; the app preference is then applied uniformly to text and
/// icons, without replacing the platform accessibility setting.
class _PlatformTextScaler extends TextScaler {
  _PlatformTextScaler({
    required this.systemScaler,
    required double applicationScale,
  }) : applicationScale = applicationScale.clamp(0.85, 1.30).toDouble();

  final TextScaler systemScaler;
  final double applicationScale;

  @override
  double scale(double fontSize) => systemScaler.scale(fontSize) * applicationScale;

  @override
  @Deprecated('Compatibility estimate only; use scale(fontSize) instead.')
  double get textScaleFactor => scale(14.0) / 14.0;

  @override
  bool operator ==(Object other) =>
      other is _PlatformTextScaler &&
      other.systemScaler == systemScaler &&
      other.applicationScale == applicationScale;

  @override
  int get hashCode => Object.hash(systemScaler, applicationScale);
}

/// Compile-time path to the bundled application logo.
///
/// This path is declared in `pubspec.yaml` under `flutter.assets`. Keeping the
/// entry-point reference local prevents an outdated generated `assets.dart`
/// file from breaking compilation when a generated logo-path member is missing.
const String _appLogoAssetPath = 'assets/AmitarGalleryPlayer.png';

bool get _usesCompactPlatformTypography =>
    kIsWeb || uio.Platform.isAndroid || uio.Platform.isIOS;

double _platformMinFontScale() => _usesCompactPlatformTypography ? 0.90 : 0.85;
double _platformMaxFontScale() => _usesCompactPlatformTypography ? 1.20 : 1.30;

double _platformDefaultFontScale() {
  if (_usesCompactPlatformTypography) return 1.0;
  if (uio.Platform.isWindows || uio.Platform.isLinux || uio.Platform.isMacOS) {
    return 0.98;
  }
  return 1.0;
}
const int _maxImageReadBytes = 32 * 1024 * 1024;
const int _maxScopedPlaybackBytes = 48 * 1024 * 1024;
const int _maxBrowserMediaBytes = 256 * 1024 * 1024;
const String _webMediaScheme = 'web-media';
const int _maxStoredThumbnailBytes = 900 * 1024;
const int _thumbnailWidth = 420;
const Duration _folderDeepAuditInterval = Duration(hours: 24);
const Duration _previewSaveDebounce = Duration(seconds: 5);
const Duration _previewNotifyDebounce = Duration(milliseconds: 90);

/// Decode persisted JSON away from the UI isolate on native platforms.
/// The model conversion is intentionally chunked after decoding so Web can
/// yield to the browser even though compute shares its event loop there.
List<dynamic> _decodeJsonListForRestore(String raw) {
  final decoded = jsonDecode(raw);
  return decoded is List ? decoded : <dynamic>[];
}

/// Decode a local image away from the UI isolate only when its card is requested
/// by the active page. The gallery cache stores only a bounded thumbnail; the
/// original is loaded separately and on demand by the full-screen viewer.
Map<String, Uint8List?> _decodeScannedImage(Map<String, Object?> payload) {
  final raw = payload['bytes'] as Uint8List;
  final extension = (payload['extension'] as String? ?? '').toLowerCase();
  Uint8List? thumbnail;

  if (extension == 'svg') {
    if (raw.length <= 700 * 1024) thumbnail = raw;
  } else if (kIsWeb) {
    // `compute` shares the browser event loop. Avoid running package:image's
    // full decode/resize pipeline on the Web UI thread; Image.memory's codec
    // gets cacheWidth and performs the platform decode when the card is shown.
    if (raw.length <= 5 * 1024 * 1024) thumbnail = raw;
  } else {
    final decoded = img.decodeImage(raw);
    if (decoded != null) {
      final resized = img.copyResize(
        decoded,
        width: _thumbnailWidth,
        interpolation: img.Interpolation.average,
      );
      thumbnail = Uint8List.fromList(img.encodeJpg(resized, quality: 78));
    } else if (raw.length <= 5 * 1024 * 1024) {
      thumbnail = raw;
    }
  }
  // The original is always loaded by the full-resolution viewer on demand.
  return <String, Uint8List?>{'thumbnail': thumbnail, 'preview': null};
}

// Legacy Android SAF/content:// records are read through ContentResolver and
// copied to a bounded cache file. Normal local files use universal_io directly.
const MethodChannel _androidContentUriChannel = MethodChannel(
  'com.amitar.amitar_gallery_player/content_uri',
);

Future<String> _copyAndroidContentUriToCache(
  String source, {
  required int maxBytes,
  String? fileExtension,
}) async {
  final uri = Uri.tryParse(source);
  if (uri == null || uri.scheme.toLowerCase() != 'content') {
    throw FormatException('Expected an Android content:// URI.', source);
  }
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    throw UnsupportedError(
      'Reading legacy content:// references is supported only on Android.',
    );
  }
  if (maxBytes <= 0) {
    throw ArgumentError.value(
      maxBytes,
      'maxBytes',
      'Must be greater than zero.',
    );
  }
  final safeExtension = (fileExtension ?? '')
      .trim()
      .replaceFirst(RegExp(r'^\.'), '')
      .toLowerCase();
  final stagedPath = await _androidContentUriChannel.invokeMethod<String>(
    'copyToCache',
    <String, Object>{
      'uri': source,
      'maxBytes': maxBytes,
      if (RegExp(r'^[a-z0-9]{1,10}$').hasMatch(safeExtension))
        'extension': safeExtension,
    },
  );
  if (stagedPath == null || stagedPath.isEmpty) {
    throw StateError('Android did not return a staged content URI path.');
  }
  return stagedPath;
}

Future<Uint8List> _readAndroidContentUriBytes(
  String source, {
  required int maxBytes,
}) async {
  final stagedPath = await _copyAndroidContentUriToCache(
    source,
    maxBytes: maxBytes,
  );
  final stagedFile = uio.File(stagedPath);
  try {
    if (!await stagedFile.exists()) {
      throw StateError('The temporary Android content copy is missing.');
    }
    final length = await stagedFile.length();
    if (length > maxBytes) {
      throw UnsupportedError(
        'The content URI exceeds the configured read limit.',
      );
    }
    return await stagedFile.readAsBytes();
  } finally {
    try {
      if (await stagedFile.exists()) await stagedFile.delete();
    } catch (_) {
      // The operating system will eventually evict any orphaned cache file.
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep framework errors visible in diagnostics and report uncaught asynchronous
  // failures instead of silently losing them. Feature-level operations still
  // surface localized errors through AppController.reportError.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stackTrace) {
    debugPrint('$appName: uncaught asynchronous error: $error\n$stackTrace');
    return false;
  };
  try {
    MediaKit.ensureInitialized();
    // Use the platform application-support directory directly. This keeps
    // Hive CE on its pure-Dart core and avoids hive_ce_flutter's native C/C++
    // build hook, which otherwise makes even VM unit tests require MSVC on
    // Windows. path_provider is already part of the application's dependencies.
    if (kIsWeb) {
      // Browser storage is backed by the Hive CE web implementation; it has
      // no filesystem application-support directory.
      hive.Hive.init(null);
    } else {
      final hiveDirectory = await getApplicationSupportDirectory();
      hive.Hive.init(hiveDirectory.path);
    }
    await hive.Hive.openBox<dynamic>('amitar_gallery_player_library');
    runApp(const AmitarGalleryPlayerApp());
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: appName,
        context: ErrorDescription('while initializing the media application'),
      ),
    );
    runApp(_StartupFailureApp(error: error));
  }
}

class _StartupFailureApp extends StatelessWidget {
  const _StartupFailureApp({required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('fa', 'IR'),
    supportedLocales: _supportedAppLocales,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) {
      // Keep the fallback route compatible with plugins that still import
      // package:flutter/material.dart. The normal app and the startup-error
      // screen must expose the same two MaterialLocalizations type families.
      // ignore: deprecated_member_use
      return MaterialUiCompatibilityBridge(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
      );
    },
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 88,
                    height: 88,
                    child: Image.asset(
                      _appLogoAssetPath,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(Icons.perm_media_rounded, size: 58),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Icon(Icons.error_outline_rounded, size: 42),
                  const SizedBox(height: 16),
                  const Text(
                    appName,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'برنامه راه‌اندازی نشد. فضای ذخیره‌سازی یا موتور رسانه را بررسی کنید.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  SelectableText(error.toString(), textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

enum MediaKind { image, video, audio, unknown }

enum MediaControlAction {
  queue,
  transport,
  timeline,
  volume,
  shuffleRepeat,
  imageZoom,
  imageNavigate,
  imageRotate,
  imageExport,
  imageEffects,
  imageAdvancedEdit,
  videoSubtitles,
  videoAudioTracks,
  videoExternalSubtitle,
  videoExternalAudio,
  videoFrameCapture,
  videoEffects,
  videoEditExport,
  audioPitch,
  audioEditExport,
  audioExternalTrack,
  audioOutput,
}

/// Central policy for media-specific controls. Keep widget composition and
/// tests in sync by deriving available actions from this one contract.
class MediaControlPolicy {
  const MediaControlPolicy._();

  /// Only audio/video have a persistent transport dock; images and unknown
  /// files must never inherit player-only chrome.
  static bool isPlayable(MediaKind? kind) =>
      kind == MediaKind.audio || kind == MediaKind.video;

  static Set<MediaControlAction> actionsFor(MediaKind kind) => switch (kind) {
    MediaKind.image => const <MediaControlAction>{
      MediaControlAction.imageZoom,
      MediaControlAction.imageNavigate,
      MediaControlAction.imageRotate,
      MediaControlAction.imageExport,
      MediaControlAction.imageEffects,
      MediaControlAction.imageAdvancedEdit,
    },
    MediaKind.video => const <MediaControlAction>{
      MediaControlAction.queue,
      MediaControlAction.transport,
      MediaControlAction.timeline,
      MediaControlAction.volume,
      MediaControlAction.videoSubtitles,
      MediaControlAction.videoAudioTracks,
      MediaControlAction.videoExternalSubtitle,
      MediaControlAction.videoExternalAudio,
      MediaControlAction.videoFrameCapture,
      MediaControlAction.videoEffects,
      MediaControlAction.videoEditExport,
      MediaControlAction.shuffleRepeat,
    },
    MediaKind.audio => const <MediaControlAction>{
      MediaControlAction.queue,
      MediaControlAction.transport,
      MediaControlAction.timeline,
      MediaControlAction.volume,
      MediaControlAction.shuffleRepeat,
      MediaControlAction.audioPitch,
      MediaControlAction.audioExternalTrack,
      MediaControlAction.audioOutput,
      MediaControlAction.audioEditExport,
    },
    MediaKind.unknown => const <MediaControlAction>{},
  };

  static bool supports(MediaKind kind, MediaControlAction action) =>
      actionsFor(kind).contains(action);

  static double timelineMax(int durationMs) =>
      durationMs > 0 ? durationMs.toDouble() : 1.0;

  static double timelineValue(int positionMs, int durationMs) =>
      durationMs <= 0 ? 0.0 : positionMs.clamp(0, durationMs).toDouble();

  static bool canSeek(int durationMs) => durationMs > 0;
}

enum RepeatMode { off, all, one }

enum MediaFilter { all, image, video, audio, favorite, recent, unknown }

String _normalizeMediaSearchText(String value) => value
    .toLowerCase()
    .replaceAll('ي', 'ی')
    .replaceAll('ى', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll('ۀ', 'ه')
    .replaceAll('ة', 'ه')
    .replaceAll('ـ', '')
    .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
    .replaceAll('\u200c', '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

bool _matchesMediaSearchQuery(Iterable<String> values, String query) {
  final terms = _normalizeMediaSearchText(query)
      .split(' ')
      .where((term) => term.isNotEmpty)
      .toList(growable: false);
  if (terms.isEmpty) return true;
  final searchable = _normalizeMediaSearchText(values.join(' '));
  return terms.every((term) => searchable.contains(term));
}

class MediaSearchCriteria {
  const MediaSearchCriteria({
    this.query = '',
    this.folder = '',
    this.extension = '',
    this.kind = 'all',
    this.favoritesOnly = false,
    this.minSizeMiB,
    this.maxSizeMiB,
  });

  final String query;
  final String folder;
  final String extension;
  final String kind;
  final bool favoritesOnly;
  final double? minSizeMiB;
  final double? maxSizeMiB;

  bool get isActive => query.trim().isNotEmpty || folder.trim().isNotEmpty ||
      extension.trim().isNotEmpty || kind != 'all' || favoritesOnly ||
      minSizeMiB != null || maxSizeMiB != null;

  bool matches(MediaEntry entry, AppController controller) {
    final folderQuery = _normalizeMediaSearchText(folder);
    final ext = extension.trim().replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    final searchableFields = <String>[
      entry.title, entry.album, controller.groupForAlbum(entry.album),
      entry.extension, entry.artist, entry.albumArtist, entry.genre,
      entry.comment, entry.description,
    ];
    if (!_matchesMediaSearchQuery(searchableFields, query)) return false;
    if (folderQuery.isNotEmpty &&
        !_matchesMediaSearchQuery([entry.album, controller.groupForAlbum(entry.album)], folder)) {
      return false;
    }
    if (ext.isNotEmpty && entry.extension.toLowerCase() != ext) return false;
    if (kind != 'all' && entry.kind.name != kind) return false;
    if (favoritesOnly && !entry.favorite) return false;
    final sizeMiB = entry.sizeBytes / (1024 * 1024);
    if (minSizeMiB != null && sizeMiB < minSizeMiB!) return false;
    if (maxSizeMiB != null && sizeMiB > maxSizeMiB!) return false;
    return controller.isEntryVisible(entry);
  }
}

enum GallerySort {
  newest,
  oldest,
  nameAsc,
  nameDesc,
  largest,
  smallest,
  recentlyPlayed,
  mostPlayed,
}

enum MediaViewMode { list, grid, tiles, masonry }

extension MediaViewModeLabel on MediaViewMode {
  String label(bool persian) => switch (this) {
    MediaViewMode.list => persian ? 'فهرست' : 'List',
    MediaViewMode.grid => persian ? 'شبکه‌ای' : 'Grid',
    MediaViewMode.tiles => persian ? 'کاشی' : 'Tiles',
    MediaViewMode.masonry => persian ? 'موزاییکی' : 'Masonry',
  };

  IconData get icon => switch (this) {
    MediaViewMode.list => Icons.view_list_rounded,
    MediaViewMode.grid => Icons.grid_view_rounded,
    MediaViewMode.tiles => Icons.dashboard_rounded,
    MediaViewMode.masonry => Icons.view_quilt_rounded,
  };
}

/// Filters only the browser's empty-media-element noise while the player is
/// idle. An empty source during an active load/playback remains a real error.
class MediaErrorPolicy {
  const MediaErrorPolicy._();

  static bool isIgnorableIdleSourceError(
    String message, {
    required bool hasActiveSource,
  }) {
    final normalized = message.toLowerCase();
    final emptySource = normalized.contains('empty src') ||
        normalized.contains('empty src attribute');
    return emptySource && !hasActiveSource;
  }
}


/// Single source of truth for the video/audio export combinations exposed by
/// the editor and revalidated by the domain controller before FFmpeg starts.
class MediaExportPolicy {
  const MediaExportPolicy._();

  static const Map<String, List<(String, String)>> videoCodecsByContainer = {
    'mp4': <(String, String)>[
      ('h264', 'H.264 · OpenH264'),
      ('mpeg4', 'MPEG-4 Part 2'),
    ],
    'mkv': <(String, String)>[
      ('h264', 'H.264 · OpenH264'),
      ('hevc', 'H.265 / HEVC · Kvazaar'),
      ('av1', 'AV1 · libaom'),
      ('mpeg4', 'MPEG-4 Part 2'),
    ],
    'webm': <(String, String)>[
      ('vp9', 'VP9 · libvpx'),
    ],
  };

  static const Set<String> audioExportFormats = {'mp3', 'm4a', 'wav'};

  static List<(String, String)> videoCodecsForContainer(String container) =>
      videoCodecsByContainer[container.trim().toLowerCase()] ?? const [];

  static bool supportsVideoCodec(String container, String codec) {
    final normalizedCodec = codec.trim().toLowerCase();
    return normalizedCodec.isNotEmpty &&
        videoCodecsForContainer(container).any(
          (item) => item.$1 == normalizedCodec,
        );
  }

  static bool supportsAudioFormat(String format) =>
      audioExportFormats.contains(format.trim().toLowerCase());
}

enum AccentPalette {
  aurora,
  violet,
  ocean,
  ember,
  emerald,
  teal,
  sapphire,
  rose,
  amber,
  indigo,
  mint,
  coral,
  cyan,
  lime,
  graphite,
}

extension AccentPalettePresentation on AccentPalette {
  Color get color => switch (this) {
    AccentPalette.aurora => const Color(0xFF8B5CF6),
    AccentPalette.violet => const Color(0xFFB45CFF),
    AccentPalette.ocean => const Color(0xFF10A7D8),
    AccentPalette.ember => const Color(0xFFFF7A45),
    AccentPalette.emerald => const Color(0xFF16B88A),
    AccentPalette.teal => const Color(0xFF14B8A6),
    AccentPalette.sapphire => const Color(0xFF2563EB),
    AccentPalette.rose => const Color(0xFFE11D48),
    AccentPalette.amber => const Color(0xFFD97706),
    AccentPalette.indigo => const Color(0xFF6366F1),
    AccentPalette.mint => const Color(0xFF10B981),
    AccentPalette.coral => const Color(0xFFF9735B),
    AccentPalette.cyan => const Color(0xFF06B6D4),
    AccentPalette.lime => const Color(0xFF84CC16),
    AccentPalette.graphite => const Color(0xFF64748B),
  };

  String label(bool fa) => switch (this) {
    AccentPalette.aurora => fa ? 'شفق' : 'Aurora',
    AccentPalette.violet => fa ? 'بنفش' : 'Violet',
    AccentPalette.ocean => fa ? 'اقیانوسی' : 'Ocean',
    AccentPalette.ember => fa ? 'اخگری' : 'Ember',
    AccentPalette.emerald => fa ? 'زمردی' : 'Emerald',
    AccentPalette.teal => fa ? 'سبزآبی' : 'Blue-green',
    AccentPalette.sapphire => fa ? 'یاقوت کبود' : 'Sapphire',
    AccentPalette.rose => fa ? 'رز' : 'Rose',
    AccentPalette.amber => fa ? 'کهربایی' : 'Amber',
    AccentPalette.indigo => fa ? 'نیلی' : 'Indigo',
    AccentPalette.mint => fa ? 'نعنایی' : 'Mint',
    AccentPalette.coral => fa ? 'مرجانی' : 'Coral',
    AccentPalette.cyan => fa ? 'فیروزه‌ای روشن' : 'Cyan',
    AccentPalette.lime => fa ? 'لیمویی' : 'Lime',
    AccentPalette.graphite => fa ? 'گرافیتی' : 'Graphite',
  };
}

/// Controls the visual material used by bounded app surfaces.
/// Auto adapts to the available layout; the other modes are user-persisted.
enum SurfaceMaterial { auto, micaAlt, acrylic, aeroGlass }

bool _sameName(String left, String right) =>
    left.trim().toLowerCase() == right.trim().toLowerCase();

extension MediaKindLabel on MediaKind {
  String label(bool fa) => switch (this) {
    MediaKind.image => fa ? 'تصویر' : 'Image',
    MediaKind.video => fa ? 'ویدیو' : 'Video',
    MediaKind.audio => fa ? 'موسیقی' : 'Audio',
    MediaKind.unknown => fa ? 'ناشناخته' : 'Unknown',
  };

  IconData get icon => switch (this) {
    MediaKind.image => Icons.image_rounded,
    MediaKind.video => Icons.movie_rounded,
    MediaKind.audio => Icons.music_note_rounded,
    MediaKind.unknown => Icons.insert_drive_file_rounded,
  };
}

// Extension-based classification is only a hint about a media container.
// Actual decoder support is validated by the playback/preview backend.
const Set<String> _imageExtensions = {
  'jpg',
  'jpeg',
  'jpe',
  'jfif',
  'png',
  'apng',
  'gif',
  'webp',
  'bmp',
  'dib',
  'tif',
  'tiff',
  'tga',
  'ico',
  'psd',
  'exr',
  'pbm',
  'pgm',
  'ppm',
  'pnm',
  'pvr',
  'svg',
  'avif',
  'heic',
  'heif',
  'jxl',
  'qoi',
  'cur',
  'jp2',
  'j2k',
  'arw',
  'cr2',
  'cr3',
  'dng',
  'nef',
  'nrw',
  'orf',
  'raf',
  'rw2',
  'pef',
  'srw',
  '3fr',
  'ari',
  'bay',
  'cap',
  'dcs',
  'dcr',
  'drf',
  'eip',
  'erf',
  'fff',
  'gpr',
  'iiq',
  'k25',
  'kdc',
  'mdc',
  'mef',
  'mos',
  'mrw',
  'obm',
  'ptx',
  'pxn',
  'r3d',
  'rwl',
  'x3f',
};

const Set<String> _videoExtensions = {
  'mp4',
  'm4v',
  'mkv',
  'webm',
  'mov',
  'qt',
  'avi',
  'mpeg',
  'mpg',
  'mpe',
  'm2v',
  'ts',
  'm2ts',
  'mts',
  'mxf',
  '3gp',
  '3g2',
  'ogv',
  'flv',
  'wmv',
  'asf',
  'vob',
  'ifo',
  'f4v',
  'rm',
  'rmvb',
  'divx',
  'm3u8',
  'mpd',
  'ism',
  'ismv',
  'isma',
  'hevc',
  'h264',
  'h265',
  'av1',
  'y4m',
  'ivf',
  'nut',
};

const Set<String> _audioExtensions = {
  'mp3',
  'aac',
  'm4a',
  'm4b',
  'm4p',
  'flac',
  'wav',
  'wave',
  'aiff',
  'aif',
  'alac',
  'ape',
  'wv',
  'mpc',
  'oga',
  'ogg',
  'opus',
  'spx',
  'wma',
  'amr',
  'ac3',
  'eac3',
  'dts',
  'tta',
  'tak',
  'dsf',
  'dff',
  'mid',
  'midi',
  'mka',
  'caf',
  'au',
  'ra',
  'ram',
  '3ga',
  'pls',
  'cue',
  'aob',
  'mlp',
  'thd',
};

MediaKind classifyMediaExtension(String extension) {
  final normalized = extension.trim().toLowerCase().replaceFirst(
    RegExp(r'^\.'),
    '',
  );
  if (_imageExtensions.contains(normalized)) return MediaKind.image;
  if (_videoExtensions.contains(normalized)) return MediaKind.video;
  if (_audioExtensions.contains(normalized)) return MediaKind.audio;
  return MediaKind.unknown;
}

/// Returns the containing folder name for a stored folder path. This is kept
/// separate from the path itself so album cards show a readable folder name.
String _albumFolderName(String value, {String fallback = 'Imports'}) {
  final normalized = value.trim().replaceAll('\\', '/').replaceAll(RegExp(r'/+'), '/');
  if (normalized.isEmpty) return fallback;
  final segments = normalized.split('/').where((part) => part.trim().isNotEmpty).toList(growable: false);
  return segments.isEmpty ? fallback : segments.last.trim();
}

class MediaEntry {
  final String id;
  final String source;

  /// Stable photo-library identifier supplied by photo_manager; null for picker/URL entries.
  final String? assetId;

  /// Original picker path/URI used only for stable duplicate detection.
  final String? pickerReference;

  /// Original path retained only when a local desktop file is physically moved
  /// into the application's private trash directory.
  final String? trashedOriginalSource;

  /// True when Android MediaStore has moved this asset into its system trash.
  final bool inSystemTrash;

  /// True when the binary was copied into the application's private Imported folder.
  final bool managedByApp;
  final String title;
  final String extension;
  final String album;
  /// Original folder/path metadata; never used as the user-facing album title.
  final String? albumPath;
  final MediaKind kind;
  final int sizeBytes;
  final DateTime addedAt;
  /// Last modification timestamp reported by the OS media library or filesystem.
  /// It is persisted as a scan fingerprint so later scans only refresh changed items.
  final DateTime? sourceModifiedAt;
  final bool favorite;
  final bool hidden;
  final String artist;
  final String albumArtist;
  final String genre;
  final String comment;
  final String description;
  final int? year;
  final int? trackNumber;
  final DateTime? lastPlayedAt;
  final int playCount;
  final Uint8List? thumbnailBytes;
  final Uint8List? previewBytes;
  final Future<Uint8List> Function()? readBytes;

  const MediaEntry({
    required this.id,
    required this.source,
    this.assetId,
    this.pickerReference,
    this.trashedOriginalSource,
    this.inSystemTrash = false,
    this.managedByApp = false,
    required this.title,
    required this.extension,
    required this.album,
    this.albumPath,
    required this.kind,
    required this.sizeBytes,
    required this.addedAt,
    this.sourceModifiedAt,
    this.favorite = false,
    this.hidden = false,
    this.artist = '',
    this.albumArtist = '',
    this.genre = '',
    this.comment = '',
    this.description = '',
    this.year,
    this.trackNumber,
    this.lastPlayedAt,
    this.playCount = 0,
    this.thumbnailBytes,
    this.previewBytes,
    this.readBytes,
  });

  MediaEntry copyWith({
    String? id,
    String? source,
    String? assetId,
    bool clearAssetId = false,
    String? pickerReference,
    bool clearPickerReference = false,
    String? trashedOriginalSource,
    bool clearTrashedOriginalSource = false,
    bool? inSystemTrash,
    bool? managedByApp,
    String? title,
    String? extension,
    String? album,
    String? albumPath,
    bool clearAlbumPath = false,
    MediaKind? kind,
    int? sizeBytes,
    DateTime? addedAt,
    DateTime? sourceModifiedAt,
    bool clearSourceModifiedAt = false,
    bool? favorite,
    bool? hidden,
    String? artist,
    String? albumArtist,
    String? genre,
    String? comment,
    String? description,
    int? year,
    int? trackNumber,
    bool clearYear = false,
    bool clearTrackNumber = false,
    DateTime? lastPlayedAt,
    bool clearLastPlayedAt = false,
    int? playCount,
    Uint8List? thumbnailBytes,
    bool clearThumbnailBytes = false,
    Uint8List? previewBytes,
    bool clearPreviewBytes = false,
    Future<Uint8List> Function()? readBytes,
  }) => MediaEntry(
    id: id ?? this.id,
    source: source ?? this.source,
    assetId: clearAssetId ? null : (assetId ?? this.assetId),
    pickerReference: clearPickerReference
        ? null
        : (pickerReference ?? this.pickerReference),
    trashedOriginalSource: clearTrashedOriginalSource
        ? null
        : (trashedOriginalSource ?? this.trashedOriginalSource),
    inSystemTrash: inSystemTrash ?? this.inSystemTrash,
    managedByApp: managedByApp ?? this.managedByApp,
    title: title ?? this.title,
    extension: extension ?? this.extension,
    album: album ?? this.album,
    albumPath: clearAlbumPath ? null : (albumPath ?? this.albumPath),
    kind: kind ?? this.kind,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    addedAt: addedAt ?? this.addedAt,
    sourceModifiedAt: clearSourceModifiedAt
        ? null
        : (sourceModifiedAt ?? this.sourceModifiedAt),
    favorite: favorite ?? this.favorite,
    hidden: hidden ?? this.hidden,
    artist: artist ?? this.artist,
    albumArtist: albumArtist ?? this.albumArtist,
    genre: genre ?? this.genre,
    comment: comment ?? this.comment,
    description: description ?? this.description,
    year: clearYear ? null : (year ?? this.year),
    trackNumber: clearTrackNumber ? null : (trackNumber ?? this.trackNumber),
    lastPlayedAt: clearLastPlayedAt
        ? null
        : (lastPlayedAt ?? this.lastPlayedAt),
    playCount: playCount ?? this.playCount,
    thumbnailBytes: clearThumbnailBytes
        ? null
        : (thumbnailBytes ?? this.thumbnailBytes),
    previewBytes: clearPreviewBytes
        ? null
        : (previewBytes ?? this.previewBytes),
    readBytes: readBytes ?? this.readBytes,
  );

  Map<String, Object?> toJson({bool includeThumbnail = true}) => {
    'id': id,
    'source': source,
    'assetId': assetId,
    'pickerReference': pickerReference,
    'trashedOriginalSource': trashedOriginalSource,
    'inSystemTrash': inSystemTrash,
    'managedByApp': managedByApp,
    'title': title,
    'extension': extension,
    'album': album,
    'albumPath': albumPath,
    'kind': kind.name,
    'sizeBytes': sizeBytes,
    'addedAt': addedAt.toIso8601String(),
    'sourceModifiedAt': sourceModifiedAt?.toIso8601String(),
    'favorite': favorite,
    'hidden': hidden,
    'artist': artist,
    'albumArtist': albumArtist,
    'genre': genre,
    'comment': comment,
    'description': description,
    'year': year,
    'trackNumber': trackNumber,
    'lastPlayedAt': lastPlayedAt?.toIso8601String(),
    'playCount': playCount,
    if (includeThumbnail && thumbnailBytes != null)
      'thumbnail': base64Encode(thumbnailBytes!),
  };

  factory MediaEntry.fromJson(Map<String, dynamic> json) {
    String readString(String key, [String fallback = '']) =>
        json[key] is String ? json[key] as String : fallback;
    String? readOptionalString(String key) =>
        json[key] is String ? json[key] as String : null;
    int readInt(String key) {
      final value = json[key];
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value.trim()) ?? 0;
      return 0;
    }

    final kindName = readString('kind', 'unknown').trim().toLowerCase();
    final parsedKind = MediaKind.values.firstWhere(
      (value) => value.name == kindName,
      orElse: () => MediaKind.unknown,
    );
    final restoredSource = readString('source').trim();
    final windowsDrivePath = RegExp(r'^[A-Za-z]:[\\/]').hasMatch(restoredSource);
    final parsedSource = Uri.tryParse(restoredSource);
    final sourcePath = !windowsDrivePath && parsedSource != null &&
            parsedSource.hasScheme && parsedSource.path.isNotEmpty
        ? parsedSource.path
        : restoredSource;
    final sourceLeaf = p.basename(sourcePath.replaceAll('\\', '/'));
    final derivedTitle = p.basenameWithoutExtension(sourceLeaf).trim();
    final restoredTitle = readString('title').trim();
    final normalizedTitle = restoredTitle.isNotEmpty
        ? restoredTitle
        : (derivedTitle.isNotEmpty ? derivedTitle : 'Untitled');
    final restoredAlbum = readString('album').trim();
    final restoredAssetId = readOptionalString('assetId');
    final restoredAlbumPath = readOptionalString('albumPath');
    final legacyAlbumPath = restoredAlbum.contains(' / ')
        ? restoredAlbum.replaceAll('\\', '/')
        : null;
    final physicalParent = !restoredSource.contains('://') && restoredSource.isNotEmpty
        ? p.dirname(sourcePath.replaceAll('\\', '/'))
        : null;
    final normalizedAlbum = restoredAlbum.isNotEmpty
        ? ((restoredAlbum.contains(' / ') || restoredAlbum.contains('\\'))
            ? _albumFolderName(restoredAlbum)
            : restoredAlbum)
        : 'Imports';
    final normalizedAlbumPath = restoredAlbumPath ?? legacyAlbumPath ?? physicalParent;
    final restoredExtension = readString('extension').trim().replaceFirst(RegExp(r'^\.'), '');
    final normalizedExtension = restoredExtension.isNotEmpty
        ? restoredExtension.toLowerCase()
        : p.extension(sourceLeaf).replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    final kind = parsedKind == MediaKind.unknown
        ? classifyMediaExtension(normalizedExtension)
        : parsedKind;
    Uint8List? thumbnail;
    final encoded = readOptionalString('thumbnail');
    if (encoded != null && encoded.isNotEmpty && encoded.length <= 1_300_000) {
      try {
        final decoded = base64Decode(encoded);
        if (decoded.length <= _maxStoredThumbnailBytes) thumbnail = decoded;
      } catch (_) {
        thumbnail = null;
      }
    }
    final rawId = readString('id').trim();
    final rawSize = readInt('sizeBytes');
    final rawPlayCount = readInt('playCount');
    final rawYearValue = json['year'];
    final rawTrackValue = json['trackNumber'];
    final rawYear = rawYearValue is num
        ? rawYearValue.toInt()
        : rawYearValue is String
        ? int.tryParse(rawYearValue.trim())
        : null;
    final rawTrack = rawTrackValue is num
        ? rawTrackValue.toInt()
        : rawTrackValue is String
        ? int.tryParse(rawTrackValue.trim())
        : null;
    return MediaEntry(
      id: rawId.isEmpty
          ? 'restored_${DateTime.now().microsecondsSinceEpoch}'
          : rawId,
      source: restoredSource,
      assetId: restoredAssetId,
      pickerReference: readOptionalString('pickerReference'),
      trashedOriginalSource: readOptionalString('trashedOriginalSource'),
      inSystemTrash: json['inSystemTrash'] is bool
          ? json['inSystemTrash'] as bool
          : false,
      managedByApp: json['managedByApp'] is bool
          ? json['managedByApp'] as bool
          : false,
      title: normalizedTitle,
      extension: normalizedExtension,
      album: normalizedAlbum,
      albumPath: normalizedAlbumPath,
      kind: kind,
      sizeBytes: rawSize < 0 ? 0 : rawSize,
      addedAt: DateTime.tryParse(readString('addedAt')) ?? DateTime.now(),
      sourceModifiedAt: DateTime.tryParse(readString('sourceModifiedAt')),
      favorite: json['favorite'] is bool ? json['favorite'] as bool : false,
      hidden: json['hidden'] is bool ? json['hidden'] as bool : false,
      artist: readString('artist'),
      albumArtist: readString('albumArtist'),
      genre: readString('genre'),
      comment: readString('comment'),
      description: readString('description'),
      year: rawYear != null && rawYear >= 0 && rawYear <= 9999 ? rawYear : null,
      trackNumber: rawTrack != null && rawTrack > 0 ? rawTrack : null,
      lastPlayedAt: DateTime.tryParse(readString('lastPlayedAt')),
      playCount: rawPlayCount < 0 ? 0 : rawPlayCount,
      thumbnailBytes: thumbnail,
    );
  }
}

class AlbumRecord {
  final String name;
  final String groupName;
  final String? sourcePath;
  final bool hidden;
  final DateTime createdAt;
  const AlbumRecord({
    required this.name,
    this.groupName = '',
    this.sourcePath,
    this.hidden = false,
    required this.createdAt,
  });
  AlbumRecord copyWith({String? name, String? groupName, String? sourcePath, bool clearSourcePath = false, bool? hidden}) =>
      AlbumRecord(
        name: name ?? this.name,
        groupName: groupName ?? this.groupName,
        sourcePath: clearSourcePath ? null : (sourcePath ?? this.sourcePath),
        hidden: hidden ?? this.hidden,
        createdAt: createdAt,
      );
  Map<String, Object?> toJson() => {
    'name': name,
    'groupName': groupName,
    'sourcePath': sourcePath,
    'hidden': hidden,
    'createdAt': createdAt.toIso8601String(),
  };
  factory AlbumRecord.fromJson(Map<String, dynamic> json) {
    final rawName = json['name'];
    final rawGroup = json['groupName'];
    final rawHidden = json['hidden'];
    final rawCreatedAt = json['createdAt'];
    final parsedGroup = rawGroup is String ? rawGroup.trim() : '';
    final normalizedGroup = parsedGroup.isEmpty ||
            parsedGroup.toLowerCase() == 'ungrouped' ||
            parsedGroup == 'بدون گروه'
        ? ''
        : parsedGroup;
    return AlbumRecord(
      name: rawName is String ? rawName.trim() : '',
      groupName: normalizedGroup,
      sourcePath: json['sourcePath'] is String ? (json['sourcePath'] as String).trim() : null,
      hidden: rawHidden is bool ? rawHidden : false,
      createdAt: DateTime.tryParse(
            rawCreatedAt is String ? rawCreatedAt : '',
          ) ??
          DateTime.now(),
    );
  }
}

class AlbumGroupRecord {
  final String name;
  final bool hidden;
  final DateTime createdAt;
  const AlbumGroupRecord({
    required this.name,
    this.hidden = false,
    required this.createdAt,
  });
  AlbumGroupRecord copyWith({String? name, bool? hidden}) => AlbumGroupRecord(
    name: name ?? this.name,
    hidden: hidden ?? this.hidden,
    createdAt: createdAt,
  );
  Map<String, Object?> toJson() => {
    'name': name,
    'hidden': hidden,
    'createdAt': createdAt.toIso8601String(),
  };
  factory AlbumGroupRecord.fromJson(Map<String, dynamic> json) {
    final rawName = json['name'];
    final rawHidden = json['hidden'];
    final rawCreatedAt = json['createdAt'];
    return AlbumGroupRecord(
      name: rawName is String ? rawName.trim() : '',
      hidden: rawHidden is bool ? rawHidden : false,
      createdAt: DateTime.tryParse(
            rawCreatedAt is String ? rawCreatedAt : '',
          ) ??
          DateTime.now(),
    );
  }
}

class AppController extends ChangeNotifier {
  AppController() {
    player = Player(
      configuration: PlayerConfiguration(
        title: appName,
        // Keep pitch coupling disabled: in media_kit pitch mode setRate only
        // changes the audio tempo filter, while setPitch changes MPV's global
        // speed property. A shared A/V player needs one authoritative rate.
        pitch: false,
        logLevel: MPVLogLevel.error,
      ),
    );
    try {
      videoController = VideoController(
        player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: true,
          scale: _videoOutputRenderScaleForPlatform(),
          // Explicitly request Android's safe hardware-decoder selection;
          // unsupported codec/profile combinations can still fall back.
          hwdec: kIsWeb
              ? null
              : defaultTargetPlatform == TargetPlatform.android
                  ? 'auto-safe'
                  : 'auto',
        ),
      );
      _attachPlayerStreams();
    } catch (_) {
      for (final subscription in _subscriptions) {
        unawaited(subscription.cancel());
      }
      unawaited(player.dispose());
      rethrow;
    }
  }

  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();
  final AppLockService _appLockService = AppLockService();
  final MediaSessionCoordinator _mediaSession = MediaSessionCoordinator();
  Player? _systemMediaSessionPlayer;
  MediaEntry? _systemMediaSessionEntry;
  bool _systemMediaSessionPrimary = false;
  Future<void> _settingsSaveChain = Future<void>.value();
  Future<void> _collectionSaveChain = Future<void>.value();
  late final Player player;
  late final VideoController videoController;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, StreamSubscription<dynamic>> _folderWatchers = {};
  // Linux inotify does not support recursive Directory.watch; attach one
  // non-recursive subscription to each granted directory instead.
  final Map<String, Map<String, StreamSubscription<dynamic>>> _linuxDirectoryWatchers = {};
  final Map<String, Timer> _folderWatchTimers = {};
  final Map<String, Set<String>> _pendingFolderWatchPaths = {};
  Timer? _deviceLibraryChangeDebounce;
  void Function(MethodCall)? _deviceLibraryChangeCallback;
  bool _deviceLibraryNotificationsStarted = false;
  bool _deviceLibraryChangePending = false;
  // Browser object URLs are session-scoped and must be released explicitly.
  final Map<String, String> _browserObjectUrls = <String, String>{};
  // Independent compare/workspace panes own separate Players and Blob URLs.
  // Their URLs must never be revoked when the primary player changes media.
  final Map<String, String> _independentBrowserObjectUrls = <String, String>{};
  void Function()? onPlayerRequested;
  void Function()? onPlayerMinimized;
  void Function(bool isFullscreen)? onPlayerFullscreenChanged;
  bool isPlayerFullscreen = false;
  final math.Random _random = math.Random();

  /// Reads best-effort decoder/render diagnostics for the currently opened
  /// video. Browser engines intentionally expose only a coarse status because
  /// web pages cannot inspect the browser's private decoder internals.
  Future<Map<String, String>> readVideoPlaybackDiagnostics() {
    return playback_diagnostics.readVideoPlaybackDiagnostics(
      player: player,
      platformLabel: kIsWeb ? 'Web / browser-managed' : defaultTargetPlatform.name,
      playbackLabel: isPlaying ? 'Playing' : (isBuffering ? 'Buffering' : 'Paused'),
    );
  }

  /// Limits native decoded output to the actual display surface. Android and
  /// Web ignore width/height in media_kit_video, so those backends keep their
  /// platform-managed output path. Requests are debounced and serialized.
  void updateVideoOutputSize(Size logicalSize, double devicePixelRatio) {
    if (_controllerDisposed ||
        kIsWeb ||
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        !logicalSize.width.isFinite ||
        !logicalSize.height.isFinite ||
        logicalSize.width <= 0 ||
        logicalSize.height <= 0) {
      return;
    }

    final dpr = devicePixelRatio.isFinite
        ? devicePixelRatio.clamp(1.0, 3.0).toDouble()
        : 1.0;
    var width = (logicalSize.width * dpr).round().clamp(320, 2560).toInt();
    var height = (logicalSize.height * dpr).round().clamp(240, 2560).toInt();
    final maxEdge = math.max(width, height);
    if (maxEdge > 2560) {
      final factor = 2560 / maxEdge;
      width = (width * factor).round();
      height = (height * factor).round();
    }
    if (width == _videoOutputTargetWidth &&
        height == _videoOutputTargetHeight) {
      return;
    }
    if (width == _videoOutputAppliedWidth &&
        height == _videoOutputAppliedHeight) {
      _videoOutputTargetWidth = width;
      _videoOutputTargetHeight = height;
      return;
    }

    _videoOutputTargetWidth = width;
    _videoOutputTargetHeight = height;
    _videoOutputResizeTimer?.cancel();
    _videoOutputResizeTimer = Timer(const Duration(milliseconds: 320), () {
      final requestedWidth = _videoOutputTargetWidth;
      final requestedHeight = _videoOutputTargetHeight;
      if (_controllerDisposed || requestedWidth <= 0 || requestedHeight <= 0) {
        return;
      }
      final operation = _videoOutputResizeChain.then((_) async {
        if (_controllerDisposed) return;
        try {
          await videoController.setSize(
            width: requestedWidth,
            height: requestedHeight,
          );
          if (!_controllerDisposed) {
            _videoOutputAppliedWidth = requestedWidth;
            _videoOutputAppliedHeight = requestedHeight;
          }
        } catch (error) {
          if (!_controllerDisposed && !_videoOutputResizeWarningShown) {
            _videoOutputResizeWarningShown = true;
            reportStatus(t(
              'بهینه‌سازی اندازهٔ خروجی ویدیو روی این دستگاه در دسترس نبود؛ پخش با تنظیم پیش‌فرض ادامه دارد.',
              'Adaptive video output sizing is unavailable on this device; playback continues with the default output.',
            ));
            debugPrint('Video output resize failed: $error');
          }
        }
      });
      _videoOutputResizeChain = operation.catchError((Object error) {
        debugPrint('Video output resize chain failed: $error');
      });
    });
  }

  /// Synchronizes application chrome and the platform's fullscreen surface.
  Future<void> setPlayerFullscreen(bool value) async {
    if (_controllerDisposed || isPlayerFullscreen == value) return;
    // The fullscreen flag belongs to the application controller/shell, not
    // to PlayerPage's widget lifetime. Rebuilding or temporarily detaching a
    // page must never implicitly reverse an explicit user request.
    isPlayerFullscreen = value;
    onPlayerFullscreenChanged?.call(value);
    notifyListeners();

    if (kIsWeb) {
      try {
        await browser_fullscreen.BrowserFullscreenBridge.setEnabled(value);
      } catch (error) {
        if (value) {
          reportStatus(t(
            'مرورگر اجازهٔ تمام‌صفحهٔ واقعی نداد؛ نمای تمام‌صفحهٔ داخل برنامه فعال باقی ماند. ($error)',
            'The browser denied native fullscreen; the in-app fullscreen view remains active. ($error)',
          ));
        }
      }
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      await SystemChrome.setEnabledSystemUIMode(
        value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    } catch (error) {
      if (value) {
        reportStatus(t(
          'حالت تمام‌صفحهٔ سیستمی در دسترس نیست؛ نمای تمام‌صفحهٔ داخل برنامه فعال باقی ماند. ($error)',
          'System fullscreen is unavailable; the in-app fullscreen view remains active. ($error)',
        ));
      }
    }
  }

  final List<MediaEntry> _library = [];
  final List<MediaEntry> _trash = [];
  // A stable-ID playback queue, independent from gallery sorting and order.
  final List<String> _queueIds = [];
  final List<String> _playHistory = [];
  final List<AlbumRecord> _albumRecords = [];
  final List<AlbumGroupRecord> _albumGroupRecords = [];
  List<MediaEntry>? _sortedLibraryCache;
  GallerySort? _sortedLibraryCacheMode;
  Map<String, List<MediaEntry>>? _albumsCache;
  Timer? _previewSaveTimer;
  Timer? _previewNotifyTimer;
  bool _previewChangesPending = false;
  List<MediaEntry> get library => List.unmodifiable(_library);
  List<MediaEntry> get trash => List.unmodifiable(_trash);

  Future<void> _restoreScanSummary() async {
    final raw = await _prefs.getString('agp.scanSummary');
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final values = Map<String, dynamic>.from(decoded);
      int readCount(String key) {
        final value = values[key];
        return value is num ? value.toInt().clamp(0, 1 << 31).toInt() : 0;
      }
      lastScanChecked = readCount('checked');
      lastScanAdded = readCount('added');
      lastScanUpdated = readCount('updated');
      lastScanSkipped = readCount('skipped');
      lastScanSource = values['source'] is String ? values['source'] as String : '';
      lastScanFingerprintMatched = values['fingerprintMatched'] == true;
      lastLibraryCheckAt = DateTime.tryParse(values['checkedAt'] as String? ?? '');
    } catch (error) {
      debugPrint('AmitarGalleryPlayer ignored invalid scan summary: $error');
    }
  }

  Future<void> _recordScanSummary({
    required int checked,
    required int added,
    required int updated,
    required int skipped,
    required String source,
    bool fingerprintMatched = false,
  }) async {
    lastScanChecked = checked;
    lastScanAdded = added;
    lastScanUpdated = updated;
    lastScanSkipped = skipped;
    lastScanSource = source;
    lastScanFingerprintMatched = fingerprintMatched;
    lastLibraryCheckAt = DateTime.now();
    try {
      await _prefs.setString('agp.scanSummary', jsonEncode(<String, Object>{
        'checked': lastScanChecked,
        'added': lastScanAdded,
        'updated': lastScanUpdated,
        'skipped': lastScanSkipped,
        'source': lastScanSource,
        'fingerprintMatched': lastScanFingerprintMatched,
        'checkedAt': lastLibraryCheckAt!.toIso8601String(),
      }));
    } catch (error) {
      debugPrint('AmitarGalleryPlayer could not persist scan summary: $error');
    }
    if (!_controllerDisposed) notifyListeners();
  }
  List<String> get queueIds => List.unmodifiable(_queueIds);
  List<MediaEntry> get queueEntries {
    final byId = <String, MediaEntry>{
      for (final entry in _library) entry.id: entry,
    };
    return _queueIds
        .map((id) => byId[id])
        .whereType<MediaEntry>()
        .toList(growable: false);
  }

  int get currentQueueIndex {
    final id = currentItem?.id;
    return id == null ? -1 : _queueIds.indexOf(id);
  }

  List<AlbumRecord> get albumRecords => List.unmodifiable(_albumRecords);
  List<AlbumGroupRecord> get albumGroups =>
      List.unmodifiable(_albumGroupRecords);
  hive.Box<dynamic> get _collectionBox =>
      hive.Hive.box<dynamic>('amitar_gallery_player_library');
  List<MediaEntry> get recentLibrary =>
      List<MediaEntry>.from(_library.where((e) => e.lastPlayedAt != null))
        ..sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!));
  bool isEntryVisible(MediaEntry entry) {
    if (showHidden && isVaultUnlocked) return true;
    if (entry.hidden) return false;
    final album = _findAlbum(entry.album);
    if (album?.hidden == true) return false;
    final groupName = album?.groupName.trim() ?? '';
    if (groupName.isEmpty ||
        groupName.toLowerCase() == 'ungrouped' ||
        groupName == 'بدون گروه') {
      return true;
    }
    final group = _findGroup(groupName);
    return group?.hidden != true;
  }

  AlbumRecord? _findAlbum(String name) {
    for (final album in _albumRecords) {
      if (_sameName(album.name, name)) return album;
    }
    return null;
  }

  AlbumGroupRecord? _findGroup(String name) {
    for (final group in _albumGroupRecords) {
      if (_sameName(group.name, name)) return group;
    }
    return null;
  }

  String groupForAlbum(String albumName) {
    final name = _findAlbum(albumName)?.groupName.trim() ?? '';
    if (name.isEmpty || name.toLowerCase() == 'ungrouped' || name == 'بدون گروه') {
      return '';
    }
    return name;
  }

  String displayGroupName(String name) => name.trim();

  String displayAlbumName(String name) {
    final normalized = name.trim();
    if (normalized.isEmpty || isImportsAlbum(normalized)) {
      return t('واردشده‌ها', 'Imports');
    }
    return normalized;
  }

  bool isImportsAlbum(String name) =>
      _sameName(name, 'Imports') || _sameName(name, 'واردشده‌ها');

  /// Inserts a new library item at the top without changing which media item
  /// the current playback index points to.
  void _insertLibraryAtStart(MediaEntry entry) {
    _invalidateLibraryCaches();
    _library.insert(0, entry);
    if (_currentIndex >= 0) _currentIndex++;
  }

  int _currentIndex = -1;
  int get currentIndex => _currentIndex;
  MediaEntry? get currentItem =>
      _currentIndex >= 0 && _currentIndex < _library.length
      ? _library[_currentIndex]
      : null;
  String? _openedMediaId;
  String? _openingMediaId;
  bool get isCurrentMediaOpened =>
      _openedMediaId != null && currentItem?.id == _openedMediaId;
  bool get isOpeningCurrentMedia =>
      _openingMediaId != null && currentItem?.id == _openingMediaId;

  bool isPlaying = false;
  bool isBuffering = false;
  Duration position = Duration.zero;
  final ValueNotifier<Duration> positionNotifier = ValueNotifier<Duration>(
    Duration.zero,
  );
  Duration duration = Duration.zero;
  double volume = 0.82;
  double _volumeBeforeMute = 0.82;
  double speed = 1.0;
  // A newly requested playback rate takes precedence over stale rate events
  // emitted while a source is switching or a backend command is in flight.
  // The pending value is cleared only when the backend confirms that rate or a
  // newer request supersedes it.
  double? _pendingPlaybackRate;
  int _speedRequestGeneration = 0;
  Future<void> _speedOperation = Future<void>.value();
  double pitch = 1.0;
  double zoom = 1.0;
  Offset imagePan = Offset.zero;
  final ValueNotifier<Offset> imagePanNotifier = ValueNotifier<Offset>(Offset.zero);
  Size imageViewportSize = Size.zero;
  double videoZoom = 1.0;
  Offset videoPan = Offset.zero;
  Size videoViewportSize = Size.zero;
  final ValueNotifier<double> videoZoomNotifier = ValueNotifier<double>(1.0);
  final ValueNotifier<Offset> videoPanNotifier = ValueNotifier<Offset>(Offset.zero);
  int imageRotationQuarterTurns = 0;
  double brightness = 0.0;
  double contrast = 0.0;
  double saturation = 0.0;
  double subtitleSize = 24.0;
  double subtitleBackgroundOpacity = 0.76;
  int subtitleColorValue = 0xFFFFFFFF;
  double seekStep = 10.0;
  bool shuffle = false;
  bool gridMode = true; // Legacy setting retained for migration.
  MediaViewMode mediaViewMode = MediaViewMode.grid;
  MediaViewMode albumViewMode = MediaViewMode.grid;
  bool showHidden = false;
  bool isVaultUnlocked = false;
  bool appLockConfigured = false;
  bool isAppUnlocked = true;
  AppLockMethod appLockMethod = AppLockMethod.pin;
  RepeatMode repeatMode = RepeatMode.off;
  GallerySort sortMode = GallerySort.newest;
  ThemeMode themeMode = ThemeMode.system;
  AccentPalette palette = AccentPalette.aurora;
  double fontScale = 1.0;
  SurfaceMaterial surfaceMaterial = SurfaceMaterial.auto;
  Locale locale = const Locale('fa', 'IR');
  bool isBusy = false;
  bool isBackgroundIndexing = false;
  bool _libraryScanActive = false;
  int lastScanChecked = 0;
  int lastScanAdded = 0;
  int lastScanUpdated = 0;
  int lastScanSkipped = 0;
  String lastScanSource = '';
  bool lastScanFingerprintMatched = false;
  DateTime? lastLibraryCheckAt;
  String? lastError;
  String? statusMessage;
  Timer? _feedbackDismissTimer;
  int _feedbackGeneration = 0;
  bool mediaSessionEnabled = true;
  bool autoScanOnStartup = true;
  bool get autoHidePlayerSidebar => true;
  bool groupNavigationEnabled = true;
  bool isPlayerMinimized = false;
  final List<String> _scanRoots = <String>[];
  List<String> get scanRoots => List<String>.unmodifiable(_scanRoots);
  bool _startupScanStarted = false;
  bool _initialized = false;
  bool _ready = false;
  bool get isReady => _ready;
  bool _isSeeking = false;
  int _seekOperations = 0;
  int _playbackRequestToken = 0;
  Future<void> _playbackOperation = Future<void>.value();
  bool _controllerDisposed = false;
  Timer? _videoOutputResizeTimer;
  int _videoOutputTargetWidth = 0;
  int _videoOutputTargetHeight = 0;
  int _videoOutputAppliedWidth = 0;
  int _videoOutputAppliedHeight = 0;
  Future<void> _videoOutputResizeChain = Future<void>.value();
  bool _videoOutputResizeWarningShown = false;

  bool get isPersian => locale.languageCode == 'fa';
  int get visibleImageCount =>
      _library.where((entry) => entry.kind == MediaKind.image && isEntryVisible(entry)).length;
  bool get supportsPitch => false;
  String get creatorDisplayName => isPersian
      ? appCreator
      : 'Seyed Amir Mohammad Emami';
  Color get accent => palette.color;

  String t(String fa, String en) => isPersian ? fa : en;

  List<MediaEntry> get sortedLibrary {
    final cached = _sortedLibraryCache;
    if (cached != null && _sortedLibraryCacheMode == sortMode) return cached;
    final result = List<MediaEntry>.from(_library);
    switch (sortMode) {
      case GallerySort.newest:
        result.sort((a, b) => b.addedAt.compareTo(a.addedAt));
        break;
      case GallerySort.oldest:
        result.sort((a, b) => a.addedAt.compareTo(b.addedAt));
        break;
      case GallerySort.nameAsc:
        result.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        break;
      case GallerySort.nameDesc:
        result.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
        );
        break;
      case GallerySort.largest:
        result.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
        break;
      case GallerySort.smallest:
        result.sort((a, b) => a.sizeBytes.compareTo(b.sizeBytes));
        break;
      case GallerySort.recentlyPlayed:
        result.sort(
          (a, b) => (b.lastPlayedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(
                a.lastPlayedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
              ),
        );
        break;
      case GallerySort.mostPlayed:
        result.sort((a, b) => b.playCount.compareTo(a.playCount));
        break;
    }
    _sortedLibraryCache = result;
    _sortedLibraryCacheMode = sortMode;
    return result;
  }

  Map<String, List<MediaEntry>> get albums {
    final cached = _albumsCache;
    if (cached != null) return cached;
    final result = <String, List<MediaEntry>>{};
    for (final record in _albumRecords) {
      result.putIfAbsent(record.name, () => <MediaEntry>[]);
    }
    for (final entry in _library) {
      result.putIfAbsent(entry.album, () => <MediaEntry>[]).add(entry);
    }
    _albumsCache = <String, List<MediaEntry>>{
      for (final item in result.entries) item.key: List<MediaEntry>.unmodifiable(item.value),
    };
    return _albumsCache!;
  }

  void _invalidateLibraryCaches() {
    _sortedLibraryCache = null;
    _sortedLibraryCacheMode = null;
    _albumsCache = null;
  }

  @override
  void notifyListeners() {
    if (_controllerDisposed) return;
    // Most controller notifications are player/settings feedback, not library
    // mutations. Cache invalidation is explicit at mutation sites so playback
    // state, volume, seek feedback and dialogs do not re-sort/re-group a large
    // library on every rebuild.
    super.notifyListeners();
  }

  bool _isExpectedSourceSwitchError(String message) {
    final value = message.toLowerCase();
    // An empty/missing source is always a genuine media error and must remain
    // visible. Chromium's specific "play() ... interrupted by a new load"
    // rejection, however, belongs to an obsolete play promise when a newer
    // media source has replaced it. It can arrive after the new source starts,
    // so do not depend on a short wall-clock grace period.
    if (value.contains('empty src') || value.contains('empty src attribute')) {
      return false;
    }
    final interruptedByNewLoad =
        value.contains('play() request was interrupted') &&
        value.contains('new load request');
    // Do not suppress a generic AbortError: a user pause, network abort or
    // decoder failure is not necessarily a stale source-switch promise.
    return interruptedByNewLoad;
  }

  bool _isAutoplayPolicyError(String message) {
    final value = message.toLowerCase();
    return value.contains('notallowederror') ||
        value.contains('user gesture') ||
        value.contains('user interaction') ||
        value.contains('autoplay');
  }

  void _attachPlayerStreams() {
    _subscriptions.add(
      player.stream.playing.listen((value) {
        isPlaying = value;
        final videoActive = currentItem?.kind == MediaKind.video;
        _ThumbnailWorkQueue.setVideoPlaybackPriority(
          this,
          videoActive && (value || isBuffering || isOpeningCurrentMedia),
        );
        _ThumbnailWorkQueue.setVideoBufferingPriority(
          this,
          videoActive && (isBuffering || isOpeningCurrentMedia),
        );
        if (value && mediaSessionEnabled) {
          final item = currentItem;
          if (item != null &&
              (item.kind == MediaKind.audio || item.kind == MediaKind.video) &&
              (!identical(_mediaSession.activePlayer, player) || !_mediaSession.isActive)) {
            unawaited(bindSystemMediaSession(player, item, primary: true));
          }
        }
        notifyListeners();
      }),
    );
    _subscriptions.add(
      player.stream.position.listen((value) {
        if (!_isSeeking) {
          position = value;
          positionNotifier.value = value;
        }
      }),
    );
    _subscriptions.add(
      player.stream.duration.listen((value) {
        duration = value;
        notifyListeners();
      }),
    );
    _subscriptions.add(
      player.stream.volume.listen((value) {
        volume = (value / 100).clamp(0.0, 1.0).toDouble();
        notifyListeners();
      }),
    );
    _subscriptions.add(
      player.stream.rate.listen((value) {
        final observed = value.isFinite
            ? value.clamp(0.25, 4.0).toDouble()
            : 1.0;
        final pending = _pendingPlaybackRate;
        if (pending != null && (observed - pending).abs() > 0.015) {
          // Ignore a late 1.0 event from the previous source. It must not
          // overwrite the rate the user has just selected for the new source.
          return;
        }
        speed = observed;
        if (pending != null) _pendingPlaybackRate = null;
        notifyListeners();
      }),
    );
    _subscriptions.add(
      player.stream.buffering.listen((value) {
        isBuffering = value;
        final videoActive = currentItem?.kind == MediaKind.video;
        _ThumbnailWorkQueue.setVideoPlaybackPriority(
          this,
          videoActive && (value || isPlaying || isOpeningCurrentMedia),
        );
        _ThumbnailWorkQueue.setVideoBufferingPriority(
          this,
          videoActive && (value || isOpeningCurrentMedia),
        );
        notifyListeners();
      }),
    );
    _subscriptions.add(
      player.stream.error.listen((message) {
        // Chromium/WebKit can reject a pending play() promise when a newer
        // source is loaded. This is a normal source transition, not a media
        // failure. Never surface that stale promise rejection as a red error
        // banner after the new source is already active.
        if (_isExpectedSourceSwitchError(message)) return;
        if (_controllerDisposed) return;
        if (MediaErrorPolicy.isIgnorableIdleSourceError(
          message,
          hasActiveSource: isCurrentMediaOpened || isOpeningCurrentMedia,
        )) {
          return;
        }
        reportError(message);
      }),
    );
    _subscriptions.add(
      player.stream.completed.listen((completed) {
        if (completed) unawaited(_onCompleted());
      }),
    );
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final values = await Future.wait<String?>([
        _prefs.getString('agp.theme'),
        _prefs.getString('agp.palette'),
        _prefs.getString('agp.locale'),
        _prefs.getString('agp.sort'),
        _prefs.getString('agp.surface'),
      ]);
      themeMode = ThemeMode.values.firstWhere(
        (v) => v.name == values[0],
        orElse: () => ThemeMode.system,
      );
      palette = AccentPalette.values.firstWhere(
        (v) => v.name == values[1],
        orElse: () => AccentPalette.aurora,
      );
      locale = values[2] == 'en'
          ? const Locale('en', 'US')
          : const Locale('fa', 'IR');
      sortMode = GallerySort.values.firstWhere(
        (v) => v.name == values[3],
        orElse: () => GallerySort.newest,
      );
      surfaceMaterial = SurfaceMaterial.values.firstWhere(
        (v) => v.name == values[4],
        orElse: () => SurfaceMaterial.auto,
      );
      fontScale = ((await _prefs.getDouble('agp.fontScale')) ??
              _platformDefaultFontScale())
          .clamp(_platformMinFontScale(), _platformMaxFontScale())
          .toDouble();
      mediaSessionEnabled = await _prefs.getBool('agp.mediaSessionEnabled') ?? true;
      autoScanOnStartup =
          await _prefs.getBool('agp.autoScanOnStartup') ?? true;
      groupNavigationEnabled =
          await _prefs.getBool('agp.groupNavigationEnabled') ?? true;
      await _restoreScanSummary();
      final storedScanRoots =
          await _prefs.getStringList('agp.scanRoots') ?? const <String>[];
      _scanRoots
        ..clear()
        ..addAll(_normalizeScanRoots(storedScanRoots));

      // One-time migration: v3/v4 collections were stored in SharedPreferences.
      final legacy = await Future.wait<String?>([
        _prefs.getString('agp.library'),
        _prefs.getString('agp.trash'),
        _prefs.getString('agp.albums'),
        _prefs.getString('agp.albumGroups'),
      ]);
      String? storedCollection(String key) {
        final value = _collectionBox.get(key);
        return value is String ? value : null;
      }

      final libraryRaw = storedCollection('library') ?? legacy[0];
      final trashRaw = storedCollection('trash') ?? legacy[1];
      final albumsRaw = storedCollection('albums') ?? legacy[2];
      final groupsRaw = storedCollection('groups') ?? legacy[3];
      await _restoreCollection(libraryRaw, _library);
      await _restoreCollection(trashRaw, _trash);
      await _pruneOrphanedBrowserMedia();
      _restoreAlbumRecords(albumsRaw);
      _restoreAlbumGroups(groupsRaw);
      _normalizeInitialCollectionMetadata();
      final restoredCollectionsDeduplicated = _deduplicateRestoredCollections();
      final storedQueue = _collectionBox.get('queue');
      _queueIds.clear();
      if (storedQueue is List) {
        final available = _library.map((entry) => entry.id).toSet();
        final seenQueueIds = <String>{};
        for (final rawId in storedQueue) {
          if (rawId is String &&
              available.contains(rawId) &&
              seenQueueIds.add(rawId)) {
            final entry = _library.firstWhere(
              (candidate) => candidate.id == rawId,
            );
            if (_isQueueable(entry)) _queueIds.add(rawId);
          }
        }
      } else {
        _queueIds.addAll(_library.where(_isQueueable).map((entry) => entry.id));
      }
      for (final entry in [..._library, ..._trash]) {
        _ensureAlbum(entry.album);
      }

      final settings = await _prefs.getString('agp.playerSettings');
      _restorePlayerSettings(settings);
      _volumeBeforeMute = volume > 0
          ? volume
          : _volumeBeforeMute.clamp(0.05, 1.0).toDouble();
      try {
        await player.setVolume(volume * 100);
      } catch (error) {
        reportStatus(
          t(
            'تنظیم سطح صدا در این پلتفرم اعمال نشد: $error',
            'The saved volume could not be applied on this platform: $error',
          ),
        );
      }
      await _applyPlaybackRate(speed, persist: false);
      final collectionStoreNeedsRepair =
          _collectionBox.get('library') is! String ||
          _collectionBox.get('trash') is! String ||
          _collectionBox.get('albums') is! String ||
          _collectionBox.get('groups') is! String ||
          _collectionBox.get('queue') is! List;
      if (collectionStoreNeedsRepair || restoredCollectionsDeduplicated) {
        await _saveCollections();
      }
      // Hidden collections are never restored as visible after a new process.
      // A protected session must unlock both the app and the hidden-items vault.
      final configuredMethod = await _appLockService.configuredMethod();
      appLockConfigured = configuredMethod != null && await _appLockService.isConfigured;
      if (configuredMethod != null) appLockMethod = configuredMethod;
      isAppUnlocked = !appLockConfigured;
      isVaultUnlocked = false;
      showHidden = false;
    } catch (e) {
      reportError('Initialization failed: $e');
      // Fail closed if secure storage cannot be read. Never expose the library
      // merely because a platform key store is temporarily unavailable.
      try {
        appLockConfigured = await _appLockService.isConfigured;
        isAppUnlocked = !appLockConfigured;
      } catch (_) {
        appLockConfigured = true;
        isAppUnlocked = false;
      }
    }
    _ready = true;
    notifyListeners();
    if (autoScanOnStartup && isAppUnlocked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_controllerDisposed && isAppUnlocked) unawaited(_runStartupScan());
      });
    }
  }

  void _restorePlayerSettings(String? raw) {
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('Player settings must be a JSON object.');
      }
      final values = Map<String, dynamic>.from(decoded);

      double readDouble(
        String key,
        double fallback, {
        required double min,
        required double max,
      }) {
        final rawValue = values[key];
        if (rawValue is! num) return fallback;
        final value = rawValue.toDouble();
        if (!value.isFinite) return fallback;
        return value.clamp(min, max).toDouble();
      }

      bool readBool(String key, bool fallback) {
        final value = values[key];
        return value is bool ? value : fallback;
      }

      volume = readDouble('volume', volume, min: 0, max: 1);
      _volumeBeforeMute = readDouble(
        'volumeBeforeMute',
        _volumeBeforeMute,
        min: 0.05,
        max: 1,
      );
      speed = readDouble('speed', speed, min: 0.25, max: 4);
      _pendingPlaybackRate = speed;
      pitch = readDouble('pitch', pitch, min: 0.5, max: 2);
      zoom = readDouble('zoom', zoom, min: 1, max: 6);
      videoZoom = readDouble('videoZoom', videoZoom, min: 1, max: 3);
      videoZoomNotifier.value = videoZoom;
      subtitleSize = readDouble(
        'subtitleSize',
        subtitleSize,
        min: 12,
        max: 52,
      );
      subtitleBackgroundOpacity = readDouble(
        'subtitleBackgroundOpacity',
        subtitleBackgroundOpacity,
        min: 0.1,
        max: 1,
      );
      brightness = readDouble('brightness', brightness, min: -1, max: 1);
      contrast = readDouble('contrast', contrast, min: -1, max: 1);
      saturation = readDouble('saturation', saturation, min: -1, max: 1);
      seekStep = readDouble('seekStep', seekStep, min: 3, max: 90);
      shuffle = readBool('shuffle', shuffle);
      gridMode = readBool('gridMode', gridMode);
      MediaViewMode readViewMode(String key, MediaViewMode fallback) {
        final raw = values[key];
        return MediaViewMode.values.firstWhere(
          (mode) => mode.name == raw,
          orElse: () => fallback,
        );
      }
      mediaViewMode = readViewMode(
        'mediaViewMode',
        gridMode ? MediaViewMode.grid : MediaViewMode.list,
      );
      albumViewMode = readViewMode('albumViewMode', MediaViewMode.grid);
      gridMode = mediaViewMode != MediaViewMode.list;
      showHidden = false;

      final rawColor = values['subtitleColorValue'];
      if (rawColor is num) {
        final colorValue = rawColor.toInt();
        if (colorValue >= 0 && colorValue <= 0xFFFFFFFF) {
          subtitleColorValue = colorValue;
        }
      }
      final repeatValue = values['repeatMode'];
      if (repeatValue is String) {
        repeatMode = RepeatMode.values.firstWhere(
          (value) => value.name == repeatValue,
          orElse: () => RepeatMode.off,
        );
      }
    } catch (error) {
      reportStatus(
        t(
          'تنظیمات پخش قبلی قابل‌بازیابی نبود؛ مقادیر پیش‌فرض جایگزین شدند. ($error)',
          'Saved player settings were invalid; safe defaults were restored. ($error)',
        ),
      );
    }
  }

  Future<void> _restoreCollection(
    String? raw,
    List<MediaEntry> destination,
  ) async {
    destination.clear();
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = await compute<String, List<dynamic>>(
        _decodeJsonListForRestore,
        raw,
        debugLabel: 'AmitarGalleryPlayer.restoreCollection',
      );
      final seen = <String>{};
      for (var index = 0; index < decoded.length; index++) {
        final item = decoded[index];
        if (item is Map) {
          try {
            final entry = MediaEntry.fromJson(Map<String, dynamic>.from(item));
            if (entry.source.isNotEmpty &&
                !_isEphemeralSource(entry.source) &&
                seen.add(entry.id)) {
              destination.add(entry);
            }
          } catch (_) {
            // Skip a damaged item without losing the rest of the library.
          }
        }
        if ((index + 1) % 128 == 0) {
          await Future<void>.delayed(Duration.zero);
          if (_controllerDisposed) return;
        }
      }
    } catch (e) {
      reportError('Library data could not be restored: $e');
    }
  }

  void _restoreAlbumRecords(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw);
      if (data is! List) return;
      for (final item in data) {
        if (item is Map) {
          try {
            final record = AlbumRecord.fromJson(Map<String, dynamic>.from(item));
            if (record.name.isNotEmpty && _findAlbum(record.name) == null) {
              _invalidateLibraryCaches();
              _albumRecords.add(record);
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      reportError('Album metadata could not be restored: $e');
    }
  }

  void _restoreAlbumGroups(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw);
      if (data is! List) return;
      for (final item in data) {
        if (item is Map) {
          try {
            final record = AlbumGroupRecord.fromJson(
              Map<String, dynamic>.from(item),
            );
            if (record.name.isNotEmpty && _findGroup(record.name) == null) {
              _albumGroupRecords.add(record);
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      reportError('Album group metadata could not be restored: $e');
    }
  }

  Future<void> _saveSettings() {
    _settingsSaveChain = _settingsSaveChain.then((_) async {
      try {
        await _prefs.setString('agp.theme', themeMode.name);
        await _prefs.setString('agp.palette', palette.name);
        await _prefs.setString('agp.locale', locale.languageCode);
        await _prefs.setString('agp.sort', sortMode.name);
        await _prefs.setString('agp.surface', surfaceMaterial.name);
        await _prefs.setDouble('agp.fontScale', fontScale);
        await _prefs.setBool('agp.mediaSessionEnabled', mediaSessionEnabled);
        await _prefs.setBool(
          'agp.groupNavigationEnabled',
          groupNavigationEnabled,
        );
        await _prefs.setString(
          'agp.playerSettings',
          jsonEncode({
            'volume': volume,
            'volumeBeforeMute': _volumeBeforeMute,
            'speed': speed,
            'pitch': pitch,
            'zoom': zoom,
            'videoZoom': videoZoom,
            'subtitleSize': subtitleSize,
            'subtitleBackgroundOpacity': subtitleBackgroundOpacity,
            'subtitleColorValue': subtitleColorValue,
            'brightness': brightness,
            'contrast': contrast,
            'saturation': saturation,
            'seekStep': seekStep,
            'shuffle': shuffle,
            'gridMode': gridMode,
            'mediaViewMode': mediaViewMode.name,
            'albumViewMode': albumViewMode.name,
            'showHidden': false,
            'repeatMode': repeatMode.name,
          }),
        );
      } catch (e) {
        reportError('Settings could not be saved: $e');
      }
    });
    return _settingsSaveChain;
  }

  Future<void> _saveCollections({bool rethrowOnFailure = false}) {
    final operation = _collectionSaveChain.then((_) async {
      try {
        var budget = _maxStoredThumbnailBytes;
        List<Map<String, Object?>> encode(List<MediaEntry> entries) =>
            entries.map((entry) {
              final thumb = entry.thumbnailBytes;
              final include = thumb != null && thumb.length <= budget;
              if (include) budget -= thumb.length;
              return entry.toJson(includeThumbnail: include);
            }).toList();
        final durableLibrary = _library
            .where((entry) => !_isEphemeralSource(entry.source))
            .toList();
        final durableIds = durableLibrary.map((entry) => entry.id).toSet();
        final durableTrash = _trash
            .where((entry) => !_isEphemeralSource(entry.source))
            .toList();
        await _collectionBox.put('library', jsonEncode(encode(durableLibrary)));
        await _collectionBox.put('trash', jsonEncode(encode(durableTrash)));
        await _collectionBox.put(
          'albums',
          jsonEncode(_albumRecords.map((e) => e.toJson()).toList()),
        );
        await _collectionBox.put(
          'groups',
          jsonEncode(_albumGroupRecords.map((e) => e.toJson()).toList()),
        );
        await _collectionBox.put(
          'queue',
          _queueIds.where(durableIds.contains).toList(growable: false),
        );
      } catch (e) {
        reportError('Library database could not be saved: $e');
        if (rethrowOnFailure) rethrow;
      }
    });
    // Keep the serialized write queue usable after a failed strict save. The
    // caller awaiting `operation` still receives the failure, while later
    // ordinary saves are not permanently poisoned by this one operation.
    _collectionSaveChain = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  // Only known playable media types enter the queue. Unknown files remain
  // available for explicit open attempts, but must never auto-play by accident.
  bool _isQueueable(MediaEntry entry) =>
      entry.kind == MediaKind.audio || entry.kind == MediaKind.video;

  bool _isEphemeralSource(String source) {
    final scheme = Uri.tryParse(source)?.scheme.toLowerCase();
    return scheme == 'blob' || scheme == 'data';
  }

  void _enqueueIfPlayable(MediaEntry entry, {bool next = false}) {
    if (!_isQueueable(entry) || _queueIds.contains(entry.id)) return;
    final currentPosition = currentQueueIndex;
    final insertAt = next && currentPosition >= 0
        ? currentPosition + 1
        : _queueIds.length;
    _queueIds.insert(insertAt.clamp(0, _queueIds.length).toInt(), entry.id);
  }

  void enqueue(String id, {bool playNext = false}) {
    final entryIndex = _library.indexWhere((candidate) => candidate.id == id);
    if (entryIndex < 0) return;
    final entry = _library[entryIndex];
    if (!_isQueueable(entry)) return;

    if (playNext) {
      if (currentItem?.id == id) {
        reportStatus(
          t('این رسانه در حال پخش است.', 'This media is already playing.'),
        );
        return;
      }
      // Move an existing entry instead of silently leaving it in its old slot.
      _queueIds.remove(id);
      final currentPosition = currentQueueIndex;
      final insertAt = currentPosition >= 0 ? currentPosition + 1 : 0;
      _queueIds.insert(insertAt.clamp(0, _queueIds.length).toInt(), id);
    } else if (!_queueIds.contains(id)) {
      _queueIds.add(id);
    } else {
      reportStatus(
        t(
          'این رسانه از قبل در صف قرار دارد.',
          'This media is already in the queue.',
        ),
      );
      return;
    }

    notifyListeners();
    unawaited(_saveCollections());
    reportStatus(
      playNext
          ? t('رسانه برای پخش بعدی تنظیم شد.', 'Media will play next.')
          : t(
              'رسانه به انتهای صف افزوده شد.',
              'Media added to the end of the queue.',
            ),
    );
  }

  void removeFromQueue(String id) {
    _queueIds.remove(id);
    notifyListeners();
    unawaited(_saveCollections());
  }

  void clearQueue() {
    final currentId = currentItem?.id;
    _queueIds
      ..clear()
      ..addAll(
        currentId != null &&
                _library.any(
                  (entry) => entry.id == currentId && _isQueueable(entry),
                )
            ? <String>[currentId]
            : const <String>[],
      );
    notifyListeners();
    unawaited(_saveCollections());
  }

  Future<void> playQueueAt(int queueIndex) async {
    if (queueIndex < 0 || queueIndex >= _queueIds.length) return;
    final id = _queueIds[queueIndex];
    final libraryIndex = _library.indexWhere((entry) => entry.id == id);
    if (libraryIndex < 0) return;
    await playAt(libraryIndex);
  }

  void _scheduleFeedbackDismiss({required bool isError}) {
    _feedbackDismissTimer?.cancel();
    final generation = ++_feedbackGeneration;
    _feedbackDismissTimer = Timer(
      Duration(milliseconds: isError ? 9000 : 5600),
      () {
        if (_controllerDisposed || generation != _feedbackGeneration) return;
        // Keep progress visible while a long scan/import is actively running.
        if (isBusy) {
          _feedbackDismissTimer = Timer(const Duration(seconds: 2), () {
            if (_controllerDisposed || generation != _feedbackGeneration) return;
            if (!isBusy) {
              dismissMessage();
            } else {
              _scheduleFeedbackDismiss(isError: isError);
            }
          });
          return;
        }
        dismissMessage();
      },
    );
  }

  void reportError(Object error) {
    if (_controllerDisposed) return;
    lastError = error.toString();
    statusMessage = null;
    _scheduleFeedbackDismiss(isError: true);
    notifyListeners();
  }

  void reportStatus(String message) {
    if (_controllerDisposed) return;
    statusMessage = message;
    lastError = null;
    _scheduleFeedbackDismiss(isError: false);
    notifyListeners();
  }

  void dismissMessage() {
    if (_controllerDisposed) return;
    _feedbackDismissTimer?.cancel();
    _feedbackDismissTimer = null;
    _feedbackGeneration++;
    lastError = null;
    statusMessage = null;
    notifyListeners();
  }

  String? _restoredMediaIdentity(MediaEntry entry) {
    final rawAssetId = entry.assetId?.trim();
    if (rawAssetId != null && rawAssetId.isNotEmpty) {
      return 'asset:$rawAssetId';
    }
    if (entry.source.startsWith('photo-manager://')) {
      final legacyId = entry.source.substring('photo-manager://'.length).trim();
      if (legacyId.isNotEmpty) return 'asset:$legacyId';
    }

    String? pathIdentity(String? raw) {
      final value = raw?.trim() ?? '';
      if (value.isEmpty) return null;
      final uri = Uri.tryParse(value);
      if (uri != null && uri.scheme.toLowerCase() == 'file') {
        try {
          final path = p.normalize(uri.toFilePath());
          if (path.isNotEmpty) {
            final normalized = defaultTargetPlatform == TargetPlatform.windows
                ? path.toLowerCase()
                : path;
            return 'path:$normalized';
          }
        } catch (_) {
          return null;
        }
      }
      if (uri != null && uri.scheme.toLowerCase() == 'content') {
        return 'content:${uri.toString()}';
      }
      final windowsDrivePath = RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(value);
      if (uri != null && uri.hasScheme && !windowsDrivePath) return null;
      if (!p.isAbsolute(value)) return null;
      final path = p.normalize(value);
      final normalized = defaultTargetPlatform == TargetPlatform.windows
          ? path.toLowerCase()
          : path;
      return 'path:$normalized';
    }

    return pathIdentity(entry.source) ?? pathIdentity(entry.pickerReference);
  }

  MediaEntry _mergeRestoredDuplicate(MediaEntry kept, MediaEntry incoming) {
    DateTime? newest(DateTime? a, DateTime? b) {
      if (a == null) return b;
      if (b == null) return a;
      return a.isAfter(b) ? a : b;
    }

    Uint8List? preferredBytes(Uint8List? a, Uint8List? b) {
      if (a != null && a.isNotEmpty) return a;
      if (b != null && b.isNotEmpty) return b;
      return null;
    }

    return kept.copyWith(
      assetId: kept.assetId ?? incoming.assetId,
      pickerReference: kept.pickerReference ?? incoming.pickerReference,
      title: kept.title.trim().isNotEmpty ? kept.title : incoming.title,
      extension: kept.extension.trim().isNotEmpty ? kept.extension : incoming.extension,
      album: kept.album.trim().isNotEmpty ? kept.album : incoming.album,
      albumPath: kept.albumPath ?? incoming.albumPath,
      sizeBytes: math.max(kept.sizeBytes, incoming.sizeBytes),
      sourceModifiedAt: newest(kept.sourceModifiedAt, incoming.sourceModifiedAt),
      favorite: kept.favorite || incoming.favorite,
      hidden: kept.hidden || incoming.hidden,
      managedByApp: kept.managedByApp || incoming.managedByApp,
      artist: kept.artist.isNotEmpty ? kept.artist : incoming.artist,
      albumArtist: kept.albumArtist.isNotEmpty ? kept.albumArtist : incoming.albumArtist,
      genre: kept.genre.isNotEmpty ? kept.genre : incoming.genre,
      comment: kept.comment.isNotEmpty ? kept.comment : incoming.comment,
      description: kept.description.isNotEmpty ? kept.description : incoming.description,
      year: kept.year ?? incoming.year,
      trackNumber: kept.trackNumber ?? incoming.trackNumber,
      lastPlayedAt: newest(kept.lastPlayedAt, incoming.lastPlayedAt),
      playCount: math.max(kept.playCount, incoming.playCount),
      thumbnailBytes: preferredBytes(kept.thumbnailBytes, incoming.thumbnailBytes),
      previewBytes: preferredBytes(kept.previewBytes, incoming.previewBytes),
    );
  }

  bool _deduplicateRestoredCollections() {
    var changed = false;
    for (final records in <List<MediaEntry>>[_library, _trash]) {
      final originalLength = records.length;
      final identityToIndex = <String, int>{};
      final unique = <MediaEntry>[];
      for (final entry in records) {
        final identity = _restoredMediaIdentity(entry);
        final existingIndex = identity == null ? null : identityToIndex[identity];
        if (existingIndex == null) {
          if (identity != null) identityToIndex[identity] = unique.length;
          unique.add(entry);
          continue;
        }
        unique[existingIndex] = _mergeRestoredDuplicate(
          unique[existingIndex],
          entry,
        );
        changed = true;
      }
      if (unique.length != originalLength) {
        records
          ..clear()
          ..addAll(unique);
      }
    }
    if (changed) _invalidateLibraryCaches();
    return changed;
  }

  void _normalizeInitialCollectionMetadata() {
    for (final records in <List<MediaEntry>>[_library, _trash]) {
      for (var index = 0; index < records.length; index++) {
        final entry = records[index];
        final rawAlbum = entry.album.trim();
        final migratedPath = (rawAlbum.contains(' / ') || rawAlbum.contains('\\'))
            ? rawAlbum.replaceAll('\\', '/')
            : null;
        final cleanAlbum = rawAlbum.isEmpty
            ? t('واردشده‌ها', 'Imports')
            : migratedPath == null ? rawAlbum : _albumFolderName(migratedPath);
        final cleanAlbumPath = entry.albumPath ?? migratedPath;
        if (cleanAlbum != entry.album || cleanAlbumPath != entry.albumPath) {
          records[index] = entry.copyWith(album: cleanAlbum, albumPath: cleanAlbumPath);
        }
        _ensureAlbum(cleanAlbum, sourcePath: cleanAlbumPath);
      }
    }
    for (var index = 0; index < _albumRecords.length; index++) {
      final record = _albumRecords[index];
      final rawName = record.name.trim();
      final cleanName = rawName.contains(' / ') || rawName.contains('\\')
          ? _albumFolderName(rawName)
          : rawName;
      final migratedPath = (rawName.contains(' / ') || rawName.contains('\\'))
          ? rawName.replaceAll('\\', '/')
          : null;
      final rawGroup = record.groupName.trim();
      final cleanGroup = rawGroup.isEmpty ||
              rawGroup.toLowerCase() == 'ungrouped' ||
              rawGroup == 'بدون گروه'
          ? ''
          : rawGroup;
      if (cleanName.isEmpty) continue;
      if (cleanName != record.name || cleanGroup != record.groupName ||
          (record.sourcePath == null && migratedPath != null)) {
        _invalidateLibraryCaches();
        _albumRecords[index] = record.copyWith(
          name: cleanName,
          groupName: cleanGroup,
          sourcePath: migratedPath,
        );
      }
    }
    for (var index = _albumGroupRecords.length - 1; index >= 0; index--) {
      final groupName = _albumGroupRecords[index].name.trim();
      if (groupName.isEmpty ||
          groupName.toLowerCase() == 'ungrouped' ||
          groupName == 'بدون گروه') {
        _albumGroupRecords.removeAt(index);
      }
    }
  }

  void _ensureAlbum(String rawName, {String groupName = '', String? sourcePath}) {
    final name = rawName.trim().isEmpty
        ? t('واردشده‌ها', 'Imports')
        : rawName.trim();
    final existing = _findAlbum(name);
    if (existing == null) {
      _invalidateLibraryCaches();
      _albumRecords.add(
        AlbumRecord(
          name: name,
          groupName: groupName,
          sourcePath: sourcePath,
          createdAt: DateTime.now(),
        ),
      );
    } else if ((existing.sourcePath == null || existing.sourcePath!.isEmpty) &&
        sourcePath != null && sourcePath.trim().isNotEmpty) {
      final index = _albumRecords.indexWhere((record) => _sameName(record.name, name));
      _invalidateLibraryCaches();
      if (index >= 0) _albumRecords[index] = existing.copyWith(sourcePath: sourcePath.trim());
    }
    if (groupName.trim().isNotEmpty && _findGroup(groupName) == null) {
      _albumGroupRecords.add(
        AlbumGroupRecord(name: groupName, createdAt: DateTime.now()),
      );
    }
  }

  bool createAlbum(String name, {String groupName = ''}) {
    final value = name.trim();
    if (value.isEmpty || _findAlbum(value) != null) return false;
    final rawGroup = groupName.trim();
    final group = rawGroup.toLowerCase() == 'ungrouped' || rawGroup == 'بدون گروه'
        ? ''
        : rawGroup;
    if (group.isNotEmpty && _findGroup(group) == null) {
      _albumGroupRecords.add(
        AlbumGroupRecord(name: group, createdAt: DateTime.now()),
      );
    }
    _invalidateLibraryCaches();
    _albumRecords.add(
      AlbumRecord(name: value, groupName: group, createdAt: DateTime.now()),
    );
    notifyListeners();
    unawaited(_saveCollections());
    return true;
  }

  bool renameAlbum(String oldName, String newName) {
    final index = _albumRecords.indexWhere((e) => _sameName(e.name, oldName));
    if (index < 0) return false;
    final currentName = _albumRecords[index].name;
    if (isImportsAlbum(currentName)) return false;
    final nextName = newName.trim();
    if (nextName.isEmpty ||
        (!_sameName(nextName, currentName) && _findAlbum(nextName) != null)) {
      return false;
    }
    _invalidateLibraryCaches();
    _albumRecords[index] = _albumRecords[index].copyWith(name: nextName);
    for (var i = 0; i < _library.length; i++) {
      if (_sameName(_library[i].album, currentName)) {
        _invalidateLibraryCaches();
        _library[i] = _library[i].copyWith(album: nextName);
      }
    }
    for (var i = 0; i < _trash.length; i++) {
      if (_sameName(_trash[i].album, currentName)) {
        _trash[i] = _trash[i].copyWith(album: nextName);
      }
    }
    notifyListeners();
    unawaited(_saveCollections());
    return true;
  }

  void deleteAlbum(String name) {
    final record = _findAlbum(name);
    final currentName = record?.name ?? name.trim();
    if (isImportsAlbum(currentName)) return;
    final fallback = t('واردشده‌ها', 'Imports');
    for (var i = 0; i < _library.length; i++) {
      if (_sameName(_library[i].album, currentName)) {
        _invalidateLibraryCaches();
        _library[i] = _library[i].copyWith(album: fallback);
      }
    }
    for (var i = 0; i < _trash.length; i++) {
      if (_sameName(_trash[i].album, currentName)) {
        _trash[i] = _trash[i].copyWith(album: fallback);
      }
    }
    _invalidateLibraryCaches();
    _albumRecords.removeWhere((e) => _sameName(e.name, currentName));
    _ensureAlbum(fallback);
    notifyListeners();
    unawaited(_saveCollections());
  }

  void toggleAlbumHidden(String name) {
    final index = _albumRecords.indexWhere((e) => _sameName(e.name, name));
    if (index < 0) return;
    if (_albumRecords[index].hidden && !isVaultUnlocked) {
      reportStatus(t('برای بازیابی آلبوم مخفی، ابتدا گاوصندوق را باز کنید.', 'Unlock the hidden-items vault before restoring this album.'));
      return;
    }
    final shouldHide = !_albumRecords[index].hidden;
    _invalidateLibraryCaches();
    _albumRecords[index] = _albumRecords[index].copyWith(hidden: shouldHide);
    if (shouldHide && _sameName(currentItem?.album ?? '', _albumRecords[index].name)) {
      unawaited(closeCurrentMedia());
    }
    notifyListeners();
    unawaited(_saveCollections());
  }

  bool createAlbumGroup(String name) {
    final value = name.trim();
    if (value.isEmpty || _findGroup(value) != null) return false;
    _albumGroupRecords.add(
      AlbumGroupRecord(name: value, createdAt: DateTime.now()),
    );
    notifyListeners();
    unawaited(_saveCollections());
    return true;
  }

  bool renameAlbumGroup(String oldName, String newName) {
    final index = _albumGroupRecords.indexWhere(
      (e) => _sameName(e.name, oldName),
    );
    if (index < 0) return false;
    final currentName = _albumGroupRecords[index].name;
    final nextName = newName.trim();
    if (nextName.isEmpty ||
        (!_sameName(nextName, currentName) && _findGroup(nextName) != null)) {
      return false;
    }
    _albumGroupRecords[index] = _albumGroupRecords[index].copyWith(
      name: nextName,
    );
    for (var i = 0; i < _albumRecords.length; i++) {
      if (_sameName(_albumRecords[i].groupName, currentName)) {
        _invalidateLibraryCaches();
        _albumRecords[i] = _albumRecords[i].copyWith(groupName: nextName);
      }
    }
    notifyListeners();
    unawaited(_saveCollections());
    return true;
  }

  void deleteAlbumGroup(String name) {
    final record = _findGroup(name);
    final currentName = record?.name ?? name.trim();
    if (currentName.isEmpty || currentName.toLowerCase() == 'ungrouped' || currentName == 'بدون گروه') return;
    _albumGroupRecords.removeWhere((e) => _sameName(e.name, currentName));
    for (var i = 0; i < _albumRecords.length; i++) {
      if (_sameName(_albumRecords[i].groupName, currentName)) {
        _invalidateLibraryCaches();
        _albumRecords[i] = _albumRecords[i].copyWith(groupName: '');
      }
    }
    notifyListeners();
    unawaited(_saveCollections());
  }

  void toggleAlbumGroupHidden(String name) {
    final index = _albumGroupRecords.indexWhere(
      (e) => _sameName(e.name, name),
    );
    if (index < 0) return;
    if (_albumGroupRecords[index].hidden && !isVaultUnlocked) {
      reportStatus(t('برای بازیابی گروه مخفی، ابتدا گاوصندوق را باز کنید.', 'Unlock the hidden-items vault before restoring this group.'));
      return;
    }
    final shouldHide = !_albumGroupRecords[index].hidden;
    _albumGroupRecords[index] = _albumGroupRecords[index].copyWith(hidden: shouldHide);
    final activeAlbum = currentItem?.album;
    if (shouldHide && activeAlbum != null &&
        _sameName(groupForAlbum(activeAlbum), _albumGroupRecords[index].name)) {
      unawaited(closeCurrentMedia());
    }
    notifyListeners();
    unawaited(_saveCollections());
  }

  void setAlbumGroup(String albumName, String groupName) {
    final index = _albumRecords.indexWhere(
      (e) => _sameName(e.name, albumName),
    );
    if (index < 0) return;
    final requestedGroup = groupName.trim();
    if (requestedGroup.isEmpty ||
        requestedGroup.toLowerCase() == 'ungrouped' ||
        requestedGroup == 'بدون گروه') {
      _invalidateLibraryCaches();
      _albumRecords[index] = _albumRecords[index].copyWith(groupName: '');
    } else {
      var group = _findGroup(requestedGroup)?.name;
      if (group == null) {
        group = requestedGroup;
        _albumGroupRecords.add(
          AlbumGroupRecord(name: group, createdAt: DateTime.now()),
        );
      }
      _invalidateLibraryCaches();
      _albumRecords[index] = _albumRecords[index].copyWith(groupName: group);
    }
    notifyListeners();
    unawaited(_saveCollections());
  }

  Future<void> updateMediaDetails(
    String id, {
    required String title,
    required String artist,
    required String albumArtist,
    required String album,
    required String genre,
    required String comment,
    required String description,
    int? year,
    int? trackNumber,
  }) async {
    final index = _library.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      reportError(
        t('عنوان رسانه نمی‌تواند خالی باشد.', 'Media title cannot be empty.'),
      );
      return;
    }
    if (year != null && (year < 1000 || year > 9999)) {
      reportError(
        t(
          'سال باید یک عدد چهاررقمی معتبر باشد.',
          'Year must be a valid four-digit number.',
        ),
      );
      return;
    }
    if (trackNumber != null && trackNumber < 1) {
      reportError(
        t('شمارهٔ قطعه باید حداقل ۱ باشد.', 'Track number must be at least 1.'),
      );
      return;
    }
    final previous = _library[index];
    final albumName = album.trim().isEmpty ? previous.album : album.trim();
    _ensureAlbum(albumName);
    final updated = previous.copyWith(
      title: cleanTitle,
      artist: artist.trim(),
      albumArtist: albumArtist.trim(),
      album: albumName,
      genre: genre.trim(),
      comment: comment.trim(),
      description: description.trim(),
      year: year,
      trackNumber: trackNumber,
      clearYear: year == null,
      clearTrackNumber: trackNumber == null,
    );
    _invalidateLibraryCaches();
    _library[index] = updated;
    notifyListeners();
    await _saveCollections();

    // Metadata writes are attempted only for directly addressable local files.
    // SAF assets, Photo Library assets, URLs and web handles are never treated as paths.
    final localPath = _directLocalPath(updated.source);
    if (localPath == null || kIsWeb || updated.assetId != null) {
      reportStatus(
        t(
          'اطلاعات کتابخانه ذخیره شد؛ دسترسی مستقیم برای بازنویسی تگ فایل در این منبع وجود ندارد.',
          'Library metadata saved. This source does not expose a writable local file path.',
        ),
      );
      return;
    }
    try {
      if (!media_meta.MediaMetadata.isSupported(localPath)) {
        reportStatus(
          t(
            'اطلاعات کتابخانه ذخیره شد؛ قالب یا سیستم‌عامل، نوشتن تگ فایل اصلی را پشتیبانی نمی‌کند.',
            'Library metadata saved; this platform or file format does not support writing the original file tags.',
          ),
        );
        return;
      }
      final written = await media_meta.MediaMetadata.write(
        localPath,
        media_meta.Metadata(
          title: cleanTitle,
          artist: artist.trim(),
          albumArtist: albumArtist.trim(),
          album: albumName,
          genre: genre.trim(),
          year: year,
          trackNumber: trackNumber,
          comment: comment.trim(),
        ),
      );
      reportStatus(
        written
            ? t(
                'اطلاعات کتابخانه و تگ‌های قابل‌پشتیبانی فایل به‌روزرسانی شدند.',
                'Library metadata and supported embedded file tags were updated.',
              )
            : t(
                'اطلاعات کتابخانه ذخیره شد؛ نوشتن تگ در این پلتفرم یا قالب ممکن نبود.',
                'Library metadata saved; embedded tag writing is unsupported for this platform or format.',
              ),
      );
    } catch (e) {
      reportStatus(
        t(
          'اطلاعات کتابخانه ذخیره شد، اما نوشتن تگ فایل انجام نشد: $e',
          'Library metadata saved, but writing the file tags failed: $e',
        ),
      );
    }
  }

  String? _directLocalPath(String source) {
    final value = source.trim();
    if (value.isEmpty || value.startsWith('photo-manager://')) return null;
    final uri = Uri.tryParse(value);
    if (uri == null) return value;
    if (uri.scheme.toLowerCase() == 'file') return uri.toFilePath();
    if (uri.scheme.isEmpty || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(value)) {
      return value;
    }
    return null;
  }

  bool canRenameLocal(MediaEntry entry) =>
      !kIsWeb &&
      (supportsFolderScanning || entry.managedByApp) &&
      entry.assetId == null &&
      _directLocalPath(entry.source) != null;

  bool canCopyMoveLocal(MediaEntry entry) =>
      supportsFolderScanning &&
      entry.assetId == null &&
      _directLocalPath(entry.source) != null;

  Future<media_meta.Metadata?> readEmbeddedMetadata(MediaEntry entry) async {
    if (kIsWeb) return null;

    String? path = _directLocalPath(entry.source);
    String? stagedPath;
    try {
      if (entry.assetId != null) {
        try {
          final asset = await pm.AssetEntity.fromId(entry.assetId!);
          final file = await asset?.file;
          path = file?.path ?? path;
        } catch (_) {
          // A revoked media-library permission should not prevent a fallback
          // attempt through an Android content URI that the app can still read.
        }
      }

      final sourceUri = Uri.tryParse(entry.source);
      if ((path == null || path.isEmpty) &&
          sourceUri?.scheme.toLowerCase() == 'content' &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        stagedPath = await _copyAndroidContentUriToCache(
          entry.source,
          maxBytes: _maxScopedPlaybackBytes,
          fileExtension: entry.extension,
        );
        path = stagedPath;
      }

      if (path == null || path.isEmpty) return null;
      return await media_meta.MediaMetadata.read(path, createThumbnail: true);
    } finally {
      if (stagedPath != null && stagedPath.isNotEmpty) {
        try {
          final stagedFile = uio.File(stagedPath);
          if (await stagedFile.exists()) await stagedFile.delete();
        } catch (_) {
          // Keep metadata extraction best-effort; the OS may evict orphaned
          // temporary cache files later if immediate cleanup is unavailable.
        }
      }
    }
  }

  String _browserMimeType(MediaEntry entry) {
    final extension = entry.extension.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    if (entry.kind == MediaKind.video) {
      return switch (extension) {
        'mp4' || 'm4v' => 'video/mp4',
        'webm' => 'video/webm',
        'ogv' || 'ogg' => 'video/ogg',
        'mov' => 'video/quicktime',
        'mkv' => 'video/x-matroska',
        'avi' => 'video/x-msvideo',
        'flv' => 'video/x-flv',
        'wmv' => 'video/x-ms-wmv',
        'mpg' || 'mpeg' => 'video/mpeg',
        '3gp' => 'video/3gpp',
        'm3u8' => 'application/vnd.apple.mpegurl',
        'mpd' => 'application/dash+xml',
        _ => 'application/octet-stream',
      };
    }
    if (entry.kind == MediaKind.audio) {
      return switch (extension) {
        'mp3' => 'audio/mpeg',
        'm4a' || 'm4b' => 'audio/mp4',
        'aac' => 'audio/aac',
        'wav' || 'wave' => 'audio/wav',
        'flac' => 'audio/flac',
        'opus' => 'audio/opus',
        'ogg' || 'oga' => 'audio/ogg',
        'webm' => 'audio/webm',
        'wma' => 'audio/x-ms-wma',
        'mid' || 'midi' => 'audio/midi',
        _ => 'application/octet-stream',
      };
    }
    return 'application/octet-stream';
  }

  Future<String> _resolveBrowserPlaybackSource(MediaEntry entry) async {
    final source = entry.source.trim();
    final uri = Uri.tryParse(source);
    final scheme = uri?.scheme.toLowerCase() ?? '';

    if (source.isEmpty) {
      throw StateError(t('نشانی رسانه خالی است؛ فایل را دوباره از مرورگر انتخاب کنید.', 'The media URL is empty. Re-select the file in this browser.'));
    }
    if (scheme == 'http' || scheme == 'https' || scheme == 'blob' || scheme == 'data') {
      return source;
    }

    // web-media:// records hold the binary in Hive/IndexedDB. Create a fresh
    // object URL for this browser session instead of persisting an expired blob:
    // URL across reloads.
    if (scheme == _webMediaScheme || entry.readBytes != null) {
      final cached = _browserObjectUrls[entry.id];
      if (cached != null && cached.isNotEmpty) return cached;
      final bytes = await readEntryBytes(entry, maxBytes: _maxBrowserMediaBytes);
      if (bytes.isEmpty) {
        throw StateError(t('فایل انتخاب‌شده خالی است.', 'The selected file is empty.'));
      }
      final objectUrl = browser_media.MediaObjectUrlBridge.create(
        bytes,
        _browserMimeType(entry),
      );
      if (objectUrl.trim().isEmpty || !objectUrl.startsWith('blob:')) {
        throw StateError(t('ساخت نشانی موقت رسانه در مرورگر ناموفق بود.', 'The browser could not create a playable media URL.'));
      }
      _browserObjectUrls[entry.id] = objectUrl;
      return objectUrl;
    }

    // A native absolute path (for example C:\\Media\\clip.mp4 or
    // /storage/emulated/0/...) is not a browser URL. Never pass it to the
    // HTMLMediaElement, otherwise Chrome reports MEDIA_ELEMENT_ERROR: Empty src.
    throw UnsupportedError(
      t(
        'مرورگر به مسیر محلی سیستم‌عامل دسترسی مستقیم ندارد؛ فایل را با دکمهٔ افزودن رسانه از همین مرورگر دوباره انتخاب کنید.',
        'A browser cannot read a native filesystem path. Re-select this file with Add media in the same browser.',
      ),
    );
  }

  /// Builds a media source for a secondary compare pane. Each pane receives
  /// its own Player/VideoController and, on Web, its own Blob URL so closing or
  /// switching the primary player cannot invalidate a comparison surface.
  Future<Media> createIndependentPlaybackMedia(
    MediaEntry entry, {
    required String ownerKey,
  }) async {
    final source = entry.source.trim();
    final uri = Uri.tryParse(source);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (source.isEmpty || source == 'about:blank' || source == 'null') {
      throw StateError(t('منبع رسانه معتبر نیست.', 'The media source is invalid.'));
    }

    if (kIsWeb) {
      if ({'http', 'https', 'blob', 'data'}.contains(scheme)) {
        return Media(source);
      }
      if (scheme != _webMediaScheme && entry.readBytes == null) {
        throw UnsupportedError(
          t(
            'برای نمایش چندگانه، فایل محلی را از همین مرورگر وارد کنید.',
            'For multi-view, import the local file from this browser first.',
          ),
        );
      }
      final bytes = await readEntryBytes(
        entry,
        maxBytes: _maxBrowserMediaBytes,
      );
      if (bytes.isEmpty) {
        throw StateError(t('فایل خالی است.', 'The file is empty.'));
      }
      final objectUrl = browser_media.MediaObjectUrlBridge.create(
        bytes,
        _browserMimeType(entry),
      );
      if (!objectUrl.startsWith('blob:')) {
        throw StateError(
          t('ساخت منبع مستقل مرورگر ناموفق بود.', 'Could not create an isolated browser media source.'),
        );
      }
      final previous = _independentBrowserObjectUrls.remove(ownerKey);
      if (previous != null) browser_media.MediaObjectUrlBridge.revoke(previous);
      _independentBrowserObjectUrls[ownerKey] = objectUrl;
      return Media(objectUrl);
    }

    if (entry.assetId != null) {
      final asset = await pm.AssetEntity.fromId(entry.assetId!);
      final file = await asset?.file;
      if (file == null) {
        throw StateError(t('رسانهٔ سیستم دیگر در دسترس نیست.', 'The system media asset is no longer available.'));
      }
      return Media(file.path);
    }

    if (scheme == 'content') {
      if (entry.sizeBytes > _maxScopedPlaybackBytes) {
        throw UnsupportedError(
          t(
            'نمایش هم‌زمان فایل‌های content بیش از ۴۸ مگابایت پشتیبانی نمی‌شود.',
            'Side-by-side preview of content:// files larger than 48 MiB is not supported.',
          ),
        );
      }
      final bytes = await readEntryBytes(
        entry,
        maxBytes: _maxScopedPlaybackBytes,
      );
      if (bytes.isEmpty) throw StateError('The selected media file is empty.');
      return Media.memory(
        bytes,
        type: entry.extension.isEmpty ? null : entry.extension,
      );
    }

    return Media(source);
  }

  void releaseIndependentPlaybackSource(String ownerKey) {
    final objectUrl = _independentBrowserObjectUrls.remove(ownerKey);
    if (objectUrl != null) browser_media.MediaObjectUrlBridge.revoke(objectUrl);
  }

  Future<void> _releaseBrowserObjectUrl(String? entryId) async {
    if (!kIsWeb || entryId == null) return;
    final objectUrl = _browserObjectUrls.remove(entryId);
    if (objectUrl != null) browser_media.MediaObjectUrlBridge.revoke(objectUrl);
  }

  Future<void> _deleteBrowserMediaBytes(MediaEntry entry) async {
    if (!kIsWeb) return;
    final scheme = Uri.tryParse(entry.source.trim())?.scheme.toLowerCase() ?? '';
    if (scheme != _webMediaScheme) return;
    await _collectionBox.delete('web.media.${entry.id}');
    await _releaseBrowserObjectUrl(entry.id);
  }

  Future<void> _pruneOrphanedBrowserMedia() async {
    if (!kIsWeb) return;
    final referencedIds = <String>{
      for (final entry in [..._library, ..._trash])
        if ((Uri.tryParse(entry.source.trim())?.scheme.toLowerCase() ?? '') == _webMediaScheme)
          entry.id,
    };
    final orphanedKeys = _collectionBox.keys
        .whereType<String>()
        .where((key) => key.startsWith('web.media.'))
        .where((key) => !referencedIds.contains(key.substring('web.media.'.length)))
        .toList(growable: false);
    for (final key in orphanedKeys) {
      await _collectionBox.delete(key);
    }
  }

  void cacheGeneratedPreview(
    MediaEntry expectedEntry,
    Uint8List? thumbnail,
    Uint8List? preview,
  ) {
    if ((thumbnail == null || thumbnail.isEmpty) &&
        (preview == null || preview.isEmpty)) {
      return;
    }
    final index = _library.indexWhere((entry) => entry.id == expectedEntry.id);
    if (index < 0) return;
    final current = _library[index];
    // An asynchronous preview from an earlier file revision must never be
    // attached to a replacement item that happens to keep the same stable ID.
    if (current.source != expectedEntry.source ||
        current.assetId != expectedEntry.assetId ||
        current.sizeBytes != expectedEntry.sizeBytes ||
        current.sourceModifiedAt != expectedEntry.sourceModifiedAt) {
      return;
    }
    final hasThumbnail = current.thumbnailBytes?.isNotEmpty ?? false;
    final hasPreview = current.previewBytes?.isNotEmpty ?? false;
    final hasIncomingThumbnail = thumbnail?.isNotEmpty ?? false;
    final hasIncomingPreview = preview?.isNotEmpty ?? false;
    if ((!hasIncomingThumbnail || hasThumbnail) && (!hasIncomingPreview || hasPreview)) return;
    final updated = current.copyWith(
      thumbnailBytes: hasIncomingThumbnail ? thumbnail : current.thumbnailBytes,
      previewBytes: hasIncomingPreview ? preview : current.previewBytes,
    );
    _library[index] = updated;

    // Preview bytes do not participate in sort/group keys. Keep the existing
    // projections warm rather than invalidating and re-sorting thousands of
    // records for every visible thumbnail that completes.
    final sorted = _sortedLibraryCache;
    if (sorted != null) {
      final sortedIndex = sorted.indexWhere((entry) => entry.id == expectedEntry.id);
      if (sortedIndex >= 0) sorted[sortedIndex] = updated;
    }
    final albums = _albumsCache;
    if (albums != null) {
      final albumItems = albums[current.album];
      if (albumItems != null) {
        final albumIndex = albumItems.indexWhere((entry) => entry.id == expectedEntry.id);
        if (albumIndex >= 0) {
          final replacement = List<MediaEntry>.of(albumItems);
          replacement[albumIndex] = updated;
          albums[current.album] = List<MediaEntry>.unmodifiable(replacement);
        }
      }
    }
    _schedulePreviewCacheFlush();
  }

  void _schedulePreviewCacheFlush() {
    _previewChangesPending = true;
    _previewNotifyTimer?.cancel();
    _previewNotifyTimer = Timer(_previewNotifyDebounce, () {
      if (!_controllerDisposed) notifyListeners();
    });
    _previewSaveTimer?.cancel();
    _previewSaveTimer = Timer(_previewSaveDebounce, () {
      unawaited(_flushPreviewCache());
    });
  }

  Future<void> _flushPreviewCache() async {
    _previewSaveTimer?.cancel();
    _previewSaveTimer = null;
    _previewNotifyTimer?.cancel();
    _previewNotifyTimer = null;
    if (!_previewChangesPending) return;
    _previewChangesPending = false;
    await _saveCollections();
  }

  Future<Uint8List> readEntryBytes(
    MediaEntry entry, {
    int maxBytes = 256 * 1024 * 1024,
  }) async {
    final sizeBytes = entry.sizeBytes;
    if (sizeBytes > maxBytes && sizeBytes > 0) {
      throw UnsupportedError(
        t(
          'حجم فایل از حد مجاز این عملیات بیشتر است.',
          "The file exceeds this operation's memory limit.",
        ),
      );
    }
    final entryUri = Uri.tryParse(entry.source.trim());
    final entryScheme = entryUri?.scheme.toLowerCase() ?? '';
    if (kIsWeb && entryScheme == _webMediaScheme) {
      final stored = _collectionBox.get('web.media.${entry.id}');
      final Uint8List? storedBytes = stored is Uint8List
          ? stored
          : stored is List<int>
              ? Uint8List.fromList(stored)
              : null;
      if (storedBytes == null || storedBytes.isEmpty) {
        throw StateError(
          t(
            'دادهٔ ذخیره‌شدهٔ این رسانه در مرورگر پیدا نشد؛ فایل را دوباره از همین مرورگر انتخاب کنید.',
            'This media is no longer present in browser storage. Re-import the file from this browser.',
          ),
        );
      }
      if (storedBytes.length > maxBytes) {
        throw UnsupportedError(
          t('حجم رسانه از سقف خواندن حافظه بیشتر است.', 'The media exceeds the in-memory read limit.'),
        );
      }
      return storedBytes;
    }
    if (entry.readBytes != null) {
      final data = await entry.readBytes!();
      if (data.length > maxBytes) {
        throw UnsupportedError(
          t(
            'حجم فایل از حد مجاز حافظه بیشتر است.',
            'File exceeds the in-memory limit.',
          ),
        );
      }
      return data;
    }
    if (entry.assetId != null) {
      final asset = await pm.AssetEntity.fromId(entry.assetId!);
      final file = await asset?.file;
      if (file == null) {
        throw StateError(
          t(
            'رسانه در کتابخانهٔ سیستم دیگر در دسترس نیست.',
            'The system media asset is no longer available.',
          ),
        );
      }
      final source = uio.File(file.path);
      final length = await source.length();
      if (length > maxBytes) {
        throw UnsupportedError(
          t(
            'فایل اصلی برای خواندن کامل بیش از حد بزرگ است.',
            'The original file is too large to read into memory.',
          ),
        );
      }
      return source.readAsBytes();
    }
    final uri = Uri.tryParse(entry.source.trim());
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (kIsWeb || scheme == 'http' || scheme == 'https') {
      throw UnsupportedError(
        t(
          'خواندن فایل اصلی از این منبع در دسترس نیست.',
          'The original bytes are unavailable from this source.',
        ),
      );
    }
    if (scheme == 'content') {
      return _readAndroidContentUriBytes(entry.source, maxBytes: maxBytes);
    }
    final sourcePath = uri?.scheme.toLowerCase() == 'file'
        ? uri!.toFilePath()
        : entry.source;
    final source = uio.File(sourcePath);
    final length = await source.length();
    if (length > maxBytes) {
      throw UnsupportedError(
        t(
          'فایل اصلی برای خواندن کامل بیش از حد بزرگ است.',
          'The original file is too large to read into memory.',
        ),
      );
    }
    return source.readAsBytes();
  }

  bool get supportsSystemMediaLibrary =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// A cheap MediaStore/PhotoKit fingerprint. The all-assets path exposes its
  /// count and latest modification date without paging through every asset or
  /// asking for every title/thumbnail. A null result means the platform did not
  /// provide a trustworthy modification timestamp, so the bounded fallback
  /// query below is used instead of incorrectly skipping the scan.
  Future<String?> _readDeviceLibraryFingerprint() async {
    try {
      final paths = await pm.PhotoManager.getAssetPathList(
        hasAll: true,
        onlyAll: true,
        type: pm.RequestType.all,
      );
      pm.AssetPathEntity? allPath;
      for (final path in paths) {
        if (path.isAll) {
          allPath = path;
          break;
        }
      }
      if (allPath == null) return null;
      final count = await allPath.assetCountAsync;
      final modifiedAt = allPath.lastModified;
      if (count == 0) return 'empty:0';
      if (modifiedAt == null) return null;
      return '$count:${modifiedAt.microsecondsSinceEpoch}';
    } catch (error) {
      debugPrint('AmitarGalleryPlayer device fingerprint unavailable: $error');
      return null;
    }
  }

  void _queueDeviceLibraryChangeCheck() {
    if (_controllerDisposed || !supportsSystemMediaLibrary) return;
    _deviceLibraryChangePending = true;
    _deviceLibraryChangeDebounce?.cancel();
    _deviceLibraryChangeDebounce = Timer(
      const Duration(milliseconds: 900),
      _drainDeviceLibraryChangeCheck,
    );
  }

  void _drainDeviceLibraryChangeCheck() {
    if (_controllerDisposed || !isAppUnlocked || !autoScanOnStartup) return;
    // Do not lose notifications that arrive while the first scan or a folder
    // reconciliation is active. The pending bit is drained from the current
    // operation's finally block after its state has been committed.
    if (_libraryScanActive) {
      _deviceLibraryChangePending = true;
      return;
    }
    if (!_deviceLibraryChangePending) return;
    _deviceLibraryChangePending = false;
    unawaited(scanDeviceLibrary(automatic: true, forceIncremental: true));
  }

  void _schedulePendingDeviceLibraryChange() {
    if (!_deviceLibraryChangePending || _controllerDisposed ||
        !isAppUnlocked || !autoScanOnStartup) {
      return;
    }
    _deviceLibraryChangeDebounce?.cancel();
    _deviceLibraryChangeDebounce = Timer(
      const Duration(milliseconds: 650),
      _drainDeviceLibraryChangeCheck,
    );
  }

  void _startDeviceLibraryChangeNotifications() {
    if (!supportsSystemMediaLibrary || _deviceLibraryNotificationsStarted) return;
    void onDeviceLibraryChange(MethodCall call) {
      _queueDeviceLibraryChangeCheck();
    }
    _deviceLibraryChangeCallback = onDeviceLibraryChange;
    pm.PhotoManager.addChangeCallback(onDeviceLibraryChange);
    _deviceLibraryNotificationsStarted = true;
    unawaited(() async {
      try {
        await pm.PhotoManager.startChangeNotify();
      } catch (error) {
        debugPrint('AmitarGalleryPlayer could not start media change notifications: $error');
      }
    }());
  }

  Future<void> scanDeviceLibrary({bool automatic = false, bool forceIncremental = false}) async {
    if (!supportsSystemMediaLibrary) {
      if (!automatic) {
        reportStatus(t(
          'اسکن مستقیم کتابخانهٔ سیستم در این پلتفرم ارائه نشده است؛ از انتخاب فایل یا پوشه استفاده کنید.',
          'Direct system-library scanning is unavailable on this platform. Use the system file or folder picker.',
        ));
      }
      return;
    }
    if (_controllerDisposed || !isAppUnlocked) return;
    if (!automatic && isBusy) return;
    // Permission state is owned by the operating system. Never let a stale
    // preference permanently suppress discovery after the user changes access
    // in Settings (notably Android 14 partial-photo selection).
    // Re-check after the async preference lookup. This is the actual lock
    // acquisition point, so notification/manual scans cannot overlap.
    if (_controllerDisposed || !isAppUnlocked || _libraryScanActive) {
      if (forceIncremental && !_controllerDisposed) {
        _deviceLibraryChangePending = true;
        _schedulePendingDeviceLibraryChange();
      }
      return;
    }

    _libraryScanActive = true;
    if (forceIncremental) _deviceLibraryChangePending = false;
    isBackgroundIndexing = automatic;
    if (automatic) notifyListeners();
    if (!automatic) {
      isBusy = true;
      statusMessage = t(
        'در حال بررسی تغییرات کتابخانهٔ رسانهٔ دستگاه…',
        'Checking the device media library for changes…',
      );
      lastError = null;
      notifyListeners();
    }

    var examined = 0;
    var added = 0;
    var updated = 0;
    var skipped = 0;
    try {
      const permissionOptions = pm.PermissionRequestOption(
        androidPermission: pm.AndroidPermission(
          type: pm.RequestType.all,
          mediaLocation: false,
        ),
      );
      final currentPermission = await pm.PhotoManager.getPermissionState(
        requestOption: permissionOptions,
      );
      // Do not repeatedly show a denial dialog on every process start. Ask on
      // first use (notDetermined) and when the user explicitly starts a scan;
      // on resume, re-read the OS state and reconcile when access is restored.
      final permission = currentPermission.hasAccess ||
              (automatic && currentPermission != pm.PermissionState.notDetermined)
          ? currentPermission
          : await pm.PhotoManager.requestPermissionExtend(
              requestOption: permissionOptions,
            );
      if (!permission.hasAccess) {
        await _prefs.setBool('agp.deviceScanPermissionDenied', true);
        if (!automatic) {
          throw StateError(t(
            'اجازهٔ دسترسی به کتابخانهٔ رسانه داده نشد. از تنظیمات سیستم، دسترسی عکس‌ها، ویدیوها و صوت را مجاز کنید.',
            'Media-library permission was not granted. Allow Photos, Videos and Audio access in system settings.',
          ));
        }
        return;
      }
      await _prefs.setBool('agp.deviceScanPermissionDenied', false);
      _startDeviceLibraryChangeNotifications();

      const fingerprintKey = 'agp.deviceLibraryFingerprint';
      final previousFingerprint = await _prefs.getString(fingerprintKey);
      final currentFingerprint = await _readDeviceLibraryFingerprint();
      var audioBackfillComplete =
          await _prefs.getBool('agp.deviceAudioBackfillComplete') ?? false;
      // Older iOS/macOS Photos libraries have no separate Music backfill path.
      // Mark that migration step complete once so the fingerprint fast path can
      // be used on their next launch instead of repeatedly querying the library.
      if (defaultTargetPlatform != TargetPlatform.android && !audioBackfillComplete) {
        await _prefs.setBool('agp.deviceAudioBackfillComplete', true);
        audioBackfillComplete = true;
      }
      // When the OS reports the same all-assets count and modification stamp,
      // skip paging entirely on ordinary startup. A PhotoManager change event
      // bypasses this shortcut exactly once and runs the bounded incremental
      // create/update query; existing IDs are still checked before title/bytes.
      final hasLimitedLibraryAccess = permission == pm.PermissionState.limited;
      if (automatic &&
          !forceIncremental &&
          !hasLimitedLibraryAccess &&
          currentFingerprint != null &&
          previousFingerprint == currentFingerprint &&
          audioBackfillComplete) {
        await _recordScanSummary(
          checked: 0,
          added: 0,
          updated: 0,
          skipped: 0,
          source: 'device',
          fingerprintMatched: true,
        );
        return;
      }

      String? assetIdFor(MediaEntry entry) {
        final direct = entry.assetId?.trim();
        if (direct != null && direct.isNotEmpty) return direct;
        const prefix = 'photo-manager://';
        if (entry.source.startsWith(prefix)) {
          final legacyId = entry.source.substring(prefix.length).trim();
          return legacyId.isEmpty ? null : legacyId;
        }
        return null;
      }

      final existingByAssetId = <String, int>{};
      for (var index = 0; index < _library.length; index++) {
        final id = assetIdFor(_library[index]);
        if (id != null) existingByAssetId.putIfAbsent(id, () => index);
      }
      final trashedAssetIds = <String>{
        for (final entry in _trash)
          if (assetIdFor(entry) != null) assetIdFor(entry)!,
      };

      const watermarkKey = 'agp.deviceScanWatermark';
      const initialNextPageKey = 'agp.deviceInitialScanNextPage';
      const audioBackfillKey = 'agp.deviceAudioBackfillComplete';
      const audioNextPageKey = 'agp.deviceAudioBackfillNextPage';
      var lastCompletedScan = DateTime.tryParse(
        (await _prefs.getString(watermarkKey) ?? '').trim(),
      );
      final savedInitialScanPage = await _prefs.getInt(initialNextPageKey) ?? 0;

      // Upgrade existing libraries without forcing a complete re-index of
      // thousands of already-imported images/videos. The newest known source
      // fingerprint becomes the baseline; Android receives one audio-only
      // reconciliation pass to backfill music that older builds could miss.
      if (lastCompletedScan == null &&
          savedInitialScanPage == 0 &&
          existingByAssetId.isNotEmpty) {
        DateTime? latestKnownSource;
        for (final entry in _library) {
          if (assetIdFor(entry) == null) continue;
          final timestamp = entry.sourceModifiedAt ?? entry.addedAt;
          if (latestKnownSource == null || timestamp.isAfter(latestKnownSource)) {
            latestKnownSource = timestamp;
          }
        }
        if (latestKnownSource != null) {
          lastCompletedScan = latestKnownSource;
          await _prefs.setString(watermarkKey, latestKnownSource.toIso8601String());
        }
      }

      final now = DateTime.now();
      // A five-minute overlap covers coarse filesystem/media timestamps while
      // avoiding the former 36-hour window that re-visited thousands of old
      // items on every launch. Stable IDs are still checked before metadata.
      final overlapStart = (lastCompletedScan ?? now.subtract(const Duration(minutes: 5)))
          .subtract(const Duration(minutes: 2));
      final isInitialIndex = lastCompletedScan == null;
      final queries = <({
        pm.RequestType type,
        pm.FilterOptionGroup? filter,
        String? checkpointKey,
        bool initial,
        bool audioBackfill,
      })>[];

      if (isInitialIndex || hasLimitedLibraryAccess) {
        queries.add((
          type: pm.RequestType.all,
          filter: null,
          checkpointKey: isInitialIndex ? initialNextPageKey : null,
          initial: isInitialIndex,
          audioBackfill: false,
        ));
      } else {
        queries.add((
          type: pm.RequestType.all,
          filter: pm.FilterOptionGroup(
            createTimeCond: pm.DateTimeCond(min: overlapStart, max: now),
          ),
          checkpointKey: null,
          initial: false,
          audioBackfill: false,
        ));
        queries.add((
          type: pm.RequestType.all,
          filter: pm.FilterOptionGroup(
            updateTimeCond: pm.DateTimeCond(min: overlapStart, max: now),
          ),
          checkpointKey: null,
          initial: false,
          audioBackfill: false,
        ));
        final audioBackfillComplete =
            await _prefs.getBool(audioBackfillKey) ?? false;
        if (defaultTargetPlatform == TargetPlatform.android && !audioBackfillComplete) {
          queries.add((
            type: pm.RequestType.audio,
            filter: null,
            checkpointKey: audioNextPageKey,
            initial: false,
            audioBackfill: true,
          ));
        }
      }

      const pageSize = 60;
      const checkpointEveryPages = 2;
      final processedAssetIds = <String>{};
      var collectionsSavedInBatch = false;
      // Indexing is metadata-only. Do not ask PhotoManager for thumbnails
      // here: a first-run scan can contain thousands of assets, and generating
      // previews during a global library reconciliation delays first paint and
      // competes with foreground playback. The active page requests previews
      // lazily through _Thumbnail when a card is actually built.

      for (final query in queries) {
        await _ThumbnailWorkQueue.waitUntilLowPriorityWindow();
        if (_controllerDisposed || !isAppUnlocked) return;
        final total = await pm.PhotoManager.getAssetCount(
          type: query.type,
          filterOption: query.filter,
        );
        final pages = (total / pageSize).ceil();
        var queryProcessed = 0;
        final storedPage = query.checkpointKey == null
            ? 0
            : (query.initial
                    ? savedInitialScanPage
                    : (await _prefs.getInt(query.checkpointKey!) ?? 0))
                .clamp(0, pages)
                .toInt();
        for (var page = storedPage; page < pages; page++) {
          await _ThumbnailWorkQueue.waitUntilLowPriorityWindow();
          if (_controllerDisposed || !isAppUnlocked) return;
          final assets = await pm.PhotoManager.getAssetListPaged(
            page: page,
            pageCount: pageSize,
            type: query.type,
            filterOption: query.filter,
          );
          if (assets.isEmpty) break;
          for (final asset in assets) {
            // Metadata-only scan: yield every 16 assets. Preview decoders are
            // separate and video playback pauses the queue immediately.
            if (queryProcessed % 16 == 0) {
              await _ThumbnailWorkQueue.waitUntilLowPriorityWindow();
              if (_controllerDisposed || !isAppUnlocked) return;
            }
            if (!processedAssetIds.add(asset.id)) continue;
            examined++;
            queryProcessed++;
            if (!automatic && queryProcessed % 30 == 0) {
              final queryLabel = switch (query.type) {
                pm.RequestType.audio => t('صوت', 'audio'),
                pm.RequestType.video => t('ویدیو', 'video'),
                pm.RequestType.image => t('تصویر', 'image'),
                _ => t('رسانه', 'media'),
              };
              statusMessage = t(
                'بررسی $queryLabel: $queryProcessed از $total',
                'Checking $queryLabel: $queryProcessed of $total',
              );
              notifyListeners();
              await Future<void>.delayed(const Duration(milliseconds: 1));
              if (_controllerDisposed || !isAppUnlocked) return;
            }
            if (asset.isTrashed || trashedAssetIds.contains(asset.id)) {
              skipped++;
              continue;
            }

            try {
              final relative = (asset.relativePath ?? '')
                  .replaceAll('\\', '/')
                  .trim()
                  .replaceAll(RegExp(r'^/+|/+$'), '');
              final pieces = relative
                  .split('/')
                  .where((value) => value.trim().isNotEmpty)
                  .toList(growable: false);
              final albumPath = pieces.join('/');
              final album = pieces.isNotEmpty
                  ? pieces.last
                  : t('کتابخانهٔ دستگاه', 'Device library');
              final modifiedAt = asset.modifiedDateTime;
              final existingIndex = existingByAssetId[asset.id];
              final typedKind = switch (asset.type) {
                pm.AssetType.image => MediaKind.image,
                pm.AssetType.video => MediaKind.video,
                pm.AssetType.audio => MediaKind.audio,
                _ => MediaKind.unknown,
              };
              if (existingIndex != null && typedKind != MediaKind.unknown) {
                final existing = _library[existingIndex];
                final oldModifiedAt = existing.sourceModifiedAt ?? existing.addedAt;
                final unchanged = existing.sourceModifiedAt != null &&
                    oldModifiedAt.isAtSameMomentAs(modifiedAt) &&
                    existing.favorite == asset.isFavorite &&
                    existing.kind == typedKind &&
                    _sameName(existing.album, album) &&
                    (existing.albumPath ?? '') == albumPath;
                if (unchanged) {
                  skipped++;
                  continue;
                }
              }

              // Only new or changed IDs pay the asynchronous title lookup cost.
              final name = (await asset.titleAsync).trim();
              final titleExtension = p.extension(name)
                  .replaceFirst('.', '')
                  .toLowerCase();
              final mimeType = (asset.mimeType ?? '').trim().toLowerCase();
              final ext = titleExtension.isNotEmpty
                  ? titleExtension
                  : switch (mimeType) {
                      'audio/mpeg' => 'mp3',
                      'audio/mp4' => 'm4a',
                      'audio/aac' => 'aac',
                      'audio/flac' => 'flac',
                      'audio/wav' || 'audio/x-wav' => 'wav',
                      'audio/ogg' => 'ogg',
                      'audio/opus' => 'opus',
                      'audio/webm' => 'webm',
                      'video/mp4' => 'mp4',
                      'video/quicktime' => 'mov',
                      'video/webm' => 'webm',
                      'image/jpeg' => 'jpg',
                      'image/png' => 'png',
                      'image/webp' => 'webp',
                      _ => '',
                    };
              final kind = switch (asset.type) {
                pm.AssetType.image => MediaKind.image,
                pm.AssetType.video => MediaKind.video,
                pm.AssetType.audio => MediaKind.audio,
                _ => classifyMediaExtension(ext),
              };
              if (kind == MediaKind.unknown) {
                skipped++;
                continue;
              }

              if (existingIndex != null) {
                final existing = _library[existingIndex];
                final oldModifiedAt = existing.sourceModifiedAt ?? existing.addedAt;
                final mediaChanged = !oldModifiedAt.isAtSameMomentAs(modifiedAt) ||
                    existing.title != name ||
                    existing.extension != ext ||
                    existing.kind != kind ||
                    !_sameName(existing.album, album) ||
                    (existing.albumPath ?? '') != albumPath;
                final metadataChanged = mediaChanged ||
                    existing.favorite != asset.isFavorite ||
                    existing.sourceModifiedAt == null;
                if (!metadataChanged) {
                  skipped++;
                  continue;
                }
                if (!mediaChanged) {
                  _invalidateLibraryCaches();
                  _library[existingIndex] = existing.copyWith(
                    sourceModifiedAt: modifiedAt,
                    favorite: asset.isFavorite,
                    assetId: asset.id,
                    albumPath: albumPath.isEmpty ? null : albumPath,
                  );
                  updated++;
                  continue;
                }
                const Uint8List? thumbnail = null;
                _ensureAlbum(album, sourcePath: albumPath.isEmpty ? null : albumPath);
                _invalidateLibraryCaches();
                _library[existingIndex] = existing.copyWith(
                  title: name.isEmpty ? existing.title : name,
                  extension: ext,
                  album: album,
                  albumPath: albumPath.isEmpty ? null : albumPath,
                  kind: kind,
                  sourceModifiedAt: modifiedAt,
                  favorite: asset.isFavorite,
                  assetId: asset.id,
                  clearThumbnailBytes: true,
                  thumbnailBytes: thumbnail,
                  clearPreviewBytes: true,
                );
                updated++;
                continue;
              }

              const Uint8List? thumbnail = null;
              _ensureAlbum(album, sourcePath: albumPath.isEmpty ? null : albumPath);
              _invalidateLibraryCaches();
              _library.add(
                MediaEntry(
                  id: 'system:${asset.id}',
                  source: 'photo-manager://${asset.id}',
                  assetId: asset.id,
                  title: name.isEmpty ? 'Untitled' : name,
                  extension: ext,
                  album: album,
                  albumPath: albumPath.isEmpty ? null : albumPath,
                  kind: kind,
                  sizeBytes: 0,
                  addedAt: asset.createDateTime,
                  sourceModifiedAt: modifiedAt,
                  favorite: asset.isFavorite,
                  thumbnailBytes: thumbnail,
                ),
              );
              existingByAssetId[asset.id] = _library.length - 1;
              _enqueueIfPlayable(_library.last);
              added++;
            } catch (_) {
              skipped++;
            }
          }

          // A first run can index thousands of assets. Persist a bounded batch
          // and its next page so a process exit resumes from this point instead
          // of starting over. Collection data is committed before the cursor.
          final nextPage = page + 1;
          final isCheckpointPage = nextPage % checkpointEveryPages == 0 || nextPage == pages;
          if (query.checkpointKey != null && isCheckpointPage) {
            await _saveCollections(rethrowOnFailure: true);
            collectionsSavedInBatch = true;
            await _prefs.setInt(query.checkpointKey!, nextPage);
          }
        }
        if (query.audioBackfill) {
          await _prefs.setBool(audioBackfillKey, true);
          await _prefs.remove(audioNextPageKey);
        }
        if (query.initial) {
          await _prefs.setString(watermarkKey, now.toIso8601String());
          await _prefs.remove(initialNextPageKey);
          await _prefs.setBool(audioBackfillKey, true);
        }
      }

      if ((added > 0 || updated > 0) && !collectionsSavedInBatch) {
        await _saveCollections(rethrowOnFailure: true);
      }
      await _prefs.setString(watermarkKey, now.toIso8601String());
      if (currentFingerprint != null) {
        await _prefs.setString(fingerprintKey, currentFingerprint);
      }
      await _recordScanSummary(
        checked: examined,
        added: added,
        updated: updated,
        skipped: skipped,
        source: 'device',
      );
      // Automatic startup checks are deliberately silent. Existing items are
      // filtered by creation/update timestamps and stable asset IDs; only real
      // additions or metadata changes are persisted. A manual scan reports its
      // result explicitly to the user.
      if (!automatic) {
        reportStatus(t(
          'بررسی کتابخانه تمام شد؛ $added رسانهٔ جدید افزوده، $updated مورد به‌روزرسانی و $skipped مورد بدون تغییر یا غیرقابل‌خواندن رد شد.',
          'Library check complete: $added new media item(s) added, $updated updated, and $skipped unchanged or unreadable item(s) skipped.',
        ));
      }
    } catch (error) {
      if (automatic) {
        debugPrint('AmitarGalleryPlayer background device-library check failed: $error');
      } else {
        reportError('${t('اسکن کتابخانهٔ سیستم ناموفق بود', 'Device library scan failed')}: $error');
      }
    } finally {
      _libraryScanActive = false;
      isBackgroundIndexing = false;
      if (!automatic) isBusy = false;
      // Always publish the final idle state. On an unchanged fingerprint the
      // scan summary is persisted before this finally block, so without this
      // notification the gallery could keep displaying its background spinner.
      if (!_controllerDisposed) notifyListeners();
      _schedulePendingDeviceLibraryChange();
    }
  }

  /// Desktop folder access is always user-granted through the operating-system
  /// picker. The app stores only the selected root paths and rechecks access on
  /// every startup; a removed drive or revoked sandbox grant is never bypassed.
  bool get supportsFolderScanning =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  String _scanRootKey(String root) {
    final normalized = p.normalize(root);
    return defaultTargetPlatform == TargetPlatform.windows
        ? normalized.toLowerCase()
        : normalized;
  }

  void _ensureFolderWatchers() {
    if (!supportsFolderScanning || _controllerDisposed) return;
    for (final root in List<String>.of(_scanRoots)) {
      final key = _scanRootKey(root);
      if (defaultTargetPlatform == TargetPlatform.linux) {
        // Subscribe to the root now. Descendant watchers are registered during
        // the same metadata reconciliation that already visits those folders.
        _watchLinuxDirectory(root, key, root);
        continue;
      }
      if (_folderWatchers.containsKey(key)) continue;
      try {
        final subscription = uio.Directory(root).watch(recursive: true).listen(
          (dynamic event) {
            final rawPath = (event.path as String?)?.trim() ?? '';
            if (rawPath.isEmpty) return;
            final fullPath = p.isAbsolute(rawPath) ? rawPath : p.join(root, rawPath);
            _queueFolderWatchChange(root, p.normalize(fullPath));
          },
          onError: (Object error, StackTrace stack) {
            debugPrint('AmitarGalleryPlayer folder watcher stopped for $root: $error');
            _folderWatchers.remove(key);
          },
          cancelOnError: false,
        );
        _folderWatchers[key] = subscription;
      } catch (error) {
        debugPrint('AmitarGalleryPlayer could not watch selected folder $root: $error');
      }
    }
  }

  void _watchLinuxDirectory(String root, String rootKey, String directoryPath) {
    if (_controllerDisposed || !_scanRoots.any(
      (savedRoot) => _scanRootKey(savedRoot) == rootKey,
    )) {
      return;
    }
    final normalizedDirectory = p.normalize(directoryPath);
    final directoryKey = _scanRootKey(normalizedDirectory);
    final subscriptions = _linuxDirectoryWatchers.putIfAbsent(
      rootKey,
      () => <String, StreamSubscription<dynamic>>{},
    );
    if (subscriptions.containsKey(directoryKey)) return;
    try {
      final subscription = uio.Directory(normalizedDirectory).watch(recursive: false).listen(
        (dynamic event) {
          final rawPath = (event.path as String?)?.trim() ?? '';
          if (rawPath.isEmpty) return;
          final fullPath = p.isAbsolute(rawPath)
              ? rawPath
              : p.join(normalizedDirectory, rawPath);
          _queueFolderWatchChange(root, p.normalize(fullPath));
        },
        onError: (Object error, StackTrace stack) {
          debugPrint('AmitarGalleryPlayer Linux directory watcher stopped for $normalizedDirectory: $error');
          subscriptions.remove(directoryKey);
        },
        cancelOnError: false,
      );
      subscriptions[directoryKey] = subscription;
    } catch (error) {
      debugPrint('AmitarGalleryPlayer could not watch Linux directory $normalizedDirectory: $error');
    }
  }

  Future<void> _removeLinuxDirectoryWatchersUnder(
    String rootKey,
    String removedPath,
  ) async {
    final subscriptions = _linuxDirectoryWatchers[rootKey];
    if (subscriptions == null) return;
    final removedKey = _scanRootKey(removedPath);
    final prefix = removedKey.endsWith('/') ? removedKey : '$removedKey/';
    final staleKeys = subscriptions.keys
        .where((key) => key == removedKey || key.startsWith(prefix))
        .toList(growable: false);
    for (final key in staleKeys) {
      try {
        await subscriptions.remove(key)?.cancel();
      } catch (_) {
        // Continue releasing the remaining stale directory watchers.
      }
    }
    if (subscriptions.isEmpty) _linuxDirectoryWatchers.remove(rootKey);
  }

  Future<void> _pruneLinuxDirectoryWatchers(
    String rootKey,
    Set<String> seenDirectoryKeys,
  ) async {
    final subscriptions = _linuxDirectoryWatchers[rootKey];
    if (subscriptions == null) return;
    final staleKeys = subscriptions.keys
        .where((key) => !seenDirectoryKeys.contains(key))
        .toList(growable: false);
    for (final key in staleKeys) {
      try {
        await subscriptions.remove(key)?.cancel();
      } catch (_) {
        // Continue releasing stale watcher resources.
      }
    }
    if (subscriptions.isEmpty) _linuxDirectoryWatchers.remove(rootKey);
  }

  void _queueFolderWatchChange(String root, String changedPath) {
    if (_controllerDisposed || !isAppUnlocked || !autoScanOnStartup) return;
    final key = _scanRootKey(root);
    _pendingFolderWatchPaths.putIfAbsent(key, () => <String>{}).add(changedPath);
    _folderWatchTimers[key]?.cancel();
    _folderWatchTimers[key] = Timer(const Duration(milliseconds: 850), () {
      unawaited(_drainFolderWatchChanges(root, key));
    });
  }

  Future<void> _drainFolderWatchChanges(String root, String key) async {
    if (_controllerDisposed || !isAppUnlocked) return;
    if (_libraryScanActive) {
      _folderWatchTimers[key] = Timer(const Duration(milliseconds: 700), () {
        unawaited(_drainFolderWatchChanges(root, key));
      });
      return;
    }
    final paths = _pendingFolderWatchPaths.remove(key)?.toList(growable: false) ?? const <String>[];
    _folderWatchTimers.remove(key)?.cancel();
    if (paths.isNotEmpty && !_controllerDisposed && isAppUnlocked) {
      // Coalesce a burst of file events into one reconciliation transaction.
      // This avoids rebuilding the in-memory path index and writing Hive once
      // per file when a camera folder or export directory receives many files.
      await _scanFolderPath(root, automatic: true, changedPaths: paths);
    }
  }

  List<String> _normalizeScanRoots(Iterable<String> values) {
    final result = <String>[];
    final seen = <String>{};
    for (final raw in values) {
      final value = raw.trim();
      if (value.isEmpty) continue;
      final normalized = p.normalize(value);
      final key = defaultTargetPlatform == TargetPlatform.windows
          ? normalized.toLowerCase()
          : normalized;
      if (seen.add(key)) result.add(normalized);
    }
    return result;
  }

  Future<void> _saveScanRoots() async {
    final normalized = _normalizeScanRoots(_scanRoots);
    _scanRoots
      ..clear()
      ..addAll(normalized);
    await _prefs.setStringList('agp.scanRoots', _scanRoots);
    notifyListeners();
  }

  Future<void> setAutoScanOnStartup(bool value) async {
    if (autoScanOnStartup == value) return;
    autoScanOnStartup = value;
    await _prefs.setBool('agp.autoScanOnStartup', value);
    notifyListeners();
    if (value) {
      _startupScanStarted = false;
      unawaited(_runStartupScan());
    }
  }

  Future<void> removeScanRoot(String root) async {
    final key = defaultTargetPlatform == TargetPlatform.windows
        ? p.normalize(root).toLowerCase()
        : p.normalize(root);
    _scanRoots.removeWhere((value) {
      final candidate = defaultTargetPlatform == TargetPlatform.windows
          ? p.normalize(value).toLowerCase()
          : p.normalize(value);
      return candidate == key;
    });
    await _saveScanRoots();
    final removedRootKey = _scanRootKey(root);
    final watcher = _folderWatchers.remove(removedRootKey);
    await watcher?.cancel();
    final linuxWatchers = _linuxDirectoryWatchers.remove(removedRootKey);
    if (linuxWatchers != null) {
      for (final subscription in linuxWatchers.values) {
        await subscription.cancel();
      }
    }
    _folderWatchTimers.remove(removedRootKey)?.cancel();
    _pendingFolderWatchPaths.remove(removedRootKey);
  }

  Future<void> _runStartupScan() async {
    if (_controllerDisposed || !autoScanOnStartup || _startupScanStarted) {
      return;
    }
    _startupScanStarted = true;
    // macOS can expose both the Photos library and user-authorized folders;
    // scan both sources. iOS/Android expose only the system media library here,
    // while Windows/Linux use saved filesystem roots.
    if (supportsSystemMediaLibrary) {
      await scanDeviceLibrary(automatic: true);
    }
    if (supportsFolderScanning) {
      // Desktop operating systems do not grant unrestricted filesystem
      // enumeration. On first launch, ask once for a directory via the native
      // picker; the saved grant is then rechecked and recursively reconciled.
      if (_scanRoots.isEmpty &&
          !(await _prefs.getBool('agp.initialFolderGrantPrompted') ?? false)) {
        await _prefs.setBool('agp.initialFolderGrantPrompted', true);
        try {
          final selectedUri = await FilePicker.pickDirectory();
          if (selectedUri != null && selectedUri.scheme.toLowerCase() == 'file') {
            final selectedPath = p.normalize(selectedUri.toFilePath());
            if (selectedPath.isNotEmpty && await uio.Directory(selectedPath).exists()) {
              _scanRoots.add(selectedPath);
              await _saveScanRoots();
            }
          }
        } catch (error) {
          debugPrint('AmitarGalleryPlayer initial folder grant was not completed: $error');
        }
      }
      // Watch user-approved roots while the app is open. Startup performs a
      // metadata-only recursive reconciliation; cached directory stamps avoid
      // repeatedly enumerating unchanged nested trees.
      _ensureFolderWatchers();
      if (_scanRoots.isEmpty) return;
      await rescanSavedFolders(automatic: true);
    }
  }

  /// Returns a directly accessible local path for desktop folder operations.
  /// Android returns a content:// SAF tree URI, not a filesystem path; Android
  /// media is instead indexed through MediaStore/PhotoManager permissions.
  Future<String?> _pickDirectLocalDirectoryPath() async {
    final selectedUri = await FilePicker.pickDirectory();
    if (selectedUri == null) return null;
    if (selectedUri.scheme.toLowerCase() != 'file') {
      throw UnsupportedError(
        t(
          'این مسیر یک پوشهٔ محلی مستقیم نیست. در Android کتابخانهٔ مشترک رسانه از مسیر مجوز MediaStore اسکن می‌شود.',
          'This is not a directly accessible local folder. Android shared media is scanned through the MediaStore permission flow.',
        ),
      );
    }
    try {
      return selectedUri.toFilePath();
    } on FormatException catch (error) {
      throw FormatException(
        t(
          'تبدیل نشانی پوشهٔ انتخاب‌شده به مسیر محلی ناموفق بود.',
          'Could not convert the selected directory URI to a local path.',
        ),
        selectedUri,
        error.offset,
      );
    }
  }

  /// Adds a user-approved directory/drive root. Its path is stored so future
  /// sessions can rescan it without asking the user to select every file.
  Future<void> scanChosenFolder() async {
    if (!supportsFolderScanning) {
      reportStatus(
        t(
          'اسکن پوشه در این پلتفرم ارائه نشده است؛ از اسکن کتابخانهٔ دستگاه یا انتخاب فایل استفاده کنید.',
          'Folder scanning is unavailable on this platform. Use device-library scanning or the system file picker.',
        ),
      );
      return;
    }
    if (isBusy || _libraryScanActive) return;
    try {
      final selected = await _pickDirectLocalDirectoryPath();
      if (selected == null || selected.trim().isEmpty) return;
      final normalized = p.normalize(selected.trim());
      final root = uio.Directory(normalized);
      if (!await root.exists()) {
        throw StateError(
          t(
            'پوشه یا درایو انتخاب‌شده در دسترس نیست.',
            'The selected folder or drive is not available.',
          ),
        );
      }
      final key = defaultTargetPlatform == TargetPlatform.windows
          ? normalized.toLowerCase()
          : normalized;
      final alreadySaved = _scanRoots.any((value) {
        final candidate = p.normalize(value);
        return (defaultTargetPlatform == TargetPlatform.windows
                ? candidate.toLowerCase()
                : candidate) ==
            key;
      });
      if (!alreadySaved) {
        _scanRoots.add(normalized);
        await _saveScanRoots();
      }
      _ensureFolderWatchers();
      await _scanFolderPath(normalized);
    } catch (error) {
      reportError(
        '${t('افزودن پوشه برای اسکن ناموفق بود', 'Could not add the folder for scanning')}: $error',
      );
    }
  }

  /// Re-scans only roots that the user has previously selected. Missing drives
  /// remain in the saved list and are retried when they become available.
  Future<void> rescanSavedFolders({bool automatic = false}) async {
    if (!supportsFolderScanning) return;
    if (isBusy || _libraryScanActive) return;
    if (_scanRoots.isEmpty) {
      if (!automatic) {
        reportStatus(
          t(
            'هنوز پوشه‌ای برای اسکن ذخیره نشده است؛ ابتدا پوشه یا ریشهٔ درایو را اضافه کنید.',
            'No scan folders are saved yet. Add a folder or drive root first.',
          ),
        );
      }
      return;
    }
    var availableRoots = 0;
    for (final root in List<String>.of(_scanRoots)) {
      if (_controllerDisposed || !isAppUnlocked) return;
      try {
        if (!await uio.Directory(root).exists()) {
          if (!automatic) {
            reportStatus(
              t(
                'درایو یا پوشه فعلاً در دسترس نیست و برای اجرای بعدی نگه داشته شد: $root',
                'This drive or folder is currently unavailable and will be retried later: $root',
              ),
            );
          }
          continue;
        }
        availableRoots++;
        await _scanFolderPath(root, automatic: automatic);
      } catch (error) {
        if (automatic) {
          debugPrint('AmitarGalleryPlayer background folder check failed for $root: $error');
        } else {
          reportError('$root: $error');
        }
      }
    }
    if (availableRoots == 0 && !automatic) {
      reportStatus(
        t(
          'هیچ‌یک از پوشه‌های ذخیره‌شده فعلاً در دسترس نیستند. درایوها را متصل کنید یا مسیر مجاز جدیدی اضافه کنید.',
          'None of the saved folders are currently available. Connect the drives or add an accessible folder.',
        ),
      );
    }
  }

  /// Reconciles only user-authorized roots. Every run streams lightweight
  /// metadata (path, file size and modification time), but unchanged file bytes
  /// are never reopened or re-imported. Background startup reconciliation is
  /// silent and does not occupy the foreground busy state.
  Future<void> _scanFolderPath(
    String selected, {
    bool automatic = false,
    String? changedPath,
    List<String>? changedPaths,
  }) async {
    if (_libraryScanActive || _controllerDisposed || !isAppUnlocked) return;
    if (!automatic && isBusy) return;
    _libraryScanActive = true;
    isBackgroundIndexing = automatic;
    if (automatic) notifyListeners();
    lastError = null;
    if (!automatic) {
      isBusy = true;
      statusMessage = t(
        'در حال بررسی پوشهٔ انتخاب‌شده…',
        'Checking the selected folder…',
      );
      notifyListeners();
    }
    var discovered = 0;
    var added = 0;
    var updated = 0;
    var skipped = 0;
    try {
      final root = uio.Directory(selected);
      if (!await root.exists()) {
        throw StateError(
          t(
            'پوشهٔ انتخاب‌شده وجود ندارد یا مجوز آن لغو شده است.',
            'The selected folder no longer exists or its access has been revoked.',
          ),
        );
      }

      String pathKey(String value) {
        final normalized = p.normalize(value).replaceAll('\\', '/');
        return defaultTargetPlatform == TargetPlatform.windows
            ? normalized.toLowerCase()
            : normalized;
      }

      final rootKey = pathKey(root.path);
      final hasScopedRequest = changedPath != null || changedPaths != null;
      final snapshotToken = base64Url.encode(utf8.encode(rootKey)).replaceAll('=', '');
      final directorySnapshotKey = 'folder.directorySnapshot.$snapshotToken';
      final directoryAuditKey = 'folder.directoryAuditAt.$snapshotToken';
      Map<String, String> previousDirectorySnapshot = <String, String>{};
      try {
        final storedSnapshot = _collectionBox.get(directorySnapshotKey);
        if (storedSnapshot is Map) {
          previousDirectorySnapshot = <String, String>{
            for (final item in storedSnapshot.entries)
              if (item.key is String && item.value is String) item.key as String: item.value as String,
          };
        }
      } catch (error) {
        debugPrint('AmitarGalleryPlayer ignored invalid folder snapshot for $selected: $error');
      }
      final lastDirectoryAuditRaw = _collectionBox.get(directoryAuditKey);
      final lastDirectoryAudit = lastDirectoryAuditRaw is num
          ? DateTime.fromMillisecondsSinceEpoch(lastDirectoryAuditRaw.toInt())
          : DateTime.tryParse(lastDirectoryAuditRaw is String ? lastDirectoryAuditRaw : '');
      final deepAuditDue = !automatic || hasScopedRequest || previousDirectorySnapshot.isEmpty ||
          lastDirectoryAudit == null ||
          DateTime.now().difference(lastDirectoryAudit) >= _folderDeepAuditInterval;
      final allowDirectoryFastSkip = automatic && !hasScopedRequest && !deepAuditDue;
      final nextDirectorySnapshot = <String, String>{};
      final seenLinuxDirectoryKeys = <String>{rootKey};
      if (defaultTargetPlatform == TargetPlatform.linux) {
        _watchLinuxDirectory(selected, _scanRootKey(selected), root.path);
      }

      String? localFolderPath(String raw) {
        final value = raw.trim();
        if (value.isEmpty) return null;
        final uri = Uri.tryParse(value);
        if (uri != null && uri.scheme.toLowerCase() == 'file') {
          try { return p.normalize(uri.toFilePath()); } catch (_) { return null; }
        }
        final windowsDrivePath = RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(value);
        if (uri != null && uri.hasScheme && !windowsDrivePath) return null;
        return p.isAbsolute(value) ? p.normalize(value) : null;
      }

      final existingByPath = <String, int>{};
      for (var index = 0; index < _library.length; index++) {
        final entry = _library[index];
        for (final candidate in <String?>[entry.source, entry.pickerReference]) {
          final localPath = candidate == null ? null : localFolderPath(candidate);
          if (localPath != null) {
            existingByPath.putIfAbsent(pathKey(localPath), () => index);
          }
        }
      }
      final trashedPathKeys = <String>{};
      for (final entry in _trash) {
        final localPath = localFolderPath(entry.source);
        if (localPath != null) trashedPathKeys.add(pathKey(localPath));
        final originalPath = entry.trashedOriginalSource;
        if (originalPath != null) {
          final normalizedOriginal = localFolderPath(originalPath);
          if (normalizedOriginal != null) trashedPathKeys.add(pathKey(normalizedOriginal));
        }
      }

      bool isSameOrDescendantPath(String candidateKey, String parentKey) {
        final prefix = parentKey.endsWith('/') ? parentKey : '$parentKey/';
        return candidateKey == parentKey || candidateKey.startsWith(prefix);
      }

      final requestedPaths = <String>[];
      final requestedKeys = <String>{};
      for (final rawPath in changedPaths ?? <String>[
        ?changedPath,
      ]) {
        final normalized = p.normalize(rawPath.trim());
        if (normalized.isEmpty) continue;
        final key = pathKey(normalized);
        if (isSameOrDescendantPath(key, rootKey) && requestedKeys.add(key)) {
          requestedPaths.add(normalized);
        }
      }
      // A directory event subsumes any events for its descendants in the same
      // debounce batch. Prefer the shortest parent paths to avoid enumerating
      // the same newly-created folder repeatedly during bulk imports.
      requestedPaths.sort((a, b) => a.length.compareTo(b.length));
      final minimalRequestedPaths = <String>[];
      for (final candidate in requestedPaths) {
        final candidateKey = pathKey(candidate);
        final coveredByParent = minimalRequestedPaths.any(
          (parent) => isSameOrDescendantPath(candidateKey, pathKey(parent)),
        );
        if (!coveredByParent) minimalRequestedPaths.add(candidate);
      }

      var inaccessibleDirectories = 0;
      var inaccessibleFiles = 0;
      var excludedProtectedDirectories = 0;
      var scanHadDirectoryErrors = false;
      final accessErrorSamples = <String>[];

      bool shouldExcludeDirectory(uio.Directory directory) {
        if (defaultTargetPlatform != TargetPlatform.windows) return false;
        final directoryKey = pathKey(directory.path);
        if (directoryKey == rootKey) return false;
        final name = p.basename(directoryKey).toLowerCase();
        const protectedNames = <String>{
          'system volume information',
          r'$recycle.bin',
          'recovery',
          'config.msi',
          'msocache',
        };
        if (protectedNames.contains(name)) return true;

        // When a user explicitly chooses a drive root, avoid traversing the
        // operating-system installation and machine-wide application folders.
        // Choosing one of these folders directly remains supported because the
        // selected root itself is never excluded.
        final normalizedRoot = p.normalize(root.path);
        final driveRoot = p.normalize(p.rootPrefix(root.path));
        if (normalizedRoot == driveRoot) {
          const driveSystemRoots = <String>{
            'windows',
            'program files',
            'program files (x86)',
            'programdata',
            'documents and settings',
          };
          final relative = p.relative(directory.path, from: root.path);
          if (!relative.contains(p.separator) &&
              driveSystemRoots.contains(name)) {
            return true;
          }
        }
        return false;
      }

      void recordDirectoryAccessFailure(String path, Object error) {
        inaccessibleDirectories++;
        scanHadDirectoryErrors = true;
        if (accessErrorSamples.length < 3) {
          accessErrorSamples.add(path);
          debugPrint(
            'AmitarGalleryPlayer skipped an inaccessible directory during indexing: $path ($error)',
          );
        }
      }

      Stream<uio.FileSystemEntity> safeWalkDirectory(
        uio.Directory directory, {
        bool includeDirectories = false,
      }) async* {
        if (_controllerDisposed || !isAppUnlocked) return;
        if (shouldExcludeDirectory(directory)) {
          excludedProtectedDirectories++;
          return;
        }
        try {
          await for (final child in directory.list(followLinks: false)) {
            if (child is uio.Directory) {
              if (includeDirectories) yield child;
              yield* safeWalkDirectory(
                child,
                includeDirectories: includeDirectories,
              );
            } else if (child is uio.File) {
              yield child;
            }
          }
        } on uio.FileSystemException catch (error) {
          // A denied or vanished child folder is isolated to that subtree.
          // Keep scanning siblings and avoid committing an incomplete snapshot.
          recordDirectoryAccessFailure(directory.path, error);
        } catch (error) {
          recordDirectoryAccessFailure(directory.path, error);
        }
      }

      Stream<uio.FileSystemEntity> entitiesForPath(String path) async* {
        uio.FileSystemEntityType type;
        try {
          type = await uio.FileSystemEntity.type(path, followLinks: false);
        } on uio.FileSystemException catch (error) {
          recordDirectoryAccessFailure(path, error);
          return;
        } catch (error) {
          recordDirectoryAccessFailure(path, error);
          return;
        }
        if (type == uio.FileSystemEntityType.file) {
          yield uio.File(path);
        } else if (type == uio.FileSystemEntityType.directory) {
          final directory = uio.Directory(path);
          if (defaultTargetPlatform == TargetPlatform.linux) {
            seenLinuxDirectoryKeys.add(pathKey(path));
            _watchLinuxDirectory(selected, _scanRootKey(selected), path);
          }
          yield* safeWalkDirectory(directory, includeDirectories: true);
        } else if (defaultTargetPlatform == TargetPlatform.linux) {
          await _removeLinuxDirectoryWatchersUnder(rootKey, path);
        }
      }

      Stream<uio.FileSystemEntity> requestedPathEntities() async* {
        for (final path in minimalRequestedPaths) {
          yield* entitiesForPath(path);
        }
      }

      // A launch-time folder check no longer recursively enumerates every file
      // when directory metadata is unchanged. The saved per-directory stamps
      // let us skip whole subtrees; active filesystem watchers still reconcile
      // file modifications while the app is running. A low-priority full
      // metadata audit (at most once per 24 hours) catches edits made while the
      // application was closed that do not alter the containing directory's
      // modification time. User-triggered scans always perform a full audit.
      Stream<uio.FileSystemEntity> cachedDirectoryEntities(uio.Directory directory) async* {
        if (_controllerDisposed || !isAppUnlocked) return;
        if (shouldExcludeDirectory(directory)) {
          excludedProtectedDirectories++;
          return;
        }
        final normalizedDirectory = p.normalize(directory.path);
        final directoryKey = pathKey(normalizedDirectory);
        uio.FileStat directoryStat;
        try {
          directoryStat = await directory.stat();
        } on uio.FileSystemException catch (error) {
          recordDirectoryAccessFailure(normalizedDirectory, error);
          return;
        } catch (error) {
          recordDirectoryAccessFailure(normalizedDirectory, error);
          return;
        }
        final stamp = '${directoryStat.modified.microsecondsSinceEpoch}:${directoryStat.size}:${directoryStat.mode}';
        nextDirectorySnapshot[directoryKey] = stamp;
        seenLinuxDirectoryKeys.add(directoryKey);
        if (defaultTargetPlatform == TargetPlatform.linux) {
          _watchLinuxDirectory(selected, _scanRootKey(selected), normalizedDirectory);
        }

        if (allowDirectoryFastSkip && previousDirectorySnapshot[directoryKey] == stamp) {
          final prefix = directoryKey.endsWith('/') ? directoryKey : '$directoryKey/';
          for (final previous in previousDirectorySnapshot.entries) {
            if (previous.key.startsWith(prefix)) {
              nextDirectorySnapshot[previous.key] = previous.value;
              seenLinuxDirectoryKeys.add(previous.key);
              if (defaultTargetPlatform == TargetPlatform.linux) {
                _watchLinuxDirectory(selected, _scanRootKey(selected), previous.key);
              }
            }
          }
          return;
        }

        try {
          await for (final child in directory.list(followLinks: false)) {
            if (child is uio.Directory) {
              yield* cachedDirectoryEntities(child);
            } else if (child is uio.File) {
              yield child;
            }
          }
        } on uio.FileSystemException catch (error) {
          recordDirectoryAccessFailure(normalizedDirectory, error);
        } catch (error) {
          recordDirectoryAccessFailure(normalizedDirectory, error);
        }
      }

      final Stream<uio.FileSystemEntity> entities = !hasScopedRequest
          ? cachedDirectoryEntities(root)
          : requestedPathEntities();
      final processedPathKeys = <String>{};
      var folderBatchCount = 0;
      await for (final entity in entities) {
        // Metadata-only directory indexing yields in small batches; this keeps
        // scan overhead low while still allowing active video to take priority.
        if (folderBatchCount++ % 24 == 0) {
          await _ThumbnailWorkQueue.waitUntilLowPriorityWindow();
          if (_controllerDisposed || !isAppUnlocked) return;
        }
        if (entity is uio.Directory) {
          if (defaultTargetPlatform == TargetPlatform.linux) {
            final directoryPath = p.normalize(entity.path);
            seenLinuxDirectoryKeys.add(pathKey(directoryPath));
            _watchLinuxDirectory(selected, _scanRootKey(selected), directoryPath);
          }
          continue;
        }
        if (entity is! uio.File) continue;
        final normalizedEntityPath = p.normalize(entity.path);
        if (!processedPathKeys.add(pathKey(normalizedEntityPath))) continue;
        discovered++;
        try {
          final path = entity.path;
          final normalized = p.normalize(path);
          final key = pathKey(normalized);
          if (trashedPathKeys.contains(key)) {
            skipped++;
            continue;
          }
          final stat = await entity.stat();
          if (stat.type != uio.FileSystemEntityType.file) {
            skipped++;
            continue;
          }
          final extension = p.extension(path)
              .replaceFirst('.', '')
              .toLowerCase();
          final kind = detectKind(extension);
          if (kind == MediaKind.unknown) {
            skipped++;
            continue;
          }

          final containingFolder = p.dirname(path);
          final rootLabel = p.basename(root.path).isEmpty
              ? p.rootPrefix(root.path)
              : p.basename(root.path);
          final albumPath = containingFolder;
          final folderName = p.basename(containingFolder);
          final album = folderName.isEmpty || folderName == '.'
              ? rootLabel
              : folderName;
          final title = p.basename(path);
          final existingIndex = existingByPath[key];
          final previous = existingIndex == null ? null : _library[existingIndex];
          if (previous != null) {
            final previousModified = previous.sourceModifiedAt ?? previous.addedAt;
            final unchanged = previous.sizeBytes == stat.size &&
                previousModified.isAtSameMomentAs(stat.modified) &&
                previous.title == title &&
                previous.extension == extension &&
                previous.kind == kind &&
                _sameName(previous.album, album) &&
                (previous.albumPath ?? '') == albumPath;
            if (unchanged) {
              skipped++;
              continue;
            }
          }

          // Indexing is metadata-only. Do not read/decode every image while
          // importing a folder: this was a major startup hitch on large drives.
          // _Thumbnail generates previews lazily for visible cards using a
          // bounded worker queue, and persists the result in a debounced batch.
          const Uint8List? thumbnail = null;
          const Uint8List? preview = null;

          _ensureAlbum(album, sourcePath: albumPath);
          if (previous != null && existingIndex != null) {
            _invalidateLibraryCaches();
            _library[existingIndex] = previous.copyWith(
              title: title,
              extension: extension,
              album: album,
              albumPath: albumPath,
              kind: kind,
              sizeBytes: stat.size,
              sourceModifiedAt: stat.modified,
              clearThumbnailBytes: true,
              thumbnailBytes: thumbnail,
              clearPreviewBytes: true,
              previewBytes: preview,
              readBytes: () => uio.File(path).readAsBytes(),
            );
            updated++;
          } else {
            final stableId = 'local:${base64Url.encode(utf8.encode(normalized)).replaceAll('=', '')}';
            _invalidateLibraryCaches();
            _library.add(
              MediaEntry(
                id: stableId,
                source: path,
                title: title,
                extension: extension,
                album: album,
                albumPath: albumPath,
                kind: kind,
                sizeBytes: stat.size,
                addedAt: stat.modified,
                sourceModifiedAt: stat.modified,
                thumbnailBytes: thumbnail,
                previewBytes: preview,
                readBytes: () => uio.File(path).readAsBytes(),
              ),
            );
            existingByPath[key] = _library.length - 1;
            _enqueueIfPlayable(_library.last);
            added++;
          }
        } on uio.FileSystemException catch (error) {
          // Do not cache a directory snapshot when any discovered file could
          // not be inspected. The next audit must retry it instead of silently
          // treating the subtree as complete.
          inaccessibleFiles++;
          scanHadDirectoryErrors = true;
          skipped++;
          if (accessErrorSamples.length < 3) {
            accessErrorSamples.add(normalizedEntityPath);
            debugPrint(
              'AmitarGalleryPlayer skipped an inaccessible media file during indexing: $normalizedEntityPath ($error)',
            );
          }
        } catch (error) {
          scanHadDirectoryErrors = true;
          skipped++;
          if (accessErrorSamples.length < 3) {
            accessErrorSamples.add(normalizedEntityPath);
            debugPrint(
              'AmitarGalleryPlayer skipped a media file that could not be indexed: $normalizedEntityPath ($error)',
            );
          }
        }
        if (discovered % 128 == 0) {
          if (!automatic) {
            statusMessage = t(
              'بررسی $discovered فایل؛ $added جدید و $updated به‌روزرسانی‌شده…',
              'Checked $discovered files; $added new and $updated updated…',
            );
            notifyListeners();
          }
          await Future<void>.delayed(const Duration(milliseconds: 1));
          if (_controllerDisposed || !isAppUnlocked) return;
        }
      }
      if (defaultTargetPlatform == TargetPlatform.linux && !hasScopedRequest) {
        await _pruneLinuxDirectoryWatchers(rootKey, seenLinuxDirectoryKeys);
      }
      if (!hasScopedRequest &&
          nextDirectorySnapshot.isNotEmpty &&
          !scanHadDirectoryErrors) {
        // Avoid unbounded preference/index records on pathological directory
        // trees. If the limit is exceeded, the next launch safely falls back
        // to a full metadata audit rather than using a partial snapshot.
        if (nextDirectorySnapshot.length <= 30000) {
          await _collectionBox.put(directorySnapshotKey, nextDirectorySnapshot);
          if (deepAuditDue) {
            await _collectionBox.put(directoryAuditKey, DateTime.now().millisecondsSinceEpoch);
          }
        } else {
          await _collectionBox.delete(directorySnapshotKey);
          await _collectionBox.delete(directoryAuditKey);
        }
      }
      if (added > 0 || updated > 0) {
        await _saveCollections(rethrowOnFailure: true);
      }
      await _recordScanSummary(
        checked: discovered,
        added: added,
        updated: updated,
        skipped: skipped,
        source: 'folders',
      );
      if (!automatic) {
        reportStatus(
          t(
            'بررسی پوشه تمام شد؛ $added رسانهٔ جدید افزوده، $updated رسانه به‌روزرسانی و $skipped فایل بدون تغییر یا پشتیبانی‌نشده رد شد. $excludedProtectedDirectories پوشهٔ سیستمی محافظت‌شده مستثنا، $inaccessibleDirectories پوشه و $inaccessibleFiles فایل غیرقابل‌دسترسی بدون توقف اسکن رد شد.',
            'Folder check complete: $added new media item(s) added, $updated updated, and $skipped unchanged or unsupported file(s) skipped. $excludedProtectedDirectories protected system folder(s), $inaccessibleDirectories inaccessible folder(s), and $inaccessibleFiles inaccessible file(s) were skipped without stopping the scan.',
          ),
        );
      }
    } catch (error) {
      if (automatic) {
        debugPrint('AmitarGalleryPlayer background folder scan failed: $error');
      } else {
        reportError(
          '${t('اسکن پوشه ناموفق بود', 'Folder scan failed')}: $error',
        );
      }
    } finally {
      _libraryScanActive = false;
      isBackgroundIndexing = false;
      if (!automatic) isBusy = false;
      if (!_controllerDisposed) notifyListeners();
      _schedulePendingDeviceLibraryChange();
    }
  }

  Future<void> deleteSystemAsset(MediaEntry entry) async {
    if (entry.assetId == null) {
      reportError(
        t(
          'این مورد فایل انتخاب‌شدهٔ عادی است و شناسهٔ رسانهٔ سیستم ندارد.',
          'This item is not a system-library asset.',
        ),
      );
      return;
    }
    final wasCurrent = currentItem?.assetId == entry.assetId;
    final wasPlaying = isPlaying;
    var playbackStopped = false;
    try {
      if (wasCurrent) {
        await _stopCurrentPlaybackForRemoval();
        playbackStopped = true;
      }
      final permission = await pm.PhotoManager.requestPermissionExtend();
      if (!permission.hasAccess) {
        throw StateError(
          t(
            'دسترسی به کتابخانهٔ سیستم وجود ندارد.',
            'System media-library access is unavailable.',
          ),
        );
      }
      final asset = await pm.AssetEntity.fromId(entry.assetId!);
      if (asset == null) {
        throw StateError(
          t(
            'رسانه دیگر در کتابخانهٔ سیستم قابل دسترسی نیست.',
            'The media asset is no longer accessible in the system library.',
          ),
        );
      }

      var movedToOsTrash = false;
      var systemOperationSucceeded = false;

      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          !entry.inSystemTrash) {
        // Never fall through from a cancelled/failed trash request to deletion.
        // Android 11+ exposes the reversible MediaStore trash operation. On
        // older Android releases, use the system gallery/file manager.
        final movedIds = await pm.PhotoManager.editor.android.moveToTrash([
          asset,
        ]);
        movedToOsTrash = movedIds.contains(entry.assetId);
        systemOperationSucceeded = movedToOsTrash;
      } else {
        // Permanent deletion is a separate action only for assets already in
        // Android trash. On Apple platforms this invokes the Photos deletion
        // authorization flow; Recently Deleted recovery stays in Photos.
        final deletedIds = await pm.PhotoManager.editor.deleteWithIds([
          entry.assetId!,
        ]);
        systemOperationSucceeded = deletedIds.contains(entry.assetId);
      }
      if (!systemOperationSucceeded) {
        if (playbackStopped) {
          await _restorePlaybackAfterCancelledOperation(
            entry,
            wasPlaying: wasPlaying,
          );
          playbackStopped = false;
        }
        reportStatus(
          t(
            'سیستم عملیات را تأیید نکرد یا درخواست مجوز لغو شد.',
            'The operating system did not confirm the operation or its permission request was cancelled.',
          ),
        );
        return;
      }

      final removedLibraryIndex = _library.indexWhere(
        (e) => e.assetId == entry.assetId,
      );
      _invalidateLibraryCaches();
      _library.removeWhere((e) => e.assetId == entry.assetId);
      _queueIds.remove(entry.id);
      if (movedToOsTrash) {
        final trashed = entry.copyWith(inSystemTrash: true);
        final trashIndex = _trash.indexWhere((e) => e.assetId == entry.assetId);
        if (trashIndex >= 0) {
          _trash[trashIndex] = trashed;
        } else {
          _trash.insert(0, trashed);
        }
      } else {
        _trash.removeWhere((e) => e.assetId == entry.assetId);
      }

      if (wasCurrent) {
        _currentIndex = -1;
        position = Duration.zero;
        positionNotifier.value = Duration.zero;
        duration = Duration.zero;
      } else {
        if (removedLibraryIndex >= 0 && _currentIndex > removedLibraryIndex) {
          _currentIndex--;
        }
        if (_currentIndex >= _library.length) {
          _currentIndex = _library.isEmpty ? -1 : _library.length - 1;
        }
      }
      await _saveCollections();
      notifyListeners();
      reportStatus(
        movedToOsTrash
            ? t(
                'رسانه به سطل زبالهٔ واقعی Android منتقل شد و اکنون از همین صفحه قابل‌بازیابی است.',
                'The asset was moved to Android system trash and can now be restored from this page.',
              )
            : entry.inSystemTrash
            ? t(
                'رسانه از سطل زبالهٔ سیستم به‌صورت دائمی حذف شد.',
                'The media asset was permanently deleted from Android system trash.',
              )
            : t(
                'رسانه از کتابخانهٔ دستگاه حذف شد؛ چرخهٔ حذف نهایی را سیستم‌عامل مدیریت می‌کند.',
                'The media asset was deleted through the system library; final retention is managed by the operating system.',
              ),
      );
    } catch (e) {
      if (playbackStopped) {
        await _restorePlaybackAfterCancelledOperation(
          entry,
          wasPlaying: wasPlaying,
        );
      }
      reportError(
        '${t('عملیات رسانهٔ سیستم ناموفق بود', 'System media operation failed')}: $e',
      );
    }
  }

  Future<void> restoreSystemTrashAsset(MediaEntry entry) async {
    if (entry.assetId == null || !entry.inSystemTrash) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      reportError(
        t(
          'بازیابی مستقیم سطل سیستم فقط در Android 11 به بالا پشتیبانی می‌شود.',
          'Direct system-trash restoration is supported only on Android 11 and later.',
        ),
      );
      return;
    }
    try {
      final permission = await pm.PhotoManager.requestPermissionExtend();
      if (!permission.hasAccess) {
        throw StateError(
          t(
            'دسترسی به کتابخانهٔ رسانه داده نشده است.',
            'Media-library access was not granted.',
          ),
        );
      }
      final asset = await pm.AssetEntity.fromId(entry.assetId!);
      if (asset == null) {
        throw StateError(
          t(
            'رسانه در سطل سیستم پیدا نشد یا دسترسی آن لغو شده است.',
            'The media item was not found in system trash or its access was revoked.',
          ),
        );
      }
      if (!asset.isTrashed) {
        // The user may have restored it externally in the system gallery.
        _trash.removeWhere((e) => e.id == entry.id);
        final restored = entry.copyWith(inSystemTrash: false);
        _insertLibraryAtStart(restored);
        _enqueueIfPlayable(restored);
        await _saveCollections();
        notifyListeners();
        reportStatus(
          t(
            'رسانه قبلاً از برنامهٔ گالری سیستم بازیابی شده بود؛ به کتابخانه افزوده شد.',
            'The asset had already been restored in the system gallery; it was added back to the app library.',
          ),
        );
        return;
      }
      final restoredIds = await pm.PhotoManager.editor.android.restoreFromTrash(
        [asset],
      );
      if (!restoredIds.contains(entry.assetId)) {
        throw StateError(
          t(
            'سیستم بازیابی را تأیید نکرد؛ مورد در سطل باقی ماند.',
            'The system did not confirm restoration; the item remains in trash.',
          ),
        );
      }
      _trash.removeWhere((e) => e.id == entry.id);
      final restored = entry.copyWith(inSystemTrash: false);
      _insertLibraryAtStart(restored);
      _enqueueIfPlayable(restored);
      await _saveCollections();
      notifyListeners();
      reportStatus(
        t(
          'رسانه از سطل زبالهٔ Android بازیابی شد.',
          'The media asset was restored from Android system trash.',
        ),
      );
    } catch (e) {
      reportError(
        '${t('بازیابی از سطل سیستم ناموفق بود', 'System-trash restore failed')}: $e',
      );
    }
  }

  void toggleShowHidden(bool value) {
    if (value && !isVaultUnlocked) {
      reportStatus(t('برای نمایش یا بازیابی موارد مخفی، گاوصندوق را باز کنید.', 'Unlock the hidden-items vault before viewing or restoring hidden items.'));
      return;
    }
    showHidden = value;
    if (!value) isVaultUnlocked = false;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void toggleMediaHidden(String id) {
    final index = _library.indexWhere((entry) => entry.id == id);
    if (index < 0) return;
    final entry = _library[index];
    if (entry.hidden && !isVaultUnlocked) {
      reportStatus(t('برای بازیابی رسانهٔ مخفی، ابتدا گاوصندوق را باز کنید.', 'Unlock the hidden-items vault before restoring this media.'));
      return;
    }
    final shouldHide = !entry.hidden;
    _invalidateLibraryCaches();
    _library[index] = entry.copyWith(hidden: shouldHide);
    if (shouldHide) {
      _queueIds.remove(id);
      if (currentItem?.id == id) unawaited(closeCurrentMedia());
    }
    notifyListeners();
    unawaited(_saveCollections());
  }

  Future<void> configureAppLock(AppLockMethod method, String secret) async {
    await _appLockService.configure(method, secret);
    appLockMethod = method;
    appLockConfigured = true;
    isAppUnlocked = true;
    isVaultUnlocked = false;
    showHidden = false;
    notifyListeners();
    reportStatus(t('قفل برنامه با موفقیت تنظیم شد.', 'Application lock configured successfully.'));
  }

  Future<bool> verifyAppLock(String secret) async {
    try {
      final valid = await _appLockService.verify(secret);
      if (valid) {
        final wasLocked = !isAppUnlocked;
        isAppUnlocked = true;
        notifyListeners();
        if (wasLocked && autoScanOnStartup && !_startupScanStarted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!_controllerDisposed && isAppUnlocked) {
              unawaited(_runStartupScan());
            }
          });
        }
      }
      return valid;
    } on AppLockRateLimitException catch (error) {
      reportStatus(t('تلاش‌های ناموفق زیاد بود. ${error.remaining.inSeconds} ثانیه دیگر امتحان کنید.', 'Too many failed attempts. Try again in ${error.remaining.inSeconds} seconds.'));
      return false;
    } catch (error) {
      reportError(t('بررسی قفل امن ناموفق بود: $error', 'Secure lock verification failed: $error'));
      return false;
    }
  }

  Future<bool> removeAppLock(String secret) async {
    if (!await verifyAppLock(secret)) return false;
    await _appLockService.clear();
    appLockConfigured = false;
    isAppUnlocked = true;
    isVaultUnlocked = false;
    showHidden = false;
    notifyListeners();
    reportStatus(t('قفل برنامه حذف شد.', 'Application lock removed.'));
    return true;
  }

  Future<void> lockApplication() async {
    if (!appLockConfigured) return;
    if (isPlayerFullscreen) await setPlayerFullscreen(false);
    isVaultUnlocked = false;
    showHidden = false;
    isAppUnlocked = false;
    isPlayerMinimized = true;
    try {
      await player.pause();
    } catch (_) {}
    notifyListeners();
  }

  MediaKind detectKind(String extension) => classifyMediaExtension(extension);

  Future<String?> _stagePickedFileOnMobile(
    PlatformFile file, {
    String folder = 'Imported',
  }) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return null;
    }
    final safeFolder = p
        .basename(folder.trim())
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final root = await getApplicationSupportDirectory();
    final imported = uio.Directory(
      p.join(root.path, appName, safeFolder.isEmpty ? 'Imported' : safeFolder),
    );
    await imported.create(recursive: true);
    final safeName = p
        .basename(file.name)
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final destination = await _uniquePath(
      imported.path,
      safeName.isEmpty ? 'media.bin' : safeName,
    );
    final sink = uio.File(destination).openWrite();
    try {
      // Stream to the app-private directory: no whole-file RAM allocation.
      await sink.addStream(file.readAsByteStream());
      await sink.flush();
      await sink.close();
      final staged = uio.File(destination);
      if (!await staged.exists() || await staged.length() == 0) {
        throw StateError(
          t(
            'کپی داخلی فایل کامل نشد یا فایل خالی است.',
            'The private import copy is missing or empty.',
          ),
        );
      }
      return destination;
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        await uio.File(destination).delete();
      } catch (_) {}
      rethrow;
    }
  }

  Future<int> addPickedFiles(List<PlatformFile> files) async {
    if (isBusy || files.isEmpty) return 0;
    var added = 0;
    var duplicates = 0;
    var failures = 0;
    String? firstFailure;
    isBusy = true;
    lastError = null;
    statusMessage = t('در حال افزودن رسانه‌ها…', 'Importing media…');
    notifyListeners();
    try {
      for (final file in files) {
        String? stagedPath;
        String? pendingBrowserStorageKey;
        try {
          final extension =
              (file.extension ?? p.extension(file.name).replaceFirst('.', ''))
                  .toLowerCase();
          final kind = detectKind(extension);
          final size = file.lengthSync() ?? await file.length() ?? 0;
          final entryId = '${DateTime.now().microsecondsSinceEpoch}_${added}_${_random.nextInt(1 << 20)}';
          Uint8List? browserBytes;
          String pickerReference;
          String source;
          if (kIsWeb) {
            final suppliedUri = file.uri.toString().trim();
            final suppliedScheme = Uri.tryParse(suppliedUri)?.scheme.toLowerCase() ?? '';
            if (size <= 0) {
              throw StateError(t('اندازهٔ فایل مرورگر قابل تشخیص نیست.', 'The browser did not provide a valid file size.'));
            }
            if (size > _maxBrowserMediaBytes && suppliedScheme != 'blob') {
              throw UnsupportedError(
                t(
                  'برای واردکردن پایدار در مرورگر، حجم فایل باید حداکثر ${_maxBrowserMediaBytes ~/ (1024 * 1024)} مگابایت باشد. برای فایل بزرگ‌تر، از URL مستقیم HTTPS استفاده کنید.',
                  'Persistent browser imports are limited to ${_maxBrowserMediaBytes ~/ (1024 * 1024)} MiB. For larger files, use a direct HTTPS media URL.',
                ),
              );
            }
            if (size <= _maxBrowserMediaBytes) {
              browserBytes = await file.readAsBytes();
              if (browserBytes.isEmpty || browserBytes.length > _maxBrowserMediaBytes) {
                throw StateError(t('خواندن دادهٔ فایل در مرورگر ناموفق بود.', 'The browser could not read the selected file.'));
              }
              var hash = 0x811c9dc5;
              final stride = math.max(1, browserBytes.length ~/ 8192);
              for (var i = 0; i < browserBytes.length; i += stride) {
                hash = ((hash ^ browserBytes[i]) * 0x01000193) & 0xFFFFFFFF;
              }
              pickerReference = 'web-file:${Uri.encodeComponent(file.name)}:${browserBytes.length}:${hash.toRadixString(16)}';
              if (_library.any((entry) => entry.pickerReference == pickerReference)) {
                duplicates++;
                continue;
              }
              source = '$_webMediaScheme://$entryId';
              pendingBrowserStorageKey = 'web.media.$entryId';
              await _collectionBox.put(pendingBrowserStorageKey, browserBytes);
            } else {
              // FilePicker can expose an already-created browser Blob URL for
              // very large files. It works for this tab only and is deliberately
              // excluded from durable collection records.
              if (suppliedScheme != 'blob' || suppliedUri.isEmpty) {
                throw UnsupportedError(t('این فایل بزرگ‌تر از سقف حافظهٔ مرورگر است و URL موقت معتبری ندارد.', 'This file is larger than the browser memory limit and has no usable temporary URL.'));
              }
              pickerReference = suppliedUri;
              source = suppliedUri;
            }
          } else {
            pickerReference = file.path?.isNotEmpty == true
                ? file.path!
                : file.uri.toString();
            if (pickerReference.isEmpty ||
                _library.any(
                  (entry) =>
                      entry.source == pickerReference ||
                      entry.pickerReference == pickerReference,
                )) {
              duplicates++;
              continue;
            }
            // Android/iOS picker grants may be temporary. Stage selected files
            // into app-private storage with a stream, not a whole-file buffer.
            stagedPath = await _stagePickedFileOnMobile(file);
            source = stagedPath ?? pickerReference;
          }
          if (source.isEmpty || _library.any((entry) => entry.source == source)) {
            if (kIsWeb && source.startsWith('$_webMediaScheme://')) {
              await _collectionBox.delete('web.media.$entryId');
            }
            duplicates++;
            continue;
          }
          // Keep import responsive: never decode or resize image contents here.
          // The active page requests a bounded thumbnail only when its card is
          // built; the original remains untouched for the full-resolution viewer.
          const Uint8List? thumbnail = null;
          const Uint8List? preview = null;
          final albumPath = file.path == null ? null : p.dirname(file.path!);
          final album = file.path == null
              ? t('واردشده‌ها', 'Imports')
              : _folderFromPath(file.path!);
          _ensureAlbum(album, sourcePath: albumPath);
          final committedPath = stagedPath;
          _invalidateLibraryCaches();
          _library.add(
            MediaEntry(
              id: entryId,
              source: source,
              pickerReference: pickerReference,
              title: file.name,
              extension: extension,
              album: album,
              albumPath: albumPath,
              kind: kind,
              sizeBytes: size,
              addedAt: DateTime.now(),
              managedByApp: committedPath != null,
              thumbnailBytes: thumbnail,
              previewBytes: preview,
              readBytes: committedPath != null
                  ? () => uio.File(committedPath).readAsBytes()
                  : browserBytes != null
                      ? () async => Uint8List.fromList(browserBytes!)
                      : () => file.readAsBytes(),
            ),
          );
          final addedEntry = _library.last;
          // The collection now owns the persistent browser bytes. Until this
          // point, the per-file finally block removes the pending record.
          pendingBrowserStorageKey = null;
          _enqueueIfPlayable(addedEntry);
          stagedPath = null; // Ownership moved to the durable library entry.
          added++;
        } catch (e) {
          failures++;
          firstFailure ??= '${file.name}: $e';
        } finally {
          // Remove browser bytes if import failed before the MediaEntry was committed.
          if (pendingBrowserStorageKey != null) {
            try {
              await _collectionBox.delete(pendingBrowserStorageKey);
            } catch (_) {
              // A future startup orphan sweep retries this cleanup.
            }
          }
          // Remove a staged copy if an import failed before creating its entry.
          if (stagedPath != null) {
            try {
              final staged = uio.File(stagedPath);
              if (await staged.exists()) await staged.delete();
            } catch (_) {
              // Preserve the original import error; orphan cleanup can be retried.
            }
          }
        }
      }
      if (added > 0) await _saveCollections();
      if (failures > 0) {
        reportError(
          t(
            '$added فایل اضافه شد، $duplicates مورد تکراری رد شد و $failures مورد خطا داشت. نخستین خطا: $firstFailure',
            '$added file(s) added, $duplicates duplicate(s) skipped and $failures import(s) failed. First error: $firstFailure',
          ),
        );
      } else if (added > 0) {
        reportStatus(
          t(
            '$added فایل به کتابخانه اضافه شد؛ $duplicates مورد تکراری رد شد. پیش‌نمایش‌ها هنگام نمایش صفحه به‌صورت تنبل ساخته می‌شوند.',
            '$added file(s) added; $duplicates duplicate(s) skipped. Previews are generated lazily when their page is visible.',
          ),
        );
      } else {
        reportStatus(
          t('فایل جدیدی برای افزودن پیدا نشد.', 'No new files were added.'),
        );
      }
    } catch (e) {
      reportError(
        '${t('ذخیرهٔ کتابخانه پس از واردکردن رسانه ناموفق بود', 'The library could not be saved after importing media')}: $e',
      );
    } finally {
      isBusy = false;
      notifyListeners();
    }
    return added;
  }

  String _folderFromPath(String path) {
    try {
      final parent = p.basename(p.dirname(path));
      if (parent.isEmpty || parent == '.' || parent == '/') {
        return t('واردشده‌ها', 'Imports');
      }
      return parent;
    } catch (_) {
      return t('واردشده‌ها', 'Imports');
    }
  }

  Future<void> addUrl(String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty) {
      reportError(
        t(
          'نشانی باید یک URL معتبر با http یا https باشد.',
          'Enter a valid http or https URL.',
        ),
      );
      return;
    }
    final extension = p.extension(uri.path).replaceFirst('.', '').toLowerCase();
    final source = uri.toString();
    if (_library.any((e) => e.source == source)) return;
    _ensureAlbum(t('پیوندهای آنلاین', 'Online sources'));
    _invalidateLibraryCaches();
    _library.add(
      MediaEntry(
        id: 'url_${DateTime.now().microsecondsSinceEpoch}',
        source: source,
        title: p.basename(uri.path).isEmpty ? uri.host : p.basename(uri.path),
        extension: extension,
        album: t('پیوندهای آنلاین', 'Online sources'),
        kind: detectKind(extension),
        sizeBytes: 0,
        addedAt: DateTime.now(),
      ),
    );
    _enqueueIfPlayable(_library.last);
    await _saveCollections();
    notifyListeners();
  }

  /// Invalidates pending opens, waits for the active serialized playback
  /// operation, and only then releases the native file handle.
  Future<void> _stopCurrentPlaybackForRemoval() async {
    if (_controllerDisposed) return;
    _playbackRequestToken++;
    Object? stopError;
    StackTrace? stopStackTrace;
    final stopOperation = _playbackOperation.then((_) async {
      if (_controllerDisposed) return;
      try {
        await player.stop();
      } catch (error, stackTrace) {
        stopError = error;
        stopStackTrace = stackTrace;
      }
    });
    // Keep the serialized command chain usable even if the native stop fails;
    // the caller receives the captured error and must not delete/move the file.
    _playbackOperation = stopOperation.catchError(
      (Object error, StackTrace stackTrace) {
        stopError ??= error;
        stopStackTrace ??= stackTrace;
      },
    );
    await _playbackOperation;
    _openedMediaId = null;
    notifyListeners();
    if (stopError != null) {
      Error.throwWithStackTrace(
        stopError!,
        stopStackTrace ?? StackTrace.current,
      );
    }
  }

  /// Reopens a media item after a cancelled/failed system operation without
  /// recording a second play in the user's history or play counter.
  Future<void> _restorePlaybackAfterCancelledOperation(
    MediaEntry entry, {
    required bool wasPlaying,
  }) async {
    if (_controllerDisposed) return;
    if (currentItem?.id != entry.id) return;
    final index = _library.indexWhere((item) => item.id == entry.id);
    if (index < 0) return;
    try {
      await playAt(index, recordHistory: false, updatePlayStats: false);
      if (!wasPlaying && !_controllerDisposed) await player.pause();
    } catch (_) {
      // Preserve the primary operation error; the UI still exposes it.
    }
  }

  Future<void> playAt(
    int index, {
    bool recordHistory = true,
    bool updatePlayStats = true,
  }) {
    if (_controllerDisposed || index < 0 || index >= _library.length) {
      return Future<void>.value();
    }

    final previousId = currentItem?.id;
    final selected = _library[index];
    final item = updatePlayStats
        ? selected.copyWith(
            lastPlayedAt: DateTime.now(),
            playCount: selected.playCount + 1,
          )
        : selected;
    final requestToken = ++_playbackRequestToken;

    if (recordHistory && previousId != null && previousId != item.id) {
      _playHistory.add(previousId);
      if (_playHistory.length > 200) _playHistory.removeAt(0);
    }
    if (_isQueueable(item)) _enqueueIfPlayable(item);
    _invalidateLibraryCaches();
    _library[index] = item;
    _currentIndex = index;
    _ThumbnailWorkQueue.setVideoPlaybackPriority(
      this,
      item.kind == MediaKind.video,
    );
    _ThumbnailWorkQueue.setVideoBufferingPriority(
      this,
      item.kind == MediaKind.video,
    );
    _openedMediaId = null;
    _openingMediaId = item.kind == MediaKind.image ? null : item.id;
    isPlaying = false;
    isBuffering = item.kind != MediaKind.image;
    // Zoom belongs to the active image viewport, not to the global player.
    // Carrying a previous image's transform into the next item can make the
    // new image appear cropped and feel impossible to leave. Always start the
    // next media session fitted; the user can zoom again explicitly.
    if (previousId != item.id || item.kind != MediaKind.image) {
      zoom = 1.0;
      imagePan = Offset.zero;
      imagePanNotifier.value = Offset.zero;
      imageRotationQuarterTurns = 0;
    }
    if (previousId != item.id || item.kind != MediaKind.video) {
      videoZoom = 1.0;
      videoPan = Offset.zero;
      videoZoomNotifier.value = 1.0;
      videoPanNotifier.value = Offset.zero;
    }
    onPlayerRequested?.call();
    unawaited(_saveCollections());
    position = Duration.zero;
    positionNotifier.value = Duration.zero;
    duration = Duration.zero;
    lastError = null;
    notifyListeners();

    // Player commands are serialized. A newer selection invalidates queued
    // stale work, while an already-running native open is allowed to finish
    // before the newest request is sent to the backend.
    final operation = _playbackOperation.then((_) async {
      if (_controllerDisposed || requestToken != _playbackRequestToken) return;
      if (!_library.any((entry) => entry.id == item.id)) return;

      try {
        // Clear metadata owned by the primary player before switching items.
        // This is identity-scoped, so it never detaches a focused MDI pane.
        await detachSystemMediaSession(player);
        if (_controllerDisposed || requestToken != _playbackRequestToken) return;
        if (item.kind == MediaKind.image) {
          await player.stop();
          if (requestToken == _playbackRequestToken) {
            _ThumbnailWorkQueue.setVideoPlaybackPriority(this, false);
            _ThumbnailWorkQueue.setVideoBufferingPriority(this, false);
            _openedMediaId = null;
            _openingMediaId = null;
            isPlaying = false;
            isBuffering = false;
            notifyListeners();
          }
          if (previousId != null && previousId != item.id) {
            await _releaseBrowserObjectUrl(previousId);
          }
          if (!_controllerDisposed &&
              requestToken == _playbackRequestToken) {
            reportStatus(
              t(
                'تصویر در نمایشگر گالری باز شد.',
                'Image opened in the gallery viewer.',
              ),
            );
          }
          return;
        }

        await player.stop();
        if (_controllerDisposed || requestToken != _playbackRequestToken) return;
        final sourceUri = Uri.tryParse(item.source.trim());
        final sourceScheme = sourceUri?.scheme.toLowerCase() ?? '';
        final Media playable;
        if (kIsWeb) {
          final browserSource = await _resolveBrowserPlaybackSource(item);
          if (browserSource.trim().isEmpty) {
            throw StateError(t('نشانی رسانه برای پخش خالی است.', 'The playback URL is empty.'));
          }
          playable = Media(browserSource);
        } else if (item.assetId != null) {
          final asset = await pm.AssetEntity.fromId(item.assetId!);
          final localFile = await asset?.file;
          if (localFile == null) {
            throw StateError(
              t(
                'رسانهٔ انتخاب‌شده در کتابخانهٔ سیستم پیدا نشد یا دسترسی آن محدود شده است.',
                'The selected system-library asset was not found or its access is restricted.',
              ),
            );
          }
          playable = Media(localFile.path);
        } else if (sourceScheme == 'content') {
          // Android SAF content URIs are not in libmpv's default protocol
          // whitelist. Use a bounded temporary copy instead.
          if (item.sizeBytes > _maxScopedPlaybackBytes) {
            throw UnsupportedError(
              t(
                'پخش مستقیم این URI برای فایل‌های بزرگ‌تر از ۴۸ مگابایت در این نسخه پشتیبانی نمی‌شود؛ فایل را از یک مسیر محلی قابل‌دسترسی انتخاب کنید.',
                'In-memory playback of scoped-storage items is limited to 48 MiB. Select an accessible local file for larger media.',
              ),
            );
          }
          final bytes = await readEntryBytes(
            item,
            maxBytes: _maxScopedPlaybackBytes,
          );
          if (bytes.length > _maxScopedPlaybackBytes) {
            throw UnsupportedError(
              t(
                'حجم فایل از سقف پخش حافظه‌ای بیشتر است.',
                'The file exceeds the in-memory playback limit.',
              ),
            );
          }
          playable = await Media.memory(
            bytes,
            type: item.extension.isEmpty ? null : item.extension,
          );
        } else {
          final nativeSource = item.source.trim();
          if (nativeSource.isEmpty) {
            throw StateError(t('مسیر رسانه خالی است؛ فایل را دوباره به کتابخانه اضافه کنید.', 'The media source is empty. Re-add the file to the library.'));
          }
          if (nativeSource == 'about:blank' || nativeSource == 'null') {
            throw StateError(t('منبع رسانه معتبر نیست؛ فایل را دوباره انتخاب کنید.', 'The media source is invalid. Re-select the file.'));
          }
          playable = Media(nativeSource);
        }

        // Avoid opening an older selection if a newer tap arrived while the
        // source file or system asset was being resolved.
        if (_controllerDisposed || requestToken != _playbackRequestToken) {
          return;
        }
        await player.open(playable, play: false);
        if (_controllerDisposed || requestToken != _playbackRequestToken) return;
        _openedMediaId = item.id;
        _openingMediaId = item.id;
        isPlaying = false;
        isBuffering = true;
        notifyListeners();
        if (previousId != null && previousId != item.id) {
          await _releaseBrowserObjectUrl(previousId);
        }
        // Optional player settings must never roll back a successfully opened
        // source or unmount its Video surface. Treat them as independent capabilities.
        try {
          await player.setVolume(volume * 100);
        } catch (error) {
          reportStatus(t('تنظیم صدا روی این backend اعمال نشد: $error', 'The backend did not apply the volume setting: $error'));
        }
        // Re-apply the user's selected rate after every open. This shared
        // method also rejects stale stream.rate events from the previous item.
        await _applyPlaybackRate(speed, persist: false);
        // Wait until the Video widget has built with the newly opened player.
        // Starting HTMLMediaElement playback before the output is attached can
        // race a subsequent source load and produce the browser's interrupted-play error.
        await WidgetsBinding.instance.endOfFrame;
        if (_controllerDisposed || requestToken != _playbackRequestToken) return;
        if (kIsWeb) {
          // Browser autoplay must be initiated by a trusted user gesture.
          // Loading a file can take several async turns, so the original
          // gallery tap is no longer a valid media-element gesture. Leave the
          // source attached and let the visible Play button call player.play.
          _openingMediaId = null;
          isPlaying = false;
          isBuffering = false;
          _ThumbnailWorkQueue.setVideoPlaybackPriority(this, false);
          _ThumbnailWorkQueue.setVideoBufferingPriority(this, false);
          reportStatus(t(
            'رسانه آماده است؛ برای شروع پخش، دکمهٔ Play را در کنترل‌های پخش بزنید.',
            'Media is ready. Press Play in the player controls to start playback.',
          ));
          return;
        }
        await player.play();
        if (_controllerDisposed || requestToken != _playbackRequestToken) return;
        _openingMediaId = null;
        isPlaying = player.state.playing;
        isBuffering = player.state.buffering;
        _ThumbnailWorkQueue.setVideoPlaybackPriority(
          this,
          currentItem?.kind == MediaKind.video && (isPlaying || isBuffering),
        );
        _ThumbnailWorkQueue.setVideoBufferingPriority(
          this,
          currentItem?.kind == MediaKind.video && isBuffering,
        );
        notifyListeners();
      } catch (error) {
        if (!_controllerDisposed && requestToken == _playbackRequestToken) {
          if (kIsWeb) await _releaseBrowserObjectUrl(item.id);
          if (previousId != null && previousId != item.id) {
            await _releaseBrowserObjectUrl(previousId);
          }
          _openedMediaId = null;
          _openingMediaId = null;
          isPlaying = false;
          isBuffering = false;
          _ThumbnailWorkQueue.setVideoPlaybackPriority(this, false);
          _ThumbnailWorkQueue.setVideoBufferingPriority(this, false);
          reportError(
            '${t('پخش این فایل ممکن نشد', 'Could not play this file')}: ${item.title}\n$error',
          );
        }
      }
    });

    _playbackOperation = operation.catchError(
      (Object error, StackTrace stackTrace) {
        if (!_controllerDisposed && requestToken == _playbackRequestToken) {
          reportError(error);
        }
      },
    );
    return _playbackOperation;
  }

  Future<void> togglePlayback() async {
    if (_controllerDisposed) return;
    final item = currentItem;
    if (item == null || !MediaControlPolicy.isPlayable(item.kind)) return;
    if (isOpeningCurrentMedia) return;
    try {
      if (!isCurrentMediaOpened) {
        await playAt(_currentIndex, recordHistory: false, updatePlayStats: false);
        return;
      }
      if (player.state.playing || isPlaying) {
        // Update the visible state before awaiting the backend so the button
        // changes to Play immediately and never remains visually stuck.
        final pauseCommand = player.pause();
        isPlaying = false;
        isBuffering = false;
        notifyListeners();
        await pauseCommand;
        isPlaying = player.state.playing;
        isBuffering = player.state.buffering;
      } else {
        // Bind before issuing play so Android can request notification access
        // from this explicit user action; the media element still receives play
        // synchronously in the same tap on Web.
        if (item.kind == MediaKind.audio || item.kind == MediaKind.video) {
          unawaited(bindSystemMediaSession(player, item, primary: true));
        }
        // Invoke play synchronously in the trusted tap callback. Do not put an
        // await, timer or post-frame callback before this call on Web.
        final playCommand = player.play();
        isPlaying = true;
        isBuffering = true;
        statusMessage = null;
        lastError = null;
        notifyListeners();
        await playCommand;
        // The playing stream is authoritative and will reconcile this state.
        // Keep the optimistic state if the backend is still entering play.
        if (player.state.playing) isPlaying = true;
        isBuffering = player.state.buffering;
      }
      if (isPlaying) {
        statusMessage = null;
        lastError = null;
      }
      notifyListeners();
    } catch (error) {
      final message = error.toString();
      if (_isExpectedSourceSwitchError(message)) return;
      isPlaying = player.state.playing;
      isBuffering = player.state.buffering;
      if (kIsWeb && _isAutoplayPolicyError(message)) {
        isPlaying = false;
        isBuffering = false;
        reportStatus(t(
          'مرورگر هنوز اجازهٔ پخش نداده است؛ یک‌بار دیگر روی Play بزنید و صدای برگه را نیز بررسی کنید.',
          'The browser has not allowed playback yet. Tap Play again and check that the tab is not muted.',
        ));
        return;
      }
      reportError(error);
    }
  }

  /// A multi-view workspace owns isolated Players for each video pane.
  /// Pause the primary player before opening it so audio can never overlap
  /// with the independent previews. The user can resume the primary session
  /// after closing the workspace.
  Future<void> pausePrimaryForMultiView() async {
    if (_controllerDisposed) return;
    try {
      if (player.state.playing) await player.pause();
    } catch (error) {
      reportStatus(
        t(
          'توقف پخش اصلی پیش از بازکردن فضای چندپنجره‌ای ناموفق بود: $error',
          'Could not pause the primary player before opening multi-view: $error',
        ),
      );
    }
  }

  /// Minimizes only the player surface; the primary engine and current media
  /// remain alive. MainShell restores the last non-player destination.
  void minimizePlayer() {
    if (currentItem == null || isPlayerMinimized) return;
    isPlayerMinimized = true;
    onPlayerMinimized?.call();
    notifyListeners();
  }

  void restorePlayer() {
    if (currentItem == null) return;
    isPlayerMinimized = false;
    onPlayerRequested?.call();
    notifyListeners();
  }

  /// Closes the current playback session without deleting its library entry or
  /// removing it from the queue. Commands are serialized with pending opens.
  Future<void> closeCurrentMedia() async {
    if (_controllerDisposed) return;
    final closingId = currentItem?.id;
    _playbackRequestToken++;
    final stopOperation = _playbackOperation.then((_) async {
      if (!_controllerDisposed) await player.stop();
    });
    _playbackOperation = stopOperation.catchError(
      (Object error, StackTrace stackTrace) {
        if (!_controllerDisposed) reportError(error);
      },
    );
    await _playbackOperation;
    await detachSystemMediaSession(player);
    if (_controllerDisposed) return;
    _ThumbnailWorkQueue.setVideoPlaybackPriority(this, false);
    _ThumbnailWorkQueue.setVideoBufferingPriority(this, false);
    _openedMediaId = null;
    _openingMediaId = null;
    _currentIndex = -1;
    isPlayerMinimized = false;
    unawaited(setPlayerFullscreen(false));
    imageRotationQuarterTurns = 0;
    zoom = 1.0;
    imagePan = Offset.zero;
    imagePanNotifier.value = Offset.zero;
    videoZoom = 1.0;
    videoPan = Offset.zero;
    videoZoomNotifier.value = 1.0;
    videoPanNotifier.value = Offset.zero;
    isPlaying = false;
    isBuffering = false;
    position = Duration.zero;
    positionNotifier.value = Duration.zero;
    duration = Duration.zero;
    if (closingId != null) await _releaseBrowserObjectUrl(closingId);
    notifyListeners();
    reportStatus(t('پخش‌کننده بسته شد؛ فایل در کتابخانه باقی ماند.', 'Player closed; the file remains in your library.'));
  }

  Future<void> seekTo(Duration value) async {
    if (_controllerDisposed) return;
    final maxMs = duration.inMilliseconds;
    final target = Duration(
      milliseconds: value.inMilliseconds
          .clamp(0, maxMs > 0 ? maxMs : 1 << 30)
          .toInt(),
    );
    try {
      _seekOperations++;
      _isSeeking = true;
      position = target;
      positionNotifier.value = target;
      await player.seek(target);
    } catch (e) {
      reportError(e);
    } finally {
      _seekOperations = _seekOperations > 0 ? _seekOperations - 1 : 0;
      _isSeeking = _seekOperations > 0;
    }
  }

  Future<void> seekBy(double seconds) =>
      seekTo(position + Duration(milliseconds: (seconds * 1000).round()));

  Future<void> setVolume(double value) async {
    final next = value.clamp(0.0, 1.0).toDouble();
    if (next > 0) _volumeBeforeMute = next;
    volume = next;
    notifyListeners();
    try {
      await player.setVolume(volume * 100);
    } catch (e) {
      reportError(e);
    }
    unawaited(_saveSettings());
  }

  Future<void> toggleMute() =>
      setVolume(volume > 0 ? 0 : _volumeBeforeMute.clamp(0.05, 1).toDouble());

  Future<void> _applyPlaybackRate(
    double value, {
    bool persist = true,
  }) async {
    if (_controllerDisposed) return;
    final next = (value.isFinite ? value : 1.0)
        .clamp(0.25, 4.0)
        .toDouble();
    final request = ++_speedRequestGeneration;
    _pendingPlaybackRate = next;
    speed = next;
    notifyListeners();
    final operation = _speedOperation.then((_) async {
      if (_controllerDisposed || request != _speedRequestGeneration) return;
      await player.setRate(next);
    });
    _speedOperation = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    try {
      await operation;
      if (_controllerDisposed || request != _speedRequestGeneration) return;
      // The rate stream confirms the applied value. Until it does, ignore an
      // old source's 1.0 event rather than reverting the selected menu value.
      if (persist) unawaited(_saveSettings());
    } catch (error) {
      if (_controllerDisposed || request != _speedRequestGeneration) return;
      _pendingPlaybackRate = null;
      final backendRate = player.state.rate;
      speed = backendRate.isFinite
          ? backendRate.clamp(0.25, 4.0).toDouble()
          : 1.0;
      notifyListeners();
      reportError(error);
    }
  }

  Future<void> setSpeed(double value) =>
      _applyPlaybackRate(value, persist: true);

  Future<void> setPitch(double value) async {
    // The shared player intentionally disables pitch mode so video and audio
    // share one reliable playback clock. Do not expose a control that would
    // silently change the global video rate.
    if (supportsPitch) return;
    pitch = 1.0;
    reportStatus(t(
      'تغییر مستقل زیر و بمی در موتور مشترک صوت/ویدیو فعال نیست؛ سرعت پخش از کنترل سرعت قابل تنظیم است.',
      'Independent pitch shifting is disabled in the shared audio/video engine; use Playback speed to change the media rate.',
    ));
  }

  Future<void> _onCompleted() async {
    if (repeatMode == RepeatMode.one) {
      await seekTo(Duration.zero);
      await player.play();
      return;
    }
    await next(fromCompletion: true);
  }

  Future<void> next({bool fromCompletion = false}) async {
    if (_library.isEmpty) return;
    if (currentItem?.kind == MediaKind.image) {
      final images = sortedLibrary
          .where((entry) => entry.kind == MediaKind.image && isEntryVisible(entry))
          .toList(growable: false);
      if (images.isEmpty) return;
      final currentImageIndex = images.indexWhere((entry) => entry.id == currentItem?.id);
      var target = currentImageIndex + 1;
      if (shuffle && images.length > 1) {
        final candidates = List<int>.generate(images.length, (index) => index)
            .where((index) => index != currentImageIndex).toList(growable: false);
        target = candidates[_random.nextInt(candidates.length)];
      } else if (target >= images.length) {
        target = 0;
      }
      final libraryIndex = _library.indexWhere((entry) => entry.id == images[target].id);
      if (libraryIndex >= 0) await playAt(libraryIndex);
      return;
    }
    _queueIds.removeWhere(
      (id) => !_library.any((entry) => entry.id == id && _isQueueable(entry)),
    );
    if (_queueIds.isEmpty) {
      reportStatus(t('صف پخش خالی است.', 'The playback queue is empty.'));
      return;
    }
    final currentId = currentItem?.id;
    final currentPosition = currentId == null
        ? -1
        : _queueIds.indexOf(currentId);
    late final int nextPosition;
    if (shuffle && _queueIds.length > 1) {
      final candidates = List<int>.generate(
        _queueIds.length,
        (index) => index,
      ).where((index) => index != currentPosition).toList(growable: false);
      nextPosition = candidates[_random.nextInt(candidates.length)];
    } else if (currentPosition < 0) {
      nextPosition = 0;
    } else if (currentPosition + 1 < _queueIds.length) {
      nextPosition = currentPosition + 1;
    } else if (repeatMode == RepeatMode.all) {
      nextPosition = 0;
    } else {
      if (fromCompletion) notifyListeners();
      return;
    }
    await playQueueAt(nextPosition);
  }

  Future<void> previous() async {
    final current = currentItem;
    if (current == null) return;
    if (current.kind == MediaKind.image) {
      // Previous/Next must use one deterministic gallery order. Playback
      // history can contain images from another album or a prior filter and
      // made the visible previous button appear to skip or stop unexpectedly.
      final images = sortedLibrary
          .where((entry) => entry.kind == MediaKind.image && isEntryVisible(entry))
          .toList(growable: false);
      if (images.length < 2) return;
      final currentImageIndex = images.indexWhere((entry) => entry.id == current.id);
      if (currentImageIndex < 0) return;
      final target = (currentImageIndex - 1 + images.length) % images.length;
      final libraryIndex = _library.indexWhere((entry) => entry.id == images[target].id);
      if (libraryIndex >= 0) await playAt(libraryIndex);
      return;
    }
    if (position > const Duration(seconds: 3)) {
      await seekTo(Duration.zero);
      return;
    }
    while (_playHistory.isNotEmpty) {
      final previousId = _playHistory.removeLast();
      final index = _library.indexWhere((entry) => entry.id == previousId);
      if (index >= 0) {
        await playAt(index, recordHistory: false);
        return;
      }
    }
    if (_queueIds.isEmpty) return;
    final currentId = currentItem?.id;
    final currentPosition = currentId == null
        ? -1
        : _queueIds.indexOf(currentId);
    final previousPosition = currentPosition > 0
        ? currentPosition - 1
        : (repeatMode == RepeatMode.all ? _queueIds.length - 1 : -1);
    if (previousPosition >= 0) {
      await playQueueAt(previousPosition);
    } else {
      await seekTo(Duration.zero);
    }
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void cycleRepeat() {
    repeatMode = switch (repeatMode) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setZoom(double value) {
    final next = value.clamp(1.0, 6.0).toDouble();
    if ((zoom - next).abs() < 0.001) return;
    zoom = next;
    notifyListeners();
    unawaited(_saveSettings());
  }

  /// Updates the image pan without rebuilding the complete application shell.
  /// The viewport clamps the requested offset to the currently visible bounds.
  void setImagePan(Offset value) {
    if (!value.dx.isFinite || !value.dy.isFinite) return;
    final size = imageViewportSize;
    final maxX = size.width > 0 ? size.width * (zoom - 1) / 2 : 0.0;
    final maxY = size.height > 0 ? size.height * (zoom - 1) / 2 : 0.0;
    final next = zoom <= 1.001
        ? Offset.zero
        : Offset(
            value.dx.clamp(-maxX, maxX).toDouble(),
            value.dy.clamp(-maxY, maxY).toDouble(),
          );
    if ((imagePan - next).distance < 0.5) return;
    imagePan = next;
    imagePanNotifier.value = next;
  }

  void panImageBy(Offset delta) {
    final size = imageViewportSize;
    if (size.width <= 0 || size.height <= 0 || zoom <= 1.001) return;
    final maxX = size.width * (zoom - 1) / 2;
    final maxY = size.height * (zoom - 1) / 2;
    setImagePan(Offset(
      (imagePan.dx + delta.dx).clamp(-maxX, maxX).toDouble(),
      (imagePan.dy + delta.dy).clamp(-maxY, maxY).toDouble(),
    ));
  }

  /// Video transforms use notifiers so pinch/pan frames do not rebuild the
  /// gallery shell. Pan is expressed in viewport pixels around the stage centre.
  void setVideoTransform(double value, Offset pan, {bool persist = false}) {
    final nextZoom = value.clamp(1.0, 3.0).toDouble();
    final size = videoViewportSize;
    final maxPanX = size.width > 0 ? size.width * (nextZoom - 1) / 2 : 0.0;
    final maxPanY = size.height > 0 ? size.height * (nextZoom - 1) / 2 : 0.0;
    final nextPan = nextZoom <= 1.001 || !pan.dx.isFinite || !pan.dy.isFinite
        ? Offset.zero
        : Offset(
            pan.dx.clamp(-maxPanX, maxPanX).toDouble(),
            pan.dy.clamp(-maxPanY, maxPanY).toDouble(),
          );
    final zoomChanged = (videoZoom - nextZoom).abs() >= 0.001;
    final panChanged = (videoPan - nextPan).distance >= 0.5;
    if (!zoomChanged && !panChanged) return;
    videoZoom = nextZoom;
    videoPan = nextPan;
    if (zoomChanged) videoZoomNotifier.value = nextZoom;
    if (panChanged) videoPanNotifier.value = nextPan;
    if (persist) unawaited(_saveSettings());
  }

  void setVideoZoom(double value, {bool persist = true}) {
    final next = value.clamp(1.0, 3.0).toDouble();
    if ((videoZoom - next).abs() < 0.004) return;
    final ratio = next / videoZoom;
    final nextPan = next <= 1.001 ? Offset.zero : videoPan * ratio;
    setVideoTransform(next, nextPan, persist: persist);
  }

  void panVideoBy(Offset delta) {
    final size = videoViewportSize;
    if (size.width <= 0 || size.height <= 0 || videoZoom <= 1.001) return;
    final maxX = size.width * (videoZoom - 1) / 2;
    final maxY = size.height * (videoZoom - 1) / 2;
    setVideoTransform(
      videoZoom,
      Offset(
        (videoPan.dx + delta.dx).clamp(-maxX, maxX).toDouble(),
        (videoPan.dy + delta.dy).clamp(-maxY, maxY).toDouble(),
      ),
    );
  }

  void persistVideoZoom() => unawaited(_saveSettings());

  void rotateImageBy(int quarterTurns) {
    if (currentItem?.kind != MediaKind.image) return;
    imageRotationQuarterTurns = (imageRotationQuarterTurns + quarterTurns) % 4;
    if (imageRotationQuarterTurns < 0) imageRotationQuarterTurns += 4;
    notifyListeners();
  }

  void resetImageTransform() {
    if (currentItem?.kind != MediaKind.image) return;
    zoom = 1.0;
    imagePan = Offset.zero;
    imagePanNotifier.value = Offset.zero;
    imageRotationQuarterTurns = 0;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setBrightness(double value) {
    brightness = value.clamp(-1.0, 1.0).toDouble();
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setContrast(double value) {
    contrast = value.clamp(-1.0, 1.0).toDouble();
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setSaturation(double value) {
    saturation = value.clamp(-1.0, 1.0).toDouble();
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setSubtitleSize(double value) {
    subtitleSize = value.clamp(12, 52).toDouble();
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setSubtitleBackgroundOpacity(double value) {
    subtitleBackgroundOpacity = value.clamp(0.1, 1).toDouble();
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setSubtitleColorValue(int value) {
    subtitleColorValue = value;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setSeekStep(double value) {
    seekStep = value.clamp(3, 90).toDouble();
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setGridMode(bool value) => setMediaViewMode(
    value ? MediaViewMode.grid : MediaViewMode.list,
  );

  void setMediaViewMode(MediaViewMode value) {
    if (mediaViewMode == value) return;
    mediaViewMode = value;
    gridMode = value != MediaViewMode.list;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setAlbumViewMode(MediaViewMode value) {
    if (albumViewMode == value) return;
    albumViewMode = value;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setGroupNavigationEnabled(bool value) {
    if (groupNavigationEnabled == value) return;
    groupNavigationEnabled = value;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setThemeMode(ThemeMode value) {
    if (themeMode == value) return;
    themeMode = value;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setPalette(AccentPalette value) {
    if (palette == value) return;
    palette = value;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setFontScale(double value) {
    final next = value.clamp(_platformMinFontScale(), _platformMaxFontScale()).toDouble();
    if ((fontScale - next).abs() < 0.001) return;
    fontScale = next;
    notifyListeners();
    unawaited(_saveSettings());
  }

  /// Enables/disables the single system media session. The runtime permission
  /// prompt (Android 13+) is requested only when playback is explicitly started.
  void setMediaSessionEnabled(bool value) {
    if (mediaSessionEnabled == value) return;
    mediaSessionEnabled = value;
    notifyListeners();
    unawaited(_saveSettings());
    if (!value) {
      // Keep the current owner so the user can re-enable the session without
      // unexpectedly switching away from a focused MDI audio pane.
      unawaited(_mediaSession.deactivate());
      return;
    }
    final rememberedPlayer = _systemMediaSessionPlayer;
    final rememberedEntry = _systemMediaSessionEntry;
    if (rememberedPlayer != null && rememberedEntry != null &&
        rememberedPlayer.state.playing) {
      unawaited(bindSystemMediaSession(
        rememberedPlayer,
        rememberedEntry,
        primary: _systemMediaSessionPrimary,
      ));
      return;
    }
    final item = currentItem;
    if (item != null &&
        (item.kind == MediaKind.audio || item.kind == MediaKind.video) &&
        (isPlaying || player.state.playing)) {
      unawaited(bindSystemMediaSession(player, item, primary: true));
    }
  }

  /// Bind the focused playback engine to the OS/browser media surface.
  /// Only one player is published at a time, matching native session semantics.
  Future<void> bindSystemMediaSession(
    Player sourcePlayer,
    MediaEntry entry, {
    bool primary = false,
  }) async {
    if (_controllerDisposed ||
        !mediaSessionEnabled ||
        (entry.kind != MediaKind.audio && entry.kind != MediaKind.video)) {
      return;
    }
    _systemMediaSessionPlayer = sourcePlayer;
    _systemMediaSessionEntry = entry;
    _systemMediaSessionPrimary = primary;
    try {
      await _mediaSession.bind(
        player: sourcePlayer,
        title: entry.title,
        artist: entry.artist.isNotEmpty ? entry.artist : entry.albumArtist,
        album: entry.album,
        onPlay: () async {
          if (primary && !isCurrentMediaOpened) {
            await togglePlayback();
          } else {
            await sourcePlayer.play();
          }
        },
        onPause: () async => sourcePlayer.pause(),
        // Stop is mapped to pause to retain the current position and queue.
        onStop: () async => sourcePlayer.pause(),
        onSeekTo: (position) async {
          if (primary) {
            await seekTo(position);
          } else {
            final duration = sourcePlayer.state.duration;
            final bounded = position < Duration.zero
                ? Duration.zero
                : (duration > Duration.zero && position > duration ? duration : position);
            await sourcePlayer.seek(bounded);
          }
        },
        onSkipToNext: primary ? () async => next() : null,
        onSkipToPrevious: primary ? () async => previous() : null,
        onRewind: () async {
          final current = sourcePlayer.state.position - const Duration(seconds: 10);
          await sourcePlayer.seek(current < Duration.zero ? Duration.zero : current);
        },
        onFastForward: () async {
          final current = sourcePlayer.state.position + const Duration(seconds: 10);
          final duration = sourcePlayer.state.duration;
          await sourcePlayer.seek(duration > Duration.zero && current > duration ? duration : current);
        },
      );
    } catch (error) {
      if (!_controllerDisposed) {
        reportStatus(t(
          'کنترل رسانهٔ سیستم‌عامل در این دستگاه فعال نشد؛ پخش داخل برنامه ادامه دارد. ($error)',
          'System media controls could not be activated on this device; in-app playback remains available. ($error)',
        ));
      }
    }
  }

  Future<void> detachSystemMediaSession(Player sourcePlayer) async {
    if (identical(_systemMediaSessionPlayer, sourcePlayer)) {
      _systemMediaSessionPlayer = null;
      _systemMediaSessionEntry = null;
      _systemMediaSessionPrimary = false;
    }
    await _mediaSession.unbindIf(sourcePlayer);
  }

  void setSurfaceMaterial(SurfaceMaterial value) {
    if (surfaceMaterial == value) return;
    surfaceMaterial = value;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setLocale(Locale value) {
    final nextLocale = value.languageCode.toLowerCase() == 'en'
        ? const Locale('en', 'US')
        : const Locale('fa', 'IR');
    if (locale == nextLocale) return;
    locale = nextLocale;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void setSortMode(GallerySort value) {
    sortMode = value;
    notifyListeners();
    unawaited(_saveSettings());
  }

  void toggleFavorite(String id) {
    final index = _library.indexWhere((e) => e.id == id);
    if (index < 0) return;
    _invalidateLibraryCaches();
    _library[index] = _library[index].copyWith(
      favorite: !_library[index].favorite,
    );
    notifyListeners();
    unawaited(_saveCollections());
  }

  Future<String> _uniquePath(String directory, String fileName) async {
    final original = p.basename(fileName);
    final stem = p.basenameWithoutExtension(original);
    final extension = p.extension(original);
    var candidate = p.join(directory, original);
    var suffix = 2;
    while (await uio.File(candidate).exists()) {
      candidate = p.join(directory, '$stem ($suffix)$extension');
      suffix++;
    }
    return candidate;
  }

  Future<void> _relocateFile(String sourcePath, String destinationPath) async {
    final source = uio.File(sourcePath);
    try {
      await source.rename(destinationPath);
    } catch (_) {
      // Cross-volume moves cannot be implemented with rename. Copy first and
      // only delete the source after a successful destination write.
      final destination = await source.copy(destinationPath);
      try {
        await source.delete();
      } catch (_) {
        try {
          await destination.delete();
        } catch (_) {}
        rethrow;
      }
    }
  }

  Future<void> moveToTrash(String id) async {
    final index = _library.indexWhere((entry) => entry.id == id);
    if (index < 0 || isBusy) return;
    final entry = _library[index];
    final originalPath = _directLocalPath(entry.source);
    final canPhysicallyTrash =
        !kIsWeb &&
        (supportsFolderScanning || entry.managedByApp) &&
        entry.assetId == null &&
        originalPath != null;
    final wasCurrent = currentItem?.id == id;
    final wasPlaying = isPlaying;
    var playbackStopped = false;
    var movedPath = entry.source;

    try {
      if (entry.assetId != null &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        if (wasCurrent) {
          await _stopCurrentPlaybackForRemoval();
          playbackStopped = true;
        }
        final permission = await pm.PhotoManager.requestPermissionExtend();
        if (!permission.hasAccess) {
          throw StateError(
            t(
              'دسترسی به کتابخانهٔ رسانه داده نشده است.',
              'Media-library access was not granted.',
            ),
          );
        }
        final asset = await pm.AssetEntity.fromId(entry.assetId!);
        if (asset == null) {
          throw StateError(
            t(
              'رسانه در کتابخانهٔ دستگاه پیدا نشد.',
              'The media asset could not be found in the device library.',
            ),
          );
        }
        var moved = asset.isTrashed;
        if (!moved) {
          final movedIds = await pm.PhotoManager.editor.android.moveToTrash([
            asset,
          ]);
          moved = movedIds.contains(entry.assetId);
        }
        if (!moved) {
          throw StateError(
            t(
              'سیستم انتقال به سطل زباله را تأیید نکرد.',
              'The system did not confirm moving the asset to trash.',
            ),
          );
        }
        _invalidateLibraryCaches();
        _library.removeAt(index);
        _queueIds.remove(entry.id);
        _trash.insert(0, entry.copyWith(inSystemTrash: true));
        if (wasCurrent) {
          _currentIndex = -1;
          position = Duration.zero;
          positionNotifier.value = Duration.zero;
          duration = Duration.zero;
        } else if (_currentIndex > index) {
          _currentIndex--;
        }
        await _saveCollections();
        notifyListeners();
        reportStatus(
          t(
            'رسانه به سطل واقعی Android منتقل شد و از همین‌جا قابل‌بازیابی است.',
            'The asset was moved to real Android system trash and can be restored here.',
          ),
        );
        return;
      }

      if (canPhysicallyTrash) {
        final source = uio.File(originalPath);
        if (!await source.exists()) {
          throw StateError(
            t(
              'فایل اصلی دیگر وجود ندارد؛ مورد به سطل زباله منتقل نشد.',
              'The original file no longer exists; it was not moved to trash.',
            ),
          );
        }
        if (wasCurrent) {
          await _stopCurrentPlaybackForRemoval();
          playbackStopped = true;
        }
        final support = await getApplicationSupportDirectory();
        final trashDirectory = uio.Directory(
          p.join(support.path, appName, 'Trash'),
        );
        await trashDirectory.create(recursive: true);
        movedPath = await _uniquePath(
          trashDirectory.path,
          '${DateTime.now().microsecondsSinceEpoch}_${p.basename(originalPath)}',
        );
        await _relocateFile(originalPath, movedPath);
      } else if (wasCurrent) {
        await _stopCurrentPlaybackForRemoval();
        playbackStopped = true;
      }

      final movedEntry = canPhysicallyTrash
          ? entry.copyWith(
              source: movedPath,
              trashedOriginalSource: originalPath,
              clearAssetId: true,
              sizeBytes: await uio.File(movedPath).length(),
              readBytes: () => uio.File(movedPath).readAsBytes(),
            )
          : entry;
      _invalidateLibraryCaches();
      _library.removeAt(index);
      _queueIds.remove(entry.id);
      _trash.insert(0, movedEntry);
      if (wasCurrent) {
        _currentIndex = -1;
        position = Duration.zero;
        positionNotifier.value = Duration.zero;
        duration = Duration.zero;
      } else if (_currentIndex > index) {
        _currentIndex--;
      }
      await _saveCollections();
      notifyListeners();
      reportStatus(
        canPhysicallyTrash
            ? t(
                'فایل به‌صورت فیزیکی به سطل زبالهٔ خصوصی برنامه منتقل شد؛ امکان بازیابی وجود دارد.',
                'The file was physically moved to the app-private trash and can be restored.',
              )
            : t(
                'مرجع رسانه از کتابخانهٔ برنامه به سطل زباله منتقل شد؛ فایل اصلی به‌دلیل محدودیت دسترسی سیستم‌عامل جابه‌جا نشد.',
                'The media reference was moved to app trash; the original file was not moved because this platform does not expose a writable path.',
              ),
      );
    } catch (error) {
      // Roll back a partial physical move even when the item was not current.
      if (canPhysicallyTrash && movedPath != entry.source) {
        try {
          final stagedFile = uio.File(movedPath);
          final originalFile = uio.File(originalPath);
          if (await stagedFile.exists() && !await originalFile.exists()) {
            await _relocateFile(movedPath, originalPath);
          }
        } catch (_) {
          // Keep the primary error visible; the moved path remains in the
          // diagnostic message below for manual recovery if necessary.
        }
      }
      if (wasCurrent && playbackStopped) {
        await _restorePlaybackAfterCancelledOperation(
          entry,
          wasPlaying: wasPlaying,
        );
      }
      reportError(
        '${t('انتقال به سطل زباله ناموفق بود', 'Move to trash failed')}: $error',
      );
    }
  }

  Future<void> restoreFromTrash(String id) async {
    final index = _trash.indexWhere((entry) => entry.id == id);
    if (index < 0 || isBusy) return;
    final entry = _trash[index];
    if (entry.inSystemTrash) {
      await restoreSystemTrashAsset(entry);
      return;
    }
    try {
      var restored = entry;
      if (entry.trashedOriginalSource != null) {
        final trashedFile = uio.File(entry.source);
        if (!await trashedFile.exists()) {
          throw StateError(
            t(
              'نسخهٔ موجود در سطل زباله پیدا نشد؛ بازیابی انجام نشد.',
              'The trashed file could not be found; restore was cancelled.',
            ),
          );
        }
        final originalPath = entry.trashedOriginalSource!;
        final originalDirectory = p.dirname(originalPath);
        if (!await uio.Directory(originalDirectory).exists()) {
          throw StateError(
            t(
              'پوشهٔ اصلی دیگر وجود ندارد؛ ابتدا آن را در سیستم‌عامل بازسازی کنید.',
              'The original folder no longer exists. Recreate it in the operating system first.',
            ),
          );
        }
        final destinationPath = await _uniquePath(
          originalDirectory,
          p.basename(originalPath),
        );
        await _relocateFile(entry.source, destinationPath);
        restored = entry.copyWith(
          source: destinationPath,
          clearTrashedOriginalSource: true,
          sizeBytes: await uio.File(destinationPath).length(),
          readBytes: () =>
              uio.File(destinationPath).readAsBytes(),
        );
      }
      _trash.removeAt(index);
      _insertLibraryAtStart(restored);
      _enqueueIfPlayable(restored);
      await _saveCollections();
      notifyListeners();
      reportStatus(
        entry.trashedOriginalSource != null
            ? t(
                'فایل به مسیر اصلی (با نام یکتا در صورت تداخل) بازیابی شد.',
                'The file was restored to its original folder, using a unique name if needed.',
              )
            : t(
                'رکورد رسانه به کتابخانهٔ برنامه بازگردانده شد؛ فایل اصلی در محل خود باقی بود.',
                'The media reference was restored; the original file remained in place.',
              ),
      );
    } catch (error) {
      reportError('${t('بازیابی ناموفق بود', 'Restore failed')}: $error');
    }
  }

  Future<void> permanentlyDeleteTrashEntry(String id) async {
    final index = _trash.indexWhere((entry) => entry.id == id);
    if (index < 0 || isBusy) return;
    final entry = _trash[index];
    try {
      if (entry.trashedOriginalSource != null) {
        final file = uio.File(entry.source);
        if (await file.exists()) await file.delete();
      }
      _trash.removeAt(index);
      await _deleteBrowserMediaBytes(entry);
      await _saveCollections();
      notifyListeners();
      reportStatus(
        entry.trashedOriginalSource != null
            ? t(
                'فایل منتقل‌شده از دیسک حذف دائمی شد.',
                'The internally trashed file was permanently deleted from disk.',
              )
            : t(
                'ارجاع از سطل زبالهٔ برنامه حذف شد؛ فایل اصلی تغییر نکرد.',
                'The app-trash reference was removed; the original file was not changed.',
              ),
      );
    } catch (error) {
      reportError(
        '${t('حذف دائمی ناموفق بود', 'Permanent deletion failed')}: $error',
      );
    }
  }

  Future<void> clearTrashRecords() async {
    if (isBusy) return;
    final retained = <MediaEntry>[];
    var deletedFiles = 0;
    var removedReferences = 0;
    var failedFiles = 0;
    var retainedSystemTrash = 0;
    for (final entry in List<MediaEntry>.from(_trash)) {
      if (entry.inSystemTrash) {
        retained.add(entry);
        retainedSystemTrash++;
        continue;
      }
      final original = entry.trashedOriginalSource;
      if (original == null) {
        await _deleteBrowserMediaBytes(entry);
        removedReferences++;
        continue;
      }
      try {
        final file = uio.File(entry.source);
        if (await file.exists()) {
          await file.delete();
          deletedFiles++;
        }
      } catch (_) {
        retained.add(entry);
        failedFiles++;
      }
    }
    _trash
      ..clear()
      ..addAll(retained);
    await _saveCollections();
    notifyListeners();
    reportStatus(
      t(
        'سطل برنامه پاک‌سازی شد: $deletedFiles فایل فیزیکی حذف شد، $removedReferences ارجاع پاک شد، $failedFiles فایل به‌دلیل خطا نگه داشته شد و $retainedSystemTrash رسانه در سطل Android باقی ماند.',
        'App trash cleared: $deletedFiles file(s) permanently deleted, $removedReferences reference(s) removed, $failedFiles file(s) retained after errors, and $retainedSystemTrash Android system-trash item(s) preserved.',
      ),
    );
  }

  void reorderQueue(int oldIndex, int newIndex) {
    // ReorderableListView.onReorderItem already adjusts the insertion index
    // after removing the dragged item. Do not apply the legacy decrement again.
    if (oldIndex < 0 || oldIndex >= _queueIds.length) return;
    if (newIndex < 0 || newIndex >= _queueIds.length) return;
    if (oldIndex == newIndex) return;
    final moved = _queueIds.removeAt(oldIndex);
    _queueIds.insert(newIndex, moved);
    notifyListeners();
    unawaited(_saveCollections());
  }

  void moveToAlbum(String id, String album) {
    final index = _library.indexWhere((e) => e.id == id);
    if (index < 0 || album.trim().isEmpty) return;
    _ensureAlbum(album.trim());
    _invalidateLibraryCaches();
    _library[index] = _library[index].copyWith(album: album.trim(), clearAlbumPath: true);
    notifyListeners();
    unawaited(_saveCollections());
  }

  Future<void> copyOrMoveLocalFile(
    MediaEntry entry, {
    required bool move,
  }) async {
    if (!supportsFolderScanning) {
      reportStatus(
        t(
          'کپی یا انتقال فیزیکی از این مسیر فقط در نسخهٔ دسکتاپ و برای فایل محلی قابل‌دسترسی پشتیبانی می‌شود.',
          'Physical copy/move is available only in the desktop build for directly accessible local files.',
        ),
      );
      return;
    }
    final localPath = _directLocalPath(entry.source);
    if (localPath == null || entry.assetId != null) {
      reportStatus(
        t(
          'این رسانه مسیر فایل محلیِ قابل‌نوشتن ندارد؛ برای فایل‌های کتابخانهٔ سیستم از عملیات خود سیستم‌عامل استفاده کنید.',
          'This item does not expose a writable local file path. Use the operating system for system-library assets.',
        ),
      );
      return;
    }
    var wasCurrent = false;
    var wasPlaying = false;
    var playbackStopped = false;
    String? movedDestinationPath;
    try {
      final source = uio.File(localPath);
      if (!await source.exists()) {
        throw StateError(
          t('فایل اصلی دیگر وجود ندارد.', 'The source file no longer exists.'),
        );
      }
      final selected = await _pickDirectLocalDirectoryPath();
      if (selected == null || selected.trim().isEmpty) return;
      final destinationDirectory = uio.Directory(selected);
      if (!await destinationDirectory.exists()) {
        throw StateError(
          t('پوشهٔ مقصد وجود ندارد.', 'The destination folder does not exist.'),
        );
      }

      final originalName = p.basename(localPath);
      final stem = p.basenameWithoutExtension(originalName);
      final extension = p.extension(originalName);
      var destinationPath = p.join(selected, originalName);
      var sequence = 2;
      while (await uio.File(destinationPath).exists()) {
        destinationPath = p.join(selected, '$stem ($sequence)$extension');
        sequence++;
      }
      movedDestinationPath = destinationPath;

      final currentId = currentItem?.id;
      wasCurrent = move && currentId == entry.id;
      wasPlaying = isPlaying;
      if (wasCurrent) {
        await _stopCurrentPlaybackForRemoval();
        playbackStopped = true;
      }
      if (move) {
        try {
          await source.rename(destinationPath);
        } catch (_) {
          // Rename may fail across volumes; use copy+delete and roll back the copy
          // if deleting the source fails, avoiding an ambiguous partial move.
          final destination = await source.copy(destinationPath);
          try {
            await source.delete();
          } catch (error) {
            try {
              await destination.delete();
            } catch (_) {}
            rethrow;
          }
        }
        final index = _library.indexWhere((item) => item.id == entry.id);
        if (index >= 0) {
          _invalidateLibraryCaches();
          _library[index] = entry.copyWith(
            source: destinationPath,
            clearAssetId: true,
            sizeBytes: await uio.File(destinationPath).length(),
            addedAt: DateTime.now(),
            readBytes: () =>
                uio.File(destinationPath).readAsBytes(),
          );
        }
      } else {
        await source.copy(destinationPath);
        final destination = uio.File(destinationPath);
        final destinationStat = await destination.stat();
        final albumName = p.basename(selected);
        _ensureAlbum(albumName);
        final copiedEntry = entry.copyWith(
          id: 'copy:${DateTime.now().microsecondsSinceEpoch}',
          source: destinationPath,
          clearAssetId: true,
          title: p.basename(destinationPath),
          album: albumName,
          sizeBytes: destinationStat.size,
          addedAt: DateTime.now(),
          favorite: false,
          playCount: 0,
          clearLastPlayedAt: true,
          readBytes: () =>
              uio.File(destinationPath).readAsBytes(),
        );
        _insertLibraryAtStart(copiedEntry);
        _enqueueIfPlayable(copiedEntry);
      }
      final updatedIndex = _library.indexWhere(
        (item) => item.id == (currentId ?? entry.id),
      );
      if (wasCurrent && updatedIndex >= 0) {
        await _restorePlaybackAfterCancelledOperation(
          entry,
          wasPlaying: wasPlaying,
        );
        playbackStopped = false;
      } else if (currentId != null) {
        _currentIndex = _library.indexWhere((item) => item.id == currentId);
      }
      await _saveCollections();
      notifyListeners();
      reportStatus(
        move
            ? t(
                'فایل به‌صورت فیزیکی به پوشهٔ مقصد منتقل شد.',
                'The file was physically moved to the destination folder.',
              )
            : t(
                'یک کپی مستقل از فایل در پوشهٔ مقصد ساخته و به کتابخانه افزوده شد.',
                'A separate file copy was created in the destination folder and added to the library.',
              ),
      );
    } catch (e) {
      if (move && movedDestinationPath != null) {
        try {
          final stagedFile = uio.File(movedDestinationPath);
          final originalFile = uio.File(localPath);
          if (await stagedFile.exists() && !await originalFile.exists()) {
            await _relocateFile(movedDestinationPath, localPath);
          }
        } catch (_) {
          // Keep the primary failure visible. Do not silently delete either copy.
        }
      }
      if (wasCurrent && playbackStopped) {
        await _restorePlaybackAfterCancelledOperation(
          entry,
          wasPlaying: wasPlaying,
        );
      }
      reportError(
        '${move ? t('انتقال فیزیکی ناموفق بود', 'Physical move failed') : t('کپی فیزیکی ناموفق بود', 'Physical copy failed')}: $e',
      );
    }
  }

  Future<void> renameLocalFile(MediaEntry entry, String requestedName) async {
    if (!canRenameLocal(entry)) {
      reportStatus(
        t(
          'تغییرنام فیزیکی فقط برای فایل محلیِ قابل‌دسترسی در نسخهٔ دسکتاپ ممکن است.',
          'Physical rename is available only for directly accessible local files in the desktop build.',
        ),
      );
      return;
    }
    final oldPath = _directLocalPath(entry.source);
    if (oldPath == null || oldPath.isEmpty) {
      reportStatus(
        t(
          'مسیر مستقیم فایل برای تغییرنام در دسترس نیست.',
          'The file does not expose a directly accessible path for renaming.',
        ),
      );
      return;
    }
    final source = uio.File(oldPath);
    var wasCurrent = false;
    var wasPlaying = false;
    var playbackStopped = false;
    var renamedPath = false;
    var libraryUpdated = false;
    String? renamedDestinationPath;
    MediaEntry? renamedEntry;
    try {
      if (!await source.exists()) {
        throw StateError(
          t('فایل اصلی پیدا نشد.', 'The original file could not be found.'),
        );
      }
      var baseName = requestedName.trim();
      if (baseName.isEmpty ||
          baseName == '.' ||
          baseName == '..' ||
          baseName.contains('/') ||
          baseName.contains('\\') ||
          baseName.contains(':') ||
          baseName.contains('\u0000')) {
        throw FormatException(
          t(
            'نام فایل خالی یا نامعتبر است.',
            'The file name is empty or invalid.',
          ),
        );
      }
      final originalExtension = p.extension(oldPath);
      if (originalExtension.isNotEmpty &&
          baseName.toLowerCase().endsWith(originalExtension.toLowerCase())) {
        baseName = baseName
            .substring(0, baseName.length - originalExtension.length)
            .trimRight();
      }
      if (baseName.isEmpty) {
        throw FormatException(
          t(
            'نام فایل باید حداقل یک حرف داشته باشد.',
            'The file name must contain at least one character.',
          ),
        );
      }
      final destinationName = '$baseName$originalExtension';
      final destinationPath = p.join(p.dirname(oldPath), destinationName);
      renamedDestinationPath = destinationPath;
      if (p.normalize(p.absolute(oldPath)) ==
          p.normalize(p.absolute(destinationPath))) {
        reportStatus(
          t('نام فایل تغییری نکرد.', 'The file name was not changed.'),
        );
        return;
      }
      if (await uio.File(destinationPath).exists()) {
        throw StateError(
          t(
            'فایلی با این نام از قبل وجود دارد.',
            'A file with that name already exists.',
          ),
        );
      }
      var index = _library.indexWhere((item) => item.id == entry.id);
      if (index < 0) throw StateError('The library entry no longer exists.');
      wasCurrent = currentItem?.id == entry.id;
      wasPlaying = isPlaying;
      if (wasCurrent) {
        await _stopCurrentPlaybackForRemoval();
        playbackStopped = true;
      }
      // Re-resolve the index after the asynchronous player stop. A concurrent
      // library refresh must not cause a rename to update the wrong item.
      index = _library.indexWhere((item) => item.id == entry.id);
      if (index < 0) throw StateError('The library entry no longer exists.');
      await source.rename(destinationPath);
      renamedPath = true;
      final destinationFile = uio.File(destinationPath);
      final updated = entry.copyWith(
        source: destinationPath,
        title: p.basename(destinationPath),
        sizeBytes: await destinationFile.length(),
        readBytes: () => uio.File(destinationPath).readAsBytes(),
      );
      renamedEntry = updated;
      _invalidateLibraryCaches();
      _library[index] = updated;
      libraryUpdated = true;
      await _saveCollections();
      notifyListeners();
      if (wasCurrent) {
        await _restorePlaybackAfterCancelledOperation(
          updated,
          wasPlaying: wasPlaying,
        );
        playbackStopped = false;
      }
      reportStatus(
        t(
          'نام فایل در پوشهٔ اصلی تغییر کرد؛ پسوند و محتوای فایل حفظ شدند.',
          'The file was renamed in its original folder; its extension and contents were preserved.',
        ),
      );
    } catch (e) {
      final rollbackPath = renamedDestinationPath;
      var originalPathRestored = !renamedPath;
      if (renamedPath && rollbackPath != null && rollbackPath.isNotEmpty) {
        try {
          final destinationFile = uio.File(rollbackPath);
          final originalFile = uio.File(oldPath);
          if (await destinationFile.exists() && !await originalFile.exists()) {
            await _relocateFile(rollbackPath, oldPath);
          }
          originalPathRestored = await originalFile.exists();
        } catch (_) {
          // Keep the primary failure visible. If rollback fails, retain the
          // destination URI in the library rather than pointing at a missing file.
          originalPathRestored = false;
        }
      }
      if (libraryUpdated && originalPathRestored) {
        final currentIndex = _library.indexWhere((item) => item.id == entry.id);
        _invalidateLibraryCaches();
        if (currentIndex >= 0) _library[currentIndex] = entry;
        try {
          await _saveCollections();
        } catch (_) {
          // The in-memory entry is restored even when storage is unavailable.
        }
        notifyListeners();
      } else if (renamedEntry != null && libraryUpdated) {
        // The physical rename could not be rolled back; persist the valid new
        // path so the library never points at a file that no longer exists.
        final currentIndex = _library.indexWhere((item) => item.id == entry.id);
        _invalidateLibraryCaches();
        if (currentIndex >= 0) _library[currentIndex] = renamedEntry;
        try {
          await _saveCollections();
        } catch (_) {
          // Preserve the best available in-memory path.
        }
        notifyListeners();
      }
      if (wasCurrent && playbackStopped) {
        final currentEntry = _library.firstWhere(
          (item) => item.id == entry.id,
          orElse: () => entry,
        );
        await _restorePlaybackAfterCancelledOperation(
          currentEntry,
          wasPlaying: wasPlaying,
        );
      }
      reportError('${t('تغییرنام فایل ناموفق بود', 'File rename failed')}: $e');
    }
  }

  Future<void> exportEntry(MediaEntry entry) async {
    try {
      const maxInMemoryExportBytes = 256 * 1024 * 1024;
      if (entry.sizeBytes > maxInMemoryExportBytes) {
        throw UnsupportedError(
          t(
            'خروجی‌گیری حافظه‌ای برای فایل‌های بیش از ۲۵۶ مگابایت، برای جلوگیری از مصرف بیش از حد RAM انجام نمی‌شود.',
            'In-memory export is capped at 256 MiB to avoid excessive RAM use.',
          ),
        );
      }
      final bytes = await readEntryBytes(
        entry,
        maxBytes: maxInMemoryExportBytes,
      );
      if (bytes.length > maxInMemoryExportBytes) {
        throw UnsupportedError('File exceeds the in-memory export limit.');
      }
      final result = await FilePicker.saveFile(
        fileName: entry.title,
        bytes: bytes,
      );
      if (result != null) {
        reportStatus(
          t(
            'نسخهٔ کپی در مقصد انتخاب‌شده ذخیره شد.',
            'A copy was saved to the selected destination.',
          ),
        );
      }
    } catch (e) {
      reportError('${t('خروجی گرفتن ناموفق بود', 'Export failed')}: $e');
    }
  }

  // FFmpegKit Full is a native plugin (Android/iOS/macOS/Windows/Linux x64).
  // Web intentionally stays on browser-provided APIs and the image editor.
  bool get supportsNativeMediaEditing => !kIsWeb;

  Future<String> _resolveMediaSourceForTranscode(MediaEntry entry) async {
    if (kIsWeb) {
      throw UnsupportedError(
        t(
          'ویرایش و خروجی ویدیو/صوت در نسخهٔ وب به موتور رسانهٔ بومی نیاز دارد؛ از نسخهٔ دسکتاپ یا موبایل استفاده کنید.',
          'Video/audio transcoding requires the native media engine. Use the desktop or mobile application.',
        ),
      );
    }
    if (entry.assetId != null) {
      final asset = await pm.AssetEntity.fromId(entry.assetId!);
      final file = await asset?.file;
      if (file == null) {
        throw StateError(t('فایل اصلی رسانه در کتابخانهٔ سیستم در دسترس نیست.', 'The original system-library media file is unavailable.'));
      }
      return file.path;
    }
    final uri = Uri.tryParse(entry.source.trim());
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (scheme == 'content') {
      // FFmpegKit supports Android SAF/content URIs directly; do not stage a
      // large video in memory or route it through the 256 MiB preview bridge.
      return entry.source;
    }
    if (scheme == 'file') {
      final path = uri!.toFilePath();
      if (!await uio.File(path).exists()) throw StateError('The media source no longer exists.');
      return path;
    }
    if (scheme.isEmpty) {
      if (!await uio.File(entry.source).exists()) throw StateError('The media source no longer exists.');
      return entry.source;
    }
    throw UnsupportedError(t('این منبع رسانه برای خروجی بومی قابل‌دسترسی نیست.', 'This media source cannot be opened by the native export engine.'));
  }

  Future<String> _createManagedExportPath(MediaEntry entry, String extension) async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = uio.Directory(p.join(documents.path, appName, 'Exports'));
    await directory.create(recursive: true);
    final base = p.basenameWithoutExtension(entry.title).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final name = '${base}_edited_${DateTime.now().millisecondsSinceEpoch}.$extension';
    return p.join(directory.path, name);
  }

  Future<void> _registerManagedExport(MediaEntry original, String outputPath, String extension) async {
    final output = uio.File(outputPath);
    if (!await output.exists()) throw StateError('The export engine did not create the output file.');
    final size = await output.length();
    if (size <= 0) throw StateError('The output file is empty.');
    final album = t('خروجی‌های آمیتار', 'Amitar Exports');
    final title = p.basename(outputPath);
    final exported = MediaEntry(
      id: 'managed:${DateTime.now().microsecondsSinceEpoch}:$title',
      source: outputPath,
      title: title,
      extension: extension.toLowerCase(),
      album: album,
      kind: original.kind,
      sizeBytes: size,
      addedAt: DateTime.now(),
      favorite: false,
      artist: original.artist,
      albumArtist: original.albumArtist,
      genre: original.genre,
      managedByApp: true,
      readBytes: () => output.readAsBytes(),
    );
    _ensureAlbum(album);
    _insertLibraryAtStart(exported);
    _enqueueIfPlayable(exported);
    await _saveCollections();
    notifyListeners();
    reportStatus(t('نسخهٔ ویرایش‌شده در آلبوم «$album» ذخیره شد؛ فایل اصلی بدون تغییر باقی ماند.', 'Edited copy saved to the "$album" album; the original file was left unchanged.'));
  }

  Future<void> exportVideoEdit({
    required MediaEntry entry,
    required double startSeconds,
    double? endSeconds,
    required double speed,
    required int rotationDegrees,
    required bool muteAudio,
    required String format,
    required String videoCodec,
    required int quality,
  }) async {
    if (entry.kind != MediaKind.video) return;
    if (!supportsNativeMediaEditing) {
      reportStatus(t('ویرایش خروجی ویدیو در Web در این نسخه پشتیبانی نمی‌شود.', 'Video export editing is not supported in Web in this build.'));
      return;
    }
    final normalizedFormat = format.trim().toLowerCase();
    final normalizedVideoCodec = videoCodec.trim().toLowerCase();
    final codecIsSupported = MediaExportPolicy.supportsVideoCodec(
      normalizedFormat,
      normalizedVideoCodec,
    );
    if (!startSeconds.isFinite || startSeconds < 0 ||
        !speed.isFinite || speed < 0.5 || speed > 2 ||
        !{0, 90, 180, 270}.contains(rotationDegrees) ||
        !codecIsSupported ||
        quality < 1 || quality > 3) {
      reportError(t('قالب، کدک یا مقادیر ویرایش ویدیو معتبر نیستند.', 'The container, codec or video edit values are invalid.'));
      return;
    }
    if (endSeconds != null && (!endSeconds.isFinite || endSeconds <= startSeconds)) {
      reportError(t('زمان پایان باید از زمان شروع بزرگ‌تر باشد.', 'The end time must be greater than the start time.'));
      return;
    }
    if (isBusy) return;
    isBusy = true;
    notifyListeners();
    String? outputPath;
    try {
      final input = await _resolveMediaSourceForTranscode(entry);
      outputPath = await _createManagedExportPath(entry, normalizedFormat);
      final args = <String>['-y', '-i', input, '-ss', startSeconds.toStringAsFixed(3)];
      if (endSeconds != null) args.addAll(['-t', (endSeconds - startSeconds).toStringAsFixed(3)]);
      final filters = <String>[];
      if (rotationDegrees == 90) filters.add('transpose=1');
      if (rotationDegrees == 180) filters.addAll(['hflip', 'vflip']);
      if (rotationDegrees == 270) filters.add('transpose=2');
      if ((speed - 1).abs() > 0.001) filters.add('setpts=PTS/${speed.toStringAsFixed(3)}');
      if (filters.isNotEmpty) args.addAll(['-vf', filters.join(',')]);
      args.addAll(['-map', '0:v:0', '-pix_fmt', 'yuv420p']);
      switch (normalizedVideoCodec) {
        case 'h264':
          const bitratesKbps = <int>[3000, 1800, 900];
          final bitrate = bitratesKbps[quality - 1];
          args.addAll([
            '-c:v', 'libopenh264',
            '-b:v', '${bitrate}k',
            '-maxrate', '${bitrate}k',
            '-bufsize', '${bitrate * 2}k',
          ]);
          break;
        case 'hevc':
          const bitratesKbps = <int>[2400, 1400, 800];
          args.addAll([
            '-c:v', 'libkvazaar',
            '-b:v', '${bitratesKbps[quality - 1]}k',
          ]);
          break;
        case 'av1':
          const av1Crf = <int>[24, 34, 44];
          args.addAll([
            '-c:v', 'libaom-av1',
            '-b:v', '0',
            '-crf', '${av1Crf[quality - 1]}',
            '-cpu-used', '6',
            '-row-mt', '1',
          ]);
          break;
        case 'vp9':
          const vp9Crf = <int>[24, 32, 40];
          args.addAll([
            '-c:v', 'libvpx-vp9',
            '-b:v', '0',
            '-crf', '${vp9Crf[quality - 1]}',
            '-deadline', 'good',
            '-cpu-used', '2',
          ]);
          break;
        case 'mpeg4':
          const mpeg4Quantizer = <int>[2, 5, 8];
          args.addAll([
            '-c:v', 'mpeg4',
            '-q:v', '${mpeg4Quantizer[quality - 1]}',
          ]);
          break;
      }
      if (!muteAudio) {
        final audioFilters = <String>[];
        if ((speed - 1).abs() > 0.001) audioFilters.add('atempo=${speed.toStringAsFixed(3)}');
        if (audioFilters.isNotEmpty) args.addAll(['-af', audioFilters.join(',')]);
        args.addAll(['-map', '0:a:0?']);
        if (normalizedFormat == 'webm') {
          args.addAll(['-c:a', 'libopus', '-b:a', '128k']);
        } else {
          args.addAll(['-c:a', 'aac', '-b:a', '192k']);
        }
      } else {
        args.add('-an');
      }
      args.addAll(['-map_metadata', '0']);
      if (normalizedFormat == 'mp4') args.addAll(['-movflags', '+faststart']);
      args.add(outputPath);
      reportStatus(t('در حال پردازش و خروجی‌گیری ویدیو…', 'Processing and exporting video…'));
      final session = await FFmpegKit.executeWithArguments(args);
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode)) {
        final output = await session.getOutput();
        throw StateError(output?.trim().isNotEmpty == true ? output! : 'FFmpeg video export failed.');
      }
      await _registerManagedExport(entry, outputPath, normalizedFormat);
    } catch (error) {
      if (outputPath != null) {
        try { final file = uio.File(outputPath); if (await file.exists()) await file.delete(); } catch (_) {}
      }
      reportError('${t('ویرایش ویدیو ناموفق بود', 'Video export failed')}: $error');
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  Future<void> exportAudioEdit({
    required MediaEntry entry,
    required double startSeconds,
    double? endSeconds,
    required double speed,
    required double gain,
    required bool normalize,
    required String format,
  }) async {
    if (entry.kind != MediaKind.audio) return;
    if (!supportsNativeMediaEditing) {
      reportStatus(t('ویرایش خروجی صوت در Web در این نسخه پشتیبانی نمی‌شود.', 'Audio export editing is not supported in Web in this build.'));
      return;
    }
    final normalizedFormat = format.trim().toLowerCase();
    if (!startSeconds.isFinite || startSeconds < 0 || !speed.isFinite || speed < 0.5 || speed > 2 || !gain.isFinite || gain < 0 || gain > 3 || !MediaExportPolicy.supportsAudioFormat(normalizedFormat)) {
      reportError(t('مقادیر ویرایش صوت معتبر نیستند.', 'Audio edit values are invalid.'));
      return;
    }
    if (endSeconds != null && (!endSeconds.isFinite || endSeconds <= startSeconds)) {
      reportError(t('زمان پایان باید از زمان شروع بزرگ‌تر باشد.', 'The end time must be greater than the start time.'));
      return;
    }
    if (isBusy) return;
    isBusy = true;
    notifyListeners();
    String? outputPath;
    try {
      final input = await _resolveMediaSourceForTranscode(entry);
      outputPath = await _createManagedExportPath(entry, normalizedFormat);
      final args = <String>['-y', '-i', input, '-ss', startSeconds.toStringAsFixed(3)];
      if (endSeconds != null) args.addAll(['-t', (endSeconds - startSeconds).toStringAsFixed(3)]);
      final filters = <String>[];
      if ((speed - 1).abs() > 0.001) filters.add('atempo=${speed.toStringAsFixed(3)}');
      if ((gain - 1).abs() > 0.001) filters.add('volume=${gain.toStringAsFixed(3)}');
      if (normalize) filters.add('loudnorm=I=-16:TP=-1.5:LRA=11');
      args.addAll(['-vn']);
      if (filters.isNotEmpty) args.addAll(['-af', filters.join(',')]);
      switch (normalizedFormat) {
        case 'mp3': args.addAll(['-c:a', 'libmp3lame', '-q:a', '2']); break;
        case 'm4a': args.addAll(['-c:a', 'aac', '-b:a', '192k']); break;
        case 'wav': args.addAll(['-c:a', 'pcm_s16le']); break;
      }
      args.addAll(['-map_metadata', '0', outputPath]);
      reportStatus(t('در حال پردازش و خروجی‌گیری صوت…', 'Processing and exporting audio…'));
      final session = await FFmpegKit.executeWithArguments(args);
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode)) {
        final output = await session.getOutput();
        throw StateError(output?.trim().isNotEmpty == true ? output! : 'FFmpeg audio export failed.');
      }
      await _registerManagedExport(entry, outputPath, normalizedFormat);
    } catch (error) {
      if (outputPath != null) {
        try { final file = uio.File(outputPath); if (await file.exists()) await file.delete(); } catch (_) {}
      }
      reportError('${t('ویرایش صوت ناموفق بود', 'Audio export failed')}: $error');
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  Future<void> saveEditedImageBytes(MediaEntry entry, Uint8List output) async {
    if (entry.kind != MediaKind.image || output.isEmpty || output.length > 128 * 1024 * 1024) {
      reportError(t('خروجی تصویر نامعتبر یا بیش از حد بزرگ است.', 'Edited image is invalid or exceeds the safe export limit.'));
      return;
    }
    final base = p.basenameWithoutExtension(entry.title).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    try {
      if (supportsSystemMediaLibrary) {
        final permission = await pm.PhotoManager.requestPermissionExtend();
        if (permission.hasAccess) {
          final created = await pm.PhotoManager.editor.saveImage(output, filename: '${base}_edited.jpg');
          final thumb = await created.thumbnailData;
          final album = t('ویرایش‌های آمیتار', 'Amitar Edits');
          _ensureAlbum(album);
          if (!_library.any((item) => item.assetId == created.id)) {
            _insertLibraryAtStart(MediaEntry(
              id: 'system:${created.id}', source: 'photo-manager://${created.id}', assetId: created.id,
              title: '${base}_edited.jpg', extension: 'jpg', album: album, kind: MediaKind.image,
              sizeBytes: output.length, addedAt: DateTime.now(), thumbnailBytes: thumb,
            ));
          }
          await _saveCollections();
          notifyListeners();
          reportStatus(t('نسخهٔ ویرایش‌شده در گالری دستگاه ذخیره شد؛ فایل اصلی تغییر نکرد.', 'Edited copy saved to the device gallery; the original was not changed.'));
          return;
        }
      }
      final saved = await FilePicker.saveFile(fileName: '${base}_edited.jpg', bytes: output);
      if (saved != null) reportStatus(t('نسخهٔ ویرایش‌شده ذخیره شد؛ فایل اصلی تغییر نکرد.', 'Edited copy saved; the original was not changed.'));
    } catch (error) {
      reportError('${t('ذخیرهٔ تصویر ویرایش‌شده ناموفق بود', 'Saving the edited image failed')}: $error');
    }
  }

  Future<void> exportEditedImage(MediaEntry entry) async {
    if (entry.kind != MediaKind.image) return;
    try {
      final bytes = await readEntryBytes(
        entry,
        maxBytes: _maxImageReadBytes * 4,
      );
      if (bytes.length > _maxImageReadBytes * 4) {
        throw UnsupportedError(
          t(
            'تصویر برای ویرایش درون‌برنامه‌ای بیش از حد بزرگ است.',
            'Image is too large for in-app editing.',
          ),
        );
      }
      final decodedRaw = img.decodeImage(bytes);
      if (decodedRaw == null) {
        throw UnsupportedError(
          t(
            'رمزگشای داخلی این قالب را برای ویرایش پیکسلی پشتیبانی نمی‌کند؛ نمایش آن ممکن است همچنان با رمزگشای سیستم انجام شود.',
            'The in-app pixel editor cannot decode this format. System preview may still support it.',
          ),
        );
      }
      final decoded = img.bakeOrientation(decodedRaw);
      final adjusted = img.adjustColor(
        decoded,
        brightness: (1.0 + brightness).clamp(0.0, 2.0),
        contrast: (1.0 + contrast).clamp(0.0, 2.0),
        saturation: (1.0 + saturation).clamp(0.0, 2.0),
      );
      final output = Uint8List.fromList(img.encodeJpg(adjusted, quality: 94));
      final base = p
          .basenameWithoutExtension(entry.title)
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      if (supportsSystemMediaLibrary) {
        final permission = await pm.PhotoManager.requestPermissionExtend();
        if (permission.hasAccess) {
          final created = await pm.PhotoManager.editor.saveImage(
            output,
            filename: '${base}_edited.jpg',
          );
          final thumb = await created.thumbnailData;
          final album = t('ویرایش‌های آمیتار', 'Amitar Edits');
          _ensureAlbum(album);
          if (!_library.any((e) => e.assetId == created.id)) {
            _insertLibraryAtStart(
              MediaEntry(
                id: 'system:${created.id}',
                source: 'photo-manager://${created.id}',
                assetId: created.id,
                title: '${base}_edited.jpg',
                extension: 'jpg',
                album: album,
                kind: MediaKind.image,
                sizeBytes: output.length,
                addedAt: DateTime.now(),
                thumbnailBytes: thumb,
              ),
            );
          }
          await _saveCollections();
          notifyListeners();
          reportStatus(
            t(
              'نسخهٔ ویرایش‌شده در گالری واقعی دستگاه ذخیره شد؛ فایل اصلی تغییر نکرد.',
              'Edited copy saved to the real device photo library; the original was not modified.',
            ),
          );
          return;
        }
      }
      final saved = await FilePicker.saveFile(
        fileName: '${base}_edited.jpg',
        bytes: output,
      );
      if (saved != null) {
        reportStatus(
          t(
            'نسخهٔ ویرایش‌شدهٔ JPEG در مقصد انتخاب‌شده ذخیره شد؛ فایل اصلی تغییر نکرد.',
            'Edited JPEG copy saved to the selected destination; the original was not modified.',
          ),
        );
      }
    } catch (e) {
      reportError(
        '${t('ویرایش و ذخیرهٔ تصویر ناموفق بود', 'Image edit/export failed')}: $e',
      );
    }
  }

  Future<void> captureVideoFrame() async {
    final capturedItem = currentItem;
    if (capturedItem?.kind != MediaKind.video) {
      reportStatus(
        t(
          'برای ثبت فریم، ابتدا یک ویدیو پخش کنید.',
          'Play a video before capturing a frame.',
        ),
      );
      return;
    }
    try {
      final bytes = await player.screenshot(
        format: 'image/jpeg',
        includeLibassSubtitles: true,
      );
      if (bytes == null || bytes.isEmpty) {
        throw StateError(
          t(
            'موتور پخش فریم تصویری ارائه نکرد.',
            'The playback engine did not return a video frame.',
          ),
        );
      }
      final base = p
          .basenameWithoutExtension(capturedItem!.title)
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final name = '${base}_frame_${DateTime.now().millisecondsSinceEpoch}.jpg';
      if (supportsSystemMediaLibrary) {
        final permission = await pm.PhotoManager.requestPermissionExtend();
        if (permission.hasAccess) {
          final asset = await pm.PhotoManager.editor.saveImage(
            bytes,
            filename: name,
          );
          final thumb = await asset.thumbnailData;
          _ensureAlbum(t('تصاویر ثبت‌شده', 'Captured frames'));
          _insertLibraryAtStart(
            MediaEntry(
              id: 'system:${asset.id}',
              source: 'photo-manager://${asset.id}',
              assetId: asset.id,
              title: name,
              extension: 'jpg',
              album: t('تصاویر ثبت‌شده', 'Captured frames'),
              kind: MediaKind.image,
              sizeBytes: bytes.length,
              addedAt: DateTime.now(),
              thumbnailBytes: thumb,
            ),
          );
          await _saveCollections();
          notifyListeners();
          reportStatus(
            t(
              'فریم ویدیو در گالری واقعی دستگاه ذخیره شد.',
              'Video frame saved to the device photo library.',
            ),
          );
          return;
        }
      }
      final saved = await FilePicker.saveFile(fileName: name, bytes: bytes);
      if (saved != null) {
        reportStatus(t('فریم ویدیو ذخیره شد.', 'Video frame saved.'));
      }
    } catch (error) {
      reportError(
        '${t('ثبت فریم ویدیو ناموفق بود', 'Video frame capture failed')}: $error',
      );
    }
  }

  Future<void> loadExternalSubtitle() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['srt', 'ass', 'ssa', 'vtt', 'sub'],
      );
      if (files.isEmpty) return;
      final file = files.first;
      final stagedPath = await _stagePickedFileOnMobile(
        file,
        folder: 'ExternalTracks',
      );
      final subtitleUri =
          stagedPath ??
          (file.path?.isNotEmpty == true ? file.path! : file.uri.toString());
      if (subtitleUri.isEmpty) {
        throw StateError(
          t(
            'نشانی زیرنویس قابل‌خواندن نیست.',
            'The selected subtitle has no readable URI.',
          ),
        );
      }
      await player.setSubtitleTrack(
        SubtitleTrack.uri(subtitleUri, title: file.name),
      );
      reportStatus(t('زیرنویس بارگذاری شد.', 'Subtitle loaded.'));
    } catch (e) {
      reportError(
        '${t('بارگذاری زیرنویس ناموفق بود', 'Subtitle loading failed')}: $e',
      );
    }
  }

  Future<void> loadExternalAudioTrack() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const [
          'aac',
          'ac3',
          'eac3',
          'm4a',
          'mp3',
          'ogg',
          'opus',
          'flac',
          'wav',
          'mka',
        ],
      );
      if (files.isEmpty) return;
      final file = files.first;
      final stagedPath = await _stagePickedFileOnMobile(
        file,
        folder: 'ExternalTracks',
      );
      final audioUri =
          stagedPath ??
          (file.path?.isNotEmpty == true ? file.path! : file.uri.toString());
      if (audioUri.isEmpty) {
        throw StateError(
          t(
            'نشانی ترک صوتی قابل‌خواندن نیست.',
            'The selected audio track has no readable URI.',
          ),
        );
      }
      await player.setAudioTrack(AudioTrack.uri(audioUri, title: file.name));
      reportStatus(
        t('ترک صوتی خارجی بارگذاری شد.', 'External audio track loaded.'),
      );
    } catch (e) {
      reportError(
        '${t('بارگذاری ترک صوتی ناموفق بود', 'External audio track loading failed')}: $e',
      );
    }
  }

  Future<void> disposeController() async {
    if (_controllerDisposed) return;
    _controllerDisposed = true;
    _ThumbnailWorkQueue.setVideoPlaybackPriority(this, false);
    _ThumbnailWorkQueue.setVideoBufferingPriority(this, false);
    _speedRequestGeneration++;
    _pendingPlaybackRate = null;
    _previewSaveTimer?.cancel();
    _previewNotifyTimer?.cancel();
    if (_previewChangesPending) {
      _previewChangesPending = false;
      try {
        await _saveCollections();
      } catch (error) {
        debugPrint('AmitarGalleryPlayer could not flush preview cache on dispose: $error');
      }
    }
    _feedbackDismissTimer?.cancel();
    _feedbackDismissTimer = null;
    _videoOutputResizeTimer?.cancel();
    _videoOutputResizeTimer = null;
    try {
      await _videoOutputResizeChain;
    } catch (_) {
      // A failed optional resize must not prevent player disposal.
    }
    _deviceLibraryChangeDebounce?.cancel();
    _deviceLibraryChangeDebounce = null;
    final changeCallback = _deviceLibraryChangeCallback;
    if (changeCallback != null) {
      pm.PhotoManager.removeChangeCallback(changeCallback);
      _deviceLibraryChangeCallback = null;
      if (_deviceLibraryNotificationsStarted) {
        unawaited(pm.PhotoManager.stopChangeNotify());
      }
    }
    _deviceLibraryNotificationsStarted = false;
    for (final timer in _folderWatchTimers.values) {
      timer.cancel();
    }
    _folderWatchTimers.clear();
    _pendingFolderWatchPaths.clear();
    for (final watcher in _folderWatchers.values) {
      try {
        await watcher.cancel();
      } catch (_) {
        // Continue disposing other watchers.
      }
    }
    _folderWatchers.clear();
    for (final watchers in _linuxDirectoryWatchers.values) {
      for (final watcher in watchers.values) {
        try {
          await watcher.cancel();
        } catch (_) {
          // Continue disposing remaining directory watchers.
        }
      }
    }
    _linuxDirectoryWatchers.clear();
    for (final subscription in _subscriptions) {
      try {
        await subscription.cancel();
      } catch (_) {
        // Continue disposing the remaining resources even if one stream fails.
      }
    }
    try {
      await _speedOperation;
    } catch (_) {
      // A failed optional rate command must not prevent player disposal.
    }
    await _mediaSession.dispose();
    try {
      await player.dispose();
    } catch (_) {
      // The player may already have been released by the host.
    } finally {
      for (final objectUrl in _browserObjectUrls.values) {
        browser_media.MediaObjectUrlBridge.revoke(objectUrl);
      }
      _browserObjectUrls.clear();
      for (final objectUrl in _independentBrowserObjectUrls.values) {
        browser_media.MediaObjectUrlBridge.revoke(objectUrl);
      }
      _independentBrowserObjectUrls.clear();
      positionNotifier.dispose();
      imagePanNotifier.dispose();
      videoZoomNotifier.dispose();
      videoPanNotifier.dispose();
    }
  }

  @override
  void dispose() {
    unawaited(disposeController());
    super.dispose();
  }
}

class AmitarGalleryPlayerApp extends StatefulWidget {
  const AmitarGalleryPlayerApp({super.key});

  @override
  State<AmitarGalleryPlayerApp> createState() => _AmitarGalleryPlayerAppState();
}

class _AmitarGalleryPlayerAppState extends State<AmitarGalleryPlayerApp> {
  AppController? controller;
  Object? startupError;

  @override
  void initState() {
    super.initState();
    try {
      final createdController = AppController();
      controller = createdController;
      unawaited(createdController.initialize());
    } catch (error, stackTrace) {
      startupError = error;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: appName,
          context: ErrorDescription('while creating the application controller'),
        ),
      );
    }
  }

  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeController = controller;
    if (activeController == null) {
      return _StartupFailureApp(
        error: startupError ?? StateError('The application controller is unavailable.'),
      );
    }
    return AnimatedBuilder(
      animation: activeController,
      builder: (context, _) {
        final seed = activeController.accent;

        ThemeData buildTheme(Brightness brightness) {
          final colorScheme = ColorScheme.fromSeed(
            seedColor: seed,
            brightness: brightness,
          );
          return ThemeData(
            useMaterial3: true,
            colorScheme: colorScheme,
            brightness: brightness,
            textTheme: ThemeData(brightness: brightness).textTheme,
            // Icons are glyphs rendered with the same TextScaler as body text. An
            // explicit base size ensures both inherited and size-overridden
            // Material/Fluent icons honour the in-app typography scale.
            iconTheme: IconThemeData(
              size: 24,
              applyTextScaling: true,
              color: colorScheme.onSurfaceVariant,
            ),
            primaryIconTheme: IconThemeData(
              size: 24,
              applyTextScaling: true,
              color: colorScheme.onSurface,
            ),
            scaffoldBackgroundColor: Colors.transparent,
            visualDensity: VisualDensity.standard,
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              centerTitle: false,
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: colorScheme.surface.withValues(alpha: 0.58),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: seed, width: 1.5),
              ),
            ),
            sliderTheme: SliderThemeData(
              activeTrackColor: colorScheme.primary,
              inactiveTrackColor: colorScheme.outlineVariant,
              thumbColor: colorScheme.primary,
              overlayColor: colorScheme.primary.withValues(alpha: 0.14),
              valueIndicatorColor: colorScheme.inverseSurface,
              valueIndicatorTextStyle: TextStyle(color: colorScheme.onInverseSurface),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                disabledBackgroundColor: colorScheme.onSurface.withValues(alpha: 0.12),
                disabledForegroundColor: colorScheme.onSurface.withValues(alpha: 0.38),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: colorScheme.surfaceContainerHighest,
                foregroundColor: colorScheme.onSurface,
                disabledBackgroundColor: colorScheme.onSurface.withValues(alpha: 0.10),
                disabledForegroundColor: colorScheme.onSurface.withValues(alpha: 0.38),
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            segmentedButtonTheme: SegmentedButtonThemeData(
              style: ButtonStyle(
                foregroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? colorScheme.onSecondaryContainer
                      : colorScheme.onSurface),
                backgroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? colorScheme.secondaryContainer
                      : colorScheme.surfaceContainerHighest.withValues(alpha: 0.45)),
                side: WidgetStateProperty.all(BorderSide(color: colorScheme.outlineVariant)),
                shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
              ),
            ),
            checkboxTheme: CheckboxThemeData(
              fillColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected) ? colorScheme.primary : colorScheme.surfaceContainerHighest),
              checkColor: WidgetStateProperty.all(colorScheme.onPrimary),
              side: BorderSide(color: colorScheme.outline),
            ),
            radioTheme: RadioThemeData(
              fillColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected) ? colorScheme.primary : colorScheme.onSurfaceVariant),
            ),
            tooltipTheme: TooltipThemeData(
              decoration: BoxDecoration(
                color: colorScheme.inverseSurface,
                borderRadius: BorderRadius.circular(9),
              ),
              textStyle: TextStyle(color: colorScheme.onInverseSurface),
            ),
            snackBarTheme: SnackBarThemeData(
              backgroundColor: colorScheme.surfaceContainerHighest,
              contentTextStyle: TextStyle(color: colorScheme.onSurface),
              actionTextColor: colorScheme.primary,
              behavior: SnackBarBehavior.floating,
            ),
            bottomSheetTheme: BottomSheetThemeData(
              backgroundColor: colorScheme.surface,
              modalBackgroundColor: colorScheme.surface,
              surfaceTintColor: Colors.transparent,
              showDragHandle: true,
            ),
            listTileTheme: ListTileThemeData(
              iconColor: colorScheme.onSurfaceVariant,
              textColor: colorScheme.onSurface,
              selectedColor: colorScheme.primary,
              selectedTileColor: colorScheme.secondaryContainer.withValues(alpha: 0.52),
            ),
            // Navigation glyphs and labels derive their colours from the
            // active ColorScheme. Never pin them to the user's accent colour:
            // a bright custom accent may be unreadable on either light or dark
            // surfaces, and system mode must switch palettes automatically.
            navigationRailTheme: NavigationRailThemeData(
              backgroundColor: Colors.transparent,
              indicatorColor: colorScheme.secondaryContainer,
              selectedIconTheme: IconThemeData(
                color: colorScheme.onSecondaryContainer,
                size: 24,
                applyTextScaling: true,
              ),
              unselectedIconTheme: IconThemeData(
                color: colorScheme.onSurfaceVariant,
                size: 24,
                applyTextScaling: true,
              ),
              selectedLabelTextStyle: TextStyle(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
              unselectedLabelTextStyle: TextStyle(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            navigationBarTheme: NavigationBarThemeData(
              backgroundColor: Colors.transparent,
              indicatorColor: colorScheme.secondaryContainer,
              iconTheme: WidgetStateProperty.resolveWith<IconThemeData?>((states) {
                final selected = states.contains(WidgetState.selected);
                return IconThemeData(
                  color: selected
                      ? colorScheme.onSecondaryContainer
                      : colorScheme.onSurfaceVariant,
                  size: 24,
                  applyTextScaling: true,
                );
              }),
              labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((states) {
                final selected = states.contains(WidgetState.selected);
                return TextStyle(
                  color: selected
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                );
              }),
            ),
            iconButtonTheme: IconButtonThemeData(
              style: IconButton.styleFrom(
                foregroundColor: colorScheme.onSurface,
                disabledForegroundColor: colorScheme.onSurface.withValues(alpha: 0.38),
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(foregroundColor: colorScheme.primary),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(foregroundColor: colorScheme.onSurface),
            ),
            popupMenuTheme: PopupMenuThemeData(
              color: colorScheme.surface,
              iconColor: colorScheme.onSurface,
              iconSize: 24,
              textStyle: TextStyle(color: colorScheme.onSurface),
              surfaceTintColor: Colors.transparent,
            ),
            dropdownMenuTheme: DropdownMenuThemeData(
              textStyle: TextStyle(color: colorScheme.onSurface),
              inputDecorationTheme: InputDecorationTheme(
                filled: true,
                fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
              ),
            ),
            buttonTheme: ButtonThemeData(
              alignedDropdown: true,
              colorScheme: colorScheme,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            chipTheme: ChipThemeData(
              backgroundColor: colorScheme.surfaceContainerHighest,
              selectedColor: colorScheme.secondaryContainer,
              secondarySelectedColor: colorScheme.secondaryContainer,
              labelStyle: TextStyle(color: colorScheme.onSurface),
              secondaryLabelStyle: TextStyle(color: colorScheme.onSecondaryContainer),
              checkmarkColor: colorScheme.onSecondaryContainer,
              side: BorderSide(color: colorScheme.outlineVariant),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            switchTheme: SwitchThemeData(
              thumbColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected) ? colorScheme.onPrimary : colorScheme.onSurfaceVariant),
              trackColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected) ? colorScheme.primary : colorScheme.surfaceContainerHighest),
            ),
          );
        }

        return MaterialApp(
          title: appName,
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: activeController.themeMode,
          themeAnimationDuration: const Duration(milliseconds: 420),
          themeAnimationCurve: Curves.easeInOutCubicEmphasized,
          locale: activeController.locale,
          supportedLocales: _supportedAppLocales,
          // Use the standalone Material localization types from the same
          // package as MaterialApp and every first-party Material widget.
          // Mixing package:flutter/material.dart widgets with material_ui
          // delegates creates two distinct MaterialLocalizations types and
          // is the root cause of "No MaterialLocalizations found" on Flutter
          // 3.50+ (including Web, desktop and mobile targets).
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          // ProImageEditor and some media/plugin widgets still import the
          // in-framework Material library. Bridge the entire Navigator subtree
          // once so legacy routes, menus, dialogs and overlays resolve the
          // legacy ThemeData and MaterialLocalizations on every platform.
          builder: (context, child) {
            // Apply the user's typography preference above the Navigator so
            // pages, dialogs, menus, tooltips and overlays update immediately.
            // Preserve the platform's nonlinear accessibility text scaler.
            final platformMedia = MediaQuery.maybeOf(context) ?? const MediaQueryData();
            final scaledMedia = platformMedia.copyWith(
              textScaler: _PlatformTextScaler(
                systemScaler: platformMedia.textScaler,
                applicationScale: activeController.fontScale,
              ),
            );
            return MediaQuery(
              data: scaledMedia,
              // Required while ProImageEditor/plugin descendants still use
              // package:flutter/material.dart. Flutter documents this bridge
              // as a temporary migration utility and recommends a narrow
              // deprecated-member ignore until those dependencies migrate.
              // ignore: deprecated_member_use
              child: MaterialUiCompatibilityBridge(
                child: Theme(
                  data: Theme.of(context).copyWith(
                    iconTheme: Theme.of(context).iconTheme.copyWith(applyTextScaling: true),
                    primaryIconTheme: Theme.of(context).primaryIconTheme.copyWith(applyTextScaling: true),
                  ),
                  child: IconTheme(
                    data: Theme.of(context).iconTheme.copyWith(applyTextScaling: true),
                    child: SurfaceMaterialScope(
                    material: activeController.surfaceMaterial,
                    accent: activeController.accent,
                    child: Directionality(
                      textDirection: activeController.isPersian
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                  ),
                ),
              ),
            );
          },
          home: activeController.isReady
              ? (activeController.appLockConfigured && !activeController.isAppUnlocked
                    ? _AppLockScreen(controller: activeController)
                    : MainShell(controller: activeController))
              : _StartupSplashScreen(controller: activeController),
        );
      },
    );
  }
}

class _StartupSplashScreen extends StatelessWidget {
  const _StartupSplashScreen({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: _AmbientBackground(material: c.surfaceMaterial)),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: GlassPanel(
                radius: 32,
                padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 38),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.88, end: 1),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeOutBack,
                      builder: (context, scale, child) => Transform.scale(
                        scale: scale,
                        child: child,
                      ),
                      child: Container(
                        width: 112,
                        height: 112,
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              c.accent.withValues(alpha: 0.30),
                              scheme.surface.withValues(alpha: 0.12),
                            ],
                          ),
                          border: Border.all(color: c.accent.withValues(alpha: 0.52)),
                          boxShadow: [
                            BoxShadow(color: c.accent.withValues(alpha: 0.24), blurRadius: 42, spreadRadius: 4),
                          ],
                        ),
                        child: Image.asset(
                          _appLogoAssetPath,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Icon(Icons.perm_media_rounded, size: 66, color: c.accent),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      appName,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.5),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      c.t('گالری هوشمند و پخش‌کنندهٔ چندرسانه‌ای', 'Smart gallery & multimedia player'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: 180,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: LinearProgressIndicator(minHeight: 4, color: c.accent, backgroundColor: scheme.onSurface.withValues(alpha: 0.08)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      c.t('در حال آماده‌سازی کتابخانه و تنظیمات…', 'Preparing your library and preferences…'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AppLockScreen extends StatefulWidget {
  const _AppLockScreen({required this.controller});
  final AppController controller;

  @override
  State<_AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<_AppLockScreen> {
  final TextEditingController _secretController = TextEditingController();
  String _pattern = '';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _secretController.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_busy) return;
    final c = widget.controller;
    final secret = c.appLockMethod == AppLockMethod.pattern
        ? _pattern
        : _secretController.text;
    final validation = AppLockService.validateSecret(c.appLockMethod, secret);
    if (validation != null) {
      setState(() => _error = c.isPersian
          ? 'اطلاعات ورود کامل نیست.'
          : validation);
      return;
    }
    setState(() { _busy = true; _error = null; });
    final valid = await c.verifyAppLock(secret);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = valid ? null : c.t('رمز واردشده صحیح نیست یا موقتاً محدود شده است.', 'The credential is incorrect or temporarily rate-limited.');
      if (valid) {
        _secretController.clear();
        _pattern = '';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final persian = c.isPersian;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: _AmbientBackground(material: c.surfaceMaterial)),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: GlassPanel(
                radius: 30,
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 74,
                      height: 74,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: [c.accent, scheme.tertiary]),
                        boxShadow: [BoxShadow(color: c.accent.withValues(alpha: .25), blurRadius: 26)],
                      ),
                      child: const Icon(Icons.lock_rounded, color: Colors.white, size: 34),
                    ),
                    const SizedBox(height: 16),
                    Text(appName, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 5),
                    Text(
                      c.t('برای ورود، قفل برنامه را باز کنید.', 'Unlock the application to continue.'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 20),
                    if (c.appLockMethod == AppLockMethod.pattern)
                      _PatternLockPad(
                        onChanged: (value) => setState(() { _pattern = value; _error = null; }),
                      )
                    else
                      TextField(
                        controller: _secretController,
                        autofocus: true,
                        obscureText: true,
                        keyboardType: c.appLockMethod == AppLockMethod.pin ? TextInputType.number : TextInputType.visiblePassword,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => unawaited(_unlock()),
                        decoration: InputDecoration(
                          prefixIcon: Icon(c.appLockMethod == AppLockMethod.pin ? Icons.pin_rounded : Icons.password_rounded),
                          labelText: AppLockService.methodLabel(c.appLockMethod, persian: persian),
                        ),
                      ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: scheme.error, fontSize: 12)),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _unlock,
                        icon: _busy
                            ? const SizedBox.square(dimension: 17, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.lock_open_rounded),
                        label: Text(c.t('ورود امن', 'Unlock')),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      c.t('ورودهای ناموفق به‌صورت موقت محدود می‌شوند.', 'Failed attempts are temporarily rate-limited.'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PatternLockPad extends StatefulWidget {
  const _PatternLockPad({required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  State<_PatternLockPad> createState() => _PatternLockPadState();
}

class _PatternLockPadState extends State<_PatternLockPad> {
  final List<int> _points = <int>[];

  String get _value => _points.join('-');

  void _append(Offset position, Size size) {
    final cellWidth = size.width / 3;
    final cellHeight = size.height / 3;
    final column = (position.dx / cellWidth).floor().clamp(0, 2);
    final row = (position.dy / cellHeight).floor().clamp(0, 2);
    final center = Offset((column + .5) * cellWidth, (row + .5) * cellHeight);
    if ((center - position).distance > math.min(cellWidth, cellHeight) * .62) return;
    final index = row * 3 + column + 1;
    if (_points.contains(index)) return;
    setState(() => _points.add(index));
    widget.onChanged(_value);
  }

  void _start(DragStartDetails details, Size size) {
    setState(_points.clear);
    _append(details.localPosition, size);
  }

  void _update(DragUpdateDetails details, Size size) => _append(details.localPosition, size);

  void _end(DragEndDetails details) => widget.onChanged(_value);

  void _clear() {
    setState(_points.clear);
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) => _start(details, const Size(252, 252)),
          onPanUpdate: (details) => _update(details, const Size(252, 252)),
          onPanEnd: _end,
          child: CustomPaint(
            size: const Size(252, 252),
            painter: _PatternLockPainter(points: _points, color: color),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('${_points.length} / 9', style: Theme.of(context).textTheme.labelSmall),
            const SizedBox(width: 12),
            TextButton.icon(
              onPressed: _clear,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: Text(Localizations.localeOf(context).languageCode == 'fa' ? 'پاک‌کردن' : 'Reset'),
            ),
          ],
        ),
      ],
    );
  }
}

class _PatternLockPainter extends CustomPainter {
  const _PatternLockPainter({required this.points, required this.color});
  final List<int> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final spacingX = size.width / 3;
    final spacingY = size.height / 3;
    final centers = <Offset>[
      for (var row = 0; row < 3; row++)
        for (var column = 0; column < 3; column++)
          Offset((column + .5) * spacingX, (row + .5) * spacingY),
    ];
    final linePaint = Paint()
      ..color = color.withValues(alpha: .72)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (points.length > 1) {
      final path = Path()..moveTo(centers[points.first - 1].dx, centers[points.first - 1].dy);
      for (final point in points.skip(1)) {
        path.lineTo(centers[point - 1].dx, centers[point - 1].dy);
      }
      canvas.drawPath(path, linePaint);
    }
    for (var index = 0; index < centers.length; index++) {
      final selected = points.contains(index + 1);
      canvas.drawCircle(centers[index], 15, Paint()..color = selected ? color.withValues(alpha: .92) : color.withValues(alpha: .16));
      canvas.drawCircle(centers[index], 7, Paint()..color = selected ? Colors.white : color.withValues(alpha: .78));
    }
  }

  @override
  bool shouldRepaint(covariant _PatternLockPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.color != color;
}

Future<String?> _promptAppLockSecret(
  BuildContext context,
  AppController controller, {
  required String title,
}) async {
  final text = TextEditingController();
  var pattern = '';
  var validation = '';
  final method = controller.appLockMethod;
  try {
    return await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (method == AppLockMethod.pattern)
                  _PatternLockPad(onChanged: (value) => setDialogState(() { pattern = value; validation = ''; }))
                else
                  TextField(
                    controller: text,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: method == AppLockMethod.pin ? TextInputType.number : TextInputType.visiblePassword,
                    decoration: InputDecoration(labelText: AppLockService.methodLabel(method, persian: controller.isPersian)),
                  ),
                if (validation.isNotEmpty) Text(validation, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(controller.t('انصراف', 'Cancel'))),
            FilledButton(
              onPressed: () {
                final value = method == AppLockMethod.pattern ? pattern : text.text;
                final error = AppLockService.validateSecret(method, value);
                if (error != null) {
                  setDialogState(() => validation = controller.isPersian ? 'الگو یا رمز کامل نیست.' : error);
                  return;
                }
                Navigator.pop(dialogContext, value);
              },
              child: Text(controller.t('تأیید', 'Continue')),
            ),
          ],
        ),
      ),
    );
  } finally {
    text.dispose();
  }
}

Future<void> _configureAppLock(BuildContext context, AppController c) async {
  if (c.appLockConfigured) {
    final current = await _promptAppLockSecret(
      context,
      c,
      title: c.t('تأیید قفل فعلی', 'Verify current lock'),
    );
    if (current == null || !context.mounted) return;
    final verified = await c.verifyAppLock(current);
    if (!verified || !context.mounted) return;
  }
  if (!context.mounted) return;

  final secret = TextEditingController();
  final confirm = TextEditingController();
  var method = c.appLockConfigured ? c.appLockMethod : AppLockMethod.pin;
  var pattern = '';
  var confirmPattern = '';
  var validation = '';
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(c.t('تنظیم قفل برنامه', 'Configure app lock')),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<AppLockMethod>(
                    segments: [
                      ButtonSegment(value: AppLockMethod.pin, icon: const Icon(Icons.pin_rounded), label: Text(c.t('PIN', 'PIN'))),
                      ButtonSegment(value: AppLockMethod.password, icon: const Icon(Icons.password_rounded), label: Text(c.t('رمز', 'Pass'))),
                      ButtonSegment(value: AppLockMethod.pattern, icon: const Icon(Icons.gesture_rounded), label: Text(c.t('الگو', 'Pattern'))),
                    ],
                    selected: {method},
                    showSelectedIcon: false,
                    onSelectionChanged: (value) => setDialogState(() { method = value.first; validation = ''; }),
                  ),
                  const SizedBox(height: 14),
                  if (method == AppLockMethod.pattern) ...[
                    Text(c.t('الگوی جدید را رسم کنید', 'Draw a new pattern'), textAlign: TextAlign.center),
                    const SizedBox(height: 4),
                    _PatternLockPad(onChanged: (value) => setDialogState(() { pattern = value; validation = ''; })),
                    const Divider(),
                    Text(c.t('برای تأیید دوباره رسم کنید', 'Draw it again to confirm'), textAlign: TextAlign.center),
                    _PatternLockPad(onChanged: (value) => setDialogState(() { confirmPattern = value; validation = ''; })),
                  ] else ...[
                    TextField(
                      controller: secret,
                      autofocus: true,
                      obscureText: true,
                      keyboardType: method == AppLockMethod.pin ? TextInputType.number : TextInputType.visiblePassword,
                      decoration: InputDecoration(labelText: method == AppLockMethod.pin ? c.t('رمز عددی ۶ تا ۱۲ رقمی', '6–12 digit PIN') : c.t('گذرواژه (حداقل ۸ نویسه)', 'Password (at least 8 characters)')),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: confirm,
                      obscureText: true,
                      keyboardType: method == AppLockMethod.pin ? TextInputType.number : TextInputType.visiblePassword,
                      decoration: InputDecoration(labelText: c.t('تکرار رمز', 'Confirm credential')),
                    ),
                  ],
                  if (validation.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(validation, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    c.t('رمز خام ذخیره نمی‌شود؛ فقط مقدار مشتق‌شدهٔ نمک‌دار در فضای امن سیستم ذخیره خواهد شد.', 'The raw credential is not stored; only a salted verifier is kept in platform secure storage.'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(c.t('انصراف', 'Cancel'))),
            FilledButton(
              onPressed: () async {
                final value = method == AppLockMethod.pattern ? pattern : secret.text;
                final repeated = method == AppLockMethod.pattern ? confirmPattern : confirm.text;
                final error = AppLockService.validateSecret(method, value);
                if (error != null) {
                  setDialogState(() => validation = c.isPersian ? 'رمز یا الگو شرایط لازم را ندارد.' : error);
                  return;
                }
                if (value != repeated) {
                  setDialogState(() => validation = c.t('دو مقدار یکسان نیستند.', 'The two credentials do not match.'));
                  return;
                }
                try {
                  await c.configureAppLock(method, value);
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                } catch (error) {
                  setDialogState(() => validation = c.t('ذخیرهٔ امن قفل ناموفق بود: $error', 'Secure storage failed: $error'));
                }
              },
              child: Text(c.t('ذخیرهٔ امن', 'Save securely')),
            ),
          ],
        ),
      ),
    );
  } finally {
    secret.dispose();
    confirm.dispose();
  }
}

Future<void> _removeAppLock(BuildContext context, AppController c) async {
  final secret = await _promptAppLockSecret(context, c, title: c.t('تأیید برای حذف قفل', 'Verify to remove app lock'));
  if (secret == null) return;
  final removed = await c.removeAppLock(secret);
  if (!removed && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(c.t('رمز صحیح نیست.', 'Incorrect credential.'))));
  }
}

Future<void> _openHiddenVault(BuildContext context, AppController c) async {
  if (c.showHidden && c.isVaultUnlocked) {
    c.toggleShowHidden(false);
    return;
  }
  if (!c.appLockConfigured) {
    await _configureAppLock(context, c);
    if (!c.appLockConfigured || !context.mounted) return;
  }
  final secret = await _promptAppLockSecret(context, c, title: c.t('بازکردن گاوصندوق رسانه', 'Unlock hidden-items vault'));
  if (secret == null || !context.mounted) return;
  if (await c.verifyAppLock(secret)) {
    c.isVaultUnlocked = true;
    c.toggleShowHidden(true);
    c.reportStatus(c.t('موارد مخفی تا پایان این نشست قابل مشاهده‌اند.', 'Hidden items are visible for this session only.'));
  } else {
    c.reportStatus(c.t('رمز گاوصندوق صحیح نیست.', 'Vault credential is incorrect.'));
  }
}

class _PageWorkSession {
  _PageWorkSession() : id = ++_nextId;

  static int _nextId = 0;
  final int id;
  bool _active = true;
  bool get isActive => _active;

  void cancel() {
    if (!_active) return;
    _active = false;
    _ThumbnailWorkQueue.wakeCancelledWaiters();
  }
}

class _PageActivityScope extends InheritedWidget {
  const _PageActivityScope({
    required this.session,
    required super.child,
  });

  final _PageWorkSession? session;
  static final _PageWorkSession _standaloneSession = _PageWorkSession();

  static _PageWorkSession? sessionOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_PageActivityScope>();
    if (scope == null) return _standaloneSession;
    final session = scope.session;
    return session != null && session.isActive ? session : null;
  }

  @override
  bool updateShouldNotify(_PageActivityScope oldWidget) =>
      !identical(session, oldWidget.session);
}

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.controller});
  final AppController controller;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  // A session can be opened before MainShell is mounted (for example during
  // startup restoration or an asynchronous queue action). Reflect that state
  // immediately instead of leaving the user with only the mini-player dock.
  int selectedIndex = 0;
  int _lastNonPlayerIndex = 0;
  bool _revealPlayerNavigation = false;
  bool _playerFullscreen = false;
  bool _showLandscapeHeader = true;
  bool _playerNavigationPointerInside = false;
  Timer? _playerNavigationHideTimer;
  late _PageWorkSession _activePageWorkSession;
  late List<Widget> _pages;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    selectedIndex = c.currentItem == null ? 0 : 2;
    _activePageWorkSession = _PageWorkSession();
    _playerFullscreen = c.isPlayerFullscreen;
    _revealPlayerNavigation = selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen;
    _createPages();
    c.onPlayerRequested = () {
      if (!mounted) return;
      c.isPlayerMinimized = false;
      if (selectedIndex != 2) navigate(2);
    };
    c.onPlayerMinimized = _returnToLastNonPlayerPage;
    c.onPlayerFullscreenChanged = _handlePlayerFullscreenChanged;
    if (selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _schedulePlayerNavigationHide();
      });
    }
  }

  void _handlePlayerFullscreenChanged(bool value) {
    if (!mounted || _playerFullscreen == value) return;
    _playerNavigationHideTimer?.cancel();
    setState(() {
      _playerFullscreen = value;
      _revealPlayerNavigation = !value && selectedIndex == 2 && c.autoHidePlayerSidebar;
    });
    if (!value && selectedIndex == 2 && c.autoHidePlayerSidebar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _schedulePlayerNavigationHide();
      });
    }
  }

  void _createPages() {
    _pages = <Widget>[
      AlbumsPage(
        key: const PageStorageKey<String>('gallery-page'),
        controller: c,
        onPlay: () => navigate(2),
      ),
      GalleryPage(
        key: const PageStorageKey<String>('media-page'),
        controller: c,
        onPlay: () => navigate(2),
      ),
      PlayerPage(
        key: const PageStorageKey<String>('player-page'),
        controller: c,
      ),
      TrashPage(
        key: const PageStorageKey<String>('trash-page'),
        controller: c,
      ),
      SettingsPage(
        key: const PageStorageKey<String>('settings-page'),
        controller: c,
        onAboutSelected: () => navigate(5),
      ),
      AboutPage(
        key: const PageStorageKey<String>('about-page'),
        controller: c,
      ),
    ];
  }

  @override
  void didUpdateWidget(covariant MainShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.onPlayerRequested = null;
      oldWidget.controller.onPlayerMinimized = null;
      oldWidget.controller.onPlayerFullscreenChanged = null;
      _activePageWorkSession.cancel();
      _activePageWorkSession = _PageWorkSession();
      _playerNavigationHideTimer?.cancel();
      _createPages();
      selectedIndex = c.currentItem == null ? selectedIndex : 2;
      c.onPlayerRequested = () {
        if (!mounted) return;
        c.isPlayerMinimized = false;
        if (selectedIndex != 2) navigate(2);
      };
      c.onPlayerMinimized = _returnToLastNonPlayerPage;
      c.onPlayerFullscreenChanged = _handlePlayerFullscreenChanged;
      _playerFullscreen = c.isPlayerFullscreen;
      _revealPlayerNavigation = selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen;
      if (selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _schedulePlayerNavigationHide();
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final background = state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden;
    _ThumbnailWorkQueue.setApplicationInBackground(this, background);
    if (state == AppLifecycleState.resumed && c.isAppUnlocked && c.autoScanOnStartup) {
      unawaited(_reconcileAuthorizedMediaOnResume());
    }
  }

  Future<void> _reconcileAuthorizedMediaOnResume() async {
    if (!mounted || !c.isAppUnlocked || !c.autoScanOnStartup) return;
    // Serialize device-library and filesystem-root reconciliation through the
    // controller's single scan lock. This also refreshes Android 14 limited
    // asset selections after the user returns from system Settings.
    if (c.supportsSystemMediaLibrary) {
      await c.scanDeviceLibrary(automatic: true, forceIncremental: true);
    }
    if (!mounted || !c.isAppUnlocked || !c.autoScanOnStartup) return;
    if (c.supportsFolderScanning) {
      await c.rescanSavedFolders(automatic: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playerNavigationHideTimer?.cancel();
    _activePageWorkSession.cancel();
    _ThumbnailWorkQueue.setApplicationInBackground(this, false);
    c.onPlayerRequested = null;
    c.onPlayerMinimized = null;
    c.onPlayerFullscreenChanged = null;
    super.dispose();
  }

  void _returnToLastNonPlayerPage() {
    if (!mounted) return;
    unawaited(c.setPlayerFullscreen(false));
    _activePageWorkSession.cancel();
    _activePageWorkSession = _PageWorkSession();
    _playerNavigationHideTimer?.cancel();
    _playerNavigationPointerInside = false;
    setState(() {
      _playerFullscreen = false;
      selectedIndex = _lastNonPlayerIndex == 2 ? 0 : _lastNonPlayerIndex;
      _revealPlayerNavigation = false;
    });
  }

  Duration _playerNavigationIdleDelay() {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 600 ||
        (size.width > size.height && size.height < 720 && size.width < 1200);
    return Duration(seconds: compact ? 7 : 5);
  }

  void _schedulePlayerNavigationHide() {
    _playerNavigationHideTimer?.cancel();
    if (!mounted ||
        selectedIndex != 2 ||
        _playerFullscreen ||
        !c.autoHidePlayerSidebar ||
        _playerNavigationPointerInside) {
      return;
    }
    _playerNavigationHideTimer = Timer(_playerNavigationIdleDelay(), () {
      if (!mounted ||
          selectedIndex != 2 ||
          _playerFullscreen ||
          !c.autoHidePlayerSidebar ||
          _playerNavigationPointerInside) {
        return;
      }
      if (_revealPlayerNavigation) {
        setState(() => _revealPlayerNavigation = false);
      }
    });
  }

  void _revealPlayerNavigationForInteraction() {
    if (!mounted || selectedIndex != 2 || _playerFullscreen || !c.autoHidePlayerSidebar) {
      return;
    }
    _playerNavigationHideTimer?.cancel();
    if (!_revealPlayerNavigation) {
      setState(() => _revealPlayerNavigation = true);
    }
    _schedulePlayerNavigationHide();
  }

  void _onPlayerNavigationPointerEnter() {
    _playerNavigationPointerInside = true;
    _playerNavigationHideTimer?.cancel();
    if (selectedIndex == 2 && !_playerFullscreen && c.autoHidePlayerSidebar &&
        !_revealPlayerNavigation) {
      setState(() => _revealPlayerNavigation = true);
    }
  }

  void _onPlayerNavigationPointerExit() {
    _playerNavigationPointerInside = false;
    _schedulePlayerNavigationHide();
  }

  void _onPlayerPageHover(PointerHoverEvent event) {
    _revealPlayerNavigationForInteraction();
  }

  void navigate(int index) {
    if (!mounted || index < 0 || index > 5) return;
    if (index == selectedIndex) {
      if (index == 2) _revealPlayerNavigationForInteraction();
      return;
    }
    if (selectedIndex == 2 && index != 2) {
      unawaited(c.setPlayerFullscreen(false));
    }
    _activePageWorkSession.cancel();
    _activePageWorkSession = _PageWorkSession();
    _playerNavigationHideTimer?.cancel();
    _playerNavigationPointerInside = false;
    setState(() {
      if (index != 2) _playerFullscreen = false;
      if (selectedIndex != 2) _lastNonPlayerIndex = selectedIndex;
      if (index != 2 && selectedIndex == 2 && c.currentItem != null) {
        c.isPlayerMinimized = true;
      }
      if (index == 2) c.isPlayerMinimized = false;
      selectedIndex = index;
      _revealPlayerNavigation = index == 2 && c.autoHidePlayerSidebar;
      _showLandscapeHeader = true;
    });
    if (index == 2 && c.autoHidePlayerSidebar && !_playerFullscreen) {
      _schedulePlayerNavigationHide();
    }
  }

  KeyEventResult _handleShellShortcut(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final focusedContext = FocusManager.instance.primaryFocus?.context;
    if (focusedContext != null &&
        focusedContext.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (!(keyboard.isControlPressed || keyboard.isMetaPressed) ||
        !keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final destination = switch (event.logicalKey) {
      LogicalKeyboardKey.digit1 => 0,
      LogicalKeyboardKey.digit2 => 1,
      LogicalKeyboardKey.digit3 => 2,
      LogicalKeyboardKey.digit4 => 3,
      LogicalKeyboardKey.digit5 => 4,
      LogicalKeyboardKey.digit6 => 5,
      _ => null,
    };
    if (destination == null) return KeyEventResult.ignored;
    navigate(destination);
    return KeyEventResult.handled;
  }

  Widget? _buildBottomBar(bool isWide) {
    if (isWide) return null;
    final size = MediaQuery.sizeOf(context);
    final compactLandscape = size.width > size.height && size.height < 720 && size.width < 1200;
    final compact = size.width < 600 || compactLandscape;
    final navigation = _BottomNavigation(
      selectedIndex: selectedIndex,
      onSelect: navigate,
      controller: c,
      compact: compact || selectedIndex == 2,
      compactLandscape: compactLandscape,
    );
    final shouldAutoHide = selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen;
    if (!shouldAutoHide) {
      return SafeArea(top: false, child: navigation);
    }

    final navHeight = compactLandscape ? 42.0 : 52.0;
    final visible = _revealPlayerNavigation;
    return SafeArea(
      top: false,
      child: MouseRegion(
        onEnter: (_) => _onPlayerNavigationPointerEnter(),
        onExit: (_) => _onPlayerNavigationPointerExit(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          height: visible ? navHeight : 9,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  ignoring: !visible,
                  child: AnimatedOpacity(
                    opacity: visible ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(height: navHeight, child: navigation),
                    ),
                  ),
                ),
                if (!visible)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _revealPlayerNavigationForInteraction,
                    child: Center(
                      child: Container(
                        width: 42,
                        height: 3,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.46),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _handleGalleryScroll(UserScrollNotification notification) {
    final size = MediaQuery.sizeOf(context);
    final compactLandscape = size.width > size.height && size.height < 720 && size.width < 1200;
    if (!compactLandscape || (selectedIndex != 0 && selectedIndex != 1)) {
      if (!_showLandscapeHeader) setState(() => _showLandscapeHeader = true);
      return false;
    }
    var show = _showLandscapeHeader;
    if (notification.direction == ScrollDirection.reverse) show = false;
    if (notification.direction == ScrollDirection.forward) show = true;
    if (notification.metrics.pixels <= notification.metrics.minScrollExtent + 1) {
      show = true;
    }
    if (show != _showLandscapeHeader) {
      setState(() => _showLandscapeHeader = show);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final playerFullscreen = selectedIndex == 2 && _playerFullscreen;
    final isWide = width >= 920 && !playerFullscreen;
    final hidePlayerRail =
        isWide && selectedIndex == 2 && c.autoHidePlayerSidebar;
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) => _handleShellShortcut(event),
      child: SurfaceMaterialScope(
        material: c.surfaceMaterial,
        accent: c.accent,
        child: Stack(
        // Force the shell to occupy the complete route viewport. Without an
        // expanding Stack, a positioned mini-player can be measured against a
        // smaller intrinsic child and appear halfway up a tall browser window.
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: _AmbientBackground(material: c.surfaceMaterial)),
          Positioned.fill(
            child: Scaffold(
              backgroundColor: Colors.transparent,
            body: SafeArea(
              top: !playerFullscreen,
              bottom: !playerFullscreen,
              child: Column(
                children: [
                  if (!playerFullscreen)
                    AnimatedSize(
                      duration: const Duration(milliseconds: 190),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: (width < 920 &&
                              MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height &&
                              MediaQuery.sizeOf(context).height < 720 &&
                              MediaQuery.sizeOf(context).width < 1200 &&
                              !_showLandscapeHeader)
                          ? const SizedBox.shrink()
                          : _TopHeader(controller: c, onNavigate: navigate),
                    ),
                  if (!playerFullscreen &&
                      (c.lastError != null || c.statusMessage != null))
                    _FeedbackStrip(
                      message: c.lastError ?? c.statusMessage!,
                      isError: c.lastError != null,
                      isBusy: c.isBusy,
                      onClose: c.dismissMessage,
                    ),
                  Expanded(
                    child: Row(
                      children: [
                        if (isWide && !playerFullscreen && !hidePlayerRail)
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 14),
                            child: _SideNavigation(
                              selectedIndex: selectedIndex,
                              onSelect: navigate,
                              controller: c,
                            ),
                          ),
                        Expanded(
                          // Keep every destination mounted with stable identity.
                          // IndexedStack paints only the selected tab; TickerMode
                          // and ExcludeFocus suspend inactive page activity.
                          // Playback lives in AppController, independently of tabs.
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Builder(
                                builder: (pageContext) {
                                  Widget pageContent = NotificationListener<UserScrollNotification>(
                                    onNotification: _handleGalleryScroll,
                                    child: RepaintBoundary(
                                      child: ClipRect(
                                        child: IndexedStack(
                                          index: selectedIndex,
                                          sizing: StackFit.expand,
                                          children: [
                                            for (var index = 0; index < _pages.length; index++)
                                              TickerMode(
                                                enabled: index == selectedIndex,
                                                child: ExcludeFocus(
                                                  excluding: index != selectedIndex,
                                                  child: _PageActivityScope(
                                                    session: index == selectedIndex
                                                        ? _activePageWorkSession
                                                        : null,
                                                    child: _pages[index],
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                  if (selectedIndex == 2 && !playerFullscreen && c.autoHidePlayerSidebar) {
                                    pageContent = MouseRegion(
                                      opaque: false,
                                      onHover: _onPlayerPageHover,
                                      child: Listener(
                                        behavior: HitTestBehavior.translucent,
                                        onPointerDown: (_) => _revealPlayerNavigationForInteraction(),
                                        onPointerSignal: (_) => _revealPlayerNavigationForInteraction(),
                                        child: pageContent,
                                      ),
                                    );
                                  }
                                  return pageContent;
                                },
                              ),
                              if (!playerFullscreen && hidePlayerRail) ...[
                                PositionedDirectional(
                                  start: 0,
                                  top: 0,
                                  bottom: 0,
                                  width: 10,
                                  child: MouseRegion(
                                    onEnter: (_) => _revealPlayerNavigationForInteraction(),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                                AnimatedPositionedDirectional(
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                  start: _revealPlayerNavigation ? 0 : -62,
                                  top: 0,
                                  bottom: 0,
                                  width: 62,
                                  child: MouseRegion(
                                    onEnter: (_) => _onPlayerNavigationPointerEnter(),
                                    onExit: (_) => _onPlayerNavigationPointerExit(),
                                    child: AnimatedOpacity(
                                      opacity: _revealPlayerNavigation ? 1 : 0,
                                      duration: const Duration(milliseconds: 180),
                                      child: IgnorePointer(
                                        ignoring: !_revealPlayerNavigation,
                                        child: SizedBox(
                                          width: 62,
                                          child: _SideNavigation(
                                            selectedIndex: selectedIndex,
                                            onSelect: navigate,
                                            controller: c,
                                            compact: true,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!playerFullscreen && width >= 600)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 16, 5),
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          '$appName  ·  ${c.creatorDisplayName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.62),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
              bottomNavigationBar: playerFullscreen ? null : _buildBottomBar(isWide),
            ),
          ),
          if (!playerFullscreen && c.currentItem != null && selectedIndex != 2)
            Positioned(
              left: 0,
              right: 0,
              bottom: isWide ? 36 : (width < 600 ? 98 : 82),
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(MediaQuery.sizeOf(context).width - 28, 520),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: _MiniPlayerDock(
                        controller: c,
                        onOpenPlayer: c.restorePlayer,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
        ),
      ),
    );
  }
}

class SurfaceMaterialScope extends InheritedWidget {
  const SurfaceMaterialScope({
    super.key,
    required this.material,
    required this.accent,
    required super.child,
  });

  final SurfaceMaterial material;
  final Color accent;

  static SurfaceMaterialScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SurfaceMaterialScope>();

  static SurfaceMaterial resolveMaterial(
    SurfaceMaterial requested,
    double width,
  ) {
    if (requested != SurfaceMaterial.auto) return requested;
    return width < 720 ? SurfaceMaterial.acrylic : SurfaceMaterial.micaAlt;
  }

  static SurfaceMaterial resolveOf(BuildContext context) {
    final scope = maybeOf(context);
    final chosen = scope?.material ?? SurfaceMaterial.auto;
    return resolveMaterial(chosen, MediaQuery.sizeOf(context).width);
  }

  @override
  bool updateShouldNotify(SurfaceMaterialScope oldWidget) =>
      material != oldWidget.material || accent != oldWidget.accent;
}

class _AmbientBackground extends StatefulWidget {
  const _AmbientBackground({required this.material});
  final SurfaceMaterial material;

  @override
  State<_AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<_AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController animation;
  bool _reduceMotion = true;

  @override
  void initState() {
    super.initState();
    animation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 42),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion == _reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      animation.stop();
      animation.value = 0.18;
    } else {
      animation.repeat();
    }
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  Widget _layers(ColorScheme scheme, Brightness brightness, double phase) {
    final dark = brightness == Brightness.dark;
    final base = dark ? const Color(0xFF080B16) : const Color(0xFFF1F4FB);
    final material = SurfaceMaterialScope.resolveMaterial(
      widget.material,
      MediaQuery.sizeOf(context).width,
    );
    final strength = switch (material) {
      SurfaceMaterial.micaAlt => dark ? 0.17 : 0.095,
      SurfaceMaterial.acrylic => dark ? 0.25 : 0.145,
      SurfaceMaterial.aeroGlass => dark ? 0.31 : 0.18,
      SurfaceMaterial.auto => dark ? 0.20 : 0.12,
    };
    final orbA = Alignment(math.sin(phase) * 0.70, math.cos(phase * 0.79) * 0.58);
    final orbB = Alignment(math.cos(phase * 0.63) * -0.66, math.sin(phase * 0.91) * 0.68);
    final orbC = Alignment(math.sin(phase * 0.47 + 1.1) * 0.35, math.cos(phase * 0.57) * -0.48);

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(decoration: BoxDecoration(color: base)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: orbA,
              radius: 1.25,
              colors: [
                scheme.primary.withValues(alpha: strength),
                scheme.tertiary.withValues(alpha: strength * 0.52),
                base.withValues(alpha: 0),
              ],
              stops: const [0, 0.44, 1],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: orbB,
              radius: 1.08,
              colors: [
                scheme.secondary.withValues(alpha: strength * (dark ? 0.82 : 0.68)),
                base.withValues(alpha: 0),
              ],
            ),
          ),
        ),
        if (material != SurfaceMaterial.micaAlt)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: orbC,
                radius: 0.92,
                colors: [
                  scheme.tertiary.withValues(alpha: strength * 0.42),
                  base.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        CustomPaint(
          painter: _AmbientVeilPainter(
            color: scheme.onSurface.withValues(alpha: dark ? 0.043 : 0.032),
            phase: phase,
            aero: material == SurfaceMaterial.aeroGlass,
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                base.withValues(alpha: dark ? 0.17 : 0.07),
                base.withValues(alpha: 0),
                base.withValues(alpha: dark ? 0.28 : 0.13),
              ],
              stops: const [0, 0.46, 1],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    if (_reduceMotion) {
      return RepaintBoundary(child: _layers(scheme, brightness, 0.18));
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) => _layers(
          scheme,
          brightness,
          animation.value * math.pi * 2,
        ),
      ),
    );
  }
}

class _AmbientVeilPainter extends CustomPainter {
  const _AmbientVeilPainter({
    required this.color,
    required this.phase,
    required this.aero,
  });

  final Color color;
  final double phase;
  final bool aero;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = aero ? 1.1 : 0.75;
    final path = Path();
    final waves = aero ? 5 : 3;
    for (var i = 0; i < waves; i++) {
      final yBase = size.height * (0.19 + i * 0.16);
      path.moveTo(0, yBase);
      for (var x = 0.0; x <= size.width; x += 20) {
        final y = yBase +
            math.sin((x / size.width) * math.pi * 2 + phase + i * 0.8) *
                (aero ? 9.0 : 5.0);
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);

    // A low-contrast technical lattice gives the background depth without
    // competing with gallery thumbnails or the floating player surfaces.
    final dotPaint = Paint()..color = color.withValues(alpha: color.a * (aero ? 1.75 : 0.95));
    const spacing = 54.0;
    final driftX = math.sin(phase * 0.32) * 11.0;
    final driftY = math.cos(phase * 0.27) * 8.0;
    for (var y = 26.0; y < size.height; y += spacing) {
      for (var x = 24.0; x < size.width; x += spacing) {
        final wave = math.sin((x / size.width) * math.pi * 2 + phase + y / size.height);
        final radius = 0.8 + (wave + 1) * (aero ? 0.72 : 0.35);
        canvas.drawCircle(Offset(x + driftX, y + driftY), radius, dotPaint);
      }
    }

    final orbitPaint = Paint()
      ..color = color.withValues(alpha: color.a * (aero ? 1.8 : 0.75))
      ..style = PaintingStyle.stroke
      ..strokeWidth = aero ? 0.85 : 0.55;
    final orbitCenter = Offset(size.width * (0.76 + math.sin(phase * 0.21) * 0.035), size.height * (0.30 + math.cos(phase * 0.19) * 0.04));
    canvas.save();
    canvas.translate(orbitCenter.dx, orbitCenter.dy);
    canvas.rotate(phase * 0.035);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: size.width * 0.56, height: size.height * 0.24), orbitPaint);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: size.width * 0.42, height: size.height * 0.34), orbitPaint..strokeWidth = 0.45);
    canvas.restore();

    if (aero) {
      final rim = Paint()
        ..color = color.withValues(alpha: color.a * 1.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65;
      canvas.drawLine(Offset(size.width * 0.10, size.height * 0.10), Offset(size.width * 0.90, size.height * 0.13), rim);
      final arcPaint = Paint()..color = color.withValues(alpha: color.a * 1.4)..style = PaintingStyle.stroke..strokeWidth = 0.7;
      canvas.drawArc(Rect.fromCircle(center: Offset(size.width * 0.10, size.height * 0.84), radius: size.shortestSide * 0.18), phase * 0.1, math.pi * 0.72, false, arcPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientVeilPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.color != color || oldDelegate.aero != aero;
}

Widget _glassBackdrop({required double sigma, required Widget child}) {
  if (sigma <= 0.01) return child;
  return BackdropFilter(
    filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    child: child,
  );
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.margin,
    this.blur,
    this.material,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final EdgeInsetsGeometry? margin;
  final double? blur;
  final SurfaceMaterial? material;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final compact = MediaQuery.sizeOf(context).shortestSide < 600;
    final scope = SurfaceMaterialScope.maybeOf(context);
    final resolved = material ?? SurfaceMaterialScope.resolveOf(context);
    final accent = scope?.accent ?? scheme.primary;
    final preferredBlur = blur ?? switch (resolved) {
      SurfaceMaterial.micaAlt => 8.0,
      SurfaceMaterial.acrylic => 17.0,
      SurfaceMaterial.aeroGlass => 22.0,
      SurfaceMaterial.auto => 12.0,
    };
    final sigma = compact ? math.min(preferredBlur, 12.0).toDouble() : preferredBlur;

    final fillTop = switch (resolved) {
      SurfaceMaterial.micaAlt => scheme.surface.withValues(alpha: dark ? 0.86 : 0.90),
      SurfaceMaterial.acrylic => scheme.surface.withValues(alpha: dark ? 0.58 : 0.70),
      SurfaceMaterial.aeroGlass => scheme.surface.withValues(alpha: dark ? 0.48 : 0.60),
      SurfaceMaterial.auto => scheme.surface.withValues(alpha: dark ? 0.68 : 0.78),
    };
    final fillBottom = switch (resolved) {
      SurfaceMaterial.micaAlt => scheme.surface.withValues(alpha: dark ? 0.78 : 0.84),
      SurfaceMaterial.acrylic => Color.alphaBlend(
          accent.withValues(alpha: dark ? 0.10 : 0.07),
          scheme.surface.withValues(alpha: dark ? 0.46 : 0.58),
        ),
      SurfaceMaterial.aeroGlass => Color.alphaBlend(
          accent.withValues(alpha: dark ? 0.15 : 0.11),
          scheme.surface.withValues(alpha: dark ? 0.36 : 0.49),
        ),
      SurfaceMaterial.auto => scheme.surface.withValues(alpha: dark ? 0.54 : 0.66),
    };
    final borderAlpha = switch (resolved) {
      SurfaceMaterial.micaAlt => dark ? 0.30 : 0.38,
      SurfaceMaterial.acrylic => dark ? 0.42 : 0.50,
      SurfaceMaterial.aeroGlass => dark ? 0.56 : 0.64,
      SurfaceMaterial.auto => dark ? 0.36 : 0.46,
    };
    final highlightAlpha = switch (resolved) {
      SurfaceMaterial.micaAlt => dark ? 0.07 : 0.18,
      SurfaceMaterial.acrylic => dark ? 0.15 : 0.32,
      SurfaceMaterial.aeroGlass => dark ? 0.29 : 0.56,
      SurfaceMaterial.auto => dark ? 0.10 : 0.22,
    };

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.15 : 0.055),
            blurRadius: resolved == SurfaceMaterial.micaAlt ? 18 : 28,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: accent.withValues(alpha: dark ? 0.055 : 0.035),
            blurRadius: 30,
            spreadRadius: -9,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: _glassBackdrop(
          sigma: sigma,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [fillTop, fillBottom],
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: Color.alphaBlend(
                  Colors.white.withValues(alpha: highlightAlpha * 0.32),
                  scheme.outlineVariant.withValues(alpha: borderAlpha),
                ),
              ),
            ),
            child: Stack(
              children: [
                if (resolved == SurfaceMaterial.acrylic ||
                    resolved == SurfaceMaterial.aeroGlass)
                  PositionedDirectional(
                    start: 1,
                    end: 1,
                    top: 1,
                    height: math.max(18.0, radius * 0.72).toDouble(),
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(radius - 1),
                          ),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.white.withValues(alpha: highlightAlpha),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(padding: padding, child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniPlayerDock extends StatelessWidget {
  const _MiniPlayerDock({
    required this.controller,
    required this.onOpenPlayer,
  });

  final AppController controller;
  final VoidCallback onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final entry = c.currentItem;
    if (entry == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 600;

    void selectAction(String action) {
      switch (action) {
        case 'previous':
          unawaited(c.previous());
          break;
        case 'next':
          unawaited(c.next());
          break;
        case 'restore':
          onOpenPlayer();
          break;
        case 'close':
          unawaited(c.closeCurrentMedia());
          break;
        case 'play':
          unawaited(c.togglePlayback());
          break;
      }
    }

    return GlassPanel(
      padding: EdgeInsetsDirectional.fromSTEB(
        compact ? 7 : 10,
        compact ? 5 : 8,
        compact ? 6 : 10,
        compact ? 5 : 7,
      ),
      radius: compact ? 17 : 22,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(compact ? 10 : 13),
                child: SizedBox(
                  width: compact ? 36 : 44,
                  height: compact ? 36 : 44,
                  child: _Thumbnail(entry: entry, controller: c),
                ),
              ),
              SizedBox(width: compact ? 7 : 10),
              Expanded(
                child: Semantics(
                  button: true,
                  label: c.t('بازکردن صفحهٔ پخش', 'Open player'),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onOpenPlayer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontSize: compact ? 11.5 : null,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            entry.artist.isNotEmpty
                                ? entry.artist
                                : c.isBuffering
                                    ? c.t('در حال بارگذاری', 'Loading media')
                                    : c.isPlaying
                                        ? c.t('در حال پخش', 'Now playing')
                                        : c.t('متوقف', 'Paused'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: compact ? 9.5 : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (compact) ...[
                if (MediaControlPolicy.isPlayable(entry.kind))
                  IconButton.filledTonal(
                    tooltip: c.isPlaying ? c.t('مکث', 'Pause') : c.t('پخش', 'Play'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(width: 38, height: 38),
                    padding: EdgeInsets.zero,
                    onPressed: () => selectAction('play'),
                    icon: Icon(c.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 20),
                  ),
                PopupMenuButton<String>(
                  tooltip: c.t('عملیات رسانه', 'Media actions'),
                  onSelected: selectAction,
                  icon: const Icon(Icons.more_vert_rounded, size: 21),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'previous', child: Text(c.t('رسانهٔ قبلی', 'Previous media'))),
                    if (MediaControlPolicy.isPlayable(entry.kind))
                      PopupMenuItem(value: 'play', child: Text(c.isPlaying ? c.t('مکث', 'Pause') : c.t('پخش', 'Play'))),
                    PopupMenuItem(value: 'next', child: Text(c.t('رسانهٔ بعدی', 'Next media'))),
                    PopupMenuItem(value: 'restore', child: Text(c.t('بازکردن پخش‌کننده', 'Open player'))),
                    PopupMenuItem(value: 'close', child: Text(c.t('بستن رسانه', 'Close media'))),
                  ],
                ),
              ] else ...[
                IconButton(
                  tooltip: c.t('قبلی', 'Previous'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => selectAction('previous'),
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                if (MediaControlPolicy.isPlayable(entry.kind))
                  IconButton.filledTonal(
                    tooltip: c.isPlaying ? c.t('مکث', 'Pause') : c.t('پخش', 'Play'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => selectAction('play'),
                    icon: Icon(c.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                IconButton(
                  tooltip: c.t('بازگردانی پنجرهٔ پخش', 'Restore player'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onOpenPlayer,
                  icon: const Icon(Icons.open_in_full_rounded),
                ),
                IconButton(
                  tooltip: c.t('بعدی', 'Next'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => selectAction('next'),
                  icon: const Icon(Icons.skip_next_rounded),
                ),
                IconButton(
                  tooltip: c.t('بستن رسانه', 'Close media'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => selectAction('close'),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ],
          ),
          if (MediaControlPolicy.isPlayable(entry.kind)) ...[
            SizedBox(height: compact ? 3 : 4),
            ValueListenableBuilder<Duration>(
              valueListenable: c.positionNotifier,
              builder: (context, position, _) {
                final total = c.duration.inMilliseconds;
                final progress = total <= 0
                    ? 0.0
                    : (position.inMilliseconds / total).clamp(0.0, 1.0).toDouble();
                return ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: compact ? 2 : 3,
                    backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
                    color: c.accent,
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// A settings gear with a compact badge that reflects the active appearance
/// mode. System mode combines day and night glyphs so it is distinct from an
/// explicit light or dark choice.
class _AppearanceSettingsIcon extends StatelessWidget {
  const _AppearanceSettingsIcon({required this.mode});

  final ThemeMode mode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Widget indicator = switch (mode) {
      ThemeMode.light => Icon(
        FluentIcons.weather_sunny_16_regular,
        size: 12,
        color: scheme.onPrimaryContainer,
      ),
      ThemeMode.dark => Icon(
        FluentIcons.weather_moon_16_regular,
        size: 12,
        color: scheme.onPrimaryContainer,
      ),
      ThemeMode.system => Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(FluentIcons.weather_sunny_16_regular, size: 8, color: scheme.onPrimaryContainer),
          Icon(FluentIcons.weather_moon_16_regular, size: 8, color: scheme.onPrimaryContainer),
        ],
      ),
    };

    return SizedBox(
      width: 30,
      height: 30,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: Icon(
              FluentIcons.settings_24_regular,
              size: 24,
              color: scheme.onSurface,
            ),
          ),
          PositionedDirectional(
            end: -1,
            bottom: -1,
            child: Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.surface, width: 1.4),
              ),
              alignment: Alignment.center,
              child: indicator,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopHeader extends StatelessWidget {
  const _TopHeader({required this.controller, required this.onNavigate});
  final AppController controller;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < 600;
    final density = isMobile ? VisualDensity.compact : VisualDensity.standard;

    PopupMenuItem<String> menuItem(
      String value,
      IconData icon,
      String label,
    ) => PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 11),
          Expanded(child: Text(label)),
        ],
      ),
    );

    PopupMenuItem<ThemeMode> themeItem(
      ThemeMode value,
      IconData icon,
      String label,
    ) => PopupMenuItem<ThemeMode>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 11),
          Expanded(child: Text(label)),
          if (c.themeMode == value) const Icon(Icons.check_rounded, size: 18),
        ],
      ),
    );

    return GlassPanel(
      margin: EdgeInsetsDirectional.fromSTEB(
        isMobile ? 8 : 16,
        isMobile ? 4 : 9,
        isMobile ? 8 : 16,
        isMobile ? 4 : 8,
      ),
      padding: EdgeInsetsDirectional.fromSTEB(
        isMobile ? 7 : 12,
        isMobile ? 5 : 7,
        isMobile ? 5 : 7,
        isMobile ? 5 : 7,
      ),
      radius: isMobile ? 18 : 23,
      child: Row(
        children: [
          Container(
            width: isMobile ? 34 : 40,
            height: isMobile ? 34 : 40,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(isMobile ? 11 : 13),
              color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.52),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.38),
              ),
            ),
            child: Image.asset(
              _appLogoAssetPath,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(FluentIcons.image_24_regular),
            ),
          ),
          SizedBox(width: isMobile ? 7 : 10),
          Expanded(
            child: Text(
              appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontSize: isMobile ? 13 : 15,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.25,
              ),
            ),
          ),
          PopupMenuButton<ThemeMode>(
            padding: EdgeInsets.zero,
            iconSize: isMobile ? 21 : 24,
            tooltip: c.t('تنظیمات حالت نمایش', 'Appearance settings'),
            icon: _AppearanceSettingsIcon(mode: c.themeMode),
            onSelected: c.setThemeMode,
            itemBuilder: (_) => [
              themeItem(ThemeMode.system, FluentIcons.system_24_regular, c.t('پیروی از سیستم', 'Follow system')),
              themeItem(ThemeMode.light, FluentIcons.weather_sunny_16_regular, c.t('حالت روشن', 'Light mode')),
              themeItem(ThemeMode.dark, FluentIcons.weather_moon_16_regular, c.t('حالت تاریک', 'Dark mode')),
            ],
          ),
          Tooltip(
            message: c.isPersian ? 'تغییر زبان به انگلیسی' : 'Switch language to Persian',
            child: Material(
              color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.60),
              borderRadius: BorderRadius.circular(11),
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () => c.setLocale(
                  c.isPersian ? const Locale('en', 'US') : const Locale('fa', 'IR'),
                ),
                child: SizedBox(
                  width: isMobile ? 36 : 40,
                  height: isMobile ? 34 : 40,
                  child: Center(
                    child: Text(
                      c.isPersian ? 'FA' : 'EN',
                      textDirection: TextDirection.ltr,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.45,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            visualDensity: density,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(width: isMobile ? 34 : 40, height: isMobile ? 34 : 40),
            tooltip: c.t('دربارهٔ برنامه', 'About the application'),
            onPressed: () => unawaited(_showAboutQuickPanel(
              context,
              c,
              onOpenPage: () => onNavigate(5),
            )),
            icon: const Icon(FluentIcons.info_24_regular),
          ),
          PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            iconSize: isMobile ? 21 : 24,
            tooltip: c.t('منوی ناوبری', 'Navigation menu'),
            // Material 3 PopupMenuButton uses its ButtonStyle before the
            // inherited IconTheme. Set both the button foreground and glyph
            // colour explicitly so this Fluent glyph matches the About button
            // in light, dark and system themes.
            iconColor: Theme.of(context).colorScheme.onSurface,
            style: IconButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              disabledForegroundColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38),
            ),
            icon: Icon(
              FluentIcons.navigation_24_regular,
              color: Theme.of(context).colorScheme.onSurface,
            ),
            onSelected: (action) {
              switch (action) {
                case 'albums':
                  onNavigate(0);
                  break;
                case 'media':
                  onNavigate(1);
                  break;
                case 'player':
                  onNavigate(2);
                  break;
                case 'trash':
                  onNavigate(3);
                  break;
                case 'settings':
                  onNavigate(4);
                  break;
                case 'queue':
                  _showQueue(context, c);
                  break;
                case 'library_status':
                  unawaited(_showLibraryOverviewDialog(context, c));
                  break;
                case 'scan':
                  unawaited(c.scanDeviceLibrary());
                  break;
                case 'folders':
                  unawaited(c.rescanSavedFolders());
                  break;
                case 'add_folder':
                  unawaited(c.scanChosenFolder());
                  break;
                case 'hidden':
                  unawaited(_openHiddenVault(context, c));
                  break;
                case 'lock':
                  unawaited(c.lockApplication());
                  break;
              }
            },
            itemBuilder: (_) => [
              menuItem('albums', FluentIcons.album_24_regular, c.t('آلبوم‌ها', 'Albums')),
              menuItem('media', FluentIcons.image_24_regular, c.t('همهٔ رسانه‌ها', 'All media')),
              menuItem('player', FluentIcons.play_circle_24_regular, c.t('پخش‌کننده', 'Player')),
              menuItem('trash', FluentIcons.delete_24_regular, c.t('سطل زباله', 'Trash')),
              menuItem('settings', FluentIcons.settings_24_regular, c.t('تنظیمات', 'Settings')),
              const PopupMenuDivider(),
              menuItem('queue', FluentIcons.music_note_2_20_regular, c.t('صف پخش', 'Playback queue')),
              menuItem('library_status', FluentIcons.info_24_regular, c.t('وضعیت کتابخانه و آخرین بررسی', 'Library status and last check')),
              menuItem('scan', FluentIcons.scan_24_regular, c.t('بررسی رسانه‌های دستگاه', 'Check device library')),
              if (c.supportsFolderScanning)
                menuItem('folders', FluentIcons.folder_search_24_regular, c.t('بررسی پوشه‌های ذخیره‌شده', 'Check saved folders')),
              if (c.supportsFolderScanning)
                menuItem('add_folder', FluentIcons.folder_add_24_regular, c.t('افزودن پوشه برای اسکن', 'Add folder to scan')),
              menuItem('hidden', FluentIcons.eye_off_24_regular, c.t('گاوصندوق رسانه', 'Hidden media vault')),
              if (c.appLockConfigured)
                menuItem('lock', FluentIcons.lock_shield_24_regular, c.t('قفل‌کردن برنامه', 'Lock application')),
            ],
          ),
        ],
      ),
    );
  }
}

class _FeedbackStrip extends StatelessWidget {
  const _FeedbackStrip({
    required this.message,
    required this.isError,
    required this.isBusy,
    required this.onClose,
  });
  final String message;
  final bool isError;
  final bool isBusy;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final color = isError
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;
    final mobile = MediaQuery.sizeOf(context).width < 600;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(mobile ? 10 : 16, 0, mobile ? 10 : 16, 5),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(mobile ? 12 : 14),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              border: Border.all(color: color.withValues(alpha: 0.25)),
              borderRadius: BorderRadius.circular(mobile ? 12 : 14),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(10, mobile ? 4 : 7, 4, mobile ? 4 : 7),
                  child: Row(
                    children: [
                      if (isBusy && !isError)
                        SizedBox.square(
                          dimension: mobile ? 14 : 17,
                          child: CircularProgressIndicator(strokeWidth: 2, color: color),
                        )
                      else
                        Icon(
                          isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
                          color: color,
                          size: mobile ? 17 : 19,
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          message,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                      IconButton(
                        constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        onPressed: onClose,
                        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                        icon: const Icon(Icons.close_rounded, size: 17),
                      ),
                    ],
                  ),
                ),
                if (isBusy && !isError)
                  LinearProgressIndicator(
                    minHeight: 2,
                    backgroundColor: color.withValues(alpha: 0.08),
                    color: color.withValues(alpha: 0.78),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _navIcons = [
  FluentIcons.album_24_regular,
  FluentIcons.image_24_regular,
  FluentIcons.play_circle_24_regular,
  FluentIcons.delete_24_regular,
  FluentIcons.settings_24_regular,
  FluentIcons.info_24_regular,
];

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({
    required this.selectedIndex,
    required this.onSelect,
    required this.controller,
    this.compact = false,
  });
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final AppController controller;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final labels = [
      controller.t('گالری', 'Gallery'),
      controller.t('رسانه‌ها', 'Media'),
      controller.t('پخش‌کننده', 'Player'),
      controller.t('سطل زباله', 'Trash'),
      controller.t('تنظیمات', 'Settings'),
      controller.t('دربارهٔ ما', 'About'),
    ];
    return GlassPanel(
      padding: EdgeInsets.symmetric(
        vertical: compact ? 8 : 12,
        horizontal: compact ? 4 : 8,
      ),
      radius: compact ? 18 : 22,
      child: NavigationRail(
        backgroundColor: Colors.transparent,
        labelType: compact
            ? NavigationRailLabelType.none
            : NavigationRailLabelType.all,
        minWidth: compact ? 50 : 72,
        groupAlignment: 0,
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelect,
        destinations: List.generate(
          labels.length,
          (i) => NavigationRailDestination(
            icon: Icon(_navIcons[i], size: compact ? 19 : 24),
            selectedIcon: Icon(_navIcons[i], size: compact ? 19 : 24),
            label: Text(labels[i]),
          ),
        ),
      ),
    );
  }
}

class _BottomNavigation extends StatelessWidget {
  const _BottomNavigation({
    required this.selectedIndex,
    required this.onSelect,
    required this.controller,
    this.compact = false,
    this.compactLandscape = false,
  });
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final AppController controller;
  final bool compact;
  final bool compactLandscape;

  @override
  Widget build(BuildContext context) {
    final labels = [
      controller.t('گالری', 'Gallery'),
      controller.t('رسانه‌ها', 'Media'),
      controller.t('پخش', 'Player'),
      controller.t('حذف‌شده', 'Trash'),
      controller.t('تنظیمات', 'Settings'),
      controller.t('دربارهٔ ما', 'About'),
    ];
    return GlassPanel(
      margin: EdgeInsetsDirectional.fromSTEB(
        compact ? 6 : 8,
        0,
        compact ? 6 : 8,
        compactLandscape ? 0 : (compact ? 2 : 6),
      ),
      padding: EdgeInsets.zero,
      radius: compactLandscape ? 12 : (compact ? 16 : 20),
      child: NavigationBar(
        height: compactLandscape ? 42 : (compact ? 50 : (MediaQuery.sizeOf(context).width < 420 ? 52 : 60)),
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelect,
        backgroundColor: Colors.transparent,
        elevation: 0,
        labelBehavior: compact || MediaQuery.sizeOf(context).width < 420
            ? NavigationDestinationLabelBehavior.onlyShowSelected
            : NavigationDestinationLabelBehavior.alwaysShow,
        destinations: List.generate(
          labels.length,
          (i) => NavigationDestination(
            icon: Icon(_navIcons[i], size: compact ? 19 : 24),
            label: labels[i],
          ),
        ),
      ),
    );
  }
}

class _MediaControlSurface extends StatelessWidget {
  const _MediaControlSurface({
    required this.child,
    this.padding = const EdgeInsets.all(8),
    this.radius = 18,
    this.blur = 18,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blur;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final foreground = scheme.onSurface;
    // Keep the media controls readable over arbitrary video frames and art.
    // The nearly opaque ColorScheme surface is intentional: translucent white
    // glass over bright footage made white transport icons disappear.
    final background = scheme.surfaceContainer.withValues(
      alpha: dark ? 0.97 : 0.985,
    );
    final controlTheme = theme.copyWith(
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: foreground,
          disabledForegroundColor: foreground.withValues(alpha: 0.38),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHighest,
        iconColor: foreground,
        iconSize: 24,
        textStyle: TextStyle(color: foreground),
        surfaceTintColor: Colors.transparent,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: scheme.primary),
      ),
      sliderTheme: theme.sliderTheme.copyWith(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.outlineVariant,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.14),
      ),
    );

    final compactPlatform =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        MediaQuery.sizeOf(context).shortestSide < 560;
    final effectiveBlur = compactPlatform ? 0.0 : blur;
    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: scheme.outlineVariant.withValues(
            alpha: dark ? 0.72 : 0.92,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.27 : 0.14),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Theme(
        data: controlTheme,
        child: Padding(
          padding: padding,
          child: IconTheme.merge(
            data: IconThemeData(color: foreground),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: foreground),
              child: child,
            ),
          ),
        ),
      ),
    );
    if (effectiveBlur > 0.01) {
      surface = BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: effectiveBlur,
          sigmaY: effectiveBlur,
        ),
        child: surface,
      );
    }
    return Container(
      margin: margin,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: surface,
      ),
    );
  }
}

class _CollectionViewPicker extends StatelessWidget {
  const _CollectionViewPicker({
    required this.value,
    required this.onSelected,
    required this.controller,
  });

  final MediaViewMode value;
  final ValueChanged<MediaViewMode> onSelected;
  final AppController controller;

  @override
  Widget build(BuildContext context) => PopupMenuButton<MediaViewMode>(
    tooltip: controller.t('نوع نمایش', 'View style'),
    initialValue: value,
    onSelected: onSelected,
    icon: Icon(value.icon),
    itemBuilder: (context) => [
      for (final mode in MediaViewMode.values)
        PopupMenuItem<MediaViewMode>(
          value: mode,
          child: Row(
            children: [
              Icon(mode.icon, size: 19),
              const SizedBox(width: 10),
              Text(mode.label(controller.isPersian)),
              const Spacer(),
              if (mode == value) const Icon(Icons.check_rounded, size: 17),
            ],
          ),
        ),
    ],
  );
}

int _collectionColumnCount(double width) => width >= 1500
    ? 6
    : width >= 1180
    ? 5
    : width >= 850
    ? 4
    : width >= 580
    ? 3
    : 2;

class _MediaCollectionView extends StatelessWidget {
  const _MediaCollectionView({
    required this.entries,
    required this.controller,
    required this.mode,
    required this.onTap,
    required this.storageKey,
    this.padding = const EdgeInsets.only(bottom: 22),
  });

  final List<MediaEntry> entries;
  final AppController controller;
  final MediaViewMode mode;
  final ValueChanged<MediaEntry> onTap;
  final String storageKey;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final availableWidth = math.min(1500.0, constraints.maxWidth).toDouble();
      final columns = _collectionColumnCount(availableWidth);
      if (mode != MediaViewMode.list && entries.length <= math.min(columns * 2, 8)) {
        const spacing = 12.0;
        final itemWidth = math.max(1.0,
          (availableWidth - spacing * (columns - 1)) / columns,
        ).toDouble();
        final compactPhone = MediaQuery.sizeOf(context).width < 600;
        final cardAspect = mode == MediaViewMode.tiles
            ? 1.24
            : (compactPhone ? 1.02 : 0.96);
        return SingleChildScrollView(
          key: PageStorageKey('$storageKey-${mode.name}-centered'),
          padding: padding,
          child: SizedBox(
            width: constraints.maxWidth,
            child: Center(
              child: SizedBox(
                width: availableWidth,
                child: Wrap(
                  // The collection follows the active app direction. Centered
                  // alignment stays stable, while item order mirrors RTL/LTR.
                  textDirection: Directionality.of(context),
                  alignment: WrapAlignment.center,
                  runAlignment: WrapAlignment.start,
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final entry in entries)
                      SizedBox(
                        width: itemWidth,
                        height: mode == MediaViewMode.masonry
                            ? null
                            : itemWidth / cardAspect,
                        child: switch (mode) {
                          MediaViewMode.grid => _MediaCard(
                            key: ValueKey(entry.id),
                            entry: entry,
                            controller: controller,
                            onTap: () => onTap(entry),
                          ),
                          MediaViewMode.tiles => _MediaTileCard(
                            key: ValueKey(entry.id),
                            entry: entry,
                            controller: controller,
                            onTap: () => onTap(entry),
                          ),
                          MediaViewMode.masonry => _MediaMasonryCard(
                            key: ValueKey(entry.id),
                            entry: entry,
                            controller: controller,
                            onTap: () => onTap(entry),
                          ),
                          MediaViewMode.list => const SizedBox.shrink(),
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      switch (mode) {
        case MediaViewMode.list:
          return ListView.separated(
            key: PageStorageKey('$storageKey-list'),
            padding: padding,
            scrollCacheExtent: ScrollCacheExtent.pixels(0),
            addAutomaticKeepAlives: false,
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return _MediaListTile(
                key: ValueKey(entry.id),
                entry: entry,
                controller: controller,
                onTap: () => onTap(entry),
              );
            },
          );
        case MediaViewMode.grid:
          return GridView.builder(
            key: PageStorageKey('$storageKey-grid'),
            padding: padding,
            scrollCacheExtent: ScrollCacheExtent.pixels(0),
            addAutomaticKeepAlives: false,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: MediaQuery.sizeOf(context).width < 600 ? 1.02 : 0.96,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return _MediaCard(
                key: ValueKey(entry.id),
                entry: entry,
                controller: controller,
                onTap: () => onTap(entry),
              );
            },
          );
        case MediaViewMode.tiles:
          return GridView.builder(
            key: PageStorageKey('$storageKey-tiles'),
            padding: padding,
            scrollCacheExtent: ScrollCacheExtent.pixels(0),
            addAutomaticKeepAlives: false,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.24,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return _MediaTileCard(
                key: ValueKey(entry.id),
                entry: entry,
                controller: controller,
                onTap: () => onTap(entry),
              );
            },
          );
        case MediaViewMode.masonry:
          return CustomScrollView(
            key: PageStorageKey('$storageKey-masonry'),
            scrollCacheExtent: ScrollCacheExtent.pixels(0),
            slivers: [
              SliverPadding(
                padding: padding,
                sliver: SliverMasonryGrid.count(
                  crossAxisCount: columns,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    return _MediaMasonryCard(
                      key: ValueKey(entry.id),
                      entry: entry,
                      controller: controller,
                      onTap: () => onTap(entry),
                    );
                  },
                ),
              ),
            ],
          );
      }
    },
  );
}

class _MediaTileCard extends StatelessWidget {
  const _MediaTileCard({
    super.key,
    required this.entry,
    required this.controller,
    required this.onTap,
  });

  final MediaEntry entry;
  final AppController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        onLongPress: () => _showEntryActions(context, c, entry),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Thumbnail(entry: entry, controller: c, fit: BoxFit.cover),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.08),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.84),
                    ],
                    stops: const [0, 0.35, 1],
                  ),
                ),
              ),
              PositionedDirectional(
                top: 6,
                end: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SmallGlassButton(
                      icon: entry.favorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      selected: entry.favorite,
                      onTap: () => c.toggleFavorite(entry.id),
                    ),
                    const SizedBox(width: 5),
                    Material(
                      color: Colors.black.withValues(alpha: 0.42),
                      shape: const CircleBorder(),
                      child: PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert_rounded, color: Colors.white, size: 18),
                        padding: EdgeInsets.zero,
                        onSelected: (value) => _handleEntryAction(context, c, entry, value),
                        itemBuilder: (_) => _entryMenu(c, entry),
                      ),
                    ),
                  ],
                ),
              ),
              PositionedDirectional(
                start: 10,
                bottom: 10,
                end: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _KindBadge(kind: entry.kind, controller: c),
                    const SizedBox(height: 7),
                    Text(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${entry.album} · ${entry.extension.toUpperCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onPrimary.withValues(alpha: 0.86),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MediaMasonryCard extends StatelessWidget {
  const _MediaMasonryCard({
    super.key,
    required this.entry,
    required this.controller,
    required this.onTap,
  });

  final MediaEntry entry;
  final AppController controller;
  final VoidCallback onTap;

  double get _previewAspectRatio {
    final seed = (entry.id.hashCode & 0x7fffffff) % 5;
    return switch (entry.kind) {
      MediaKind.image => 0.76 + seed * 0.13,
      MediaKind.video => 1.12 + seed * 0.10,
      MediaKind.audio => 1.28 + seed * 0.08,
      MediaKind.unknown => 1.0 + seed * 0.10,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: () => _showEntryActions(context, c, entry),
        child: GlassPanel(
          padding: EdgeInsets.zero,
          radius: 18,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                child: AspectRatio(
                  aspectRatio: _previewAspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Thumbnail(entry: entry, controller: c, fit: BoxFit.cover),
                      PositionedDirectional(
                        top: 7,
                        end: 7,
                        child: _SmallGlassButton(
                          icon: entry.favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          selected: entry.favorite,
                          onTap: () => c.toggleFavorite(entry.id),
                        ),
                      ),
                      PositionedDirectional(
                        bottom: 7,
                        start: 7,
                        child: _KindBadge(kind: entry.kind, controller: c),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(10, 9, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 3),
                          Text('${entry.album} · ${entry.extension.toUpperCase()}', maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      onSelected: (value) => _handleEntryAction(context, c, entry, value),
                      itemBuilder: (_) => _entryMenu(c, entry),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryIndexOverview extends StatelessWidget {
  const _LibraryIndexOverview({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    var images = 0;
    var videos = 0;
    var audio = 0;
    for (final entry in c.library) {
      switch (entry.kind) {
        case MediaKind.image:
          images++;
          break;
        case MediaKind.video:
          videos++;
          break;
        case MediaKind.audio:
          audio++;
          break;
        case MediaKind.unknown:
          break;
      }
    }
    final checkedAt = c.lastLibraryCheckAt?.toLocal();
    final checkedLabel = checkedAt == null
        ? c.t('هنوز بررسی ثبت نشده است', 'No previous check recorded')
        : '${checkedAt.year.toString().padLeft(4, '0')}/${checkedAt.month.toString().padLeft(2, '0')}/${checkedAt.day.toString().padLeft(2, '0')}  ${checkedAt.hour.toString().padLeft(2, '0')}:${checkedAt.minute.toString().padLeft(2, '0')}';
    final scanLabel = c.lastLibraryCheckAt == null
        ? c.t('آمادهٔ بررسی تغییرات', 'Ready to check for changes')
        : c.lastScanFingerprintMatched
            ? c.t(
                'بدون تغییر؛ ${c.library.length} رسانهٔ قبلی از حافظه بازیابی شد',
                'No changes; ${c.library.length} previously indexed items restored',
              )
            : c.t(
                'بررسی ${c.lastScanChecked} · جدید ${c.lastScanAdded} · به‌روزرسانی ${c.lastScanUpdated} · ردشده/بدون تغییر ${c.lastScanSkipped}',
                '${c.lastScanChecked} checked · ${c.lastScanAdded} new · ${c.lastScanUpdated} updated · ${c.lastScanSkipped} skipped/unchanged',
              );
    final scanSourceLabel = c.lastScanSource == 'device'
        ? c.t('کتابخانهٔ دستگاه', 'Device library')
        : c.lastScanSource == 'folders'
            ? c.t('پوشه‌های انتخاب‌شده', 'Selected folders')
            : '';

    Widget metric(IconData icon, int value, String label) => Container(
      padding: const EdgeInsetsDirectional.fromSTEB(9, 6, 9, 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Text('$value $label', style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.54),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.42)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              metric(FluentIcons.album_24_regular, c.library.length, c.t('رسانه', 'media')),
              metric(FluentIcons.image_24_regular, images, c.t('عکس', 'photos')),
              metric(FluentIcons.video_24_regular, videos, c.t('ویدیو', 'videos')),
              metric(FluentIcons.speaker_box_24_regular, audio, c.t('صوت', 'audio')),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              if (c.isBackgroundIndexing) ...[
                const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 7),
              ] else ...[
                Icon(FluentIcons.scan_24_regular, size: 15, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  c.isBackgroundIndexing
                      ? c.t('در حال بررسی فرادادهٔ تغییرات در پس‌زمینه؛ رسانه‌های قبلی دوباره وارد نمی‌شوند…', 'Checking change metadata in the background; existing media is not re-imported…')
                      : scanSourceLabel.isEmpty
                          ? scanLabel
                          : '$scanSourceLabel · $scanLabel',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              if (checkedAt != null) ...[
                const SizedBox(width: 8),
                Text(checkedLabel, textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 10)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _showLibraryOverviewDialog(BuildContext context, AppController c) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Row(
        children: [
          const Icon(FluentIcons.info_24_regular),
          const SizedBox(width: 10),
          Expanded(child: Text(c.t('وضعیت کتابخانه', 'Library status'))),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(child: _LibraryIndexOverview(controller: c)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(c.t('بستن', 'Close'))),
      ],
    ),
  );
}

class GalleryPage extends StatefulWidget {
  const GalleryPage({
    super.key,
    required this.controller,
    required this.onPlay,
  });
  final AppController controller;
  final VoidCallback onPlay;
  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  late final TextEditingController searchController;
  MediaFilter filter = MediaFilter.all;
  String query = '';
  MediaSearchCriteria advancedCriteria = const MediaSearchCriteria();
  bool _showLandscapeTools = true;

  AppController get c => widget.controller;
  @override
  void initState() {
    super.initState();
    searchController = TextEditingController();
    searchController.addListener(
      () => setState(() => query = searchController.text.trim().toLowerCase()),
    );
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  List<MediaEntry> get visibleEntries {
    return c.sortedLibrary.where((entry) {
      final matchesQuery = _matchesMediaSearchQuery(
        [
          entry.title,
          entry.album,
          c.groupForAlbum(entry.album),
          entry.extension,
          entry.artist,
          entry.albumArtist,
          entry.genre,
          entry.comment,
          entry.description,
        ],
        query,
      );
      final matchesFilter = switch (filter) {
        MediaFilter.all => true,
        MediaFilter.image => entry.kind == MediaKind.image,
        MediaFilter.video => entry.kind == MediaKind.video,
        MediaFilter.audio => entry.kind == MediaKind.audio,
        MediaFilter.favorite => entry.favorite,
        MediaFilter.recent => entry.lastPlayedAt != null,
        MediaFilter.unknown => entry.kind == MediaKind.unknown,
      };
      return matchesQuery && matchesFilter &&
          advancedCriteria.matches(entry, c) && c.isEntryVisible(entry);
    }).toList();
  }

  bool _handleGalleryCollectionScroll(UserScrollNotification notification) {
    final size = MediaQuery.sizeOf(context);
    final compactLandscape = size.width > size.height &&
        size.height < 720 && size.width < 1200;
    if (!compactLandscape) {
      if (!_showLandscapeTools && mounted) setState(() => _showLandscapeTools = true);
      return false;
    }
    var show = _showLandscapeTools;
    if (notification.direction == ScrollDirection.reverse) show = false;
    if (notification.direction == ScrollDirection.forward) show = true;
    if (notification.metrics.pixels <= notification.metrics.minScrollExtent + 1) show = true;
    if (show != _showLandscapeTools && mounted) setState(() => _showLandscapeTools = show);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final entries = visibleEntries;
        final pageSize = MediaQuery.sizeOf(context);
        final isMobile = pageSize.width < 600;
        final compactLandscape = pageSize.width > pageSize.height &&
            pageSize.height < 720 && pageSize.width < 1200;
        return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        isMobile ? 10 : 18,
        isMobile ? (compactLandscape ? 0 : 4) : 8,
        isMobile ? 10 : 18,
        isMobile ? (compactLandscape ? 2 : 7) : 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: (!compactLandscape || _showLandscapeTools)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
          if (isMobile)
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.t('رسانه‌ها', 'Media'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton.filledTonal(
                  visualDensity: VisualDensity.compact,
                  tooltip: c.t('افزودن فایل', 'Add files'),
                  onPressed: _pickFiles,
                  icon: const Icon(Icons.add_rounded),
                ),
                PopupMenuButton<String>(
                  tooltip: c.t('ابزارهای کتابخانه', 'Library tools'),
                  onSelected: (action) {
                    switch (action) {
                      case 'scan':
                        unawaited(c.scanDeviceLibrary());
                        break;
                      case 'folder':
                        unawaited(c.scanChosenFolder());
                        break;
                      case 'rescan':
                        unawaited(c.rescanSavedFolders());
                        break;
                      case 'url':
                        unawaited(_addUrl());
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    if (c.supportsSystemMediaLibrary)
                      PopupMenuItem(value: 'scan', child: Text(c.t('اسکن کتابخانهٔ دستگاه', 'Scan device library'))),
                    if (c.supportsFolderScanning)
                      PopupMenuItem(value: 'folder', child: Text(c.t('افزودن پوشه', 'Add folder'))),
                    if (c.supportsFolderScanning && c.scanRoots.isNotEmpty)
                      PopupMenuItem(value: 'rescan', child: Text(c.t('اسکن دوبارهٔ پوشه‌ها', 'Rescan folders'))),
                    PopupMenuItem(value: 'url', child: Text(c.t('افزودن نشانی آنلاین', 'Add URL'))),
                  ],
                ),
              ],
            )
          else
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: Text(
                    c.t('رسانه‌ها', 'Media'),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                _HeaderAction(icon: Icons.add_rounded, label: c.t('افزودن', 'Add'), onTap: _pickFiles),
                if (c.supportsSystemMediaLibrary)
                  IconButton.filledTonal(
                    tooltip: c.t('اسکن کتابخانهٔ رسانهٔ دستگاه', 'Scan device media library'),
                    onPressed: c.isBusy ? null : () => unawaited(c.scanDeviceLibrary()),
                    icon: const Icon(Icons.library_add_check_rounded),
                  ),
                if (c.supportsFolderScanning)
                  IconButton.filledTonal(
                    tooltip: c.t('افزودن پوشه یا ریشهٔ درایو', 'Add a folder or drive root'),
                    onPressed: c.isBusy ? null : () => unawaited(c.scanChosenFolder()),
                    icon: const Icon(Icons.create_new_folder_rounded),
                  ),
                if (c.supportsFolderScanning && c.scanRoots.isNotEmpty)
                  IconButton.filledTonal(
                    tooltip: c.t('اسکن دوبارهٔ پوشه‌های ذخیره‌شده', 'Rescan saved folders and drives'),
                    onPressed: c.isBusy ? null : () => unawaited(c.rescanSavedFolders()),
                    icon: const Icon(Icons.sync_rounded),
                  ),
                IconButton.filledTonal(
                  tooltip: c.t('افزودن نشانی آنلاین', 'Add URL'),
                  onPressed: _addUrl,
                  icon: const Icon(Icons.link_rounded),
                ),
              ],
            ),
          SizedBox(height: isMobile ? 6 : 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: searchController,
                  decoration: InputDecoration(
                    hintText: c.t(
                      'جست‌وجوی نام، آلبوم یا فرمت…',
                      'Search title, album or format…',
                    ),
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: query.isNotEmpty
                        ? IconButton(
                            onPressed: searchController.clear,
                            icon: const Icon(Icons.close_rounded),
                          )
                        : null,
                    contentPadding: EdgeInsets.symmetric(vertical: isMobile ? 9 : 13),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                tooltip: c.t('جست‌وجوی پیشرفته', 'Advanced search'),
                onPressed: () async {
                  final result = await _showAdvancedMediaSearch(context, c, initial: advancedCriteria);
                  if (result != null && mounted) setState(() => advancedCriteria = result);
                },
                icon: Icon(advancedCriteria.isActive ? Icons.filter_alt_rounded : Icons.manage_search_rounded),
              ),
              if (!isMobile) ...[
                const SizedBox(width: 4),
                _CollectionViewPicker(
                  value: c.mediaViewMode,
                  controller: c,
                  onSelected: c.setMediaViewMode,
                ),
                PopupMenuButton<GallerySort>(
                  tooltip: c.t('مرتب‌سازی', 'Sort'),
                  initialValue: c.sortMode,
                  onSelected: c.setSortMode,
                  icon: const Icon(Icons.sort_rounded),
                  itemBuilder: (_) => [
                  _sortItem(c, GallerySort.newest, 'جدیدترین', 'Newest first'),
                  _sortItem(
                    c,
                    GallerySort.oldest,
                    'قدیمی‌ترین',
                    'Oldest first',
                  ),
                  _sortItem(c, GallerySort.nameAsc, 'نام: صعودی', 'Name: A–Z'),
                  _sortItem(c, GallerySort.nameDesc, 'نام: نزولی', 'Name: Z–A'),
                  _sortItem(
                    c,
                    GallerySort.largest,
                    'حجم: بیشتر',
                    'Largest first',
                  ),
                  _sortItem(
                    c,
                    GallerySort.smallest,
                    'حجم: کمتر',
                    'Smallest first',
                  ),
                  _sortItem(
                    c,
                    GallerySort.recentlyPlayed,
                    'آخرین پخش',
                    'Recently played',
                  ),
                    _sortItem(c, GallerySort.mostPlayed, 'پربازدیدترین', 'Most played'),
                  ],
                ),
              ] else
                PopupMenuButton<String>(
                  tooltip: c.t('چیدمان و مرتب‌سازی', 'Layout and sorting'),
                  icon: const Icon(Icons.tune_rounded),
                  onSelected: (value) {
                    if (value.startsWith('view:')) {
                      final name = value.substring(5);
                      final mode = MediaViewMode.values.firstWhere((item) => item.name == name);
                      c.setMediaViewMode(mode);
                    } else if (value.startsWith('sort:')) {
                      final name = value.substring(5);
                      final sort = GallerySort.values.firstWhere((item) => item.name == name);
                      c.setSortMode(sort);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(enabled: false, child: Text(c.t('حالت نمایش', 'View mode'))),
                    for (final mode in MediaViewMode.values)
                      PopupMenuItem(value: 'view:${mode.name}', child: Row(children: [Icon(mode.icon, size: 18), const SizedBox(width: 8), Text(mode.label(c.isPersian)), if (mode == c.mediaViewMode) ...[const Spacer(), const Icon(Icons.check_rounded, size: 16)]])),
                    const PopupMenuDivider(),
                    PopupMenuItem(enabled: false, child: Text(c.t('مرتب‌سازی', 'Sort'))),
                    for (final sort in GallerySort.values)
                      PopupMenuItem(value: 'sort:${sort.name}', child: Text(_sortLabel(c, sort))),
                  ],
                ),
            ],
          ),
          SizedBox(height: isMobile ? 5 : 12),
          SizedBox(
            height: isMobile ? 34 : 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _filterChip(
                  MediaFilter.all,
                  c.t('همه', 'All'),
                  Icons.apps_rounded,
                ),
                _filterChip(
                  MediaFilter.image,
                  c.t('تصاویر', 'Images'),
                  Icons.image_rounded,
                ),
                _filterChip(
                  MediaFilter.video,
                  c.t('ویدیوها', 'Videos'),
                  Icons.movie_rounded,
                ),
                _filterChip(
                  MediaFilter.audio,
                  c.t('صوتی', 'Audio'),
                  Icons.music_note_rounded,
                ),
                _filterChip(
                  MediaFilter.favorite,
                  c.t('علاقه‌مندی', 'Favorites'),
                  Icons.favorite_rounded,
                ),
                _filterChip(
                  MediaFilter.recent,
                  c.t('اخیر', 'Recent'),
                  Icons.history_rounded,
                ),
                _filterChip(
                  MediaFilter.unknown,
                  c.t('سایر', 'Other'),
                  Icons.insert_drive_file_rounded,
                ),
              ],
            ),
          ),
          if (advancedCriteria.isActive)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.filter_alt_rounded, size: 15, color: c.accent),
                  const SizedBox(width: 6),
                  Expanded(child: Text(
                    c.t('فیلتر پیشرفته فعال است', 'Advanced filters are active'),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.accent),
                  )),
                  TextButton(
                    onPressed: () => setState(() => advancedCriteria = const MediaSearchCriteria()),
                    child: Text(c.t('پاک‌کردن', 'Clear')),
                  ),
                ],
              ),
            ),
          SizedBox(height: isMobile ? (compactLandscape ? 2 : 5) : 10),
          Row(
            children: [
              Text(
                c.t('${entries.length} مورد', '${entries.length} items'),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (!isMobile)
                Text(
                  c.t('${c.library.length} فایل در کتابخانه', '${c.library.length} in library'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: NotificationListener<UserScrollNotification>(
              onNotification: _handleGalleryCollectionScroll,
              child: entries.isEmpty
                ? _EmptyState(
                    icon: Icons.perm_media_outlined,
                    title: c.t(
                      query.isEmpty ? 'کتابخانه هنوز خالی است' : 'موردی پیدا نشد',
                      query.isEmpty ? 'Your library is empty' : 'No matches found',
                    ),
                    subtitle: c.t(
                      query.isEmpty
                          ? 'فایل‌های تصویر، ویدیو و صوتی را وارد کنید یا یک نشانی آنلاین اضافه کنید.'
                          : 'عبارت جست‌وجو یا فیلتر را تغییر دهید.',
                      query.isEmpty
                          ? 'Import images, videos and audio, or add a media URL.'
                          : 'Change the search phrase or filter.',
                    ),
                    actionLabel: c.t('انتخاب فایل', 'Choose files'),
                    onAction: _pickFiles,
                  )
                : _MediaCollectionView(
                    entries: entries,
                    controller: c,
                    mode: c.mediaViewMode,
                    storageKey: 'gallery-media',
                    onTap: _open,
                  ),
            ),
          ),
        ],
      ),
    );
      },
    );
  }

  PopupMenuItem<GallerySort> _sortItem(
    AppController c,
    GallerySort value,
    String fa,
    String en,
  ) => PopupMenuItem(value: value, child: Text(c.t(fa, en)));

  String _sortLabel(AppController c, GallerySort value) => switch (value) {
    GallerySort.newest => c.t('جدیدترین', 'Newest first'),
    GallerySort.oldest => c.t('قدیمی‌ترین', 'Oldest first'),
    GallerySort.nameAsc => c.t('نام: صعودی', 'Name: A–Z'),
    GallerySort.nameDesc => c.t('نام: نزولی', 'Name: Z–A'),
    GallerySort.largest => c.t('حجم: بیشتر', 'Largest first'),
    GallerySort.smallest => c.t('حجم: کمتر', 'Smallest first'),
    GallerySort.recentlyPlayed => c.t('آخرین پخش', 'Recently played'),
    GallerySort.mostPlayed => c.t('پربازدیدترین', 'Most played'),
  };

  Widget _filterChip(MediaFilter value, String label, IconData icon) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 7),
    child: ChoiceChip(
      selected: filter == value,
      onSelected: (_) => setState(() => filter = value),
      avatar: Icon(icon, size: 16),
      label: Text(label),
      visualDensity: VisualDensity.compact,
      showCheckmark: false,
    ),
  );

  Future<void> _pickFiles() async {
    try {
      // file_picker 12+ removed the eager withData/withReadStream flags.
      // Read the selected PlatformFile lazily in addPickedFiles via readAsBytes()
      // on Web and readAsByteStream() when staging native files.
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isNotEmpty) await c.addPickedFiles(files);
    } catch (e) {
      c.reportError(
        '${c.t('انتخاب فایل ناموفق بود', 'File selection failed')}: $e',
      );
    }
  }

  Future<void> _addUrl() async {
    final text = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(c.t('افزودن نشانی رسانه', 'Add media URL')),
        content: TextField(
          controller: text,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://example.com/media.mp4',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(c.t('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, text.text),
            child: Text(c.t('افزودن', 'Add')),
          ),
        ],
      ),
    );
    text.dispose();
    if (value != null && value.trim().isNotEmpty) await c.addUrl(value);
  }

  void _open(MediaEntry entry) {
    final index = c.library.indexWhere((e) => e.id == entry.id);
    if (index >= 0) {
      unawaited(c.playAt(index));
      widget.onPlay();
    }
  }
}

class _MediaCard extends StatelessWidget {
  const _MediaCard({
    super.key,
    required this.entry,
    required this.controller,
    required this.onTap,
  });
  final MediaEntry entry;
  final AppController controller;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        onLongPress: () => _showEntryActions(context, c, entry),
        child: GlassPanel(
          padding: EdgeInsets.zero,
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(20),
                      ),
                      child: _Thumbnail(entry: entry, controller: c, fit: BoxFit.cover),
                    ),
                    PositionedDirectional(
                      top: 8,
                      end: 8,
                      child: _SmallGlassButton(
                        icon: entry.favorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        selected: entry.favorite,
                        onTap: () => c.toggleFavorite(entry.id),
                      ),
                    ),
                    PositionedDirectional(
                      bottom: 8,
                      start: 8,
                      child: _KindBadge(kind: entry.kind, controller: c),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(11, 9, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${entry.album} · ${entry.extension.isEmpty ? '—' : entry.extension.toUpperCase()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 19,
                      onSelected: (value) =>
                          _handleEntryAction(context, c, entry, value),
                      itemBuilder: (_) => _entryMenu(c, entry),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MediaListTile extends StatelessWidget {
  const _MediaListTile({
    super.key,
    required this.entry,
    required this.controller,
    required this.onTap,
  });
  final MediaEntry entry;
  final AppController controller;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 8, 8),
      radius: 17,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 58,
              height: 58,
              child: _Thumbnail(entry: entry, controller: controller, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${entry.kind.label(controller.isPersian)} · ${entry.album} · ${_formatBytes(entry.sizeBytes)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: () => controller.toggleFavorite(entry.id),
            icon: Icon(
              entry.favorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: entry.favorite ? Colors.pinkAccent : null,
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (value) =>
                _handleEntryAction(context, controller, entry, value),
            itemBuilder: (_) => _entryMenu(controller, entry),
          ),
        ],
      ),
    );
  }
}

Future<Uint8List?> _generateVideoThumbnail(
  MediaEntry entry, {
  AppController? controller,
  bool Function()? isCancelled,
}) async {
  bool cancelled() => isCancelled?.call() ?? false;
  String? temporaryObjectUrl;
  try {
    if (cancelled()) return null;
    var source = entry.source.trim();
    var parsed = Uri.tryParse(source);
    var scheme = parsed?.scheme.toLowerCase() ?? '';
    if (source.isEmpty) return null;

    // PhotoManager owns the thumbnail cache for system-library assets; avoid
    // opening a second decoder for the same original video.
    if (!kIsWeb && entry.assetId != null) {
      try {
        final asset = await pm.AssetEntity.fromId(entry.assetId!);
        if (cancelled()) return null;
        final thumbnail = await asset?.thumbnailData;
        if (cancelled()) return null;
        if (thumbnail != null && thumbnail.isNotEmpty &&
            thumbnail.length <= 2 * 1024 * 1024) {
          return thumbnail;
        }
      } catch (_) {
        if (cancelled()) return null;
      }
    }

    if (scheme == 'photo-manager') return null;
    if (kIsWeb) {
      // A browser can process an imported binary only while it is stored in
      // this origin's IndexedDB-backed library. Read at most 48 MiB, create one
      // temporary Blob URL, and revoke it in finally. Never duplicate large
      // remote media or trust a persisted blob: URL across browser restarts.
      if (scheme == _webMediaScheme && controller != null) {
        final bytes = await controller.readEntryBytes(
          entry,
          maxBytes: _maxScopedPlaybackBytes,
        );
        if (cancelled() || bytes.isEmpty) return null;
        temporaryObjectUrl = browser_media.MediaObjectUrlBridge.create(
          bytes,
          controller._browserMimeType(entry),
        );
        source = temporaryObjectUrl;
        parsed = Uri.parse(source);
        scheme = 'blob';
      } else if (scheme != 'http' && scheme != 'https') {
        return null;
      }
    }

    final StreamThumbnailSource thumbnailSource;
    if (scheme == 'http' || scheme == 'https') {
      thumbnailSource = StreamThumbnailSource.network(parsed!);
    } else if (!kIsWeb && scheme == 'content') {
      thumbnailSource = StreamThumbnailSource.contentUri(parsed!);
    } else if (!kIsWeb && scheme == 'file') {
      thumbnailSource = StreamThumbnailSource.file(parsed!.toFilePath());
    } else if (!kIsWeb && (scheme == 'blob' || scheme == 'data' || scheme == _webMediaScheme)) {
      return null;
    } else if (kIsWeb && scheme == 'blob' && temporaryObjectUrl != null) {
      thumbnailSource = StreamThumbnailSource.network(Uri.parse(temporaryObjectUrl));
    } else if (kIsWeb) {
      return null;
    } else {
      thumbnailSource = StreamThumbnailSource.file(source);
    }

    if (cancelled()) return null;
    final generated = await StreamThumbnail.thumbnailData(
      source: thumbnailSource,
      imageFormat: StreamThumbnailFormat.jpeg,
      maxWidth: _thumbnailWidth,
      quality: 68,
      timeMs: 900,
    );
    if (cancelled() || generated.isEmpty || generated.length > 900 * 1024) {
      return null;
    }
    return generated;
  } catch (error) {
    debugPrint('AmitarGalleryPlayer video preview skipped for ${entry.id}: $error');
    return null;
  } finally {
    if (temporaryObjectUrl != null) {
      browser_media.MediaObjectUrlBridge.revoke(temporaryObjectUrl);
    }
  }
}

/// Extracts only embedded MP3 ID3v2 APIC or FLAC PICTURE blocks. The parser is
/// deliberately bounded and never follows external cover-art URLs.
Uint8List? _extractEmbeddedAudioArtwork(Uint8List bytes, String extension) {
  if (bytes.isEmpty || bytes.length > 32 * 1024 * 1024) return null;

  bool supportedImage(Uint8List data) {
    if (data.length < 12 || data.length > 8 * 1024 * 1024) return false;
    final png = data.length >= 8 &&
        data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4e && data[3] == 0x47;
    final jpeg = data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff;
    final gif = data[0] == 0x47 && data[1] == 0x49 && data[2] == 0x46;
    final webp = data[0] == 0x52 && data[1] == 0x49 && data[2] == 0x46 &&
        data[8] == 0x57 && data[9] == 0x45 && data[10] == 0x42 && data[11] == 0x50;
    return png || jpeg || gif || webp;
  }

  int syncSafe(int offset) {
    if (offset + 4 > bytes.length) return -1;
    final a = bytes[offset], b = bytes[offset + 1], c = bytes[offset + 2], d = bytes[offset + 3];
    if (((a | b | c | d) & 0x80) != 0) return -1;
    return (a << 21) | (b << 14) | (c << 7) | d;
  }

  int u24(int offset) =>
      offset + 3 <= bytes.length ? (bytes[offset] << 16) | (bytes[offset + 1] << 8) | bytes[offset + 2] : -1;
  int u32(int offset) => offset + 4 <= bytes.length
      ? (bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3]
      : -1;

  Uint8List? parseFlacPicture(int start, int length) {
    final end = start + length;
    var cursor = start;
    if (length < 32 || end > bytes.length) return null;
    cursor += 4; // Picture type.
    final mimeLength = u32(cursor);
    if (mimeLength < 0 || mimeLength > 256 || cursor + 4 + mimeLength > end) return null;
    cursor += 4;
    final mime = String.fromCharCodes(bytes.sublist(cursor, cursor + mimeLength)).toLowerCase();
    if (mime == '-->') return null;
    cursor += mimeLength;
    final descriptionLength = u32(cursor);
    if (descriptionLength < 0 || descriptionLength > 4096 || cursor + 4 + descriptionLength > end) return null;
    cursor += 4 + descriptionLength;
    if (cursor + 20 > end) return null;
    cursor += 16; // width, height, color depth, indexed colors.
    final imageLength = u32(cursor);
    cursor += 4;
    if (imageLength <= 0 || imageLength > 8 * 1024 * 1024 || cursor + imageLength > end) return null;
    final image = Uint8List.sublistView(bytes, cursor, cursor + imageLength);
    return supportedImage(image) ? Uint8List.fromList(image) : null;
  }

  if (extension.toLowerCase() == 'flac' &&
      bytes.length >= 8 &&
      bytes[0] == 0x66 && bytes[1] == 0x4c && bytes[2] == 0x61 && bytes[3] == 0x43) {
    var cursor = 4;
    while (cursor + 4 <= bytes.length) {
      final header = bytes[cursor];
      final isLast = (header & 0x80) != 0;
      final blockType = header & 0x7f;
      final blockLength = u24(cursor + 1);
      cursor += 4;
      if (blockLength < 0 || cursor + blockLength > bytes.length) return null;
      if (blockType == 6) {
        final picture = parseFlacPicture(cursor, blockLength);
        if (picture != null) return picture;
      }
      cursor += blockLength;
      if (isLast) break;
    }
    return null;
  }

  // ID3v2.3/v2.4 APIC; v2.2 PIC is handled for older MP3 libraries.
  if (bytes.length < 10 || bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) return null;
  final version = bytes[3];
  if (version < 2 || version > 4) return null;
  final tagLength = syncSafe(6);
  if (tagLength <= 0 || tagLength > bytes.length - 10) return null;
  final tagEnd = 10 + tagLength;
  var cursor = 10;
  while (cursor + (version == 2 ? 6 : 10) <= tagEnd) {
    final headerLength = version == 2 ? 6 : 10;
    final frameIdLength = version == 2 ? 3 : 4;
    final frameId = String.fromCharCodes(bytes.sublist(cursor, cursor + frameIdLength));
    if (frameId.trim().isEmpty) break;
    final frameSize = version == 2
        ? u24(cursor + 3)
        : (version == 4 ? syncSafe(cursor + 4) : u32(cursor + 4));
    if (frameSize <= 0 || cursor + headerLength + frameSize > tagEnd) break;
    final bodyStart = cursor + headerLength;
    if ((version == 2 && frameId == 'PIC') || (version >= 3 && frameId == 'APIC')) {
      final encoding = bytes[bodyStart];
      var dataStart = bodyStart + 1;
      if (version == 2) {
        if (dataStart + 4 > cursor + headerLength + frameSize) return null;
        final frameEnd = bodyStart + frameSize;
        final format = String.fromCharCodes(bytes.sublist(dataStart, dataStart + 3)).toUpperCase();
        dataStart += 3;
        dataStart++; // Picture type.
        // v2.2 PIC includes an encoded description before the picture payload.
        // Skip its encoding-specific terminator and bound the payload to this
        // frame so later tag frames are never appended to the image.
        if (encoding == 1 || encoding == 2) {
          while (dataStart + 1 < frameEnd &&
              !(bytes[dataStart] == 0 && bytes[dataStart + 1] == 0)) {
            dataStart += 2;
          }
          dataStart += 2;
        } else {
          while (dataStart < frameEnd && bytes[dataStart] != 0) {
            dataStart++;
          }
          dataStart++;
        }
        if ((format == 'PNG' || format == 'JPG') && dataStart < frameEnd) {
          final image = Uint8List.sublistView(bytes, dataStart, frameEnd);
          if (supportedImage(image)) return Uint8List.fromList(image);
        }
      } else {
        final frameEnd = bodyStart + frameSize;
        while (dataStart < frameEnd && bytes[dataStart] != 0) {
          dataStart++;
        }
        if (dataStart >= frameEnd) return null;
        dataStart++; // MIME terminator.
        if (dataStart >= frameEnd) return null;
        dataStart++; // Picture type.
        if (encoding == 1 || encoding == 2) {
          while (dataStart + 1 < frameEnd &&
              !(bytes[dataStart] == 0 && bytes[dataStart + 1] == 0)) {
            dataStart += 2;
          }
          dataStart += 2;
        } else {
          while (dataStart < frameEnd && bytes[dataStart] != 0) {
            dataStart++;
          }
          dataStart++;
        }
        if (dataStart < frameEnd) {
          final image = Uint8List.sublistView(bytes, dataStart, frameEnd);
          if (supportedImage(image)) return Uint8List.fromList(image);
        }
      }
    }
    cursor += headerLength + frameSize;
  }
  return null;
}

enum _PreviewWorkPriority { lightweightImage, decoderHeavy }

class _ThumbnailQueueWaiter {
  _ThumbnailQueueWaiter(this.isCancelled, this.priority, {this.background = false});
  final bool Function()? isCancelled;
  final _PreviewWorkPriority priority;
  final bool background;
  final Completer<void> completer = Completer<void>();
  bool reserved = false;
}

class _ThumbnailQueueLease {
  const _ThumbnailQueueLease(this.priority, {this.background = false});
  final _PreviewWorkPriority priority;
  final bool background;
}

class _ThumbnailWorkQueue {
  // Only active viewport cards request previews. Playback, decoder opening,
  // buffering and application background suspend all queued preview work.
  static int get _maxConcurrent {
    if (kIsWeb) return 1;
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      return 2;
    }
    return 3;
  }

  static int _active = 0;
  static int _activeDecoderHeavy = 0;
  static final Set<Object> _videoPlaybackOwners = Set<Object>.identity();
  static final Set<Object> _audioPlaybackOwners = Set<Object>.identity();
  static final Set<Object> _videoBufferingOwners = Set<Object>.identity();
  static final Set<Object> _applicationBackgroundOwners = Set<Object>.identity();
  static final List<_ThumbnailQueueWaiter> _waiting = <_ThumbnailQueueWaiter>[];
  static final List<Completer<void>> _priorityWaiters = <Completer<void>>[];

  static bool get _videoPlaybackPriority => _videoPlaybackOwners.isNotEmpty;
  static bool get _audioPlaybackPriority => _audioPlaybackOwners.isNotEmpty;
  static bool get _bufferingPriority => _videoBufferingOwners.isNotEmpty;
  static bool get _applicationInBackground => _applicationBackgroundOwners.isNotEmpty;

  static bool _canStart(_PreviewWorkPriority priority, {bool background = false}) {
    if (_applicationInBackground || _bufferingPriority ||
        _videoPlaybackPriority || _audioPlaybackPriority) {
      return false;
    }
    if (background) {
      // Never let a background decode occupy the only Web worker or the last
      // free native worker while a foreground preview is queued.
      return _active == 0 && !_waiting.any((item) =>
          !item.background && !_isCancelled(item.isCancelled));
    }
    if (priority == _PreviewWorkPriority.decoderHeavy) return _activeDecoderHeavy == 0;
    return true;
  }

  static void _refreshPriority() {
    _wakeWaiters();
    if (!_applicationInBackground && !_videoPlaybackPriority &&
        !_audioPlaybackPriority && !_bufferingPriority) {
      _wakePriorityWaiters();
    }
  }

  static void setVideoPlaybackPriority(Object owner, bool active) {
    if (active) {
      _videoPlaybackOwners.add(owner);
    } else {
      _videoPlaybackOwners.remove(owner);
    }
    _refreshPriority();
  }

  static void setAudioPlaybackPriority(Object owner, bool active) {
    if (active) {
      _audioPlaybackOwners.add(owner);
    } else {
      _audioPlaybackOwners.remove(owner);
    }
    _refreshPriority();
  }

  static void setVideoBufferingPriority(Object owner, bool buffering) {
    if (buffering) {
      _videoBufferingOwners.add(owner);
    } else {
      _videoBufferingOwners.remove(owner);
    }
    _refreshPriority();
  }

  static void setApplicationInBackground(Object owner, bool background) {
    if (background) {
      _applicationBackgroundOwners.add(owner);
    } else {
      _applicationBackgroundOwners.remove(owner);
    }
    _refreshPriority();
  }

  static Future<void> waitUntilLowPriorityWindow({
    bool Function()? isCancelled,
  }) async {
    while (!_isCancelled(isCancelled) &&
        (_applicationInBackground || _videoPlaybackPriority ||
            _audioPlaybackPriority || _bufferingPriority)) {
      final gate = Completer<void>();
      _priorityWaiters.add(gate);
      if (_isCancelled(isCancelled) ||
          (!_applicationInBackground && !_videoPlaybackPriority &&
              !_audioPlaybackPriority && !_bufferingPriority)) {
        _priorityWaiters.remove(gate);
        continue;
      }
      await gate.future;
    }
  }

  static void _wakePriorityWaiters({bool force = false}) {
    if (!force && (_applicationInBackground || _videoPlaybackPriority ||
        _audioPlaybackPriority || _bufferingPriority || _priorityWaiters.isEmpty)) {
      return;
    }
    if (_priorityWaiters.isEmpty) return;
    final ready = List<Completer<void>>.from(_priorityWaiters);
    _priorityWaiters.clear();
    for (final waiter in ready) {
      if (!waiter.isCompleted) {
        waiter.complete();
      }
    }
  }

  static bool _isCancelled(bool Function()? callback) => callback?.call() ?? false;

  static void _releaseReservation(_PreviewWorkPriority priority) {
    if (_active > 0) _active--;
    if (priority == _PreviewWorkPriority.decoderHeavy && _activeDecoderHeavy > 0) _activeDecoderHeavy--;
  }

  static Future<_ThumbnailQueueLease?> _acquire({
    required _PreviewWorkPriority priority,
    bool background = false,
    bool Function()? isCancelled,
  }) async {
    while (true) {
      if (_isCancelled(isCancelled)) return null;
      if (_active < _maxConcurrent && _canStart(priority, background: background)) {
        _active++;
        if (priority == _PreviewWorkPriority.decoderHeavy) _activeDecoderHeavy++;
        return _ThumbnailQueueLease(priority, background: background);
      }
      final waiter = _ThumbnailQueueWaiter(isCancelled, priority, background: background);
      _waiting.add(waiter);
      await waiter.completer.future;
      if (_isCancelled(isCancelled)) {
        if (waiter.reserved) _releaseReservation(priority);
        _wakeWaiters();
        return null;
      }
      if (waiter.reserved) return _ThumbnailQueueLease(priority, background: background);
    }
  }

  static void _wakeWaiters() {
    while (_active < _maxConcurrent && _waiting.isNotEmpty) {
      var selectedIndex = _waiting.indexWhere((candidate) =>
          _isCancelled(candidate.isCancelled));
      if (selectedIndex < 0) {
        selectedIndex = _waiting.indexWhere((candidate) =>
            !candidate.background && candidate.priority == _PreviewWorkPriority.lightweightImage &&
            _canStart(candidate.priority));
      }
      if (selectedIndex < 0) {
        selectedIndex = _waiting.indexWhere((candidate) =>
            !candidate.background && candidate.priority == _PreviewWorkPriority.decoderHeavy &&
            _canStart(candidate.priority));
      }
      if (selectedIndex < 0) {
        selectedIndex = _waiting.indexWhere((candidate) =>
            candidate.background && _canStart(candidate.priority, background: true));
      }
      if (selectedIndex < 0) break;
      final next = _waiting.removeAt(selectedIndex);
      if (_isCancelled(next.isCancelled)) {
        if (!next.completer.isCompleted) next.completer.complete();
        continue;
      }
      _active++;
      if (next.priority == _PreviewWorkPriority.decoderHeavy) _activeDecoderHeavy++;
      next.reserved = true;
      if (!next.completer.isCompleted) next.completer.complete();
    }
  }

  static void wakeCancelledWaiters() {
    for (var index = _waiting.length - 1; index >= 0; index--) {
      final waiter = _waiting[index];
      if (_isCancelled(waiter.isCancelled)) {
        _waiting.removeAt(index);
        if (!waiter.completer.isCompleted) waiter.completer.complete();
      }
    }
    // A cancelled page can be parked behind active playback/background state.
    // Wake it regardless of the gate so its captured session exits promptly.
    _wakePriorityWaiters(force: true);
    _wakeWaiters();
  }

  static Future<T?> run<T>(
    Future<T> Function() operation, {
    bool lightweight = false,
    bool background = false,
    bool Function()? isCancelled,
  }) async {
    final priority = lightweight ? _PreviewWorkPriority.lightweightImage : _PreviewWorkPriority.decoderHeavy;
    final lease = await _acquire(
      priority: priority,
      background: background,
      isCancelled: isCancelled,
    );
    if (lease == null) return null;
    try {
      if (_isCancelled(isCancelled)) return null;
      final result = await operation();
      if (_isCancelled(isCancelled)) return null;
      return result;
    } finally {
      _releaseReservation(lease.priority);
      _wakeWaiters();
    }
  }
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail({
    super.key,
    required this.entry,
    this.controller,
    this.fit = BoxFit.cover,
  });
  final MediaEntry entry;
  final AppController? controller;
  final BoxFit fit;

  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  static final Map<String, Future<Uint8List?>> _imageThumbnailJobs = {};
  static final Map<String, Future<Uint8List?>> _videoThumbnailJobs = {};
  static final Map<String, Future<Uint8List?>> _audioArtworkJobs = {};
  Future<Uint8List?>? _imageThumbnail;
  Future<Uint8List?>? _videoThumbnail;
  Future<Uint8List?>? _audioArtwork;
  Future<Uint8List?>? _localSvgBytesFuture;
  String? _localSvgBytesPath;
  _PageWorkSession? _pageSession;

  @override
  void initState() {
    super.initState();
    // Do not start any file reads or decoder work here. IndexedStack keeps
    // inactive pages mounted; page activation is resolved in didChangeDependencies.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextSession = _PageActivityScope.sessionOf(context);
    if (identical(nextSession, _pageSession)) return;
    _pageSession = nextSession;
    _imageThumbnail = null;
    _videoThumbnail = null;
    _audioArtwork = null;
    _localSvgBytesFuture = null;
    _localSvgBytesPath = null;
    if (nextSession?.isActive == true) _startPageWork();
  }

  @override
  void didUpdateWidget(covariant _Thumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.entry.source != widget.entry.source ||
        oldWidget.entry.assetId != widget.entry.assetId ||
        oldWidget.entry.sourceModifiedAt != widget.entry.sourceModifiedAt ||
        oldWidget.entry.sizeBytes != widget.entry.sizeBytes ||
        oldWidget.entry.thumbnailBytes != widget.entry.thumbnailBytes ||
        oldWidget.entry.previewBytes != widget.entry.previewBytes ||
        oldWidget.controller != widget.controller) {
      _imageThumbnail = null;
      _videoThumbnail = null;
      _audioArtwork = null;
      _localSvgBytesFuture = null;
      _localSvgBytesPath = null;
      if (_pageSession?.isActive == true) _startPageWork();
    }
  }

  bool get _hasCachedPreview =>
      (widget.entry.thumbnailBytes?.isNotEmpty ?? false) ||
      (widget.entry.previewBytes?.isNotEmpty ?? false);

  String _cacheKey(MediaEntry entry, _PageWorkSession session) {
    final modified = entry.sourceModifiedAt?.microsecondsSinceEpoch ??
        entry.addedAt.microsecondsSinceEpoch;
    return '${entry.id}:${entry.source}:$modified:${entry.sizeBytes}:page-${session.id}';
  }

  void _startPageWork() {
    if (_pageSession?.isActive != true) return;
    _startImageThumbnail();
    _startVideoThumbnail();
    _startAudioArtwork();
  }

  /// The static maps are in-flight de-duplication registries only. Completed
  /// futures may hold up to 900 KiB of preview bytes; retaining them alongside
  /// the library cache creates a second cache and keeps old page-session bytes
  /// alive. Remove both successful and failed jobs as soon as they settle.
  void _removeCompletedJob(
    Map<String, Future<Uint8List?>> jobs,
    String key,
    Future<Uint8List?> job,
  ) {
    unawaited(job.then<void>(
      (_) {
        if (identical(jobs[key], job)) jobs.remove(key);
      },
      onError: (Object _) {
        if (identical(jobs[key], job)) jobs.remove(key);
      },
    ));
  }

  static const int _maxLocalSvgBytes = 8 * 1024 * 1024;

  Future<Uint8List?> _readLocalSvgBytes(String path) async {
    try {
      final file = uio.File(path);
      final chunks = BytesBuilder(copy: false);
      var totalBytes = 0;
      // Read at most the configured limit plus one byte. A prior `length`
      // check alone would have a TOCTOU race if the file changed while reading.
      await for (final chunk in file.openRead(0, _maxLocalSvgBytes + 1)) {
        totalBytes += chunk.length;
        if (totalBytes > _maxLocalSvgBytes) return null;
        chunks.add(chunk);
      }
      if (totalBytes == 0) return null;
      return chunks.takeBytes();
    } catch (error) {
      debugPrint('AmitarGalleryPlayer local SVG preview skipped: $error');
      return null;
    }
  }

  String? _localImagePath(MediaEntry entry) {
    if (kIsWeb || entry.assetId != null || entry.kind != MediaKind.image) {
      return null;
    }
    final source = entry.source.trim();
    if (source.isEmpty) return null;
    if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(source)) return source;
    final uri = Uri.tryParse(source);
    if (uri?.scheme.toLowerCase() == 'file') {
      try {
        return uri!.toFilePath();
      } catch (_) {
        return null;
      }
    }
    if (uri != null && uri.hasScheme) return null;
    return p.isAbsolute(source) ? source : null;
  }

  void _startImageThumbnail() {
    final entry = widget.entry;
    final controller = widget.controller;
    final session = _pageSession;
    if (session == null ||
        !session.isActive ||
        entry.kind != MediaKind.image ||
        _hasCachedPreview ||
        _localImagePath(entry) != null ||
        controller == null) {
      _imageThumbnail = null;
      return;
    }
    final sourceScheme = Uri.tryParse(entry.source.trim())?.scheme.toLowerCase() ?? '';
    if ({'http', 'https', 'blob', 'data'}.contains(sourceScheme) ||
        entry.extension.toLowerCase() == 'svg') {
      _imageThumbnail = null; // Remote media and SVG stay lazy and are not rasterized globally.
      return;
    }
    final key = _cacheKey(entry, session);
    _imageThumbnail = _imageThumbnailJobs.putIfAbsent(
      key,
      () => _ThumbnailWorkQueue.run<Uint8List?>(() async {
        try {
          if (!session.isActive) return null;
          Uint8List? thumbnail;
          // OS-generated thumbnails are requested only when this page's card
          // becomes active, never during the initial whole-library scan.
          if (entry.assetId != null) {
            final asset = await pm.AssetEntity.fromId(entry.assetId!);
            if (!session.isActive) return null;
            final candidate = await asset?.thumbnailData;
            if (!session.isActive) return null;
            if (candidate != null && candidate.isNotEmpty) thumbnail = candidate;
          }
          if (thumbnail == null || thumbnail.isEmpty) {
            final raw = await controller.readEntryBytes(
              entry,
              maxBytes: _maxImageReadBytes,
            );
            if (!session.isActive || raw.isEmpty) return null;
            final decoded = await compute<Map<String, Object?>, Map<String, Uint8List?>>(
              _decodeScannedImage,
              <String, Object?>{
                'bytes': raw,
                'extension': entry.extension.toLowerCase(),
              },
            );
            if (!session.isActive) return null;
            thumbnail = decoded['thumbnail'];
          }
          if (session.isActive && (thumbnail?.isNotEmpty ?? false)) {
            controller.cacheGeneratedPreview(entry, thumbnail, null);
          }
          return session.isActive && thumbnail?.isNotEmpty == true
              ? thumbnail
              : null;
        } catch (error) {
          if (session.isActive) {
            debugPrint('AmitarGalleryPlayer lazy image thumbnail skipped for ${entry.id}: $error');
          }
          return null;
        }
      },
          lightweight: true,
          isCancelled: () => !session.isActive),
    );
    _removeCompletedJob(_imageThumbnailJobs, key, _imageThumbnail!);
  }

  void _startVideoThumbnail() {
    final entry = widget.entry;
    final session = _pageSession;
    if (session == null ||
        !session.isActive ||
        entry.kind != MediaKind.video ||
        _hasCachedPreview) {
      _videoThumbnail = null;
      return;
    }
    final key = _cacheKey(entry, session);
    final controller = widget.controller;
    _videoThumbnail = _videoThumbnailJobs.putIfAbsent(
      key,
      () => _ThumbnailWorkQueue.run<Uint8List?>(() async {
        final generated = await _generateVideoThumbnail(
          entry,
          controller: widget.controller,
          isCancelled: () => !session.isActive,
        );
        if (session.isActive && generated != null && generated.isNotEmpty) {
          controller?.cacheGeneratedPreview(entry, generated, null);
        }
        return session.isActive ? generated : null;
      },
          isCancelled: () => !session.isActive),
    );
    _removeCompletedJob(_videoThumbnailJobs, key, _videoThumbnail!);
  }

  void _startAudioArtwork() {
    final entry = widget.entry;
    final controller = widget.controller;
    final session = _pageSession;
    if (session == null ||
        !session.isActive ||
        entry.kind != MediaKind.audio ||
        _hasCachedPreview ||
        controller == null) {
      _audioArtwork = null;
      return;
    }
    final key = _cacheKey(entry, session);
    _audioArtwork = _audioArtworkJobs.putIfAbsent(
      key,
      () => _ThumbnailWorkQueue.run<Uint8List?>(() async {
        try {
          if (!session.isActive) return null;
          Uint8List? artwork;
          if (kIsWeb) {
            // Browser imports are stored in this origin's library. Remote URLs
            // are intentionally not downloaded just to render a gallery tile.
            final scheme = Uri.tryParse(entry.source.trim())?.scheme.toLowerCase() ?? '';
            if (scheme == _webMediaScheme || entry.readBytes != null) {
              final raw = await controller.readEntryBytes(entry, maxBytes: 32 * 1024 * 1024);
              if (!session.isActive) return null;
              artwork = _extractEmbeddedAudioArtwork(raw, entry.extension);
            }
          } else {
            // Use platform metadata APIs first; a bounded format-level fallback
            // covers plugins/platforms that do not expose embedded pictures.
            try {
              final metadata = await controller.readEmbeddedMetadata(entry);
              if (!session.isActive) return null;
              artwork = metadata?.imageMetadata?.data;
            } catch (_) {
              if (!session.isActive) return null;
            }
            if (artwork == null || artwork.isEmpty) {
              final raw = await controller.readEntryBytes(entry, maxBytes: 32 * 1024 * 1024);
              if (!session.isActive) return null;
              artwork = _extractEmbeddedAudioArtwork(raw, entry.extension);
            }
          }
          if (artwork == null || artwork.isEmpty || artwork.length > 8 * 1024 * 1024) return null;
          controller.cacheGeneratedPreview(entry, artwork, null);
          return session.isActive ? artwork : null;
        } catch (error) {
          if (session.isActive) {
            debugPrint('AmitarGalleryPlayer audio artwork extraction skipped for ${entry.id}: $error');
          }
          return null;
        }
      },
          isCancelled: () => !session.isActive),
    );
    _removeCompletedJob(_audioArtworkJobs, key, _audioArtwork!);
  }

  @override
  void dispose() {
    // A page owns the work token, not an individual card. The page token is
    // cancelled by MainShell on navigation, avoiding cross-card cancellations
    // when virtualized lists recycle one thumbnail widget.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // IndexedStack retains inactive pages. Do not instantiate ImageProviders,
    // SVG decoders, network requests or cached-byte decodes for an offstage tab.
    if (_pageSession?.isActive != true) return _placeholder(context);
    final entry = widget.entry;
    final source = entry.source.trim();
    final uri = Uri.tryParse(source);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    final cachedBytes = (entry.thumbnailBytes?.isNotEmpty ?? false)
        ? entry.thumbnailBytes
        : ((entry.previewBytes?.isNotEmpty ?? false) ? entry.previewBytes : null);

    if (cachedBytes != null) return _image(context, cachedBytes);

    final localImagePath = _localImagePath(entry);
    if (localImagePath != null) {
      if (entry.extension.toLowerCase() == 'svg') {
        if (_localSvgBytesPath != localImagePath ||
            _localSvgBytesFuture == null) {
          _localSvgBytesPath = localImagePath;
          _localSvgBytesFuture = _readLocalSvgBytes(localImagePath);
        }
        final svgFuture = _localSvgBytesFuture!;
        return FutureBuilder<Uint8List?>(
          future: svgFuture,
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            if (bytes == null || bytes.isEmpty) {
              return _placeholder(
                context,
                loading: snapshot.connectionState == ConnectionState.waiting,
              );
            }
            return SvgPicture.memory(
              bytes,
              fit: widget.fit,
              placeholderBuilder: (_) => _placeholder(context, loading: true),
              errorBuilder: (_, _, _) => _placeholder(context),
            );
          },
        );
      }
      return Image.file(
        uio.File(localImagePath),
        fit: widget.fit,
        cacheWidth: _thumbnailWidth,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _placeholder(context),
      );
    }

    // Remote and browser object URLs are rendered by the platform image codec
    // directly. Never download/duplicate their full bytes in the preprocessing
    // queue merely to make a gallery tile.
    if (entry.kind == MediaKind.image &&
        {'http', 'https', 'blob', 'data'}.contains(scheme)) {
      if (entry.extension.toLowerCase() == 'svg') {
        return SvgPicture.network(
          source,
          fit: widget.fit,
          placeholderBuilder: (_) => _placeholder(context, loading: true),
          errorBuilder: (_, _, _) => _placeholder(context),
        );
      }
      return Image.network(
        source,
        fit: widget.fit,
        cacheWidth: _thumbnailWidth,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _placeholder(context),
      );
    }

    final future = switch (entry.kind) {
      MediaKind.image => _imageThumbnail,
      MediaKind.video => _videoThumbnail,
      MediaKind.audio => _audioArtwork,
      MediaKind.unknown => null,
    };
    if (future == null) return _placeholder(context);
    return FutureBuilder<Uint8List?>(
      future: future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) return _image(context, bytes);
        if (snapshot.connectionState == ConnectionState.waiting &&
            _pageSession?.isActive == true) {
          return _placeholder(context, loading: true);
        }
        return _placeholder(context);
      },
    );
  }

  Widget _image(BuildContext context, Uint8List bytes) {
    if (widget.entry.extension.toLowerCase() == 'svg') {
      return SvgPicture.memory(
        bytes,
        fit: widget.fit,
        placeholderBuilder: (_) => _placeholder(context),
        errorBuilder: (_, _, _) => _placeholder(context),
      );
    }
    return Image.memory(
      bytes,
      fit: widget.fit,
      cacheWidth: _thumbnailWidth,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context, {bool loading = false}) {
    final color = Theme.of(context).colorScheme;
    if (widget.entry.kind == MediaKind.audio) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color.primary.withValues(alpha: 0.24),
              color.tertiary.withValues(alpha: 0.18),
              color.surfaceContainerHighest.withValues(alpha: 0.88),
            ],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.graphic_eq_rounded, size: 38, color: color.primary),
              const SizedBox(height: 4),
              Text(
                widget.entry.extension.toUpperCase(),
                maxLines: 1,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color.onSurfaceVariant,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.primary.withValues(alpha: 0.18),
            color.tertiary.withValues(alpha: 0.10),
            color.surfaceContainerHighest.withValues(alpha: 0.6),
          ],
        ),
      ),
      child: Center(
        child: loading
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: color.primary.withValues(alpha: 0.75),
                ),
              )
            : Icon(
                widget.entry.kind.icon,
                size: 42,
                color: color.primary.withValues(alpha: 0.78),
              ),
      ),
    );
  }
}

class _KindBadge extends StatelessWidget {
  const _KindBadge({required this.kind, required this.controller});
  final MediaKind kind;
  final AppController controller;
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.54),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(kind.icon, color: Colors.white, size: 13),
            const SizedBox(width: 5),
            Text(
              kind.label(controller.isPersian),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallGlassButton extends StatelessWidget {
  const _SmallGlassButton({
    required this.icon,
    required this.onTap,
    this.selected = false,
  });
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.42),
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Icon(
            icon,
            color: selected ? Colors.pinkAccent : Colors.white,
            size: 17,
          ),
        ),
      ),
    );
  }
}

List<PopupMenuEntry<String>> _entryMenu(AppController c, MediaEntry entry) => [
  PopupMenuItem(value: 'play', child: Text(c.t('پخش', 'Play'))),
  if (entry.kind != MediaKind.image) ...[
    PopupMenuItem(
      value: 'queue',
      child: Text(c.t('افزودن به انتهای صف', 'Add to end of queue')),
    ),
    PopupMenuItem(
      value: 'play_next',
      child: Text(c.t('پخش بعدی', 'Play next')),
    ),
  ],
  PopupMenuItem(
    value: 'favorite',
    child: Text(c.t('تغییر علاقه‌مندی', 'Toggle favorite')),
  ),
  PopupMenuItem(
    value: 'hidden',
    child: Text(entry.hidden ? c.t('بازیابی از موارد مخفی', 'Restore from hidden') : c.t('مخفی‌کردن رسانه', 'Hide media')),
  ),
  PopupMenuItem(
    value: 'export',
    child: Text(c.t('ذخیرهٔ یک نسخه', 'Export a copy')),
  ),
  PopupMenuItem(
    value: 'rename_file',
    enabled: c.canRenameLocal(entry),
    child: Text(c.t('تغییرنام واقعی فایل', 'Rename physical file')),
  ),
  PopupMenuItem(
    value: 'copy_file',
    enabled: c.canCopyMoveLocal(entry),
    child: Text(c.t('کپی فیزیکی به پوشه…', 'Copy file to folder…')),
  ),
  PopupMenuItem(
    value: 'move_file',
    enabled: c.canCopyMoveLocal(entry),
    child: Text(c.t('انتقال فیزیکی به پوشه…', 'Move file to folder…')),
  ),
  PopupMenuItem(
    value: 'album',
    child: Text(c.t('انتقال به آلبوم', 'Move to album')),
  ),
  PopupMenuItem(
    value: 'edit',
    child: Text(c.t('ویرایش اطلاعات رسانه', 'Edit media metadata')),
  ),
  PopupMenuItem(
    value: 'details',
    child: Text(c.t('مشخصات فنی و اطلاعات', 'Media details')),
  ),
  PopupMenuItem(
    value: 'trash',
    child: Text(c.t('انتقال به سطل زباله', 'Move to trash')),
  ),
];

void _handleEntryAction(
  BuildContext context,
  AppController c,
  MediaEntry entry,
  String value,
) {
  switch (value) {
    case 'play':
      final index = c.library.indexWhere((e) => e.id == entry.id);
      if (index >= 0) unawaited(c.playAt(index));
      break;
    case 'queue':
      c.enqueue(entry.id);
      break;
    case 'play_next':
      c.enqueue(entry.id, playNext: true);
      break;
    case 'favorite':
      c.toggleFavorite(entry.id);
      break;
    case 'hidden':
      c.toggleMediaHidden(entry.id);
      break;
    case 'export':
      unawaited(c.exportEntry(entry));
      break;
    case 'rename_file':
      unawaited(_renameLocalFile(context, c, entry));
      break;
    case 'copy_file':
      unawaited(c.copyOrMoveLocalFile(entry, move: false));
      break;
    case 'move_file':
      unawaited(c.copyOrMoveLocalFile(entry, move: true));
      break;
    case 'album':
      unawaited(_moveEntryToAlbum(context, c, entry));
      break;
    case 'edit':
      unawaited(_editMediaMetadata(context, c, entry));
      break;
    case 'details':
      unawaited(_showMediaDetails(context, c, entry));
      break;
    case 'trash':
      unawaited(c.moveToTrash(entry.id));
      break;
  }
}

Future<void> _showEntryActions(
  BuildContext context,
  AppController c,
  MediaEntry entry,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) => GlassPanel(
      margin: const EdgeInsets.all(10),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(entry.kind.icon),
              title: Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${entry.album} · ${_formatBytes(entry.sizeBytes)}',
              ),
            ),
            ..._entryMenu(c, entry).whereType<PopupMenuItem<String>>().map(
              (item) => ListTile(
                enabled: item.enabled,
                title: item.child,
                onTap: item.enabled
                    ? () {
                        Navigator.pop(context);
                        _handleEntryAction(context, c, entry, item.value!);
                      }
                    : null,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _renameLocalFile(
  BuildContext context,
  AppController c,
  MediaEntry entry,
) async {
  final controller = TextEditingController(
    text: p.basenameWithoutExtension(entry.title),
  );
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(c.t('تغییرنام فایل', 'Rename file')),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
          decoration: InputDecoration(
            labelText: c.t('نام جدید', 'New name'),
            helperText: c.t(
              'پسوند اصلی فایل حفظ می‌شود.',
              'The original file extension is preserved.',
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(c.t('انصراف', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, controller.text),
          child: Text(c.t('تغییرنام', 'Rename')),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result != null) await c.renameLocalFile(entry, result);
}

Future<void> _editMediaMetadata(
  BuildContext context,
  AppController c,
  MediaEntry entry,
) async {
  final title = TextEditingController(text: entry.title);
  final artist = TextEditingController(text: entry.artist);
  final albumArtist = TextEditingController(text: entry.albumArtist);
  final album = TextEditingController(text: entry.album);
  final genre = TextEditingController(text: entry.genre);
  final year = TextEditingController(text: entry.year?.toString() ?? '');
  final track = TextEditingController(
    text: entry.trackNumber?.toString() ?? '',
  );
  final comment = TextEditingController(text: entry.comment);
  final description = TextEditingController(text: entry.description);
  final save = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(c.t('ویرایش اطلاعات رسانه', 'Edit media metadata')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: InputDecoration(labelText: c.t('عنوان', 'Title')),
              ),
              TextField(
                controller: artist,
                decoration: InputDecoration(labelText: c.t('هنرمند', 'Artist')),
              ),
              TextField(
                controller: albumArtist,
                decoration: InputDecoration(
                  labelText: c.t('هنرمند آلبوم', 'Album artist'),
                ),
              ),
              TextField(
                controller: album,
                decoration: InputDecoration(labelText: c.t('آلبوم', 'Album')),
              ),
              TextField(
                controller: genre,
                decoration: InputDecoration(labelText: c.t('سبک', 'Genre')),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: year,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: c.t('سال', 'Year'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: track,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: c.t('شمارهٔ قطعه', 'Track number'),
                      ),
                    ),
                  ),
                ],
              ),
              TextField(
                controller: comment,
                decoration: InputDecoration(
                  labelText: c.t('توضیح کوتاه', 'Comment'),
                ),
              ),
              TextField(
                controller: description,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: c.t('توضیحات', 'Description'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                c.t(
                  'اطلاعات کتابخانه ذخیره می‌شود؛ در قالب‌ها و پلتفرم‌های پشتیبانی‌شده، تگ‌های قابل‌نوشتن فایل اصلی نیز به‌روزرسانی می‌شوند.',
                  'These edits are saved in the library. On supported platforms and formats, writable file tags are also updated.',
                ),
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(c.t('انصراف', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(c.t('ذخیره', 'Save')),
        ),
      ],
    ),
  );
  if (save == true) {
    await c.updateMediaDetails(
      entry.id,
      title: title.text,
      artist: artist.text,
      albumArtist: albumArtist.text,
      album: album.text,
      genre: genre.text,
      comment: comment.text,
      description: description.text,
      year: int.tryParse(year.text.trim()),
      trackNumber: int.tryParse(track.text.trim()),
    );
  }
  for (final field in [
    title,
    artist,
    albumArtist,
    album,
    genre,
    year,
    track,
    comment,
    description,
  ]) {
    field.dispose();
  }
}

Future<void> _showMediaDetails(
  BuildContext context,
  AppController c,
  MediaEntry entry,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) => GlassPanel(
      margin: const EdgeInsets.all(10),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                c.t('اطلاعات رسانه', 'Media information'),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              _SettingRow(
                title: c.t('نام', 'Name'),
                subtitle: entry.title,
                trailing: const Icon(Icons.title_rounded),
              ),
              _SettingRow(
                title: c.t('نوع و پسوند', 'Type & extension'),
                subtitle:
                    '${entry.kind.label(c.isPersian)} · ${entry.extension.toUpperCase()}',
                trailing: const Icon(Icons.insert_drive_file_outlined),
              ),
              _SettingRow(
                title: c.t('اندازه', 'File size'),
                subtitle: _formatBytes(entry.sizeBytes),
                trailing: const Icon(Icons.data_usage_rounded),
              ),
              _SettingRow(
                title: c.t('منبع', 'Source'),
                subtitle: entry.source,
                trailing: const Icon(Icons.link_rounded),
              ),
              _SettingRow(
                title: c.t('تاریخ ورود', 'Imported'),
                subtitle: entry.addedAt.toLocal().toString(),
                trailing: const Icon(Icons.calendar_today_rounded),
              ),
              _SettingRow(
                title: c.t('آخرین پخش', 'Last played'),
                subtitle: entry.lastPlayedAt?.toLocal().toString() ?? '—',
                trailing: const Icon(Icons.history_rounded),
              ),
              _SettingRow(
                title: c.t('تعداد پخش', 'Play count'),
                subtitle: '${entry.playCount}',
                trailing: const Icon(Icons.play_arrow_rounded),
              ),
              _SettingRow(
                title: c.t('هنرمند کتابخانه', 'Library artist'),
                subtitle: entry.artist.isEmpty ? '—' : entry.artist,
                trailing: const Icon(Icons.person_outline_rounded),
              ),
              _SettingRow(
                title: c.t('سبک کتابخانه', 'Library genre'),
                subtitle: entry.genre.isEmpty ? '—' : entry.genre,
                trailing: const Icon(Icons.category_outlined),
              ),
              const SizedBox(height: 10),
              Text(
                c.t('متادیتای واقعی فایل', 'Embedded file metadata'),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              FutureBuilder<media_meta.Metadata?>(
                future: c.readEmbeddedMetadata(entry),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    return Text(
                      c.t(
                        'خواندن متادیتای فنی این فایل ممکن نشد.',
                        'Could not read embedded metadata for this file.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    );
                  }
                  final metadata = snapshot.data;
                  if (metadata == null) {
                    return Text(
                      c.t(
                        'برای این منبع، خواندن مستقیم متادیتا در دسترس نیست.',
                        'Direct embedded metadata is unavailable for this source.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    );
                  }
                  final art = metadata.imageMetadata?.data;
                  final rows = <Widget>[
                    if (metadata.title?.isNotEmpty == true)
                      _SettingRow(
                        title: c.t('عنوان فایل', 'Embedded title'),
                        subtitle: metadata.title!,
                        trailing: const Icon(Icons.title_rounded),
                      ),
                    if (metadata.artist?.isNotEmpty == true)
                      _SettingRow(
                        title: c.t('هنرمند', 'Artist'),
                        subtitle: metadata.artist!,
                        trailing: const Icon(Icons.person_rounded),
                      ),
                    if (metadata.album?.isNotEmpty == true)
                      _SettingRow(
                        title: c.t('آلبوم', 'Album'),
                        subtitle: metadata.album!,
                        trailing: const Icon(Icons.album_rounded),
                      ),
                    if (metadata.albumArtist?.isNotEmpty == true)
                      _SettingRow(
                        title: c.t('هنرمند آلبوم', 'Album artist'),
                        subtitle: metadata.albumArtist!,
                        trailing: const Icon(Icons.people_rounded),
                      ),
                    if (metadata.genre?.isNotEmpty == true)
                      _SettingRow(
                        title: c.t('ژانر', 'Genre'),
                        subtitle: metadata.genre!,
                        trailing: const Icon(Icons.category_rounded),
                      ),
                    if (metadata.year != null)
                      _SettingRow(
                        title: c.t('سال', 'Year'),
                        subtitle: '${metadata.year}',
                        trailing: const Icon(Icons.calendar_today_rounded),
                      ),
                    if (metadata.trackNumber != null)
                      _SettingRow(
                        title: c.t('شمارهٔ قطعه', 'Track number'),
                        subtitle: '${metadata.trackNumber}',
                        trailing: const Icon(
                          Icons.format_list_numbered_rounded,
                        ),
                      ),
                    if (metadata.duration != null)
                      _SettingRow(
                        title: c.t('مدت', 'Duration'),
                        subtitle: _formatDuration(metadata.duration!),
                        trailing: const Icon(Icons.timer_rounded),
                      ),
                    if (metadata.audioCodec?.isNotEmpty == true)
                      _SettingRow(
                        title: c.t('کدک صوت', 'Audio codec'),
                        subtitle: metadata.audioCodec!,
                        trailing: const Icon(Icons.graphic_eq_rounded),
                      ),
                    if (metadata.videoCodec?.isNotEmpty == true)
                      _SettingRow(
                        title: c.t('کدک ویدیو', 'Video codec'),
                        subtitle: metadata.videoCodec!,
                        trailing: const Icon(Icons.movie_rounded),
                      ),
                    if (metadata.audioBitrate != null)
                      _SettingRow(
                        title: c.t('بیت‌ریت صوت', 'Audio bitrate'),
                        subtitle:
                            '${(metadata.audioBitrate! / 1000).round()} kbps',
                        trailing: const Icon(Icons.speed_rounded),
                      ),
                    if (metadata.videoBitrate != null)
                      _SettingRow(
                        title: c.t('بیت‌ریت ویدیو', 'Video bitrate'),
                        subtitle:
                            '${(metadata.videoBitrate! / 1000).round()} kbps',
                        trailing: const Icon(Icons.speed_rounded),
                      ),
                    if (metadata.sampleRate != null)
                      _SettingRow(
                        title: c.t('نرخ نمونه‌برداری', 'Sample rate'),
                        subtitle: '${metadata.sampleRate} Hz',
                        trailing: const Icon(Icons.multiline_chart_rounded),
                      ),
                    if (metadata.audioChannels != null)
                      _SettingRow(
                        title: c.t('کانال‌های صوتی', 'Audio channels'),
                        subtitle: '${metadata.audioChannels}',
                        trailing: const Icon(Icons.surround_sound_rounded),
                      ),
                    if (metadata.bitsPerSample != null)
                      _SettingRow(
                        title: c.t('عمق بیت', 'Bit depth'),
                        subtitle: '${metadata.bitsPerSample} bit',
                        trailing: const Icon(Icons.tune_rounded),
                      ),
                    if (metadata.videoWidth != null &&
                        metadata.videoHeight != null)
                      _SettingRow(
                        title: c.t('وضوح تصویر', 'Resolution'),
                        subtitle:
                            '${metadata.videoWidth} × ${metadata.videoHeight}',
                        trailing: const Icon(Icons.aspect_ratio_rounded),
                      ),
                    if (metadata.frameRate != null)
                      _SettingRow(
                        title: c.t('نرخ فریم', 'Frame rate'),
                        subtitle:
                            '${metadata.frameRate!.toStringAsFixed(2)} fps',
                        trailing: const Icon(Icons.video_settings_rounded),
                      ),
                    if (metadata.comment?.isNotEmpty == true)
                      _SettingRow(
                        title: c.t('توضیح فایل', 'Embedded comment'),
                        subtitle: metadata.comment!,
                        trailing: const Icon(Icons.notes_rounded),
                      ),
                  ];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (art != null && art.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.memory(
                              art,
                              height: 116,
                              width: 116,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      if (rows.isEmpty && (art == null || art.isEmpty))
                        Text(
                          c.t(
                            'متادیتای قابل‌خواندن پیدا نشد.',
                            'No readable embedded metadata was found.',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ...rows,
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    unawaited(_editMediaMetadata(context, c, entry));
                  },
                  icon: const Icon(Icons.edit_rounded),
                  label: Text(c.t('ویرایش اطلاعات', 'Edit metadata')),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _moveEntryToAlbum(
  BuildContext context,
  AppController c,
  MediaEntry entry,
) async {
  final text = TextEditingController(text: entry.album);
  final value = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(c.t('انتقال به آلبوم', 'Move to album')),
      content: TextField(
        controller: text,
        autofocus: true,
        decoration: InputDecoration(labelText: c.t('نام آلبوم', 'Album name')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(c.t('انصراف', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, text.text),
          child: Text(c.t('ذخیره', 'Save')),
        ),
      ],
    ),
  );
  text.dispose();
  if (value != null && value.trim().isNotEmpty) c.moveToAlbum(entry.id, value);
}

class AlbumsPage extends StatefulWidget {
  const AlbumsPage({super.key, required this.controller, required this.onPlay});
  final AppController controller;
  final VoidCallback onPlay;

  @override
  State<AlbumsPage> createState() => _AlbumsPageState();
}

class _AlbumsPageState extends State<AlbumsPage> {
  late final TextEditingController searchController;
  String query = '';
  String? _activeGroupName;
  MediaKind? kindFilter;
  MediaSearchCriteria advancedCriteria = const MediaSearchCriteria();
  bool _showLandscapeTools = true;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    searchController = TextEditingController();
    searchController.addListener(() => setState(() => query = searchController.text.trim().toLowerCase()));
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Widget _galleryKindChip(MediaKind? value, String label, IconData icon) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 7),
        child: ChoiceChip(
          selected: kindFilter == value,
          onSelected: (_) => setState(() => kindFilter = value),
          avatar: Icon(icon, size: 15),
          label: Text(label),
          visualDensity: VisualDensity.compact,
          showCheckmark: false,
        ),
      );

  bool _matchesAlbumEntry(MediaEntry entry) {
    if (!c.isEntryVisible(entry)) return false;
    final textMatches = _matchesMediaSearchQuery(
      <String>[
        entry.title,
        entry.album,
        c.groupForAlbum(entry.album),
        entry.extension,
        entry.artist,
        entry.albumArtist,
        entry.genre,
        entry.comment,
        entry.description,
      ],
      query,
    );
    final kindMatches = kindFilter == null || entry.kind == kindFilter;
    return textMatches && kindMatches && advancedCriteria.matches(entry, c);
  }

  bool _albumMatches(String name) {
    final entries = c.albums[name] ?? const <MediaEntry>[];
    final nameMatches = _matchesMediaSearchQuery([name], query);
    final matchesActiveFilters = entries.where((entry) {
      final kindMatches = kindFilter == null || entry.kind == kindFilter;
      return c.isEntryVisible(entry) && kindMatches && advancedCriteria.matches(entry, c);
    }).toList(growable: false);
    final matchesSearch = query.isEmpty || nameMatches ||
        matchesActiveFilters.any((entry) => _matchesAlbumEntry(entry));
    final hasActiveFilter = advancedCriteria.isActive || kindFilter != null;
    return matchesSearch &&
        (entries.isEmpty ? !hasActiveFilter : matchesActiveFilters.isNotEmpty);
  }

  Widget _buildAlbumCollection(BuildContext context, List<String> names) {
    final controller = c;
    Widget buildItem(String name) {
      final albumRecords = controller.albumRecords
          .where((r) => r.name.toLowerCase() == name.toLowerCase())
          .toList(growable: false);
      final album = albumRecords.isEmpty ? null : albumRecords.first;
      final albumEntries = controller.albums[name] ?? const <MediaEntry>[];
      final visibleEntries = albumEntries
          .where(controller.isEntryVisible)
          .toList(growable: false);
      var imageCount = 0;
      var videoCount = 0;
      var audioCount = 0;
      for (final entry in visibleEntries) {
        switch (entry.kind) {
          case MediaKind.image:
            imageCount++;
            break;
          case MediaKind.video:
            videoCount++;
            break;
          case MediaKind.audio:
            audioCount++;
            break;
          case MediaKind.unknown:
            break;
        }
      }
      final items = albumEntries
          .where(_matchesAlbumEntry)
          .toList(growable: false);
      return _AlbumCollectionCard(
        key: ValueKey<String>('album-card:${name.toLowerCase()}'),
        name: name,
        displayName: controller.displayAlbumName(name),
        items: items,
        itemCount: visibleEntries.length,
        imageCount: imageCount,
        videoCount: videoCount,
        audioCount: audioCount,
        hidden: album?.hidden ?? false,
        mode: controller.albumViewMode,
        controller: controller,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AlbumDetailPage(
              controller: controller,
              albumName: name,
              onPlay: widget.onPlay,
              kindFilter: kindFilter,
              query: query,
              searchCriteria: advancedCriteria,
            ),
          ),
        ),
        onAction: (action) => _handleAlbumAction(context, controller, name, action),
      );
    }

    if (controller.albumViewMode == MediaViewMode.list) {
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: Column(
          key: const ValueKey<String>('album-collection-list'),
          mainAxisSize: MainAxisSize.min,
          children: [for (final name in names) buildItem(name)],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = _collectionColumnCount(constraints.maxWidth);
        const spacing = 10.0;
        final itemWidth = math.max(
          1.0,
          (constraints.maxWidth - spacing * (columns - 1)) / columns,
        ).toDouble();
        // Album groups already live inside the page's outer scroll view.
        // Keep this collection non-scrollable: nested shrink-wrapped scroll
        // views can receive unstable viewport constraints on Web/Desktop.
        if (controller.albumViewMode == MediaViewMode.masonry) {
          final buckets = List<List<String>>.generate(
            columns,
            (_) => <String>[],
            growable: false,
          );
          final estimatedHeights = List<double>.filled(columns, 0.0);
          for (final name in names) {
            var shortest = 0;
            for (var index = 1; index < columns; index++) {
              if (estimatedHeights[index] < estimatedHeights[shortest]) {
                shortest = index;
              }
            }
            buckets[shortest].add(name);
            final variation = ((name.hashCode & 0x7fffffff) % 5) * 0.11;
            estimatedHeights[shortest] += itemWidth / (0.82 + variation) + spacing;
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var column = 0; column < columns; column++) ...[
                if (column > 0) const SizedBox(width: spacing),
                Expanded(
                  child: Column(
                    children: [
                      for (final name in buckets[column]) ...[
                        buildItem(name),
                        const SizedBox(height: spacing),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        }
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final name in names)
              SizedBox(width: itemWidth, child: buildItem(name)),
          ],
        );
      },
    );
  }

  Widget _buildGroupCollection(
    BuildContext context,
    List<String> groupNames,
    Map<String, List<String>> albumsByGroup,
  ) {
    Widget buildItem(String groupName) {
      final names = albumsByGroup[groupName] ?? const <String>[];
      final previews = names
          .expand((albumName) => c.albums[albumName] ?? const <MediaEntry>[])
          .where(_matchesAlbumEntry)
          .take(4)
          .toList(growable: false);
      // Group counts describe all currently visible media, not just the
      // subset matching the active search text or type filter.
      final count = names.fold<int>(
        0,
        (sum, albumName) => sum +
            (c.albums[albumName] ?? const <MediaEntry>[])
                .where(c.isEntryVisible)
                .length,
      );
      final matchingRecords = c.albumGroups.where((g) => g.name == groupName).toList(growable: false);
      final record = matchingRecords.isEmpty ? null : matchingRecords.first;
      return _AlbumGroupCollectionCard(
        key: ValueKey<String>('album-group-card:${groupName.toLowerCase()}'),
        name: groupName,
        albumNames: names,
        previews: previews,
        mediaCount: count,
        hidden: record?.hidden ?? false,
        mode: c.albumViewMode,
        controller: c,
        onTap: () => setState(() => _activeGroupName = groupName),
        onAction: (action) => _handleGroupAction(context, c, groupName, action),
      );
    }

    if (c.albumViewMode == MediaViewMode.list) {
      return Column(
        key: const ValueKey<String>('group-collection-list'),
        children: [for (final name in groupNames) buildItem(name)],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = _collectionColumnCount(constraints.maxWidth);
        const spacing = 10.0;
        final itemWidth = math.max(
          1.0,
          (constraints.maxWidth - spacing * (columns - 1)) / columns,
        ).toDouble();
        if (c.albumViewMode == MediaViewMode.masonry) {
          final buckets = List<List<String>>.generate(columns, (_) => <String>[]);
          final heights = List<double>.filled(columns, 0);
          for (final name in groupNames) {
            var shortest = 0;
            for (var index = 1; index < columns; index++) {
              if (heights[index] < heights[shortest]) shortest = index;
            }
            buckets[shortest].add(name);
            heights[shortest] += itemWidth *
                (0.78 + ((name.hashCode & 0x7fffffff) % 4) * 0.1) + spacing;
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var column = 0; column < columns; column++) ...[
                if (column > 0) const SizedBox(width: spacing),
                Expanded(
                  child: Column(
                    children: [
                      for (final name in buckets[column]) ...[
                        buildItem(name),
                        const SizedBox(height: spacing),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        }
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final name in groupNames)
              SizedBox(width: itemWidth, child: buildItem(name)),
          ],
        );
      },
    );
  }

  bool _handleAlbumCollectionScroll(UserScrollNotification notification) {
    final size = MediaQuery.sizeOf(context);
    final compactLandscape = size.width > size.height &&
        size.height < 720 && size.width < 1200;
    if (!compactLandscape) {
      if (!_showLandscapeTools && mounted) setState(() => _showLandscapeTools = true);
      return false;
    }
    var show = _showLandscapeTools;
    if (notification.direction == ScrollDirection.reverse) show = false;
    if (notification.direction == ScrollDirection.forward) show = true;
    if (notification.metrics.pixels <= notification.metrics.minScrollExtent + 1) show = true;
    if (show != _showLandscapeTools && mounted) setState(() => _showLandscapeTools = show);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final c = controller;
        final pageSize = MediaQuery.sizeOf(context);
        final width = pageSize.width;
        final isMobile = width < 600;
        final compactLandscape = pageSize.width > pageSize.height &&
            pageSize.height < 720 && pageSize.width < 1200;
        final allNames = c.albums.keys.where((name) {
          if (!_albumMatches(name)) return false;
          if (c.showHidden) return true;
          return c.albumRecords
              .where((record) => record.name.toLowerCase() == name.toLowerCase())
              .every((record) => !record.hidden);
        }).toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

        final groupNames = <String>{
          ...c.albumGroups.map((record) => record.name.trim()),
          ...c.albumRecords.map((record) => record.groupName.trim()),
          ...allNames.map(c.groupForAlbum),
        }.where((name) =>
            name.isNotEmpty &&
            name.toLowerCase() != 'ungrouped' &&
            name != 'بدون گروه').toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

        final albumsByGroup = <String, List<String>>{};
        for (final groupName in groupNames) {
          final matchingGroupRecords = c.albumGroups.where((g) => g.name == groupName).toList(growable: false);
          final groupRecord = matchingGroupRecords.isEmpty ? null : matchingGroupRecords.first;
          if (!c.showHidden && groupRecord?.hidden == true) continue;
          final names = allNames.where((albumName) =>
              c.groupForAlbum(albumName) == groupName).toList(growable: false);
          final nameMatches = query.isEmpty ||
              _matchesMediaSearchQuery([groupName], query);
          if (names.isEmpty && !nameMatches) continue;
          if (names.isNotEmpty || groupRecord != null) {
            albumsByGroup[groupName] = names;
          }
        }
        final visibleGroupNames = albumsByGroup.keys.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

        final currentGroup = _activeGroupName != null && albumsByGroup.containsKey(_activeGroupName)
            ? _activeGroupName
            : null;
        final currentAlbumNames = currentGroup == null
            ? const <String>[]
            : (albumsByGroup[currentGroup] ?? const <String>[]);
        final ungroupedAlbumNames = allNames
            .where((albumName) => c.groupForAlbum(albumName).isEmpty)
            .toList(growable: false);
        final showGroupCards = c.groupNavigationEnabled &&
            currentGroup == null &&
            visibleGroupNames.isNotEmpty;
        final noItems = currentGroup != null
            ? currentAlbumNames.isEmpty
            : allNames.isEmpty;

        return Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            isMobile ? 10 : 18,
            isMobile ? (compactLandscape ? 0 : 4) : 8,
            isMobile ? 10 : 18,
            isMobile ? (compactLandscape ? 2 : 8) : 14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: (!compactLandscape || _showLandscapeTools)
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
              Row(
                children: [
                  if (c.groupNavigationEnabled && currentGroup != null)
                    IconButton(
                      tooltip: c.t('بازگشت به گروه‌ها', 'Back to groups'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _activeGroupName = null),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  Expanded(
                    child: Text(
                      c.groupNavigationEnabled && currentGroup != null
                          ? c.displayGroupName(currentGroup)
                          : c.t('گالری', 'Gallery'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (!isMobile) ...[
                    IconButton(
                      tooltip: c.t('گروه جدید', 'New group'),
                      onPressed: () => _createAlbumGroup(context, c),
                      icon: const Icon(Icons.create_new_folder_rounded),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _createAlbum(context, c),
                      icon: const Icon(Icons.add_rounded),
                      label: Text(c.t('آلبوم', 'Album')),
                    ),
                    const SizedBox(width: 4),
                  ] else
                    PopupMenuButton<String>(
                      tooltip: c.t('عملیات گالری', 'Gallery actions'),
                      onSelected: (action) {
                        switch (action) {
                          case 'new_album':
                            unawaited(_createAlbum(context, c));
                            break;
                          case 'new_group':
                            unawaited(_createAlbumGroup(context, c));
                            break;
                          case 'hidden':
                            if (c.showHidden) {
                              c.toggleShowHidden(false);
                            } else {
                              unawaited(_openHiddenVault(context, c));
                            }
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'new_album', child: Text(c.t('آلبوم جدید', 'New album'))),
                        PopupMenuItem(value: 'new_group', child: Text(c.t('گروه جدید', 'New group'))),
                        PopupMenuItem(value: 'hidden', child: Text(c.showHidden ? c.t('مخفی‌کردن موارد پنهان', 'Hide hidden items') : c.t('نمایش موارد پنهان', 'Show hidden items'))),
                      ],
                    ),
                  _CollectionViewPicker(
                    value: c.albumViewMode,
                    controller: c,
                    onSelected: c.setAlbumViewMode,
                  ),
                ],
              ),
              SizedBox(height: isMobile ? 7 : 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: searchController,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search_rounded),
                        hintText: c.t('جست‌وجوی گروه، آلبوم یا رسانه…', 'Search groups, albums or media…'),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                onPressed: searchController.clear,
                                icon: const Icon(Icons.close_rounded),
                              ),
                        isDense: isMobile,
                        contentPadding: EdgeInsets.symmetric(vertical: isMobile ? 10 : 13),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    visualDensity: isMobile ? VisualDensity.compact : VisualDensity.standard,
                    tooltip: c.t('جست‌وجوی پیشرفته', 'Advanced search'),
                    onPressed: () async {
                      final result = await _showAdvancedMediaSearch(
                        context,
                        c,
                        initial: advancedCriteria,
                      );
                      if (result != null && mounted) {
                        setState(() => advancedCriteria = result);
                      }
                    },
                    icon: Icon(advancedCriteria.isActive
                        ? Icons.filter_alt_rounded
                        : Icons.manage_search_rounded),
                  ),
                ],
              ),
              SizedBox(height: isMobile ? 5 : 8),
              SizedBox(
                height: isMobile ? 36 : 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _galleryKindChip(null, c.t('همه', 'All'), Icons.folder_copy_rounded),
                    _galleryKindChip(MediaKind.image, c.t('تصویر', 'Images'), Icons.image_rounded),
                    _galleryKindChip(MediaKind.video, c.t('ویدیو', 'Videos'), Icons.movie_rounded),
                    _galleryKindChip(MediaKind.audio, c.t('صوت', 'Audio'), Icons.music_note_rounded),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 7),
                      child: FilterChip(
                        selected: c.groupNavigationEnabled,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.folder_special_rounded, size: 15),
                        label: Text(c.t('گروه‌ها', 'Groups')),
                        onSelected: (value) {
                          setState(() => _activeGroupName = null);
                          c.setGroupNavigationEnabled(value);
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 7),
                      child: FilterChip(
                        selected: c.showHidden,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.visibility_off_outlined, size: 15),
                        label: Text(c.t('مخفی', 'Hidden')),
                        onSelected: (value) {
                          if (value) {
                            unawaited(_openHiddenVault(context, c));
                          } else {
                            c.toggleShowHidden(false);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              if (advancedCriteria.isActive)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () => setState(
                      () => advancedCriteria = const MediaSearchCriteria(),
                    ),
                    icon: const Icon(Icons.filter_alt_off_rounded),
                    label: Text(c.t('پاک‌کردن فیلترها', 'Clear filters')),
                  ),
                ),
              SizedBox(height: isMobile ? 5 : 8),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
              Expanded(
                child: NotificationListener<UserScrollNotification>(
                  onNotification: _handleAlbumCollectionScroll,
                  child: noItems
                    ? _EmptyState(
                        icon: Icons.folder_open_rounded,
                        title: c.t('آلبومی وجود ندارد', 'No albums yet'),
                        subtitle: c.t(
                          'یک آلبوم بسازید یا رسانه اضافه کنید.',
                          'Create an album or import media.',
                        ),
                        actionLabel: c.t('آلبوم جدید', 'New album'),
                        onAction: () => _createAlbum(context, c),
                      )
                    : c.groupNavigationEnabled && currentGroup == null
                        ? SingleChildScrollView(
                            key: ValueKey<String>('group-root:${c.albumViewMode.name}'),
                            padding: const EdgeInsets.only(bottom: 26),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (showGroupCards)
                                  _buildGroupCollection(
                                    context,
                                    visibleGroupNames,
                                    albumsByGroup,
                                  ),
                                if (ungroupedAlbumNames.isNotEmpty) ...[
                                  if (showGroupCards)
                                    Padding(
                                      padding: const EdgeInsetsDirectional.fromSTEB(2, 14, 2, 8),
                                      child: Text(
                                        c.t('آلبوم‌ها', 'Albums'),
                                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                  _buildAlbumCollection(context, ungroupedAlbumNames),
                                ],
                                if (!showGroupCards && ungroupedAlbumNames.isEmpty)
                                  _buildAlbumCollection(context, allNames),
                              ],
                            ),
                          )
                        : SingleChildScrollView(
                            key: ValueKey<String>(
                              currentGroup != null
                                  ? 'group-albums:${currentGroup.toLowerCase()}:${c.albumViewMode.name}'
                                  : 'flat-albums:${c.albumViewMode.name}',
                            ),
                            padding: const EdgeInsets.only(bottom: 26),
                            child: _buildAlbumCollection(
                              context,
                              currentGroup != null ? currentAlbumNames : allNames,
                            ),
                          ),
                  ),
              ),
            ],
          ),
        );
      },
    );
  }

}

Future<String?> _askName(
  BuildContext context,
  AppController c,
  String title, {
  String initial = '',
  String label = '',
}) async {
  final text = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: text,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: label.isEmpty ? c.t('نام', 'Name') : label,
        ),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(c.t('انصراف', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, text.text),
          child: Text(c.t('ذخیره', 'Save')),
        ),
      ],
    ),
  );
  text.dispose();
  return result;
}

Future<MediaSearchCriteria?> _showAdvancedMediaSearch(
  BuildContext context,
  AppController c, {
  MediaSearchCriteria initial = const MediaSearchCriteria(),
}) async {
  final query = TextEditingController(text: initial.query);
  final folder = TextEditingController(text: initial.folder);
  final extension = TextEditingController(text: initial.extension);
  final minSize = TextEditingController(text: initial.minSizeMiB?.toString() ?? '');
  final maxSize = TextEditingController(text: initial.maxSizeMiB?.toString() ?? '');
  var kind = initial.kind;
  var favoritesOnly = initial.favoritesOnly;
  final result = await showDialog<MediaSearchCriteria>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.manage_search_rounded),
            const SizedBox(width: 10),
            Expanded(child: Text(c.t('جست‌وجوی پیشرفته', 'Advanced search'))),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: query, decoration: InputDecoration(
                  labelText: c.t('عبارت جست‌وجو', 'Search terms'),
                  hintText: c.t('عنوان، هنرمند، توضیحات…', 'Title, artist, description…'),
                  prefixIcon: const Icon(Icons.search_rounded),
                )),
                const SizedBox(height: 10),
                TextField(controller: folder, decoration: InputDecoration(
                  labelText: c.t('پوشه یا آلبوم', 'Folder or album'),
                  prefixIcon: const Icon(Icons.folder_outlined),
                )),
                const SizedBox(height: 10),
                TextField(controller: extension, decoration: InputDecoration(
                  labelText: c.t('پسوند دقیق', 'Exact extension'),
                  hintText: 'mp4, jpg, mp3…',
                  prefixIcon: const Icon(Icons.insert_drive_file_outlined),
                )),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: InputDecoration(
                    labelText: c.t('نوع رسانه', 'Media type'),
                    prefixIcon: const Icon(Icons.perm_media_outlined),
                  ),
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(c.t('همهٔ انواع', 'All types'))),
                    DropdownMenuItem(value: 'image', child: Text(c.t('تصویر', 'Image'))),
                    DropdownMenuItem(value: 'video', child: Text(c.t('ویدیو', 'Video'))),
                    DropdownMenuItem(value: 'audio', child: Text(c.t('صوت', 'Audio'))),
                    DropdownMenuItem(value: 'unknown', child: Text(c.t('سایر', 'Other'))),
                  ],
                  onChanged: (value) => setDialogState(() => kind = value ?? 'all'),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: favoritesOnly,
                  onChanged: (value) => setDialogState(() => favoritesOnly = value),
                  title: Text(c.t('فقط علاقه‌مندی‌ها', 'Favorites only')),
                ),
                Row(
                  children: [
                    Expanded(child: TextField(
                      controller: minSize,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: c.t('حداقل حجم (MiB)', 'Min size (MiB)')),
                    )),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(
                      controller: maxSize,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: c.t('حداکثر حجم (MiB)', 'Max size (MiB)')),
                    )),
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(c.t('فیلتر حجم اختیاری است؛ مقدارها را بر حسب مگابایت وارد کنید.', 'Size bounds are optional and use MiB.'), style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, const MediaSearchCriteria()),
            child: Text(c.t('پاک‌کردن فیلترها', 'Clear filters')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(c.t('انصراف', 'Cancel')),
          ),
          FilledButton.icon(
            onPressed: () {
              final min = double.tryParse(minSize.text.trim());
              final max = double.tryParse(maxSize.text.trim());
              if ((minSize.text.trim().isNotEmpty && (min == null || !min.isFinite || min < 0)) ||
                  (maxSize.text.trim().isNotEmpty && (max == null || !max.isFinite || max < 0)) ||
                  (min != null && max != null && max < min)) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(c.t('محدودهٔ حجم معتبر نیست.', 'The size range is invalid.'))));
                return;
              }
              Navigator.pop(dialogContext, MediaSearchCriteria(
                query: query.text, folder: folder.text, extension: extension.text,
                kind: kind, favoritesOnly: favoritesOnly,
                minSizeMiB: minSize.text.trim().isEmpty ? null : min,
                maxSizeMiB: maxSize.text.trim().isEmpty ? null : max,
              ));
            },
            icon: const Icon(Icons.check_rounded),
            label: Text(c.t('اعمال فیلتر', 'Apply filters')),
          ),
        ],
      ),
    ),
  );
  query.dispose();
  folder.dispose();
  extension.dispose();
  minSize.dispose();
  maxSize.dispose();
  return result;
}

Future<void> _createAlbum(BuildContext context, AppController c) async {
  final name = await _askName(context, c, c.t('ساخت آلبوم', 'Create album'));
  if (name == null) return;
  if (!c.createAlbum(name)) {
    c.reportError(
      c.t(
        'نام آلبوم خالی یا تکراری است.',
        'Album name is empty or already exists.',
      ),
    );
  }
}

Future<void> _createAlbumGroup(BuildContext context, AppController c) async {
  final name = await _askName(
    context,
    c,
    c.t('ساخت گروه آلبوم', 'Create album group'),
  );
  if (name == null) return;
  if (!c.createAlbumGroup(name)) {
    c.reportError(
      c.t(
        'نام گروه خالی یا تکراری است.',
        'Group name is empty or already exists.',
      ),
    );
  }
}

Future<void> _handleAlbumAction(
  BuildContext context,
  AppController c,
  String name,
  String action,
) async {
  switch (action) {
    case 'rename':
      final next = await _askName(
        context,
        c,
        c.t('تغییر نام آلبوم', 'Rename album'),
        initial: name,
      );
      if (next != null && !c.renameAlbum(name, next)) {
        c.reportError(
          c.t(
            'نام جدید نامعتبر یا تکراری است.',
            'The new album name is invalid or duplicated.',
          ),
        );
      }
      break;
    case 'group':
      final groups = c.albumGroups.map((g) => g.name).toList();
      if (groups.isEmpty) {
        await _createAlbumGroup(context, c);
        return;
      }
      final selected = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(c.t('انتخاب گروه', 'Choose group')),
          children: groups
              .map(
                (g) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, g),
                  child: Text(g),
                ),
              )
              .toList(),
        ),
      );
      if (selected != null) c.setAlbumGroup(name, selected);
      break;
    case 'hide':
      c.toggleAlbumHidden(name);
      break;
    case 'delete':
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(c.t('حذف آلبوم؟', 'Delete album?')),
          content: Text(
            c.t(
              'رسانه‌های داخل آن به آلبوم واردشده‌ها منتقل می‌شوند؛ فایل‌های اصلی حذف نمی‌شوند.',
              'Items are reassigned to Imports; original files are not deleted.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(c.t('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(c.t('حذف', 'Delete')),
            ),
          ],
        ),
      );
      if (confirm == true) c.deleteAlbum(name);
      break;
  }
}

Future<void> _handleGroupAction(
  BuildContext context,
  AppController c,
  String name,
  String action,
) async {
  switch (action) {
    case 'rename':
      final next = await _askName(
        context,
        c,
        c.t('تغییر نام گروه', 'Rename group'),
        initial: name,
      );
      if (next != null && !c.renameAlbumGroup(name, next)) {
        c.reportError(
          c.t(
            'نام جدید نامعتبر یا تکراری است.',
            'The new group name is invalid or duplicated.',
          ),
        );
      }
      break;
    case 'hide':
      c.toggleAlbumGroupHidden(name);
      break;
    case 'delete':
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(c.t('حذف گروه؟', 'Delete group?')),
          content: Text(
            c.t(
              'آلبوم‌های این گروه به فهرست عادی آلبوم‌ها بازمی‌گردند.',
              'Albums in this group return to the regular album collection.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(c.t('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(c.t('حذف', 'Delete')),
            ),
          ],
        ),
      );
      if (confirm == true) c.deleteAlbumGroup(name);
      break;
  }
}

class _AlbumGroupCollectionCard extends StatelessWidget {
  const _AlbumGroupCollectionCard({
    super.key,
    required this.name,
    required this.albumNames,
    required this.previews,
    required this.mediaCount,
    required this.hidden,
    required this.mode,
    required this.controller,
    required this.onTap,
    required this.onAction,
  });

  final String name;
  final List<String> albumNames;
  final List<MediaEntry> previews;
  final int mediaCount;
  final bool hidden;
  final MediaViewMode mode;
  final AppController controller;
  final VoidCallback onTap;
  final ValueChanged<String> onAction;

  Widget _preview(BuildContext context) {
    if (previews.isEmpty) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              controller.accent.withValues(alpha: 0.18),
              Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.75),
            ],
          ),
        ),
        child: Center(
          child: Icon(Icons.folder_special_rounded, size: 42, color: controller.accent),
        ),
      );
    }
    if (previews.length == 1) {
      return _Thumbnail(entry: previews.first, controller: controller, fit: BoxFit.cover);
    }
    final cells = previews.take(4).toList(growable: false);
    return Row(
      children: [
        for (var index = 0; index < cells.length; index++) ...[
          if (index > 0) const SizedBox(width: 2),
          Expanded(
            child: SizedBox.expand(
              child: _Thumbnail(
                key: ValueKey<String>('group-preview:${name.toLowerCase()}:${cells[index].id}'),
                entry: cells[index],
                controller: controller,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<PopupMenuEntry<String>> get _menu => [
    PopupMenuItem(value: 'rename', child: Text(controller.t('تغییر نام گروه', 'Rename group'))),
    PopupMenuItem(
      value: 'hide',
      child: Text(hidden ? controller.t('نمایش گروه', 'Show group') : controller.t('مخفی‌کردن گروه', 'Hide group')),
    ),
    PopupMenuItem(value: 'delete', child: Text(controller.t('حذف گروه', 'Delete group'))),
  ];

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final title = c.displayGroupName(name);
    final details = c.t(
      '${albumNames.length} آلبوم · $mediaCount رسانه${hidden ? ' · مخفی' : ''}',
      '${albumNames.length} albums · $mediaCount items${hidden ? ' · hidden' : ''}',
    );
    if (mode == MediaViewMode.list) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: GlassPanel(
          padding: EdgeInsets.zero,
          radius: 18,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(9, 9, 5, 9),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: SizedBox(width: 116, height: 88, child: _preview(context)),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 5),
                          Text(details, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          const SizedBox(height: 6),
                          Text(c.t('برای مشاهدهٔ آلبوم‌ها باز کنید', 'Open to view albums'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.accent)),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: c.t('عملیات گروه', 'Group actions'),
                      onSelected: onAction,
                      itemBuilder: (_) => _menu,
                      icon: const Icon(Icons.more_vert_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final ratio = switch (mode) {
      MediaViewMode.tiles => 1.55,
      MediaViewMode.masonry => 0.92 + ((name.hashCode & 0x7fffffff) % 4) * 0.12,
      _ => 1.16,
    };
    return GlassPanel(
      padding: EdgeInsets.zero,
      radius: 20,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                child: AspectRatio(
                  aspectRatio: ratio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _preview(context),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black.withValues(alpha: 0.78)],
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        top: 5,
                        end: 5,
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: const CircleBorder(),
                          child: PopupMenuButton<String>(
                            tooltip: c.t('عملیات گروه', 'Group actions'),
                            onSelected: onAction,
                            itemBuilder: (_) => _menu,
                            icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        start: 10,
                        end: 10,
                        bottom: 10,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 3),
                            Text(details, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.94))),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 10, 9),
                child: Row(
                  children: [
                    Icon(Icons.folder_special_rounded, size: 16, color: c.accent),
                    const SizedBox(width: 6),
                    Expanded(child: Text(c.t('شامل ${albumNames.length} آلبوم', '${albumNames.length} albums inside'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall)),
                    const Icon(Icons.arrow_outward_rounded, size: 17),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Album cards always display the persisted-library count of visible media,
/// independent from transient search/type filters used only for previews.
class _AlbumCollectionCard extends StatelessWidget {
  const _AlbumCollectionCard({
    super.key,
    required this.name,
    required this.displayName,
    required this.items,
    required this.itemCount,
    required this.imageCount,
    required this.videoCount,
    required this.audioCount,
    required this.hidden,
    required this.mode,
    required this.controller,
    required this.onTap,
    required this.onAction,
  });

  final String name;
  final String displayName;
  final List<MediaEntry> items;
  final int itemCount;
  final int imageCount;
  final int videoCount;
  final int audioCount;
  final bool hidden;
  final MediaViewMode mode;
  final AppController controller;
  final VoidCallback onTap;
  final ValueChanged<String> onAction;

  List<PopupMenuEntry<String>> get _menu => [
    if (!controller.isImportsAlbum(name))
      PopupMenuItem(value: 'rename', child: Text(controller.t('تغییر نام', 'Rename'))),
    PopupMenuItem(value: 'group', child: Text(controller.t('تغییر گروه', 'Change group'))),
    PopupMenuItem(value: 'hide', child: Text(hidden ? controller.t('نمایش آلبوم', 'Show album') : controller.t('مخفی‌کردن آلبوم', 'Hide album'))),
    if (!controller.isImportsAlbum(name))
      PopupMenuItem(value: 'delete', child: Text(controller.t('حذف آلبوم', 'Delete album'))),
  ];

  String _kindSummary(AppController c) => c.t(
    '$imageCount عکس · $videoCount ویدیو · $audioCount صوت',
    '$imageCount photos · $videoCount videos · $audioCount audio',
  );

  Widget _placeholder(BuildContext context, {IconData icon = Icons.photo_library_rounded}) =>
      ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Center(child: Icon(icon, color: controller.accent, size: 42)),
      );

  Widget _preview(BuildContext context) {
    final previews = items.take(4).toList(growable: false);
    if (previews.isEmpty) return _placeholder(context);
    if (previews.length == 1) {
      return _Thumbnail(entry: previews.first, controller: controller, fit: BoxFit.cover);
    }

    // Every non-list album card now contains a compact preview of its own
    // media, rather than being a list row with a separate view-mode control
    // applied only to the media screen opened after tapping it.
    if (mode == MediaViewMode.grid) {
      return Column(
        children: [
          for (var row = 0; row < 2; row++) ...[
            if (row > 0) const SizedBox(height: 2),
            Expanded(
              child: Row(
                children: [
                  for (var column = 0; column < 2; column++) ...[
                    if (column > 0) const SizedBox(width: 2),
                    Expanded(
                      child: SizedBox.expand(
                        child: row * 2 + column < previews.length
                            ? _Thumbnail(
                                key: ValueKey<String>(
                                  'album-grid-preview:${name.toLowerCase()}:${previews[row * 2 + column].id}',
                                ),
                                entry: previews[row * 2 + column],
                                controller: controller,
                                fit: BoxFit.cover,
                              )
                            : _placeholder(context, icon: Icons.photo_outlined),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    }

    if (mode == MediaViewMode.tiles) {
      return Row(
        children: [
          for (var index = 0; index < previews.length; index++) ...[
            if (index > 0) const SizedBox(width: 2),
            Expanded(
              child: SizedBox.expand(
                child: _Thumbnail(
                  key: ValueKey<String>('album-preview:${name.toLowerCase()}:${previews[index].id}'),
                  entry: previews[index],
                  controller: controller,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ],
        ],
      );
    }

    final primary = previews.first;
    final secondary = previews.skip(1).toList(growable: false);
    return Row(
      children: [
        Expanded(
          flex: 7,
          child: SizedBox.expand(
            child: _Thumbnail(
              key: ValueKey<String>('album-preview-primary:${name.toLowerCase()}:${primary.id}'),
              entry: primary,
              controller: controller,
              fit: BoxFit.cover,
            ),
          ),
        ),
        const SizedBox(width: 2),
        Expanded(
          flex: 5,
          child: Column(
            children: [
              for (var index = 0; index < 3; index++) ...[
                if (index > 0) const SizedBox(height: 2),
                Expanded(
                  child: SizedBox.expand(
                    child: index < secondary.length
                        ? _Thumbnail(
                            key: ValueKey<String>(
                              'album-preview-side:${name.toLowerCase()}:${secondary[index].id}',
                            ),
                            entry: secondary[index],
                            controller: controller,
                            fit: BoxFit.cover,
                          )
                        : _placeholder(context, icon: Icons.photo_outlined),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (mode == MediaViewMode.list) {
      final cover = items.isEmpty ? null : items.first;
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: GlassPanel(
          padding: EdgeInsets.zero,
          radius: 18,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(10, 9, 6, 9),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: MediaQuery.sizeOf(context).width < 600 ? 92 : 108,
                        height: MediaQuery.sizeOf(context).width < 600 ? 78 : 88,
                        child: cover == null
                            ? _placeholder(context, icon: Icons.photo_library_rounded)
                            : _Thumbnail(
                                key: ValueKey<String>('album-list-cover:${name.toLowerCase()}:${cover.id}'),
                                entry: cover,
                                controller: c,
                                fit: BoxFit.cover,
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            c.t('$itemCount رسانه${hidden ? ' · مخفی' : ''}', '$itemCount items${hidden ? ' · hidden' : ''}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _kindSummary(c),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.82), fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: c.t('بازکردن آلبوم', 'Open album'),
                      onPressed: onTap,
                      icon: const Icon(Icons.arrow_forward_ios_rounded, size: 17),
                    ),
                    PopupMenuButton<String>(
                      tooltip: c.t('عملیات آلبوم', 'Album actions'),
                      onSelected: onAction,
                      itemBuilder: (_) => _menu,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final availableWidth = MediaQuery.sizeOf(context).width;
    final ratio = switch (mode) {
      MediaViewMode.tiles => availableWidth < 600 ? 1.28 : 1.46,
      MediaViewMode.grid => availableWidth < 600 ? 1.18 : 1.12,
      MediaViewMode.masonry => (0.84 + ((name.hashCode & 0x7fffffff) % 5) * 0.10),
      _ => 1.08,
    };
    return GlassPanel(
      padding: EdgeInsets.zero,
      radius: 18,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                child: AspectRatio(
                  aspectRatio: ratio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _preview(context),
                      if (mode != MediaViewMode.grid)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.black.withValues(alpha: 0.74)],
                            ),
                          ),
                        ),
                      PositionedDirectional(
                        top: 6,
                        end: 6,
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.42),
                          shape: const CircleBorder(),
                          child: PopupMenuButton<String>(
                            tooltip: c.t('عملیات آلبوم', 'Album actions'),
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.more_vert_rounded, color: Colors.white, size: 19),
                            onSelected: onAction,
                            itemBuilder: (_) => _menu,
                          ),
                        ),
                      ),
                      if (mode != MediaViewMode.grid)
                        PositionedDirectional(
                          start: 10,
                          end: 10,
                          bottom: 10,
                          child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(displayName, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 3),
                            Text(c.t('$itemCount رسانه${hidden ? ' · مخفی' : ''}', '$itemCount items${hidden ? ' · hidden' : ''}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.94))),
                            const SizedBox(height: 2),
                            Text(_kindSummary(c), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.82), fontSize: 9)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (mode == MediaViewMode.grid)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(11, 9, 6, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 3),
                            Text(c.t('$itemCount رسانه${hidden ? ' · مخفی' : ''}', '$itemCount items${hidden ? ' · hidden' : ''}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                            const SizedBox(height: 2),
                            Text(_kindSummary(c), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.82), fontSize: 9)),
                          ],
                        ),
                      ),
                      Icon(Icons.arrow_outward_rounded, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showAlbumInformation(BuildContext context, AppController c, String albumName) async {
  final entries = (c.albums[albumName] ?? const <MediaEntry>[])
      .where(c.isEntryVisible).toList(growable: false);
  final albumRecord = c.albumRecords.cast<AlbumRecord?>().firstWhere(
    (record) => record != null && record.name.toLowerCase() == albumName.toLowerCase(),
    orElse: () => null,
  );
  final paths = <String>{
    if (albumRecord?.sourcePath?.trim().isNotEmpty == true) albumRecord!.sourcePath!.trim(),
    for (final entry in entries)
      if (entry.albumPath?.trim().isNotEmpty == true) entry.albumPath!.trim(),
  }.toList(growable: false)..sort();
  var images = 0;
  var videos = 0;
  var audio = 0;
  var bytes = 0;
  for (final entry in entries) {
    bytes += entry.sizeBytes;
    switch (entry.kind) {
      case MediaKind.image: images++; break;
      case MediaKind.video: videos++; break;
      case MediaKind.audio: audio++; break;
      case MediaKind.unknown: break;
    }
  }
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(c.t('اطلاعات آلبوم', 'Album information')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(c.displayAlbumName(albumName), style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              _InformationLine(label: c.t('تعداد رسانه', 'Media items'), value: entries.length.toString()),
              _InformationLine(label: c.t('تصویر', 'Images'), value: images.toString()),
              _InformationLine(label: c.t('ویدیو', 'Videos'), value: videos.toString()),
              _InformationLine(label: c.t('صوت', 'Audio'), value: audio.toString()),
              _InformationLine(label: c.t('حجم مجموع', 'Total size'), value: _formatBytes(bytes)),
              const Divider(height: 24),
              Text(c.t('مسیر پوشهٔ اصلی', 'Source folder path'), style: Theme.of(dialogContext).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 7),
              if (paths.isEmpty)
                Text(c.t('این آلبوم مسیر پوشهٔ فیزیکی ندارد یا به‌صورت دستی ساخته شده است.', 'This album has no physical source folder, or it was created manually.'))
              else
                for (final path in paths)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SelectableText(path, textDirection: TextDirection.ltr, style: Theme.of(dialogContext).textTheme.bodySmall),
                  ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(c.t('بستن', 'Close')))],
    ),
  );
}

class _InformationLine extends StatelessWidget {
  const _InformationLine({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [Expanded(child: Text(label)), Text(value, style: const TextStyle(fontWeight: FontWeight.w700))]),
  );
}

class AlbumDetailPage extends StatelessWidget {
  const AlbumDetailPage({
    super.key,
    required this.controller,
    required this.albumName,
    required this.onPlay,
    this.kindFilter,
    this.query = '',
    this.searchCriteria = const MediaSearchCriteria(),
  });
  final AppController controller;
  final String albumName;
  final VoidCallback onPlay;
  final MediaKind? kindFilter;
  final String query;
  final MediaSearchCriteria searchCriteria;
  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final normalizedQuery = query.trim().toLowerCase();
        final albumTotalCount = (c.albums[albumName] ?? const <MediaEntry>[])
            .where(c.isEntryVisible)
            .length;
        final items = c.sortedLibrary.where((entry) {
          if (!c.isEntryVisible(entry)) return false;
          if (!_sameName(entry.album, albumName)) return false;
          if (kindFilter != null && entry.kind != kindFilter) return false;
          if (!searchCriteria.matches(entry, c)) return false;
          if (normalizedQuery.isEmpty) return true;
          return <String>[
            entry.title,
            entry.album,
            entry.extension,
            entry.artist,
            entry.albumArtist,
            entry.genre,
            entry.comment,
            entry.description,
          ].any((value) => value.toLowerCase().contains(normalizedQuery));
        }).toList(growable: false);
        return Directionality(
          textDirection: c.isPersian ? TextDirection.rtl : TextDirection.ltr,
          child: SurfaceMaterialScope(
            material: c.surfaceMaterial,
            accent: c.accent,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: _AmbientBackground(material: c.surfaceMaterial),
                ),
                Scaffold(
                  backgroundColor: Colors.transparent,
                  appBar: AppBar(
                    backgroundColor: Colors.transparent,
                    surfaceTintColor: Colors.transparent,
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(c.displayAlbumName(albumName)),
                        Text(
                          c.t(
                            items.length == albumTotalCount
                                ? '$albumTotalCount رسانه'
                                : '${items.length} از $albumTotalCount رسانه',
                            items.length == albumTotalCount
                                ? '$albumTotalCount items'
                                : '${items.length} of $albumTotalCount items',
                          ),
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      IconButton(
                        tooltip: c.t('اطلاعات آلبوم', 'Album information'),
                        onPressed: () => unawaited(_showAlbumInformation(context, c, albumName)),
                        icon: const Icon(FluentIcons.info_24_regular),
                      ),
                      _CollectionViewPicker(
                        value: c.mediaViewMode,
                        controller: c,
                        onSelected: c.setMediaViewMode,
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: items.isEmpty
                        ? _EmptyState(
                            icon: Icons.folder_off_rounded,
                            title: c.t('آلبوم خالی است', 'Album is empty'),
                            subtitle: c.t(
                              'رسانه‌ای در این آلبوم باقی نمانده است.',
                              'No media remains in this album.',
                            ),
                          )
                        : _MediaCollectionView(
                            entries: items,
                            controller: c,
                            mode: c.mediaViewMode,
                            storageKey: 'album-${Uri.encodeComponent(albumName.trim().toLowerCase())}',
                            padding: EdgeInsets.zero,
                            onTap: (entry) {
                              final target = c.library.indexWhere((e) => e.id == entry.id);
                              if (target >= 0) {
                                unawaited(c.playAt(target));
                                onPlay();
                                Navigator.pop(context);
                              }
                            },
                          ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  bool _showInfo = false;
  bool _fullscreenTogglePending = false;
  final GlobalKey<_AutoHidePlayerChromeState> _playerChromeKey =
      GlobalKey<_AutoHidePlayerChromeState>();
  final ValueNotifier<bool> _keepChromeVisible = ValueNotifier<bool>(false);
  final Set<String> _chromePinReasons = <String>{};
  AppController get c => widget.controller;

  @override
  void dispose() {
    _keepChromeVisible.dispose();
    super.dispose();
  }

  /// Keeps the auto-hiding controls visible while a specific interactive
  /// surface is open. Independent reasons prevent one menu from unpinning a
  /// toolbar that is still expanded.
  void _setChromePinned(String reason, bool value) {
    if (!mounted) return;
    final changed = value
        ? _chromePinReasons.add(reason)
        : _chromePinReasons.remove(reason);
    if (changed) {
      _keepChromeVisible.value = _chromePinReasons.isNotEmpty;
    }
  }
  bool get _isFullscreen => c.isPlayerFullscreen;

  Future<void> _toggleFullscreen() async {
    // Ignore rapid duplicate taps while a platform UI-mode transition is
    // pending. The requested state is changed exactly once per user action.
    if (_fullscreenTogglePending || !mounted) return;
    _fullscreenTogglePending = true;
    try {
      await c.setPlayerFullscreen(!_isFullscreen);
    } finally {
      _fullscreenTogglePending = false;
    }
  }

  Future<void> _openInfo() async {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 720) {
      _setChromePinned('mobile-info-sheet', true);
      try {
        await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheetContext) => DraggableScrollableSheet(
          initialChildSize: 0.58,
          minChildSize: 0.28,
          maxChildSize: 0.92,
          expand: false,
          builder: (context, scrollController) => GlassPanel(
            margin: const EdgeInsets.all(10),
            child: SingleChildScrollView(
              controller: scrollController,
              child: _PlayerControls(controller: c, onClose: () => Navigator.of(sheetContext).pop()),
            ),
          ),
        ),
        );
      } finally {
        _setChromePinned('mobile-info-sheet', false);
      }
      return;
    }
    if (mounted) {
      setState(() => _showInfo = !_showInfo);
      _setChromePinned('desktop-info', _showInfo);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        final focusedContext = FocusManager.instance.primaryFocus?.context;
        final isEditingText = focusedContext != null &&
            focusedContext.findAncestorWidgetOfExactType<EditableText>() != null;
        if (isEditingText) return KeyEventResult.ignored;
        if (event is KeyDownEvent) {
          _playerChromeKey.currentState?.revealForInteraction();
        }
        // Toggle commands are edge-triggered. KeyRepeatEvent is deliberately
        // ignored for F/F11/Escape so holding a key cannot reverse the state
        // immediately after the first transition.
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            _isFullscreen) {
          unawaited(_toggleFullscreen());
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.f1) {
          unawaited(_showPlayerShortcutHelp(context, c));
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.f11 ||
                event.logicalKey == LogicalKeyboardKey.keyF)) {
          unawaited(_toggleFullscreen());
          return KeyEventResult.handled;
        }
        return _handlePlayerKey(event, c);
      },
      child: Padding(
        padding: _isFullscreen
            ? EdgeInsets.zero
            : const EdgeInsetsDirectional.fromSTEB(4, 4, 4, 4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900 && !_isFullscreen;
            c.videoViewportSize = Size(
              constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
              constraints.maxHeight.isFinite ? constraints.maxHeight : 0,
            );
            c.updateVideoOutputSize(
              c.videoViewportSize,
              MediaQuery.devicePixelRatioOf(context),
            );
            final compactControls = constraints.maxWidth < 560 || constraints.maxHeight < 520;
            final compactLandscape = constraints.maxWidth > constraints.maxHeight && constraints.maxHeight < 720;
            final current = c.currentItem;
            Widget? mediaSurface;
            if (current != null) {
              if (current.kind == MediaKind.image) {
                mediaSurface = _ImageViewport(
                  key: ValueKey(current.id),
                  controller: c,
                  entry: current,
                );
              } else if (current.kind == MediaKind.video) {
                final videoOutput = RepaintBoundary(
                  child: Video(
                    controller: c.videoController,
                    controls: NoVideoControls,
                    fit: BoxFit.contain,
                    wakelock: !kIsWeb,
                    subtitleViewConfiguration: SubtitleViewConfiguration(
                      style: TextStyle(
                        fontSize: c.subtitleSize,
                        color: Color(c.subtitleColorValue),
                        height: 1.35,
                        backgroundColor: Colors.black.withValues(
                          alpha: c.subtitleBackgroundOpacity,
                        ),
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.center,
                      padding: EdgeInsets.fromLTRB(
                        14,
                        18,
                        14,
                        compactLandscape ? 34 : (compactControls ? 70 : 116),
                      ),
                    ),
                  ),
                );
                mediaSurface = Stack(
                  fit: StackFit.expand,
                  children: [
                    if (c.isCurrentMediaOpened)
                      ValueListenableBuilder<double>(
                        valueListenable: c.videoZoomNotifier,
                        child: videoOutput,
                        builder: (context, videoZoom, videoChild) =>
                            ValueListenableBuilder<Offset>(
                          valueListenable: c.videoPanNotifier,
                          child: videoChild,
                          builder: (context, videoPan, content) {
                            final media = content!;
                            // Keep the native texture on the direct render path
                            // during normal playback. Add transforms only when
                            // the user actually zooms or pans the frame.
                            if (videoZoom <= 1.001 &&
                                videoPan.distanceSquared < 0.01) {
                              return media;
                            }
                            return ClipRect(
                              child: Transform.translate(
                                offset: videoPan,
                                child: Transform.scale(
                                  scale: videoZoom,
                                  alignment: Alignment.center,
                                  child: media,
                                ),
                              ),
                            );
                          },
                        ),
                      )
                    else
                      _VideoOpeningStage(controller: c, entry: current),
                    if (c.isCurrentMediaOpened)
                      Positioned.fill(
                        child: _PlayerTouchGestureLayer(
                          key: ValueKey<String>('player-touch-${current.id}'),
                          controller: c,
                          kind: current.kind,
                        ),
                      ),
                  ],
                );
              } else if (current.kind == MediaKind.audio) {
                mediaSurface = Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        8,
                        _isFullscreen ? 12 : (compactControls ? 40 : 48),
                        8,
                        compactLandscape ? 58 : (compactControls ? 70 : 104),
                      ),
                      child: _AudioVisual(
                        entry: current,
                        playing: c.isPlaying,
                        controller: c,
                      ),
                    ),
                    Positioned.fill(
                      child: _PlayerTouchGestureLayer(
                        key: ValueKey<String>('player-touch-${current.id}'),
                        controller: c,
                        kind: current.kind,
                      ),
                    ),
                  ],
                );
              } else {
                mediaSurface = Center(
                  child: _EmptyState(
                    icon: Icons.insert_drive_file_outlined,
                    title: c.t('قالب رسانه پشتیبانی نمی‌شود', 'Unsupported media type'),
                    subtitle: c.t(
                      'این فایل به‌عنوان تصویر، ویدیو یا صوت شناخته نشده است.',
                      'This file is not recognized as an image, video or audio item.',
                    ),
                  ),
                );
              }
            }
            final infoWidth = math.min(380.0, constraints.maxWidth * (wide ? 0.38 : 0.88));
            final stageRadius = _isFullscreen ? 0.0 : 22.0;
            return GlassPanel(
              padding: EdgeInsets.zero,
              radius: stageRadius,
              blur: 0,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(stageRadius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0xFF080A12)),
                    if (current == null)
                      Center(
                        child: _EmptyState(
                          icon: Icons.play_circle_outline_rounded,
                          title: c.t('چیزی برای پخش انتخاب نشده', 'Nothing is playing'),
                          subtitle: c.t('از گالری یک رسانه انتخاب کنید.', 'Choose a media item from your library.'),
                        ),
                      ),
                    if (current != null && mediaSurface != null)
                      Positioned.fill(
                        child: _AutoHidePlayerChrome(
                          key: _playerChromeKey,
                          controller: c,
                          keepVisible: _keepChromeVisible,
                          mediaChild: mediaSurface,
                          hideWhenIdle: current.kind != MediaKind.video,
                          idleDelay: Duration(seconds: compactControls ? 7 : 5),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (current.kind == MediaKind.video) ...[
                                PositionedDirectional(
                                  top: compactLandscape ? 3 : 10,
                                  end: _isFullscreen ? 8 : (compactLandscape ? 46 : 62),
                                  start: compactLandscape ? 54 : 88,
                                  child: _FloatingVideoToolbar(
                                    controller: c,
                                    onInfoTap: _openInfo,
                                    onExpandedChanged: (value) =>
                                        _setChromePinned('video-tools', value),
                                  ),
                                ),
                                PositionedDirectional(
                                  start: 12,
                                  end: 12,
                                  bottom: compactLandscape ? 5 : 12,
                                  child: _FloatingVideoControls(
                                    controller: c,
                                    compact: compactControls,
                                    dense: compactLandscape,
                                    onMenuVisibilityChanged: (value) =>
                                        _setChromePinned('video-menu', value),
                                  ),
                                ),
                              ],
                              if (current.kind == MediaKind.image) ...[
                                if (c.visibleImageCount > 1) ...[
                                  PositionedDirectional(
                                    start: 8,
                                    top: 0,
                                    bottom: 0,
                                    child: Center(child: _ImageNavigationButton(controller: c, previous: true, compact: compactControls)),
                                  ),
                                  PositionedDirectional(
                                    end: 8,
                                    top: 0,
                                    bottom: 0,
                                    child: Center(child: _ImageNavigationButton(controller: c, previous: false, compact: compactControls)),
                                  ),
                                ],
                                PositionedDirectional(
                                  start: 8,
                                  end: 8,
                                  bottom: compactControls ? 5 : 10,
                                  child: Center(
                                    child: _FloatingImageControls(
                                      controller: c,
                                      onInfoTap: _openInfo,
                                      compact: compactControls,
                                    ),
                                  ),
                                ),
                              ],
                              if (current.kind == MediaKind.audio) ...[
                                PositionedDirectional(
                                  top: compactLandscape ? 3 : 56,
                                  end: compactLandscape ? 8 : 10,
                                  child: _FloatingAudioToolbar(
                                    controller: c,
                                    onInfoTap: _openInfo,
                                    onExpandedChanged: (value) =>
                                        _setChromePinned('audio-tools', value),
                                  ),
                                ),
                                PositionedDirectional(
                                  start: 10,
                                  end: 10,
                                  bottom: compactLandscape ? 5 : 10,
                                  child: _FloatingAudioControls(
                                    controller: c,
                                    onInfoTap: _openInfo,
                                    compact: compactControls,
                                    dense: compactLandscape,
                                    onMenuVisibilityChanged: (value) =>
                                        _setChromePinned('audio-menu', value),
                                  ),
                                ),
                              ],
                              if (wide)
                                PositionedDirectional(
                                  end: 12,
                                  top: 56,
                                  bottom: 12,
                                  width: infoWidth,
                                  child: IgnorePointer(
                                    ignoring: !_showInfo,
                                    child: AnimatedSlide(
                                      offset: _showInfo ? Offset.zero : const Offset(0.08, 0),
                                      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      child: AnimatedOpacity(
                                        opacity: _showInfo ? 1 : 0,
                                        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
                                        child: _PlayerControls(controller: c, onClose: () {
                                          setState(() => _showInfo = false);
                                          _setChromePinned('desktop-info', false);
                                        }),
                                      ),
                                    ),
                                  ),
                                ),
                              PositionedDirectional(
                                start: 8,
                                top: 8,
                                child: SafeArea(
                                  minimum: const EdgeInsets.all(4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _PlayerPill(
                                        text: current.extension.toUpperCase().isEmpty
                                            ? current.kind.label(c.isPersian)
                                            : current.extension.toUpperCase(),
                                      ),
                                      const SizedBox(width: 8),
                                      _PlayerWindowActions(
                                        controller: c,
                                        isFullscreen: _isFullscreen,
                                        onToggleFullscreen: _toggleFullscreen,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (!_isFullscreen)
                                PositionedDirectional(
                                  end: 10,
                                  top: 10,
                                  child: SafeArea(
                                    child: _MediaControlSurface(
                                      radius: 14,
                                      padding: const EdgeInsets.all(1),
                                      child: IconButton(
                                        tooltip: c.t('کمینه‌سازی پخش‌کننده', 'Minimize player'),
                                        visualDensity: VisualDensity.compact,
                                        onPressed: c.minimizePlayer,
                                        icon: const Icon(FluentIcons.arrow_minimize_24_regular),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (current?.kind == MediaKind.audio && c.lastError != null)
                      PositionedDirectional(
                        start: 16,
                        end: 16,
                        top: 58,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 620),
                            child: _MediaControlSurface(
                              radius: 16,
                              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
                              child: Row(
                                children: [
                                  Icon(Icons.error_outline_rounded, color: Theme.of(context).colorScheme.error),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      c.lastError!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurface),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: c.currentIndex < 0
                                        ? null
                                        : () => unawaited(c.playAt(c.currentIndex, recordHistory: false, updatePlayStats: false)),
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: Text(c.t('تلاش دوباره', 'Retry')),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (current?.kind == MediaKind.video && c.isBuffering)
                      const PositionedDirectional(
                        start: 16,
                        top: 56,
                        child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
      },
    );
  }
}

/// Compact file-type badge used by the player stage.
class _PlayerPill extends StatelessWidget {
  const _PlayerPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _MediaControlSurface(
      blur: 18,
      radius: 16,
      padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 10, 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 156),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.35,
              ),
        ),
      ),
    );
  }
}

/// Metadata side panel shared by the desktop overlay and the mobile sheet.
/// It deliberately shows a storage category rather than exposing a full local
/// path, which may contain private user or device information.
class _PlayerControls extends StatelessWidget {
  const _PlayerControls({required this.controller, required this.onClose});

  final AppController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final entry = c.currentItem;
    final isPersian = c.isPersian;
    final scheme = Theme.of(context).colorScheme;

    Widget detail({
      required IconData icon,
      required String label,
      required String value,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 17, color: scheme.onSurfaceVariant),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 2),
                  SelectableText(
                    value,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return GlassPanel(
      blur: 24,
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded, color: c.accent),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  c.t('اطلاعات رسانه', 'Media information'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
              IconButton(
                tooltip: c.t('بستن پنل اطلاعات', 'Close information panel'),
                visualDensity: VisualDensity.compact,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const Divider(height: 16),
          if (entry == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                c.t('رسانه‌ای در حال پخش نیست.', 'No media is currently open.'),
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            Text(
              entry.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(entry.kind.icon, size: 15),
                  label: Text(entry.kind.label(isPersian)),
                ),
                if (entry.extension.isNotEmpty)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(entry.extension.toUpperCase()),
                  ),
                if (entry.favorite)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.favorite_rounded, size: 14),
                    label: Text(c.t('علاقه‌مندی', 'Favorite')),
                  ),
              ],
            ),
            const Divider(height: 18),
            detail(
              icon: Icons.folder_open_outlined,
              label: c.t('آلبوم', 'Album'),
              value: entry.album,
            ),
            if (entry.albumPath?.trim().isNotEmpty == true)
              detail(
                icon: Icons.folder_copy_outlined,
                label: c.t('مسیر پوشه', 'Folder path'),
                value: entry.albumPath!.trim(),
              ),
            if (entry.artist.isNotEmpty)
              detail(
                icon: Icons.person_outline_rounded,
                label: c.t('هنرمند', 'Artist'),
                value: entry.artist,
              ),
            if (entry.albumArtist.isNotEmpty)
              detail(
                icon: Icons.people_outline_rounded,
                label: c.t('هنرمند آلبوم', 'Album artist'),
                value: entry.albumArtist,
              ),
            if (entry.genre.isNotEmpty)
              detail(
                icon: Icons.category_outlined,
                label: c.t('سبک', 'Genre'),
                value: entry.genre,
              ),
            if (entry.year != null)
              detail(
                icon: Icons.calendar_today_outlined,
                label: c.t('سال', 'Year'),
                value: entry.year.toString(),
              ),
            detail(
              icon: Icons.data_usage_rounded,
              label: c.t('اندازهٔ فایل', 'File size'),
              value: _formatBytes(entry.sizeBytes),
            ),
            detail(
              icon: Icons.storage_rounded,
              label: c.t('محل نگهداری', 'Storage'),
              value: entry.assetId != null
                  ? c.t('کتابخانهٔ رسانهٔ دستگاه', 'Device media library')
                  : entry.managedByApp
                      ? c.t('فضای واردشدهٔ برنامه', 'App-managed storage')
                      : Uri.tryParse(entry.source)?.hasAuthority == true
                          ? c.t('منبع آنلاین یا انتخاب‌شده', 'Online or selected source')
                          : c.t('فایل محلی یا واردشده', 'Local or imported file'),
            ),
            detail(
              icon: Icons.event_available_outlined,
              label: c.t('افزوده‌شده', 'Added'),
              value: entry.addedAt.toLocal().toIso8601String().split('T').first,
            ),
            detail(
              icon: Icons.play_circle_outline_rounded,
              label: c.t('تعداد پخش', 'Play count'),
              value: entry.playCount.toString(),
            ),
            if (entry.lastPlayedAt != null)
              detail(
                icon: Icons.history_rounded,
                label: c.t('آخرین پخش', 'Last played'),
                value: entry.lastPlayedAt!
                    .toLocal()
                    .toIso8601String()
                    .replaceFirst('T', ' ')
                    .split('.')
                    .first,
              ),
            if (entry.description.isNotEmpty)
              detail(
                icon: Icons.notes_rounded,
                label: c.t('توضیحات', 'Description'),
                value: entry.description,
              ),
          ],
        ],
      ),
    );
  }
}

/// Floating window actions are shared by image, video and audio sessions.
/// Multi-view opens an in-app pane workspace; it does not spawn native OS windows.
/// Media-specific tools remain in their corresponding toolbars.
class _PlayerWindowActions extends StatelessWidget {
  const _PlayerWindowActions({
    required this.controller,
    required this.isFullscreen,
    required this.onToggleFullscreen,
  });

  final AppController controller;
  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final current = c.currentItem;
    final hasMedia = current != null;
    final canOpenWorkspace = current != null &&
        (current.kind == MediaKind.image || current.kind == MediaKind.video || current.kind == MediaKind.audio);
    return Material(
      color: Colors.black.withValues(alpha: 0.62),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: isFullscreen
                  ? c.t('خروج از تمام‌صفحه', 'Exit fullscreen')
                  : c.t('تمام‌صفحه', 'Fullscreen'),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 38, height: 38),
              onPressed: hasMedia ? onToggleFullscreen : null,
              icon: Icon(
                isFullscreen
                    ? FluentIcons.full_screen_minimize_24_regular
                    : FluentIcons.full_screen_maximize_24_regular,
                color: Colors.white,
              ),
            ),
            IconButton(
              tooltip: c.t('فضای کاری چندپنجره‌ای', 'Multi-window workspace'),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 38, height: 38),
              onPressed: canOpenWorkspace
                  ? () => unawaited(_openMultiMediaWorkspace(context, c))
                  : null,
              icon: const Icon(FluentIcons.window_apps_24_regular, color: Colors.white),
            ),
            IconButton(
              tooltip: c.t('بستن رسانه', 'Close media'),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 38, height: 38),
              onPressed: hasMedia ? () => unawaited(c.closeCurrentMedia()) : null,
              icon: const Icon(FluentIcons.dismiss_24_regular, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openMultiMediaWorkspace(
  BuildContext context,
  AppController controller,
) async {
  await controller.pausePrimaryForMultiView();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MultiMediaWorkspaceDialog(controller: controller),
  );
}

/// Normalized geometry for the in-app multi-window workspace. Values are
/// independent of device pixels so a saved arrangement remains meaningful
/// when the browser or desktop window is resized.
class WorkspaceWindowLayout {
  const WorkspaceWindowLayout._();

  static Rect tile(int index, int count) {
    if (count <= 1) return const Rect.fromLTWH(0.025, 0.025, 0.95, 0.95);
    const columns = 2;
    final rows = (count + columns - 1) ~/ columns;
    const leftInset = 0.025;
    const topInset = 0.025;
    const horizontalGap = 0.018;
    const verticalGap = 0.024;
    final cellWidth = (1 - leftInset * 2 - horizontalGap) / columns;
    final cellHeight = (1 - topInset * 2 - verticalGap * (rows - 1)) / rows;
    final column = index % columns;
    final row = index ~/ columns;
    return clamp(Rect.fromLTWH(
      leftInset + column * (cellWidth + horizontalGap),
      topInset + row * (cellHeight + verticalGap),
      cellWidth,
      cellHeight,
    ));
  }

  static Rect cascade(int index) => clamp(Rect.fromLTWH(
        0.055 + index * 0.035,
        0.055 + index * 0.035,
        0.70,
        0.76,
      ));

  static Rect clamp(Rect value) {
    final width = value.width.clamp(0.30, 0.97).toDouble();
    final height = value.height.clamp(0.30, 0.97).toDouble();
    final left = value.left.clamp(0.0, 1.0 - width).toDouble();
    final top = value.top.clamp(0.0, 1.0 - height).toDouble();
    return Rect.fromLTWH(left, top, width, height);
  }
}

class _MultiMediaWorkspaceDialog extends StatefulWidget {
  const _MultiMediaWorkspaceDialog({required this.controller});
  final AppController controller;

  @override
  State<_MultiMediaWorkspaceDialog> createState() =>
      _MultiMediaWorkspaceDialogState();
}

class _MultiMediaWorkspaceDialogState
    extends State<_MultiMediaWorkspaceDialog> {
  static const int _maxPanes = 4;
  final Set<String> _selectedIds = <String>{};
  final Map<String, Rect> _windowBounds = <String, Rect>{};
  final Set<String> _minimizedIds = <String>{};
  final List<String> _zOrder = <String>[];
  String? _audioFocusId;
  String? _maximizedId;
  String? _activeId;
  String _query = '';
  MediaKind? _kindFilter;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final current = c.currentItem;
    if (current != null &&
        (current.kind == MediaKind.image || current.kind == MediaKind.video || current.kind == MediaKind.audio)) {
      _selectedIds.add(current.id);
      _windowBounds[current.id] = WorkspaceWindowLayout.tile(0, 1);
      _zOrder.add(current.id);
      _activeId = current.id;
      if (current.kind == MediaKind.video || current.kind == MediaKind.audio) {
        _audioFocusId = current.id;
      }
    }
  }

  List<MediaEntry> get _available => c.library
      .where(
        (entry) =>
            c.isEntryVisible(entry) &&
            (entry.kind == MediaKind.image || entry.kind == MediaKind.video || entry.kind == MediaKind.audio) &&
            (_kindFilter == null || entry.kind == _kindFilter) &&
            (_query.trim().isEmpty ||
                entry.title.toLowerCase().contains(_query.trim().toLowerCase()) ||
                entry.album.toLowerCase().contains(_query.trim().toLowerCase())),
      )
      .take(400)
      .toList(growable: false);

  List<MediaEntry> get _selected => [
        for (final id in _selectedIds)
          for (final entry in c.library)
            if (entry.id == id &&
                (entry.kind == MediaKind.image || entry.kind == MediaKind.video || entry.kind == MediaKind.audio))
              entry,
      ].take(_maxPanes).toList(growable: false);

  void _focusWindow(String id) {
    if (_activeId == id && _zOrder.isNotEmpty && _zOrder.last == id) return;
    setState(() {
      _activeId = id;
      _zOrder.remove(id);
      _zOrder.add(id);
    });
  }

  void _toggleEntry(MediaEntry entry, bool selected) {
    setState(() {
      if (selected) {
        if (_selectedIds.length >= _maxPanes) {
          c.reportStatus(
            c.t(
              'حداکثر چهار پنجرهٔ رسانه هم‌زمان قابل نمایش است.',
              'A maximum of four media windows can be open at once.',
            ),
          );
          return;
        }
        if (_selectedIds.add(entry.id)) {
          _maximizedId = null;
          final ids = _selectedIds.toList(growable: false);
          for (var index = 0; index < ids.length; index++) {
            _windowBounds[ids[index]] = WorkspaceWindowLayout.tile(index, ids.length);
          }
          _zOrder.remove(entry.id);
          _zOrder.add(entry.id);
          _activeId = entry.id;
        }
      } else {
        _selectedIds.remove(entry.id);
        _windowBounds.remove(entry.id);
        _minimizedIds.remove(entry.id);
        _zOrder.remove(entry.id);
        if (_audioFocusId == entry.id) _audioFocusId = null;
        if (_maximizedId == entry.id) _maximizedId = null;
        if (_activeId == entry.id) _activeId = _zOrder.isEmpty ? null : _zOrder.last;
        final remainingIds = _selectedIds.toList(growable: false);
        for (var index = 0; index < remainingIds.length; index++) {
          _windowBounds[remainingIds[index]] = WorkspaceWindowLayout.tile(
            index,
            remainingIds.length,
          );
        }
      }
    });
  }

  void _moveWindow(String id, Offset delta, Size stageSize) {
    final old = _windowBounds[id] ?? WorkspaceWindowLayout.tile(0, 1);
    if (stageSize.width <= 0 || stageSize.height <= 0) return;
    setState(() {
      _windowBounds[id] = WorkspaceWindowLayout.clamp(old.shift(Offset(
        delta.dx / stageSize.width,
        delta.dy / stageSize.height,
      )));
      _activeId = id;
      _zOrder.remove(id);
      _zOrder.add(id);
    });
  }

  void _resizeWindow(String id, Offset delta, Size stageSize) {
    final old = _windowBounds[id] ?? WorkspaceWindowLayout.tile(0, 1);
    if (stageSize.width <= 0 || stageSize.height <= 0) return;
    setState(() {
      _windowBounds[id] = WorkspaceWindowLayout.clamp(Rect.fromLTWH(
        old.left,
        old.top,
        old.width + delta.dx / stageSize.width,
        old.height + delta.dy / stageSize.height,
      ));
      _activeId = id;
      _zOrder.remove(id);
      _zOrder.add(id);
    });
  }

  void _minimizeWindow(String id) {
    setState(() {
      _minimizedIds.add(id);
      if (_maximizedId == id) _maximizedId = null;
      if (_audioFocusId == id) _audioFocusId = null;
      if (_activeId == id) {
        final remaining = _zOrder
            .where((value) => !_minimizedIds.contains(value))
            .toList(growable: false);
        _activeId = remaining.isEmpty ? null : remaining.last;
      }
    });
  }

  void _restoreWindow(String id) {
    setState(() {
      _minimizedIds.remove(id);
      _activeId = id;
      _zOrder.remove(id);
      _zOrder.add(id);
    });
  }

  void _toggleMaximize(String id) {
    setState(() {
      _maximizedId = _maximizedId == id ? null : id;
      _minimizedIds.remove(id);
      _activeId = id;
      _zOrder.remove(id);
      _zOrder.add(id);
    });
  }

  void _arrangeTiled() {
    setState(() {
      _maximizedId = null;
      _minimizedIds.clear();
      final ids = _selected.map((entry) => entry.id).toList(growable: false);
      for (var i = 0; i < ids.length; i++) {
        _windowBounds[ids[i]] = WorkspaceWindowLayout.tile(i, ids.length);
      }
      _zOrder
        ..clear()
        ..addAll(ids);
      _activeId = ids.isEmpty ? null : ids.last;
    });
  }

  void _arrangeCascade() {
    setState(() {
      _maximizedId = null;
      _minimizedIds.clear();
      final ids = _selected.map((entry) => entry.id).toList(growable: false);
      for (var i = 0; i < ids.length; i++) {
        _windowBounds[ids[i]] = WorkspaceWindowLayout.cascade(i);
      }
      _zOrder
        ..clear()
        ..addAll(ids);
      _activeId = ids.isEmpty ? null : ids.last;
    });
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final selected = _selected;
    final visibleIds = <String>{for (final entry in selected) entry.id};
    final ordered = _zOrder
        .where(visibleIds.contains)
        .map((id) => selected.firstWhere((entry) => entry.id == id))
        .toList(growable: true);
    for (final entry in selected) {
      if (!ordered.any((value) => value.id == entry.id)) ordered.add(entry);
    }
    return Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: SurfaceMaterialScope(
        material: c.surfaceMaterial,
        accent: c.accent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: _AmbientBackground(material: c.surfaceMaterial)),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GlassPanel(
                      radius: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Icon(Icons.dashboard_customize_rounded, color: c.accent),
                          Text(
                            c.t('فضای کاری چندپنجره‌ای', 'Multi-window workspace'),
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                          ),
                          Text('${selected.length}/$_maxPanes', style: Theme.of(context).textTheme.labelMedium),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: selected.isEmpty ? null : _arrangeTiled,
                            icon: const Icon(Icons.grid_view_rounded),
                            label: Text(c.t('چیدمان کاشی‌ای', 'Tile')),
                          ),
                          OutlinedButton.icon(
                            onPressed: selected.isEmpty ? null : _arrangeCascade,
                            icon: const Icon(Icons.layers_rounded),
                            label: Text(c.t('چیدمان آبشاری', 'Cascade')),
                          ),
                          OutlinedButton.icon(
                            onPressed: _minimizedIds.isEmpty ? null : () => setState(() => _minimizedIds.clear()),
                            icon: const Icon(Icons.web_asset_rounded),
                            label: Text(c.t('بازگردانی پنجره‌ها', 'Restore all')),
                          ),
                          IconButton.filledTonal(
                            tooltip: c.t('بستن فضای کاری', 'Close workspace'),
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: wide
                          ? Row(
                              children: [
                                SizedBox(width: 246, child: _buildLibraryPanel(context, dense: false)),
                                const SizedBox(width: 10),
                                Expanded(child: _buildWindowStage(context, ordered)),
                              ],
                            )
                          : Column(
                              children: [
                                SizedBox(height: 118, child: _buildLibraryPanel(context, dense: true)),
                                const SizedBox(height: 8),
                                Expanded(child: _buildWindowStage(context, ordered)),
                              ],
                            ),
                    ),
                    const SizedBox(height: 8),
                    _buildWorkspaceTaskbar(context, selected, compact: width < 620),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLibraryPanel(BuildContext context, {required bool dense}) {
    final available = _available;
    final scheme = Theme.of(context).colorScheme;
    return GlassPanel(
      radius: 18,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.folder_open_rounded, size: 18),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  c.t('کتابخانه', 'Library'),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              Text('${available.length}', style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
          if (!dense) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: c.t('جست‌وجوی نام یا آلبوم', 'Search name or album'),
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              children: [
                FilterChip(
                  label: Text(c.t('همه', 'All')),
                  selected: _kindFilter == null,
                  onSelected: (_) => setState(() => _kindFilter = null),
                  visualDensity: VisualDensity.compact,
                ),
                FilterChip(
                  label: Text(c.t('تصویر', 'Images')),
                  selected: _kindFilter == MediaKind.image,
                  onSelected: (_) => setState(() => _kindFilter = _kindFilter == MediaKind.image ? null : MediaKind.image),
                  visualDensity: VisualDensity.compact,
                ),
                FilterChip(
                  label: Text(c.t('ویدیو', 'Videos')),
                  selected: _kindFilter == MediaKind.video,
                  onSelected: (_) => setState(() => _kindFilter = _kindFilter == MediaKind.video ? null : MediaKind.video),
                  visualDensity: VisualDensity.compact,
                ),
                FilterChip(
                  label: Text(c.t('صوت', 'Audio')),
                  selected: _kindFilter == MediaKind.audio,
                  onSelected: (_) => setState(() => _kindFilter = _kindFilter == MediaKind.audio ? null : MediaKind.audio),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ],
          Expanded(
            child: available.isEmpty
                ? Center(
                    child: Text(
                      c.t('رسانه‌ای پیدا نشد.', 'No media found.'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  )
                : ListView.builder(
                    scrollDirection: dense ? Axis.horizontal : Axis.vertical,
                    itemCount: available.length,
                    itemBuilder: (context, index) {
                      final entry = available[index];
                      final chosen = _selectedIds.contains(entry.id);
                      return SizedBox(
                        width: dense ? 230 : null,
                        child: ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          selected: chosen,
                          selectedTileColor: c.accent.withValues(alpha: 0.10),
                          leading: Icon(entry.kind.icon, color: chosen ? c.accent : scheme.onSurfaceVariant),
                          title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: dense ? null : Text(entry.album, maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Icon(chosen ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded, size: 18),
                          onTap: () => _toggleEntry(entry, !chosen),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildWindowStage(BuildContext context, List<MediaEntry> ordered) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stageSize = constraints.biggest;
        final compact = MediaQuery.sizeOf(context).width < 620;
        Rect pixelRect(String id, int index) {
          final normalized = _windowBounds[id] ?? WorkspaceWindowLayout.tile(index, ordered.length);
          return Rect.fromLTWH(
            normalized.left * stageSize.width,
            normalized.top * stageSize.height,
            normalized.width * stageSize.width,
            normalized.height * stageSize.height,
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.20),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.30)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _WorkspaceGridPainter(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.035)),
                  ),
                ),
                if (ordered.isEmpty)
                  Center(
                    child: _EmptyState(
                      icon: Icons.dashboard_customize_rounded,
                      title: c.t('پنجره‌ای باز نیست', 'No open media windows'),
                      subtitle: c.t('از کتابخانه یک یا چند تصویر، ویدیو یا صوت انتخاب کنید.', 'Open one or more images, videos or audio tracks from the library.'),
                    ),
                  ),
                for (var index = 0; index < ordered.length; index++)
                  Builder(
                    builder: (context) {
                      final entry = ordered[index];
                      final minimized = _minimizedIds.contains(entry.id);
                      final maximized = _maximizedId == entry.id;
                      final isCovered = _maximizedId != null && !maximized;
                      final rect = maximized || compact
                          ? Rect.fromLTWH(6, 6, stageSize.width - 12, stageSize.height - 12)
                          : pixelRect(entry.id, index);
                      return Positioned.fromRect(
                        rect: rect,
                        child: Offstage(
                          offstage: minimized || isCovered || (compact && _activeId != entry.id),
                          child: _WorkspaceMediaWindow(
                            key: ValueKey('mdi-window-${entry.id}'),
                            entry: entry,
                            controller: c,
                            active: _activeId == entry.id,
                            maximized: maximized,
                            compact: compact,
                            audioFocused: _audioFocusId == entry.id,
                            onFocus: () => _focusWindow(entry.id),
                            onMove: (delta) => _moveWindow(entry.id, delta, stageSize),
                            onResize: (delta) => _resizeWindow(entry.id, delta, stageSize),
                            onMinimize: () => _minimizeWindow(entry.id),
                            onMaximize: () => _toggleMaximize(entry.id),
                            onAudioFocus: () => setState(() {
                              _audioFocusId = _audioFocusId == entry.id ? null : entry.id;
                              _activeId = entry.id;
                            }),
                            onClose: () => _toggleEntry(entry, false),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWorkspaceTaskbar(
    BuildContext context,
    List<MediaEntry> selected, {
    required bool compact,
  }) {
    final minimized = compact
        ? selected
        : selected.where((entry) => _minimizedIds.contains(entry.id)).toList(growable: false);
    return GlassPanel(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        children: [
          Icon(Icons.desktop_windows_rounded, size: 17, color: c.accent),
          const SizedBox(width: 7),
          Text(c.t('پنجره‌ها', 'Windows'), style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(width: 8),
          Expanded(
            child: minimized.isEmpty
                ? Text(c.t('برای کمینه‌سازی از دکمهٔ پنجره استفاده کنید.', 'Use a window title-bar button to minimize it.'), style: Theme.of(context).textTheme.labelSmall)
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in minimized)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ActionChip(
                              avatar: Icon(entry.kind.icon, size: 16),
                              label: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              onPressed: () => _restoreWindow(entry.id),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          Text('${selected.length} / $_maxPanes', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _WorkspaceGridPainter extends CustomPainter {
  const _WorkspaceGridPainter({required this.color});
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color..strokeWidth = 1;
    const step = 24.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }
  @override
  bool shouldRepaint(covariant _WorkspaceGridPainter oldDelegate) => oldDelegate.color != color;
}

class _WorkspaceMediaWindow extends StatelessWidget {
  const _WorkspaceMediaWindow({
    super.key,
    required this.entry,
    required this.controller,
    required this.active,
    required this.maximized,
    required this.compact,
    required this.audioFocused,
    required this.onFocus,
    required this.onMove,
    required this.onResize,
    required this.onMinimize,
    required this.onMaximize,
    required this.onAudioFocus,
    required this.onClose,
  });

  final MediaEntry entry;
  final AppController controller;
  final bool active;
  final bool maximized;
  final bool compact;
  final bool audioFocused;
  final VoidCallback onFocus;
  final ValueChanged<Offset> onMove;
  final ValueChanged<Offset> onResize;
  final VoidCallback onMinimize;
  final VoidCallback onMaximize;
  final VoidCallback onAudioFocus;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onFocus,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          border: Border.all(
            color: active ? c.accent.withValues(alpha: 0.88) : scheme.outlineVariant.withValues(alpha: 0.55),
            width: active ? 1.7 : 1,
          ),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: active ? 0.28 : 0.17), blurRadius: active ? 28 : 18, offset: const Offset(0, 10)),
            if (active) BoxShadow(color: c.accent.withValues(alpha: 0.12), blurRadius: 22, spreadRadius: -8),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Column(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => onFocus(),
                onPanUpdate: compact ? null : (details) => onMove(details.delta),
                onDoubleTap: onMaximize,
                child: Container(
                  height: 42,
                  padding: const EdgeInsetsDirectional.only(start: 10, end: 5),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        scheme.surface.withValues(alpha: active ? 0.96 : 0.88),
                        scheme.surfaceContainerHigh.withValues(alpha: active ? 0.90 : 0.78),
                      ],
                    ),
                    border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35))),
                  ),
                  child: Row(
                    children: [
                      Icon(entry.kind.icon, size: 17, color: c.accent),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      if (entry.kind == MediaKind.video || entry.kind == MediaKind.audio)
                        IconButton(
                          tooltip: audioFocused ? c.t('قطع صدای این پنجره', 'Mute this window') : c.t('تمرکز صدا', 'Give this window audio focus'),
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                          onPressed: onAudioFocus,
                          icon: Icon(audioFocused ? Icons.volume_up_rounded : Icons.volume_off_rounded, size: 17, color: audioFocused ? c.accent : scheme.onSurfaceVariant),
                        ),
                      IconButton(
                        tooltip: c.t('کمینه‌سازی', 'Minimize'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                        onPressed: onMinimize,
                        icon: const Icon(Icons.remove_rounded, size: 17),
                      ),
                      IconButton(
                        tooltip: maximized ? c.t('بازگردانی اندازه', 'Restore') : c.t('بیشینه‌سازی', 'Maximize'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                        onPressed: onMaximize,
                        icon: Icon(maximized ? Icons.filter_none_rounded : Icons.crop_square_rounded, size: 16),
                      ),
                      IconButton(
                        tooltip: c.t('بستن پنجره', 'Close window'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                        onPressed: onClose,
                        icon: const Icon(Icons.close_rounded, size: 17),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: const Color(0xFF080A12),
                      child: _MultiMediaPaneContent(
                        entry: entry,
                        controller: c,
                        audioFocused: audioFocused,
                      ),
                    ),
                    if (!maximized && !compact)
                      PositionedDirectional(
                        end: 0,
                        bottom: 0,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: (_) => onFocus(),
                          onPanUpdate: (details) => onResize(details.delta),
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: Align(
                              alignment: AlignmentDirectional.bottomEnd,
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: c.accent.withValues(alpha: 0.22),
                                  borderRadius: const BorderRadiusDirectional.only(topStart: Radius.circular(12)),
                                ),
                                child: const Icon(Icons.open_in_full_rounded, size: 11, color: Colors.white70),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MultiMediaPaneContent extends StatelessWidget {
  const _MultiMediaPaneContent({
    required this.entry,
    required this.controller,
    required this.audioFocused,
  });
  final MediaEntry entry;
  final AppController controller;
  final bool audioFocused;

  @override
  Widget build(BuildContext context) {
    return switch (entry.kind) {
      MediaKind.video => _IndependentVideoPane(
          key: ValueKey('multi-video-${entry.id}'),
          entry: entry,
          controller: controller,
          audioFocused: audioFocused,
        ),
      MediaKind.audio => _IndependentAudioPane(
          key: ValueKey('multi-audio-${entry.id}'),
          entry: entry,
          controller: controller,
          audioFocused: audioFocused,
        ),
      MediaKind.image => _IndependentImagePane(
          key: ValueKey('multi-image-${entry.id}'),
          entry: entry,
          controller: controller,
        ),
      MediaKind.unknown => Center(
          child: Text(
            controller.t('پیش‌نمایش چندپنجره‌ای برای این نوع رسانه پشتیبانی نمی‌شود.', 'Multi-view preview is not supported for this media type.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
    };
  }
}

class _IndependentImagePane extends StatefulWidget {
  const _IndependentImagePane({
    super.key,
    required this.entry,
    required this.controller,
  });
  final MediaEntry entry;
  final AppController controller;

  @override
  State<_IndependentImagePane> createState() => _IndependentImagePaneState();
}

class _IndependentImagePaneState extends State<_IndependentImagePane> {
  late Future<Uint8List> _bytes;
  late final TransformationController _transform;
  int? _mousePanPointer;
  Offset? _mousePanLastPosition;
  Size _paneViewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _transform = TransformationController();
    _bytes = widget.controller.readEntryBytes(
      widget.entry,
      maxBytes: 64 * 1024 * 1024,
    );
  }

  @override
  void didUpdateWidget(covariant _IndependentImagePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id) {
      _mousePanPointer = null;
      _mousePanLastPosition = null;
      _transform.value = Matrix4.identity();
      _bytes = widget.controller.readEntryBytes(
        widget.entry,
        maxBytes: 64 * 1024 * 1024,
      );
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _onPanePointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        (event.buttons & kPrimaryButton) == 0 ||
        _transform.value.getMaxScaleOnAxis() <= 1.001) {
      return;
    }
    _mousePanPointer = event.pointer;
    _mousePanLastPosition = event.localPosition;
  }

  void _onPanePointerMove(PointerMoveEvent event) {
    if (event.pointer != _mousePanPointer ||
        event.kind != PointerDeviceKind.mouse ||
        (event.buttons & kPrimaryButton) == 0 ||
        _mousePanLastPosition == null ||
        _paneViewportSize.isEmpty) {
      return;
    }
    final delta = event.localPosition - _mousePanLastPosition!;
    _mousePanLastPosition = event.localPosition;
    if (delta.distanceSquared <= 0.01) return;
    final matrix = Matrix4.copy(_transform.value);
    final scale = matrix.getMaxScaleOnAxis().clamp(1.0, 6.0).toDouble();
    final center = Offset(_paneViewportSize.width / 2, _paneViewportSize.height / 2);
    // InteractiveViewer is centered and has a 240 px boundary margin. Keep
    // the custom mouse-pan path symmetric with that geometry instead of the
    // previous asymmetric fixed upper translation bound.
    final currentPan = Offset(
      matrix[12] - (1 - scale) * center.dx,
      matrix[13] - (1 - scale) * center.dy,
    );
    final maxPanX = _paneViewportSize.width * (scale - 1) / 2 + 240;
    final maxPanY = _paneViewportSize.height * (scale - 1) / 2 + 240;
    final nextPan = Offset(
      (currentPan.dx + delta.dx).clamp(-maxPanX, maxPanX).toDouble(),
      (currentPan.dy + delta.dy).clamp(-maxPanY, maxPanY).toDouble(),
    );
    matrix[12] = (1 - scale) * center.dx + nextPan.dx;
    matrix[13] = (1 - scale) * center.dy + nextPan.dy;
    _transform.value = matrix;
  }

  void _onPanePointerUp(PointerEvent event) {
    if (event.pointer != _mousePanPointer) return;
    _mousePanPointer = null;
    _mousePanLastPosition = null;
  }

  Widget _interactiveImage(Widget image) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: const Color(0xFF080A12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              _paneViewportSize = Size(constraints.maxWidth, constraints.maxHeight);
              return Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _onPanePointerDown,
                onPointerMove: _onPanePointerMove,
                onPointerUp: _onPanePointerUp,
                onPointerCancel: _onPanePointerUp,
                child: InteractiveViewer(
                  transformationController: _transform,
                  alignment: Alignment.center,
                  minScale: 1,
                  maxScale: 6,
                  panEnabled: true,
                  scaleEnabled: true,
                  boundaryMargin: const EdgeInsets.all(240),
                  clipBehavior: Clip.hardEdge,
                  interactionEndFrictionCoefficient: 0.02,
                  trackpadScrollCausesScale: false,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: constraints.maxWidth,
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(child: image),
                  ),
                ),
              );
            },
          ),
        ),
        PositionedDirectional(
          top: 5,
          end: 5,
          child: IconButton.filledTonal(
            tooltip: widget.controller.t('بازنشانی بزرگ‌نمایی', 'Reset image zoom'),
            onPressed: () => _transform.value = Matrix4.identity(),
            icon: const Icon(Icons.fit_screen_rounded, size: 18),
          ),
        ),
      ],
    );
  }
  @override
  Widget build(BuildContext context) {
    final source = widget.entry.source.trim();
    final scheme = Uri.tryParse(source)?.scheme.toLowerCase() ?? '';
    if ({'http', 'https', 'blob', 'data'}.contains(scheme)) {
      return _interactiveImage(
        Image.network(
          source,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Center(
            child: Icon(Icons.broken_image_outlined, color: Colors.white70, size: 34),
          ),
        ),
      );
    }
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              widget.controller.t('خواندن تصویر ناموفق بود.', 'Could not read this image.'),
              textAlign: TextAlign.center,
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return _interactiveImage(
          Image.memory(snapshot.data!, fit: BoxFit.contain),
        );
      },
    );
  }
}

class _IndependentVideoPane extends StatefulWidget {
  const _IndependentVideoPane({
    super.key,
    required this.entry,
    required this.controller,
    required this.audioFocused,
  });
  final MediaEntry entry;
  final AppController controller;
  final bool audioFocused;

  @override
  State<_IndependentVideoPane> createState() => _IndependentVideoPaneState();
}

class _IndependentVideoPaneState extends State<_IndependentVideoPane> {
  late final Player _player;
  late final VideoController _videoController;
  int _requestToken = 0;
  Future<void> _commandChain = Future<void>.value();
  String? _activeOwnerKey;
  StreamSubscription<bool>? _playingSubscription;
  StreamSubscription<bool>? _bufferingSubscription;
  bool _buffering = false;
  bool _ready = false;
  bool _openingPriorityActive = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _player = Player(
      configuration: PlayerConfiguration(
        title: '$appName · ${widget.entry.title}',
        pitch: false,
        logLevel: MPVLogLevel.error,
      ),
    );
    _playingSubscription = _player.stream.playing.listen((playing) {
      _ThumbnailWorkQueue.setVideoPlaybackPriority(
        this,
        playing || _buffering || _openingPriorityActive,
      );
    });
    _bufferingSubscription = _player.stream.buffering.listen((buffering) {
      _buffering = buffering;
      _ThumbnailWorkQueue.setVideoPlaybackPriority(
        this,
        buffering || _player.state.playing || _openingPriorityActive,
      );
      _ThumbnailWorkQueue.setVideoBufferingPriority(this, buffering);
    });
    _videoController = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: true,
        scale: _videoOutputRenderScaleForPlatform(),
        hwdec: kIsWeb
            ? null
            : defaultTargetPlatform == TargetPlatform.android
                ? 'auto-safe'
                : 'auto',
      ),
    );
    unawaited(_openEntry());
  }

  @override
  void didUpdateWidget(covariant _IndependentVideoPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id) {
      unawaited(_openEntry());
    } else if (oldWidget.audioFocused != widget.audioFocused) {
      unawaited(_applyAudioFocus());
    }
  }

  Future<void> _openEntry() {
    final token = ++_requestToken;
    _openingPriorityActive = true;
    // Opening a separate video pane can trigger demux/decode before the first
    // playing/buffering event. Reserve playback priority before that work.
    _ThumbnailWorkQueue.setVideoPlaybackPriority(this, true);
    if (mounted) {
      setState(() {
        _loading = true;
        _ready = false;
        _error = null;
      });
    }
    final operation = _commandChain.then((_) => _openEntryRequest(token));
    _commandChain = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return _commandChain;
  }

  Future<void> _openEntryRequest(int token) async {
    if (!mounted || token != _requestToken) return;
    final ownerKey = 'multi:${widget.entry.id}:${identityHashCode(this)}:$token';
    try {
      // A pane changing media must not leave the previous item's system title.
      // The controller only detaches when this pane owns the global session.
      await widget.controller.detachSystemMediaSession(_player);
      if (!mounted || token != _requestToken) return;
      await _player.stop();
      final previousOwnerKey = _activeOwnerKey;
      if (previousOwnerKey != null) {
        widget.controller.releaseIndependentPlaybackSource(previousOwnerKey);
        _activeOwnerKey = null;
      }
      final media = await widget.controller.createIndependentPlaybackMedia(
        widget.entry,
        ownerKey: ownerKey,
      );
      if (!mounted || token != _requestToken) {
        widget.controller.releaseIndependentPlaybackSource(ownerKey);
        return;
      }
      await _player.open(media, play: false);
      if (!mounted || token != _requestToken) {
        await _player.stop();
        widget.controller.releaseIndependentPlaybackSource(ownerKey);
        return;
      }
      await _player.setVolume(widget.audioFocused ? 75 : 0);
      if (!mounted || token != _requestToken) {
        await _player.stop();
        widget.controller.releaseIndependentPlaybackSource(ownerKey);
        return;
      }
      _activeOwnerKey = ownerKey;
      setState(() {
        _ready = true;
        _loading = false;
      });
    } catch (error) {
      widget.controller.releaseIndependentPlaybackSource(ownerKey);
      if (mounted && token == _requestToken) {
        setState(() {
          _error = error.toString();
          _loading = false;
          _ready = false;
        });
      }
    } finally {
      // Do not let a stale open request clear the priority claimed by a newer
      // media selection. Stream listeners retain priority for actual playback.
      if (mounted && token == _requestToken) {
        _openingPriorityActive = false;
        _ThumbnailWorkQueue.setVideoPlaybackPriority(
          this,
          _player.state.playing || _buffering,
        );
        _ThumbnailWorkQueue.setVideoBufferingPriority(this, _buffering);
      }
    }
  }

  Future<void> _applyAudioFocus() async {
    try {
      await _player.setVolume(widget.audioFocused ? 75 : 0);
      if (widget.audioFocused && _player.state.playing) {
        unawaited(widget.controller.bindSystemMediaSession(_player, widget.entry));
      } else if (!widget.audioFocused) {
        unawaited(widget.controller.detachSystemMediaSession(_player));
      }
    } catch (_) {
      // Muting is a safety default; if unsupported, pause this isolated pane.
      if (!widget.audioFocused) {
        try {
          await _player.pause();
        } catch (_) {}
        unawaited(widget.controller.detachSystemMediaSession(_player));
      }
    }
  }

  Future<void> _togglePlayback() async {
    try {
      if (_player.state.playing) {
        await _player.pause();
      } else {
        if (widget.audioFocused) {
          unawaited(widget.controller.bindSystemMediaSession(_player, widget.entry));
        }
        await _player.play();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  void dispose() {
    _requestToken++;
    _ThumbnailWorkQueue.setVideoPlaybackPriority(this, false);
    _ThumbnailWorkQueue.setVideoBufferingPriority(this, false);
    final playingSubscription = _playingSubscription;
    if (playingSubscription != null) unawaited(playingSubscription.cancel());
    final bufferingSubscription = _bufferingSubscription;
    if (bufferingSubscription != null) unawaited(bufferingSubscription.cancel());
    unawaited(widget.controller.detachSystemMediaSession(_player));
    final ownerKey = _activeOwnerKey;
    unawaited(
      _player.dispose().then<void>(
        (_) {
          if (ownerKey != null) {
            widget.controller.releaseIndependentPlaybackSource(ownerKey);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (ownerKey != null) {
            widget.controller.releaseIndependentPlaybackSource(ownerKey);
          }
        },
      ),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (_loading) {
      return const ColoredBox(
        color: Color(0xFF080A12),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || !_ready) {
      return ColoredBox(
        color: const Color(0xFF080A12),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _error ?? c.t('ویدیو آماده نیست.', 'Video is not ready.'),
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
        ),
      );
    }
    return ColoredBox(
      color: const Color(0xFF080A12),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Video(
            controller: _videoController,
            controls: NoVideoControls,
            fit: BoxFit.contain,
            wakelock: !kIsWeb,
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: _MediaControlSurface(
              radius: 15,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Row(
                children: [
                  StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    initialData: _player.state.playing,
                    builder: (context, snapshot) => IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: snapshot.data == true
                          ? c.t('مکث', 'Pause')
                          : c.t('پخش', 'Play'),
                      onPressed: _togglePlayback,
                      icon: Icon(
                        snapshot.data == true
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      widget.audioFocused
                          ? c.t('تمرکز صدا فعال است', 'Audio focus enabled')
                          : c.t('پخش بی‌صدا', 'Muted preview'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IndependentAudioPane extends StatefulWidget {
  const _IndependentAudioPane({
    super.key,
    required this.entry,
    required this.controller,
    required this.audioFocused,
  });

  final MediaEntry entry;
  final AppController controller;
  final bool audioFocused;

  @override
  State<_IndependentAudioPane> createState() => _IndependentAudioPaneState();
}

class _IndependentAudioPaneState extends State<_IndependentAudioPane> {
  late final Player _player;
  int _requestToken = 0;
  Future<void> _commandChain = Future<void>.value();
  String? _activeOwnerKey;
  bool _ready = false;
  bool _loading = true;
  String? _error;
  double _paneVolume = 75.0;

  @override
  void initState() {
    super.initState();
    _player = Player(
      configuration: PlayerConfiguration(
        title: '$appName · ${widget.entry.title}',
        pitch: false,
        logLevel: MPVLogLevel.error,
      ),
    );
    unawaited(_openEntry());
  }

  @override
  void didUpdateWidget(covariant _IndependentAudioPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id) {
      unawaited(_openEntry());
    } else if (oldWidget.audioFocused != widget.audioFocused) {
      unawaited(_applyAudioFocus());
    }
  }

  Future<void> _openEntry() {
    final token = ++_requestToken;
    if (mounted) {
      setState(() {
        _loading = true;
        _ready = false;
        _error = null;
      });
    }
    final operation = _commandChain.then((_) => _openEntryRequest(token));
    _commandChain = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return _commandChain;
  }

  Future<void> _openEntryRequest(int token) async {
    if (!mounted || token != _requestToken) return;
    final ownerKey = 'multi-audio:${widget.entry.id}:${identityHashCode(this)}:$token';
    try {
      // A pane changing media must not leave the previous item's system title.
      // The controller only detaches when this pane owns the global session.
      await widget.controller.detachSystemMediaSession(_player);
      if (!mounted || token != _requestToken) return;
      await _player.stop();
      final previousOwnerKey = _activeOwnerKey;
      if (previousOwnerKey != null) {
        widget.controller.releaseIndependentPlaybackSource(previousOwnerKey);
        _activeOwnerKey = null;
      }
      final media = await widget.controller.createIndependentPlaybackMedia(
        widget.entry,
        ownerKey: ownerKey,
      );
      if (!mounted || token != _requestToken) {
        widget.controller.releaseIndependentPlaybackSource(ownerKey);
        return;
      }
      await _player.open(media, play: false);
      if (!mounted || token != _requestToken) {
        await _player.stop();
        widget.controller.releaseIndependentPlaybackSource(ownerKey);
        return;
      }
      await _player.setVolume(widget.audioFocused ? _paneVolume : 0);
      if (!mounted || token != _requestToken) {
        await _player.stop();
        widget.controller.releaseIndependentPlaybackSource(ownerKey);
        return;
      }
      _activeOwnerKey = ownerKey;
      setState(() {
        _ready = true;
        _loading = false;
      });
    } catch (error) {
      widget.controller.releaseIndependentPlaybackSource(ownerKey);
      if (mounted && token == _requestToken) {
        setState(() {
          _error = error.toString();
          _loading = false;
          _ready = false;
        });
      }
    }
  }

  Future<void> _applyAudioFocus() async {
    try {
      await _player.setVolume(widget.audioFocused ? _paneVolume : 0);
      if (widget.audioFocused && _player.state.playing) {
        unawaited(widget.controller.bindSystemMediaSession(_player, widget.entry));
      } else if (!widget.audioFocused) {
        unawaited(widget.controller.detachSystemMediaSession(_player));
      }
    } catch (_) {
      if (!widget.audioFocused) {
        try {
          await _player.pause();
        } catch (_) {}
        unawaited(widget.controller.detachSystemMediaSession(_player));
      }
    }
  }

  Future<void> _setPaneVolume(double value) async {
    final next = value.clamp(0.0, 100.0).toDouble();
    if ((next - _paneVolume).abs() < 0.5) return;
    if (mounted) setState(() => _paneVolume = next);
    if (!widget.audioFocused) return;
    try {
      await _player.setVolume(next);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _togglePlayback() async {
    try {
      if (_player.state.playing) {
        await _player.pause();
      } else {
        if (widget.audioFocused) {
          unawaited(widget.controller.bindSystemMediaSession(_player, widget.entry));
        }
        await _player.play();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _seekTo(Duration requested) async {
    final duration = _player.state.duration;
    final target = requested < Duration.zero
        ? Duration.zero
        : (duration > Duration.zero && requested > duration ? duration : requested);
    try {
      await _player.seek(target);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _seekBy(Duration delta) =>
      _seekTo(_player.state.position + delta);

  Future<void> _setRate(double rate) async {
    try {
      await _player.setRate(rate.clamp(0.25, 4.0).toDouble());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  void dispose() {
    _requestToken++;
    unawaited(widget.controller.detachSystemMediaSession(_player));
    final ownerKey = _activeOwnerKey;
    unawaited(
      _player.dispose().then<void>(
        (_) {
          if (ownerKey != null) {
            widget.controller.releaseIndependentPlaybackSource(ownerKey);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (ownerKey != null) {
            widget.controller.releaseIndependentPlaybackSource(ownerKey);
          }
        },
      ),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (_loading) {
      return const ColoredBox(
        color: Color(0xFF080A12),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || !_ready) {
      return ColoredBox(
        color: const Color(0xFF080A12),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _error ?? c.t('صوت آماده نیست.', 'Audio is not ready.'),
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
        ),
      );
    }

    return ColoredBox(
      color: const Color(0xFF080A12),
      child: Stack(
        fit: StackFit.expand,
        children: [
          StreamBuilder<bool>(
            stream: _player.stream.playing,
            initialData: _player.state.playing,
            builder: (context, snapshot) => _AudioVisual(
              entry: widget.entry,
              playing: snapshot.data ?? false,
              controller: c,
            ),
          ),
          Positioned(
            left: 7,
            right: 7,
            bottom: 7,
            child: _MediaControlSurface(
              radius: 14,
              padding: const EdgeInsetsDirectional.fromSTEB(5, 3, 5, 5),
              child: StreamBuilder<Duration>(
                stream: _player.stream.duration,
                initialData: _player.state.duration,
                builder: (context, durationSnapshot) {
                  final duration = durationSnapshot.data ?? Duration.zero;
                  return StreamBuilder<Duration>(
                    stream: _player.stream.position,
                    initialData: _player.state.position,
                    builder: (context, positionSnapshot) {
                      final position = positionSnapshot.data ?? Duration.zero;
                      final safeDuration = duration > Duration.zero
                          ? duration
                          : Duration.zero;
                      final safePosition = safeDuration == Duration.zero
                          ? Duration.zero
                          : position > safeDuration
                              ? safeDuration
                              : position;
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                tooltip: c.t('۱۰ ثانیه عقب', 'Back 10 seconds'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => unawaited(_seekBy(const Duration(seconds: -10))),
                                icon: const Icon(Icons.replay_10_rounded, size: 19),
                              ),
                              StreamBuilder<bool>(
                                stream: _player.stream.playing,
                                initialData: _player.state.playing,
                                builder: (context, snapshot) => IconButton.filledTonal(
                                  tooltip: snapshot.data == true
                                      ? c.t('مکث', 'Pause')
                                      : c.t('پخش', 'Play'),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _togglePlayback,
                                  icon: Icon(
                                    snapshot.data == true
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: c.t('۱۰ ثانیه جلو', 'Forward 10 seconds'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => unawaited(_seekBy(const Duration(seconds: 10))),
                                icon: const Icon(Icons.forward_10_rounded, size: 19),
                              ),
                              StreamBuilder<double>(
                                stream: _player.stream.rate,
                                initialData: _player.state.rate,
                                builder: (context, rateSnapshot) {
                                  final rate = rateSnapshot.data ?? _player.state.rate;
                                  return PopupMenuButton<double>(
                                    tooltip: c.t('سرعت پخش', 'Playback speed'),
                                    initialValue: rate,
                                    onSelected: (value) => unawaited(_setRate(value)),
                                    itemBuilder: (context) => [
                                      for (final value in _playbackRateOptions(rate))
                                        PopupMenuItem<double>(
                                          value: value,
                                          child: Text(_formatPlaybackRate(value)),
                                        ),
                                    ],
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 5),
                                      child: Text(
                                        _formatPlaybackRate(rate),
                                        style: Theme.of(context).textTheme.labelSmall,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Text(
                                _formatDuration(safePosition),
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white70),
                              ),
                              Expanded(
                                child: Slider(
                                  min: 0,
                                  max: safeDuration.inMilliseconds > 0
                                      ? safeDuration.inMilliseconds.toDouble()
                                      : 1,
                                  value: safeDuration.inMilliseconds > 0
                                      ? safePosition.inMilliseconds.toDouble().clamp(0, safeDuration.inMilliseconds.toDouble())
                                      : 0,
                                  onChanged: safeDuration > Duration.zero
                                      ? (value) => unawaited(
                                            _seekTo(Duration(milliseconds: value.round())),
                                          )
                                      : null,
                                ),
                              ),
                              Text(
                                _formatDuration(safeDuration),
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white70),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Icon(
                                _paneVolume <= 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                size: 17,
                                color: Colors.white70,
                              ),
                              Expanded(
                                child: Slider(
                                  min: 0,
                                  max: 100,
                                  value: _paneVolume,
                                  onChanged: _setPaneVolume,
                                ),
                              ),
                              SizedBox(
                                width: 38,
                                child: Text(
                                  '${_paneVolume.round()}%',
                                  textAlign: TextAlign.end,
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white70),
                                ),
                              ),
                            ],
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              widget.audioFocused
                                  ? c.t('صدا در این پنجره فعال است', 'Audio focus is active in this window')
                                  : c.t('پیش‌نمایش بی‌صدا · تمرکز صدا را از نوار عنوان فعال کنید', 'Muted preview · enable audio focus from the title bar'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white60),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoOpeningStage extends StatelessWidget {
  const _VideoOpeningStage({required this.controller, required this.entry});

  final AppController controller;
  final MediaEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return ColoredBox(
      color: const Color(0xFF080A12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: GlassPanel(
            radius: 24,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.movie_creation_outlined, size: 44, color: c.accent),
                const SizedBox(height: 12),
                Text(
                  entry.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                if (c.lastError == null) ...[
                  const SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                  const SizedBox(height: 10),
                ] else ...[
                  Icon(Icons.error_outline_rounded, color: Theme.of(context).colorScheme.error, size: 28),
                  const SizedBox(height: 8),
                ],
                Text(
                  c.lastError ?? c.t('در حال آماده‌سازی منبع ویدیو…', 'Preparing video source…'),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (c.lastError != null) ...[
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: c.currentIndex < 0 ? null : () => unawaited(c.playAt(c.currentIndex)),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(c.t('تلاش دوباره', 'Try again')),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Touch-first playback gestures. The layer is placed above the video/audio
/// surface and below visible player controls, so controls retain normal taps.
class _PlayerTouchGestureLayer extends StatefulWidget {
  const _PlayerTouchGestureLayer({
    super.key,
    required this.controller,
    required this.kind,
  });

  final AppController controller;
  final MediaKind kind;

  @override
  State<_PlayerTouchGestureLayer> createState() => _PlayerTouchGestureLayerState();
}

class _PlayerTouchGestureLayerState extends State<_PlayerTouchGestureLayer> {
  Timer? _feedbackTimer;
  double _stageWidth = 1;
  double _stageHeight = 1;
  double _doubleTapX = 0;
  double _dragDelta = 0;
  Duration _dragStart = Duration.zero;
  String? _feedback;
  double? _speedBeforeHold;
  bool _isHolding = false;
  double _volumeGestureStartY = 0;
  double _volumeGestureStartValue = 0;
  final Map<int, Offset> _activePointers = <int, Offset>{};
  Offset? _singlePointerStart;
  Offset? _singlePointerLast;
  String? _singlePointerMode;
  bool _pinchActive = false;
  bool _pinchGestureOccurred = false;
  double _pinchStartDistance = 0;
  double _pinchStartZoom = 1.0;
  Offset _pinchStartFocal = Offset.zero;
  Offset _pinchStartPan = Offset.zero;
  DateTime? _lastPinchFeedbackAt;
  double _lastPinchFeedbackZoom = -1;

  AppController get _controller => widget.controller;

  void _onPointerDown(PointerDownEvent event) {
    _activePointers[event.pointer] = event.localPosition;
    if (_activePointers.length == 1) {
      _singlePointerStart = event.localPosition;
      _singlePointerLast = event.localPosition;
      _singlePointerMode = null;
      _dragStart = _controller.position;
      _dragDelta = 0;
      _pinchGestureOccurred = false;
      return;
    }
    if (widget.kind != MediaKind.video || _activePointers.length < 2) return;

    final points = _activePointers.values.take(2).toList(growable: false);
    _pinchStartDistance = (points[0] - points[1]).distance;
    if (_pinchStartDistance <= 0) return;
    _pinchStartZoom = _controller.videoZoom;
    _pinchStartFocal = (points[0] + points[1]) / 2;
    _pinchStartPan = _controller.videoPan;
    _lastPinchFeedbackAt = null;
    _lastPinchFeedbackZoom = -1;
    _pinchActive = true;
    _pinchGestureOccurred = true;
    _singlePointerMode = 'pinch';
    _feedbackTimer?.cancel();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = event.localPosition;

    // A single raw-pointer router owns every move gesture. It does not join
    // Flutter's gesture arena, so pinch, pan, seek and volume cannot steal one
    // another through simultaneous horizontal/vertical drag recognizers.
    if (_pinchActive && _activePointers.length >= 2 && _pinchStartDistance > 0) {
      final points = _activePointers.values.take(2).toList(growable: false);
      final distance = (points[0] - points[1]).distance;
      final focal = (points[0] + points[1]) / 2;
      final next = (_pinchStartZoom * distance / _pinchStartDistance)
          .clamp(1.0, 3.0)
          .toDouble();
      final ratio = next / _pinchStartZoom;
      final center = Offset(_stageWidth / 2, _stageHeight / 2);
      final rawPan = Offset(
        focal.dx - center.dx - ratio * (_pinchStartFocal.dx - center.dx - _pinchStartPan.dx),
        focal.dy - center.dy - ratio * (_pinchStartFocal.dy - center.dy - _pinchStartPan.dy),
      );
      final maxX = _stageWidth * (next - 1) / 2;
      final maxY = _stageHeight * (next - 1) / 2;
      final nextPan = Offset(
        rawPan.dx.clamp(-maxX, maxX).toDouble(),
        rawPan.dy.clamp(-maxY, maxY).toDouble(),
      );
      _controller.setVideoTransform(next, nextPan, persist: false);
      final now = DateTime.now();
      final feedbackDue = _lastPinchFeedbackAt == null ||
          now.difference(_lastPinchFeedbackAt!) >= const Duration(milliseconds: 100) ||
          (next - _lastPinchFeedbackZoom).abs() >= 0.2;
      if (mounted && feedbackDue) {
        _lastPinchFeedbackAt = now;
        _lastPinchFeedbackZoom = next;
        setState(() => _feedback = _controller.t(
          'بزرگ‌نمایی ${next.toStringAsFixed(1)}×',
          'Video zoom ${next.toStringAsFixed(1)}×',
        ));
      }
      return;
    }

    if (_activePointers.length != 1 ||
        (_pinchGestureOccurred && _singlePointerMode != 'pan') ||
        _singlePointerStart == null ||
        _singlePointerLast == null) {
      return;
    }

    final previous = _singlePointerLast!;
    final delta = event.localPosition - previous;
    _singlePointerLast = event.localPosition;
    final total = event.localPosition - _singlePointerStart!;

    if (_singlePointerMode == null && total.distance >= 9) {
      // The rightmost fifth is reserved for vertical volume gestures.
      final isRightEdgeVolumeGesture =
          widget.kind == MediaKind.video &&
          _singlePointerStart!.dx >= _stageWidth * 0.80 &&
          total.dy.abs() > total.dx.abs();
      if (isRightEdgeVolumeGesture) {
        _singlePointerMode = 'volume';
        _volumeGestureStartY = _singlePointerStart!.dy;
        _volumeGestureStartValue = _controller.volume;
      } else if (widget.kind == MediaKind.video && _controller.videoZoom > 1.02) {
        _singlePointerMode = 'pan';
      } else if (total.dx.abs() >= total.dy.abs() * 1.18) {
        _singlePointerMode = 'seek';
      } else if (_singlePointerStart!.dx >= _stageWidth * 0.80) {
        _singlePointerMode = 'volume';
        _volumeGestureStartY = _singlePointerStart!.dy;
        _volumeGestureStartValue = _controller.volume;
      } else {
        _singlePointerMode = 'ignored';
      }
    }

    switch (_singlePointerMode) {
      case 'pan':
        // Pan both axes; do not split horizontal and vertical movement.
        _controller.panVideoBy(delta);
        break;
      case 'seek':
        _dragDelta = total.dx;
        if (mounted) {
          setState(() => _feedback = _controller.t(
            'جست‌وجو ${(_dragDelta / _stageWidth * 30).round()} ثانیه',
            'Seeking ${(_dragDelta / _stageWidth * 30).round()} seconds',
          ));
        }
        break;
      case 'volume':
        final next = (_volumeGestureStartValue -
                (event.localPosition.dy - _volumeGestureStartY) / _stageHeight * 0.85)
            .clamp(0.0, 1.0)
            .toDouble();
        if ((next - _controller.volume).abs() >= 0.012) {
          unawaited(_controller.setVolume(next));
          if (mounted) {
            setState(() => _feedback = _controller.t(
              'صدا ${(next * 100).round()}٪',
              'Volume ${(next * 100).round()}%',
            ));
          }
        }
        break;
      default:
        break;
    }
  }

  void _onPointerFinished(PointerEvent event) {
    _activePointers.remove(event.pointer);
    if (_pinchActive && _activePointers.length < 2) {
      _pinchActive = false;
      _pinchStartDistance = 0;
      _controller.persistVideoZoom();
      _showFeedback(_controller.t(
        'بزرگ‌نمایی ${_controller.videoZoom.toStringAsFixed(1)}×',
        'Video zoom ${_controller.videoZoom.toStringAsFixed(1)}×',
      ));
      // Continue naturally with the remaining finger: once a pinch has
      // established a zoomed viewport, that pointer owns pan only. It must
      // not be reinterpreted as seeking or volume adjustment.
      if (_activePointers.length == 1 &&
          widget.kind == MediaKind.video &&
          _controller.videoZoom > 1.02) {
        final remaining = _activePointers.entries.first;
        _singlePointerStart = remaining.value;
        _singlePointerLast = remaining.value;
        _singlePointerMode = 'pan';
      } else if (_activePointers.length == 1) {
        final remaining = _activePointers.entries.first;
        _singlePointerStart = remaining.value;
        _singlePointerLast = remaining.value;
        _singlePointerMode = 'ignored';
      }
    }
    if (_activePointers.isNotEmpty) return;

    if (!_pinchGestureOccurred && _singlePointerMode == 'seek') {
      _finishSeek();
    } else if (_singlePointerMode == 'pan') {
      _showFeedback(_controller.t('جابجایی تصویر ویدیو', 'Video frame panned'));
    } else if (_singlePointerMode == 'volume') {
      _showFeedback(_controller.t(
        'صدا ${( _controller.volume * 100).round()}٪',
        'Volume ${(_controller.volume * 100).round()}%',
      ));
    }
    _pinchGestureOccurred = false;
    _singlePointerStart = null;
    _singlePointerLast = null;
    _singlePointerMode = null;
    _dragDelta = 0;
  }

  void _showFeedback(String message) {
    _feedbackTimer?.cancel();
    if (!mounted) return;
    setState(() => _feedback = message);
    _feedbackTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _feedback = null);
    });
  }

  void _handleDoubleTap() {
    if (_pinchGestureOccurred) return;
    final fraction = (_doubleTapX / _stageWidth).clamp(0.0, 1.0);
    if (fraction <= 0.24) {
      unawaited(_controller.seekBy(-10));
      _showFeedback(_controller.t('۱۰− ثانیه', '−10 seconds'));
    } else if (fraction >= 0.76) {
      unawaited(_controller.seekBy(10));
      _showFeedback(_controller.t('۱۰+ ثانیه', '+10 seconds'));
    } else {
      final willPlay = !_controller.isPlaying;
      unawaited(_controller.togglePlayback());
      _showFeedback(
        willPlay
            ? _controller.t('پخش', 'Playing')
            : _controller.t('مکث', 'Paused'),
      );
    }
  }

  void _finishSeek() {
    if (_pinchGestureOccurred) {
      _pinchGestureOccurred = false;
      _dragDelta = 0;
      return;
    }
    final duration = _controller.duration;
    if (duration <= Duration.zero || _dragDelta.abs() < 12 || _stageWidth <= 0) {
      _feedbackTimer?.cancel();
      if (mounted && _feedback != null) setState(() => _feedback = null);
      return;
    }
    final maxWindow = math.min(60.0, math.max(12.0, duration.inSeconds * 0.30));
    final seconds = (_dragDelta / _stageWidth * maxWindow).clamp(-maxWindow, maxWindow);
    final target = _dragStart + Duration(milliseconds: (seconds * 1000).round());
    unawaited(_controller.seekTo(target));
    final label = seconds < 0
        ? _controller.t('${seconds.abs().round()}− ثانیه', '−${seconds.abs().round()} seconds')
        : _controller.t('${seconds.round()}+ ثانیه', '+${seconds.round()} seconds');
    _showFeedback(label);
  }

  void _beginTemporarySpeed() {
    if (widget.kind != MediaKind.video || _isHolding) return;
    _speedBeforeHold = _controller.speed;
    _isHolding = true;
    unawaited(_controller.setSpeed(2.0));
    _showFeedback(_controller.t('سرعت موقت ۲×', 'Temporary 2× speed'));
  }

  void _endTemporarySpeed() {
    if (!_isHolding) return;
    _isHolding = false;
    final previous = _speedBeforeHold ?? 1.0;
    _speedBeforeHold = null;
    unawaited(_controller.setSpeed(previous));
    _showFeedback(_controller.t('سرعت عادی', 'Normal speed'));
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    if (_isHolding) {
      unawaited(_controller.setSpeed(_speedBeforeHold ?? 1.0));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _stageWidth = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : 1;
        _stageHeight = constraints.maxHeight.isFinite && constraints.maxHeight > 0
            ? constraints.maxHeight
            : 1;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerFinished,
          onPointerCancel: _onPointerFinished,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            // Keep only discrete gestures in the arena. Continuous drag and
            // two-finger pinch are exclusively routed by the Listener above.
            onDoubleTapDown: (details) => _doubleTapX = details.localPosition.dx,
            onDoubleTap: _handleDoubleTap,
            onLongPressStart: (_) => _beginTemporarySpeed(),
            onLongPressEnd: (_) => _endTemporarySpeed(),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const SizedBox.expand(),
                if (_feedback != null)
                  IgnorePointer(
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                          child: Text(
                            _feedback!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Player transport chrome. It reveals on pointer/touch activity and fades
/// after idle time. `MainShell` owns a separate platform-aware auto-hide policy
/// for Player-page navigation; destinations outside Player keep normal nav.
/// `hideWhenIdle` also hides controls for paused images/audio, while paused
/// video transport controls remain visible.
class _AutoHidePlayerChrome extends StatefulWidget {
  const _AutoHidePlayerChrome({
    super.key,
    required this.controller,
    required this.child,
    this.mediaChild,
    this.hideWhenIdle = false,
    this.idleDelay = const Duration(seconds: 4),
    this.keepVisible,
  });

  final AppController controller;
  /// Optional media surface placed below the chrome but inside the same input
  /// ancestor. This lets the reveal listener observe taps without intercepting
  /// the image/video's own raw pointer stream.
  final Widget? mediaChild;
  /// Controls and overlays that may be faded and made non-interactive.
  final Widget child;
  final bool hideWhenIdle;
  final Duration idleDelay;
  /// Expanded tool panels and side information keep their containing chrome
  /// visible until the user explicitly collapses/closes them.
  final ValueListenable<bool>? keepVisible;

  @override
  State<_AutoHidePlayerChrome> createState() => _AutoHidePlayerChromeState();
}

class _AutoHidePlayerChromeState extends State<_AutoHidePlayerChrome> {
  static const Duration _fadeDuration = Duration(milliseconds: 220);
  Timer? _hideTimer;
  bool _visible = true;
  late bool _wasPlaying;
  final Set<int> _activePointers = <int>{};

  @override
  void initState() {
    super.initState();
    _wasPlaying = widget.controller.isPlaying;
    widget.controller.addListener(_handlePlaybackChange);
    widget.keepVisible?.addListener(_handleKeepVisibleChanged);
    if (widget.keepVisible?.value == true) _visible = true;
    _scheduleHide();
  }

  @override
  void didUpdateWidget(covariant _AutoHidePlayerChrome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handlePlaybackChange);
      widget.controller.addListener(_handlePlaybackChange);
      _wasPlaying = widget.controller.isPlaying;
      _reveal();
    }
    if (oldWidget.keepVisible != widget.keepVisible) {
      oldWidget.keepVisible?.removeListener(_handleKeepVisibleChanged);
      widget.keepVisible?.addListener(_handleKeepVisibleChanged);
      _handleKeepVisibleChanged();
    }
    if (oldWidget.hideWhenIdle != widget.hideWhenIdle ||
        oldWidget.idleDelay != widget.idleDelay) {
      _reveal();
    }
  }

  void _handleKeepVisibleChanged() {
    if (widget.keepVisible?.value == true) {
      _hideTimer?.cancel();
      if (!_visible && mounted) setState(() => _visible = true);
    } else {
      _scheduleHide();
    }
  }

  /// Called by keyboard shortcuts and external player actions. Keeping this
  /// state transition inside the chrome avoids a hidden control tree staying
  /// invisible after a keyboard command or programmatic interaction.
  void revealForInteraction() => _reveal();

  void _handlePlaybackChange() {
    final playing = widget.controller.isPlaying;
    if (playing == _wasPlaying) return;
    _wasPlaying = playing;
    if (playing) {
      _scheduleHide();
    } else if (!widget.hideWhenIdle) {
      _hideTimer?.cancel();
      if (!_visible && mounted) setState(() => _visible = true);
    } else {
      _scheduleHide();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    // Never fade controls while a pointer is actively interacting with the
    // media surface or a control. A paused video keeps its transport controls
    // visible; images and audio can still auto-hide. Primary navigation is
    // never hidden because it must remain a one-tap destination switcher.
    if (_activePointers.isNotEmpty || widget.keepVisible?.value == true) return;
    if (!widget.hideWhenIdle && !widget.controller.isPlaying) {
      if (!_visible && mounted) setState(() => _visible = true);
      return;
    }
    _hideTimer = Timer(widget.idleDelay, () {
      final shouldHide = widget.hideWhenIdle || widget.controller.isPlaying;
      if (mounted && _activePointers.isEmpty && shouldHide && _visible) {
        setState(() => _visible = false);
      }
    });
  }

  void _reveal() {
    if (!_visible && mounted) setState(() => _visible = true);
    _scheduleHide();
  }

  void _onPointerDown(PointerDownEvent event) {
    _activePointers.add(event.pointer);
    _hideTimer?.cancel();
    _reveal();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_activePointers.contains(event.pointer)) {
      // Keep the chrome alive through long drags and multi-touch gestures.
      _hideTimer?.cancel();
      if (!_visible && mounted) setState(() => _visible = true);
    }
  }

  void _onPanZoomStart(PointerPanZoomStartEvent event) {
    _activePointers.add(event.pointer);
    _hideTimer?.cancel();
    _reveal();
  }

  void _onPointerFinished(PointerEvent event) {
    _activePointers.remove(event.pointer);
    if (_activePointers.isEmpty) _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _activePointers.clear();
    widget.controller.removeListener(_handlePlaybackChange);
    widget.keepVisible?.removeListener(_handleKeepVisibleChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final chrome = IgnorePointer(
      ignoring: !_visible,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: reduceMotion ? Duration.zero : _fadeDuration,
        curve: Curves.easeOutCubic,
        child: TickerMode(enabled: _visible, child: widget.child),
      ),
    );
    final content = widget.mediaChild == null
        ? chrome
        : Stack(
            fit: StackFit.expand,
            children: [widget.mediaChild!, chrome],
          );
    return MouseRegion(
      // This chrome is stacked above the media viewport. An opaque MouseRegion
      // would become the sole hit-test target and starve the image's raw
      // Pointer router, making zoom/pan appear to change state without moving
      // the rendered image. Keep hover observation non-opaque so pointer
      // events also reach the media surface underneath; actual controls retain
      // their own hit regions and remain interactive.
      opaque: false,
      onEnter: (_) => _reveal(),
      onHover: (_) => _reveal(),
      child: Listener(
        // This listener is an ANCESTOR of both the media and the chrome. The
        // opaque hit-test region therefore observes the first touch anywhere
        // on the stage while the child media still receives the same event.
        // Hidden controls are IgnorePointer'd, so invisible buttons cannot
        // consume taps or fire actions behind a zero-opacity surface.
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerFinished,
        onPointerCancel: _onPointerFinished,
        onPointerPanZoomStart: _onPanZoomStart,
        onPointerPanZoomUpdate: (_) {
          _hideTimer?.cancel();
          if (!_visible && mounted) setState(() => _visible = true);
        },
        onPointerPanZoomEnd: _onPointerFinished,
        onPointerHover: (_) => _reveal(),
        onPointerSignal: (_) => _reveal(),
        child: content,
      ),
    );
  }
}

Future<void> _showVideoPlaybackDiagnostics(
  BuildContext context,
  AppController controller,
) async {
  final diagnostics = controller.readVideoPlaybackDiagnostics();
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(controller.t('وضعیت فنی پخش ویدیو', 'Video playback diagnostics')),
      content: SizedBox(
        width: 560,
        child: FutureBuilder<Map<String, String>>(
          future: diagnostics,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return SelectableText(
                controller.t(
                  'خواندن اطلاعات فنی ممکن نشد: ${snapshot.error}',
                  'Could not read playback diagnostics: ${snapshot.error}',
                ),
              );
            }
            final values = snapshot.data ?? const <String, String>{};
            final report = values.entries
                .map((entry) => '${entry.key}: ${entry.value}')
                .join('\n');
            return SingleChildScrollView(
              child: SelectableText(report.isEmpty ? 'No diagnostics available.' : report),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(controller.t('بستن', 'Close')),
        ),
      ],
    ),
  );
}

class _FloatingVideoToolbar extends StatefulWidget {
  const _FloatingVideoToolbar({
    required this.controller,
    required this.onInfoTap,
    required this.onExpandedChanged,
  });
  final AppController controller;
  final VoidCallback onInfoTap;
  final ValueChanged<bool> onExpandedChanged;

  @override
  State<_FloatingVideoToolbar> createState() => _FloatingVideoToolbarState();
}

class _FloatingVideoToolbarState extends State<_FloatingVideoToolbar> {
  bool _expanded = false;

  void _setExpanded(bool value) {
    if (_expanded == value) return;
    setState(() => _expanded = value);
    widget.onExpandedChanged(value);
  }

  @override
  void dispose() {
    if (_expanded) widget.onExpandedChanged(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final kind = c.currentItem?.kind ?? MediaKind.unknown;
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Align(
      alignment: AlignmentDirectional.topEnd,
      child: _MediaControlSurface(
        blur: 22,
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: c.t('اطلاعات رسانه', 'Media information'),
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onInfoTap,
                  icon: Icon(Icons.info_outline_rounded, color: foreground),
                ),
                IconButton(
                  tooltip: _expanded ? c.t('جمع‌کردن ابزارهای بالا', 'Collapse top tools') : c.t('ابزارهای بیشتر ویدیو', 'Expand video tools'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _setExpanded(!_expanded),
                  icon: Icon(_expanded ? Icons.expand_less_rounded : Icons.tune_rounded, color: foreground),
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topRight,
              child: _expanded
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Wrap(
                        spacing: 2,
                        runSpacing: 2,
                        alignment: WrapAlignment.end,
                        children: [
                          IconButton(
                            tooltip: c.t('کوچک‌نمایی ویدیو', 'Zoom video out'),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => c.setVideoZoom(c.videoZoom - 0.25),
                            icon: Icon(Icons.zoom_out_rounded, color: foreground),
                          ),
                          ValueListenableBuilder<double>(
                            valueListenable: c.videoZoomNotifier,
                            builder: (context, zoom, _) => Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: Text(
                                '${(zoom * 100).round()}%',
                                style: TextStyle(color: foreground, fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: c.t('بزرگ‌نمایی ویدیو', 'Zoom video in'),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => c.setVideoZoom(c.videoZoom + 0.25),
                            icon: Icon(Icons.zoom_in_rounded, color: foreground),
                          ),
                          IconButton(
                            tooltip: c.t('بازنشانی بزرگ‌نمایی و جابه‌جایی', 'Reset video zoom and pan'),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => c.setVideoZoom(1.0),
                            icon: Icon(Icons.fit_screen_rounded, color: foreground),
                          ),
                          if (MediaControlPolicy.supports(kind, MediaControlAction.videoSubtitles))
                            IconButton(tooltip: c.t('زیرنویس‌های ویدیو', 'Video subtitles'), visualDensity: VisualDensity.compact, onPressed: () => _showSubtitleTracks(context, c), icon: Icon(Icons.subtitles_rounded, color: foreground)),
                          if (MediaControlPolicy.supports(kind, MediaControlAction.videoAudioTracks))
                            IconButton(tooltip: c.t('ترک‌های صوتی ویدیو', 'Video audio tracks'), visualDensity: VisualDensity.compact, onPressed: () => _showAudioTracks(context, c), icon: Icon(Icons.surround_sound_rounded, color: foreground)),
                          if (MediaControlPolicy.supports(kind, MediaControlAction.videoFrameCapture))
                            IconButton(tooltip: c.t('ثبت فریم ویدیو', 'Capture video frame'), visualDensity: VisualDensity.compact, onPressed: () => unawaited(c.captureVideoFrame()), icon: Icon(Icons.photo_camera_outlined, color: foreground)),
                          IconButton(tooltip: c.t('وضعیت فنی پخش', 'Playback diagnostics'), visualDensity: VisualDensity.compact, onPressed: () => unawaited(_showVideoPlaybackDiagnostics(context, c)), icon: Icon(Icons.monitor_heart_outlined, color: foreground)),
                          IconButton(tooltip: c.t('صف پخش', 'Playback queue'), visualDensity: VisualDensity.compact, onPressed: () => _showQueue(context, c), icon: Icon(Icons.queue_music_rounded, color: foreground)),
                          IconButton(tooltip: c.t('ادیتور ویدیو', 'Video editor'), visualDensity: VisualDensity.compact, onPressed: c.currentItem == null ? null : () => unawaited(_showMediaEditor(context, c, c.currentItem!)), icon: Icon(Icons.movie_rounded, color: foreground)),
                          PopupMenuButton<String>(
                            tooltip: c.t('ابزارهای پیشرفته ویدیو', 'Advanced video tools'),
                            icon: Icon(Icons.more_horiz_rounded, color: foreground),
                            onSelected: (value) {
                              _setExpanded(false);
                              switch (value) {
                                case 'subtitle': unawaited(c.loadExternalSubtitle()); break;
                                case 'external_audio': unawaited(c.loadExternalAudioTrack()); break;
                                case 'audio_output': unawaited(_showAudioDevices(context, c)); break;
                                case 'effects': unawaited(_showMediaSettings(context, c)); break;
                                case 'editor': if (c.currentItem != null) unawaited(_showMediaEditor(context, c, c.currentItem!)); break;
                              }
                            },
                            itemBuilder: (context) => [
                              PopupMenuItem(value: 'subtitle', child: Text(c.t('بارگذاری زیرنویس خارجی', 'Load external subtitle'))),
                              PopupMenuItem(value: 'external_audio', child: Text(c.t('بارگذاری ترک صوتی خارجی', 'Load external audio track'))),
                              PopupMenuItem(value: 'audio_output', child: Text(c.t('خروجی صدا', 'Audio output'))),
                              PopupMenuItem(value: 'effects', child: Text(c.t('تنظیمات و افکت‌های ویدیو', 'Video settings & effects'))),
                              PopupMenuItem(value: 'editor', child: Text(c.t('برش و ویرایش خروجی', 'Trim and edit export'))),
                            ],
                          ),
                        ],
                      ),
                    )
                  : const SizedBox(width: 0, height: 0),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingAudioToolbar extends StatefulWidget {
  const _FloatingAudioToolbar({
    required this.controller,
    required this.onInfoTap,
    required this.onExpandedChanged,
  });
  final AppController controller;
  final VoidCallback onInfoTap;
  final ValueChanged<bool> onExpandedChanged;

  @override
  State<_FloatingAudioToolbar> createState() => _FloatingAudioToolbarState();
}

class _FloatingAudioToolbarState extends State<_FloatingAudioToolbar> {
  bool _expanded = false;

  void _setExpanded(bool value) {
    if (_expanded == value) return;
    setState(() => _expanded = value);
    widget.onExpandedChanged(value);
  }

  @override
  void dispose() {
    if (_expanded) widget.onExpandedChanged(false);
    super.dispose();
  }

  void _runTool(String value, AppController c) {
    _setExpanded(false);
    switch (value) {
      case 'tracks': unawaited(_showAudioTracks(context, c)); break;
      case 'outputs': unawaited(_showAudioDevices(context, c)); break;
      case 'settings': unawaited(_showMediaSettings(context, c)); break;
      case 'external-audio': unawaited(c.loadExternalAudioTrack()); break;
      case 'queue': unawaited(_showQueue(context, c)); break;
      case 'editor': if (c.currentItem != null) unawaited(_showMediaEditor(context, c, c.currentItem!)); break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Align(
      alignment: AlignmentDirectional.topEnd,
      child: _MediaControlSurface(
        blur: 22,
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(tooltip: c.t('اطلاعات رسانه', 'Media information'), visualDensity: VisualDensity.compact, onPressed: widget.onInfoTap, icon: Icon(Icons.info_outline_rounded, color: foreground)),
                IconButton(tooltip: _expanded ? c.t('جمع‌کردن ابزارهای بالا', 'Collapse top tools') : c.t('ابزارهای بیشتر صوت', 'Expand audio tools'), visualDensity: VisualDensity.compact, onPressed: () => _setExpanded(!_expanded), icon: Icon(_expanded ? Icons.expand_less_rounded : Icons.tune_rounded, color: foreground)),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topRight,
              child: _expanded
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 2,
                        children: [
                          IconButton(tooltip: c.t('ترک‌های صوتی', 'Audio tracks'), visualDensity: VisualDensity.compact, onPressed: () => _runTool('tracks', c), icon: Icon(Icons.library_music_rounded, color: foreground)),
                          IconButton(tooltip: c.t('خروجی صدا', 'Audio output'), visualDensity: VisualDensity.compact, onPressed: () => _runTool('outputs', c), icon: Icon(Icons.speaker_rounded, color: foreground)),
                          IconButton(tooltip: c.t('سرعت و زیر و بمی', 'Speed and pitch'), visualDensity: VisualDensity.compact, onPressed: () => _runTool('settings', c), icon: Icon(Icons.tune_rounded, color: foreground)),
                          IconButton(tooltip: c.t('ترک صوتی خارجی', 'External audio track'), visualDensity: VisualDensity.compact, onPressed: () => _runTool('external-audio', c), icon: Icon(Icons.audio_file_rounded, color: foreground)),
                          IconButton(tooltip: c.t('صف پخش', 'Playback queue'), visualDensity: VisualDensity.compact, onPressed: () => _runTool('queue', c), icon: Icon(Icons.queue_music_rounded, color: foreground)),
                          IconButton(tooltip: c.t('ویرایش صوت', 'Audio editor'), visualDensity: VisualDensity.compact, onPressed: () => _runTool('editor', c), icon: Icon(Icons.graphic_eq_rounded, color: foreground)),
                        ],
                      ),
                    )
                  : const SizedBox(width: 0, height: 0),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingVideoControls extends StatelessWidget {
  const _FloatingVideoControls({
    required this.controller,
    required this.onMenuVisibilityChanged,
    this.compact = false,
    this.dense = false,
  });
  final AppController controller;
  final ValueChanged<bool> onMenuVisibilityChanged;
  final bool compact;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final totalMs = c.duration.inMilliseconds;
    final sliderMax = MediaControlPolicy.timelineMax(totalMs);
    return _MediaControlSurface(
      blur: 24,
      radius: dense ? 13 : 21,
      padding: dense
          ? const EdgeInsetsDirectional.fromSTEB(5, 1, 5, 2)
          : compact
              ? const EdgeInsetsDirectional.fromSTEB(7, 3, 7, 5)
              : const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<Duration>(
            valueListenable: c.positionNotifier,
            builder: (context, position, _) {
              final safeMs = MediaControlPolicy.timelineValue(
                position.inMilliseconds,
                totalMs,
              );
              return Row(
                children: [
                  Text(
                    _formatDuration(position),
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: dense ? 9 : 11),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: dense ? 2 : 3,
                        thumbShape: RoundSliderThumbShape(
                          enabledThumbRadius: dense ? 4.5 : 6,
                        ),
                        overlayShape: RoundSliderOverlayShape(
                          overlayRadius: dense ? 9 : 14,
                        ),
                      ),
                      child: Slider(
                        value: safeMs.clamp(0, sliderMax).toDouble(),
                        max: sliderMax,
                        onChanged: !MediaControlPolicy.canSeek(totalMs)
                            ? null
                            : (value) {
                                c.positionNotifier.value = Duration(
                                  milliseconds: value.round(),
                                );
                              },
                        onChangeEnd: !MediaControlPolicy.canSeek(totalMs)
                            ? null
                            : (value) => unawaited(
                                c.seekTo(Duration(milliseconds: value.round())),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatDuration(c.duration),
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: dense ? 9 : 11),
                  ),
                ],
              );
            },
          ),
          SizedBox(height: dense ? 1 : 3),
          SizedBox(
            height: dense ? 24 : (compact ? 32 : 42),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('قبلی', 'Previous'),
                icon: Icons.skip_previous_rounded,
                onPressed: () => unawaited(c.previous()),
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('۱۰ ثانیه عقب', 'Back 10 seconds'),
                icon: Icons.replay_10_rounded,
                onPressed: !MediaControlPolicy.canSeek(totalMs)
                    ? null
                    : () => unawaited(c.seekBy(-10)),
              ),
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [c.accent, Theme.of(context).colorScheme.tertiary],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: c.accent.withValues(alpha: 0.42),
                      blurRadius: 18,
                    ),
                  ],
                ),
                child: IconButton.filled(
                  tooltip: c.isPlaying ? c.t('مکث', 'Pause') : c.t('پخش', 'Play'),
                  onPressed: () => unawaited(c.togglePlayback()),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    minimumSize: compact ? const Size(36, 36) : const Size(48, 48),
                  ),
                  iconSize: compact ? 23 : 28,
                  icon: Icon(c.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                ),
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('۱۰ ثانیه جلو', 'Forward 10 seconds'),
                icon: Icons.forward_10_rounded,
                onPressed: !MediaControlPolicy.canSeek(totalMs)
                    ? null
                    : () => unawaited(c.seekBy(10)),
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('بعدی', 'Next'),
                icon: Icons.skip_next_rounded,
                onPressed: () => unawaited(c.next()),
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('تصادفی', 'Shuffle'),
                icon: Icons.shuffle_rounded,
                selected: c.shuffle,
                onPressed: c.toggleShuffle,
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('تکرار', 'Repeat'),
                icon: c.repeatMode == RepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                selected: c.repeatMode != RepeatMode.off,
                onPressed: c.cycleRepeat,
              ),
              PopupMenuButton<double>(
                padding: EdgeInsets.zero,
                constraints: BoxConstraints.tightFor(width: dense ? 26 : (compact ? 30 : 40), height: dense ? 26 : (compact ? 30 : 40)),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('سرعت پخش', 'Playback speed'),
                initialValue: c.speed,
                onOpened: () => onMenuVisibilityChanged(true),
                onCanceled: () => onMenuVisibilityChanged(false),
                onSelected: (value) {
                  onMenuVisibilityChanged(false);
                  unawaited(c.setSpeed(value));
                },
                icon: Icon(Icons.speed_rounded, color: Theme.of(context).colorScheme.onSurface),
                itemBuilder: (context) => [
                  for (final rate in _playbackRateOptions(c.speed))
                    PopupMenuItem<double>(
                      value: rate,
                      child: Text(_formatPlaybackRate(rate)),
                    ),
                ],
              ),
              PopupMenuButton<double>(
                padding: EdgeInsets.zero,
                constraints: BoxConstraints.tightFor(width: dense ? 26 : (compact ? 30 : 40), height: dense ? 26 : (compact ? 30 : 40)),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('میزان صدا', 'Volume'),
                icon: Icon(
                  c.volume <= 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                onOpened: () => onMenuVisibilityChanged(true),
                onCanceled: () => onMenuVisibilityChanged(false),
                onSelected: (value) {
                  onMenuVisibilityChanged(false);
                  unawaited(c.setVolume(value));
                },
                itemBuilder: (context) => [
                  for (final level in <double>[0, 0.25, 0.5, 0.75, 1])
                    PopupMenuItem<double>(
                      value: level,
                      child: Text('${(level * 100).round()}%'),
                    ),
                ],
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('بی‌صدا', 'Mute'),
                icon: c.volume <= 0 ? Icons.volume_off_rounded : Icons.volume_mute_rounded,
                onPressed: () => unawaited(c.toggleMute()),
              ),
            ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}


Future<void> _showQueue(BuildContext context, AppController c) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _QueueSheet(controller: c),
  );
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return DraggableScrollableSheet(
      initialChildSize: 0.68,
      minChildSize: 0.35,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) => AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final entries = c.queueEntries;
          final currentIndex = c.currentQueueIndex;
          return _MediaControlSurface(
            margin: const EdgeInsets.all(10),
            radius: 24,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.queue_music_rounded, color: c.accent),
                    const SizedBox(width: 9),
                    Expanded(child: Text(c.t('صف پخش', 'Playback queue'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))),
                    Text('${entries.length}', style: Theme.of(context).textTheme.labelMedium),
                    if (entries.isNotEmpty)
                      IconButton(
                        tooltip: c.t('پاک‌کردن صف', 'Clear queue'),
                        onPressed: c.clearQueue,
                        icon: Icon(Icons.clear_all_rounded),
                      ),
                    IconButton(
                      tooltip: c.t('بستن', 'Close'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const Divider(height: 10),
                Expanded(
                  child: entries.isEmpty
                      ? _EmptyState(
                          icon: Icons.queue_music_rounded,
                          title: c.t('صف پخش خالی است', 'The queue is empty'),
                          subtitle: c.t('رسانه‌های صوتی و ویدیویی هنگام افزودن یا پخش به صف اضافه می‌شوند.', 'Audio and video items are added to the queue when imported or played.'),
                        )
                      : ReorderableListView.builder(
                          scrollController: scrollController,
                          itemCount: entries.length,
                          onReorderItem: c.reorderQueue,
                          buildDefaultDragHandles: false,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            final selected = index == currentIndex;
                            return ListTile(
                              key: ValueKey('queue-${entry.id}'),
                              selected: selected,
                              leading: CircleAvatar(
                                backgroundColor: c.accent.withValues(alpha: 0.14),
                                child: Icon(entry.kind.icon, color: c.accent),
                              ),
                              title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text('${entry.kind.label(c.isPersian)} · ${entry.extension.toUpperCase()}'),
                              onTap: () => unawaited(c.playQueueAt(index)),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: c.t('حذف از صف', 'Remove from queue'),
                                    onPressed: () => c.removeFromQueue(entry.id),
                                    icon: Icon(Icons.close_rounded),
                                  ),
                                  ReorderableDragStartListener(
                                    index: index,
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 8),
                                      child: Icon(Icons.drag_handle_rounded),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

Future<void> _openAdvancedImageEditor(BuildContext context, AppController c, MediaEntry entry) async {
  if (entry.kind != MediaKind.image) return;
  try {
    final bytes = await c.readEntryBytes(entry, maxBytes: _maxImageReadBytes * 4);
    if (!context.mounted) return;
    final edited = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute<Uint8List>(
        builder: (editorContext) => ProImageEditor.memory(
          bytes,
          configs: ProImageEditorConfigs(theme: Theme.of(context)),
          callbacks: ProImageEditorCallbacks(
            onImageEditingComplete: (output) async {
              Navigator.of(editorContext).pop<Uint8List>(output);
            },
          ),
        ),
      ),
    );
    if (edited != null && context.mounted) await c.saveEditedImageBytes(entry, edited);
  } catch (error) {
    c.reportError('${c.t('بازکردن ادیتور تصویر ناموفق بود', 'Could not open the image editor')}: $error');
  }
}

Future<void> _showMediaEditor(BuildContext context, AppController c, MediaEntry entry) async {
  if (entry.kind != MediaKind.video && entry.kind != MediaKind.audio) return;
  if (kIsWeb) {
    c.reportStatus(c.t('ویرایش خروجی ویدیو و صوت در نسخهٔ وب به موتور بومی نیاز دارد؛ پیش‌نمایش و پخش وب همچنان فعال است.', 'Video/audio export editing requires the native engine. Web preview and playback remain available.'));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => _MediaEditSheet(controller: c, entry: entry),
  );
}

class _MediaEditSheet extends StatefulWidget {
  const _MediaEditSheet({required this.controller, required this.entry});
  final AppController controller;
  final MediaEntry entry;
  @override
  State<_MediaEditSheet> createState() => _MediaEditSheetState();
}

class _MediaEditSheetState extends State<_MediaEditSheet> {
  late final TextEditingController _start;
  late final TextEditingController _end;
  double _speed = 1;
  double _gain = 1;
  int _rotation = 0;
  bool _mute = false;
  bool _normalize = false;
  String _format = 'm4a';
  String _videoFormat = 'mp4';
  String _videoCodec = 'h264';
  int _videoQuality = 2;
  bool _working = false;

  AppController get c => widget.controller;
  bool get isVideo => widget.entry.kind == MediaKind.video;

  List<(String, String)> _videoCodecsForFormat(String format) =>
      MediaExportPolicy.videoCodecsForContainer(format);

  @override
  void initState() {
    super.initState();
    _start = TextEditingController(text: '0');
    final duration = c.duration.inMilliseconds > 0 ? c.duration.inMilliseconds / 1000 : null;
    _end = TextEditingController(text: duration == null ? '' : duration.toStringAsFixed(2));
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    final start = double.tryParse(_start.text.trim());
    final endText = _end.text.trim();
    final end = endText.isEmpty ? null : double.tryParse(endText);
    if (start == null || !start.isFinite || start < 0 || (endText.isNotEmpty && (end == null || !end.isFinite || end <= start))) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(c.t('زمان شروع/پایان را بررسی کنید.', 'Check the start/end times.'))));
      return;
    }
    setState(() => _working = true);
    try {
      Navigator.of(context).pop();
      if (isVideo) {
        await c.exportVideoEdit(entry: widget.entry, startSeconds: start, endSeconds: end, speed: _speed, rotationDegrees: _rotation, muteAudio: _mute, format: _videoFormat, videoCodec: _videoCodec, quality: _videoQuality);
      } else {
        await c.exportAudioEdit(entry: widget.entry, startSeconds: start, endSeconds: end, speed: _speed, gain: _gain, normalize: _normalize, format: _format);
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final title = isVideo ? c.t('ادیتور ویدیو', 'Video editor') : c.t('ادیتور صوت', 'Audio editor');
    final availableVideoCodecs = MediaExportPolicy.videoCodecsForContainer(_videoFormat);
    final selectedVideoCodec = availableVideoCodecs.isEmpty
        ? _videoCodec
        : availableVideoCodecs
            .firstWhere(
              (codec) => codec.$1 == _videoCodec,
              orElse: () => availableVideoCodecs.first,
            )
            .$2;
    final selectedAudioCodec = _videoFormat == 'webm' ? 'Opus' : 'AAC';
    return GlassPanel(
      margin: const EdgeInsets.all(10),
      radius: 26,
      padding: EdgeInsets.fromLTRB(18, 14, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(isVideo ? Icons.movie_rounded : Icons.audio_file_rounded, color: c.accent),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
              IconButton(tooltip: c.t('بستن', 'Close'), onPressed: _working ? null : () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ]),
            Text(widget.entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: TextField(controller: _start, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: c.t('شروع (ثانیه)', 'Start (seconds)'), prefixIcon: const Icon(Icons.first_page_rounded)))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _end, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: c.t('پایان (خالی = انتها)', 'End (blank = end)'), prefixIcon: const Icon(Icons.last_page_rounded)))),
            ]),
            const SizedBox(height: 12),
            Text(c.t('سرعت خروجی', 'Output speed'), style: Theme.of(context).textTheme.labelLarge),
            DropdownButtonFormField<double>(
              initialValue: _speed,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.speed_rounded)),
              items: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((v) => DropdownMenuItem(value: v, child: Text('$v×'))).toList(),
              onChanged: _working ? null : (value) => setState(() => _speed = value ?? 1),
            ),
            if (isVideo) ...[
              const SizedBox(height: 12),
              Text(c.t('چرخش ویدیو', 'Video rotation'), style: Theme.of(context).textTheme.labelLarge),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('0°')),
                  ButtonSegment(value: 90, label: Text('90°')),
                  ButtonSegment(value: 180, label: Text('180°')),
                  ButtonSegment(value: 270, label: Text('270°')),
                ],
                selected: {_rotation},
                onSelectionChanged: _working ? null : (value) => setState(() => _rotation = value.first),
              ),
              SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, value: _mute, onChanged: _working ? null : (value) => setState(() => _mute = value), title: Text(c.t('حذف ترک صوتی', 'Remove audio track'))),
              DropdownButtonFormField<String>(
                initialValue: _videoFormat,
                decoration: InputDecoration(labelText: c.t('قالب خروجی', 'Output container'), prefixIcon: const Icon(Icons.video_file_rounded)),
                items: const [
                  DropdownMenuItem(value: 'mp4', child: Text('MP4')),
                  DropdownMenuItem(value: 'mkv', child: Text('Matroska · MKV')),
                  DropdownMenuItem(value: 'webm', child: Text('WebM')),
                ],
                onChanged: _working ? null : (value) => setState(() {
                  _videoFormat = value ?? 'mp4';
                  final allowed = _videoCodecsForFormat(_videoFormat).map((item) => item.$1).toSet();
                  if (!allowed.contains(_videoCodec)) _videoCodec = _videoCodecsForFormat(_videoFormat).first.$1;
                }),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _videoCodec,
                decoration: InputDecoration(labelText: c.t('کدک ویدیو', 'Video codec'), prefixIcon: const Icon(Icons.video_settings_rounded)),
                items: [
                  for (final codec in _videoCodecsForFormat(_videoFormat))
                    DropdownMenuItem(value: codec.$1, child: Text(codec.$2)),
                ],
                onChanged: _working ? null : (value) => setState(() => _videoCodec = value ?? _videoCodec),
              ),
              const SizedBox(height: 8),
              Text(
                c.t('کدک‌ها از FFmpeg Full غیر-GPL انتخاب می‌شوند. سرعت، کیفیت و دسترس‌پذیری encoder به CPU و نسخهٔ باینری پلتفرم وابسته است.', 'Codecs are selected from the non-GPL FFmpeg Full build. Encoder speed, quality and availability depend on the CPU and target platform binary.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: _videoQuality,
                decoration: InputDecoration(labelText: c.t('کیفیت و فشرده‌سازی', 'Quality and compression'), prefixIcon: const Icon(Icons.compress_rounded)),
                items: [
                  DropdownMenuItem(value: 1, child: Text(c.t('کیفیت بالا · حجم بیشتر', 'High quality · larger file'))),
                  DropdownMenuItem(value: 2, child: Text(c.t('متعادل', 'Balanced'))),
                  DropdownMenuItem(value: 3, child: Text(c.t('حجم کمتر · فشرده‌تر', 'Smaller file · more compression'))),
                ],
                onChanged: _working ? null : (value) => setState(() => _videoQuality = value ?? 2),
              ),
              Text(
                c.t(
                  'کدک ویدیوی انتخاب‌شده: $selectedVideoCodec · کدک صوتی: $selectedAudioCodec. کیفیت بالاتر معمولاً حجم بیشتری دارد؛ فایل اصلی هرگز جایگزین نمی‌شود.',
                  'Selected video encoder: $selectedVideoCodec · audio encoder: $selectedAudioCodec. Higher quality usually produces a larger file; the source is never overwritten.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else ...[
              const SizedBox(height: 8),
              Text(c.t('میزان صدا', 'Gain'), style: Theme.of(context).textTheme.labelLarge),
              Slider(value: _gain.clamp(0, 3), min: 0, max: 3, divisions: 30, label: '${_gain.toStringAsFixed(1)}×', onChanged: _working ? null : (value) => setState(() => _gain = value)),
              SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, value: _normalize, onChanged: _working ? null : (value) => setState(() => _normalize = value), title: Text(c.t('نرمال‌سازی بلندی صدا', 'Loudness normalization'))),
              DropdownButtonFormField<String>(
                initialValue: _format,
                decoration: InputDecoration(labelText: c.t('قالب خروجی', 'Output format'), prefixIcon: const Icon(Icons.audiotrack_rounded)),
                items: const [
                  DropdownMenuItem(value: 'm4a', child: Text('M4A / AAC')),
                  DropdownMenuItem(value: 'mp3', child: Text('MP3')),
                  DropdownMenuItem(value: 'wav', child: Text('WAV')),
                ],
                onChanged: _working ? null : (value) => setState(() => _format = value ?? 'm4a'),
              ),
              Text(c.t('برش، تغییر سرعت، تنظیم Gain و نرمال‌سازی در خروجی اعمال می‌شوند.', 'Trim, speed, gain and normalization are applied to the exported copy.'), style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: _working ? null : _export, icon: _working ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_alt_rounded), label: Text(c.t('پردازش و ذخیرهٔ نسخهٔ جدید', 'Render and save a new copy'))),
            const SizedBox(height: 5),
            Text(c.t('نسخهٔ جدید به آلبوم «خروجی‌های آمیتار» افزوده می‌شود؛ هیچ فایل اصلی جایگزین نمی‌شود.', 'A new copy is added to the Amitar Exports album; no source file is overwritten.'), style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}


class _FloatingImageControls extends StatelessWidget {
  const _FloatingImageControls({required this.controller, required this.onInfoTap, this.compact = false});
  final AppController controller;
  final VoidCallback onInfoTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final entry = c.currentItem;
    final kind = entry?.kind ?? MediaKind.unknown;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.min(520.0, MediaQuery.sizeOf(context).width - 24.0)),
      child: _MediaControlSurface(
        blur: 20,
        radius: compact ? 14 : 18,
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 2, vertical: 1)
            : const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: SizedBox(
            height: compact ? 36 : 42,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
            IconButton(
              constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
              padding: EdgeInsets.zero,
              iconSize: compact ? 18 : 20,
              tooltip: c.t('کوچک‌نمایی', 'Zoom out'),
              visualDensity: VisualDensity.compact,
              onPressed: () => c.setZoom(c.zoom - 0.15),
              icon: Icon(Icons.zoom_out_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text('${(c.zoom * 100).round()}%', style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 11)),
            ),
            IconButton(
              constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
              padding: EdgeInsets.zero,
              iconSize: compact ? 18 : 20,
              tooltip: c.t('بزرگ‌نمایی', 'Zoom in'),
              visualDensity: VisualDensity.compact,
              onPressed: () => c.setZoom(c.zoom + 0.15),
              icon: Icon(Icons.zoom_in_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
            IconButton(
              constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
              padding: EdgeInsets.zero,
              iconSize: compact ? 18 : 20,
              tooltip: c.t('چرخش به چپ', 'Rotate left'),
              visualDensity: VisualDensity.compact,
              onPressed: () => c.rotateImageBy(-1),
              icon: Icon(Icons.rotate_left_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
            IconButton(
              constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
              padding: EdgeInsets.zero,
              iconSize: compact ? 18 : 20,
              tooltip: c.t('چرخش به راست', 'Rotate right'),
              visualDensity: VisualDensity.compact,
              onPressed: () => c.rotateImageBy(1),
              icon: Icon(Icons.rotate_right_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
            IconButton(
              constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
              padding: EdgeInsets.zero,
              iconSize: compact ? 18 : 20,
              tooltip: c.t('بازنشانی و جا دادن تصویر', 'Reset and fit image'),
              visualDensity: VisualDensity.compact,
              onPressed: c.resetImageTransform,
              icon: Icon(Icons.fit_screen_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
            IconButton(
              constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
              padding: EdgeInsets.zero,
              iconSize: compact ? 18 : 20,
              tooltip: c.t('ذخیرهٔ تصویر', 'Export image'),
              visualDensity: VisualDensity.compact,
              onPressed: entry == null ? null : () => unawaited(c.exportEntry(entry)),
              icon: Icon(Icons.save_alt_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
            if (MediaControlPolicy.supports(kind, MediaControlAction.imageEffects))
              IconButton(
                constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
                padding: EdgeInsets.zero,
                iconSize: compact ? 18 : 20,
              tooltip: c.t('افکت‌های تصویر', 'Image effects'),
              visualDensity: VisualDensity.compact,
              onPressed: () => unawaited(_showMediaSettings(context, c)),
              icon: Icon(Icons.tune_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
            if (MediaControlPolicy.supports(kind, MediaControlAction.imageAdvancedEdit))
              IconButton(
                constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
                padding: EdgeInsets.zero,
                iconSize: compact ? 18 : 20,
              tooltip: c.t('ادیتور پیشرفتهٔ تصویر', 'Advanced image editor'),
              visualDensity: VisualDensity.compact,
              onPressed: entry == null ? null : () => unawaited(_openAdvancedImageEditor(context, c, entry)),
              icon: Icon(Icons.edit_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
            IconButton(
              constraints: BoxConstraints.tightFor(width: compact ? 34 : 40, height: compact ? 34 : 40),
              padding: EdgeInsets.zero,
              iconSize: compact ? 18 : 20,
              tooltip: c.t('اطلاعات رسانه', 'Media information'),
              visualDensity: VisualDensity.compact,
              onPressed: onInfoTap,
              icon: Icon(Icons.info_outline_rounded, color: Theme.of(context).colorScheme.onSurface),
            ),
          ],
              ),
            ),
          ),
      ),
    );
  }
}

class _FloatingAudioControls extends StatelessWidget {
  const _FloatingAudioControls({
    required this.controller,
    required this.onInfoTap,
    required this.onMenuVisibilityChanged,
    this.compact = false,
    this.dense = false,
  });
  final AppController controller;
  final VoidCallback onInfoTap;
  final ValueChanged<bool> onMenuVisibilityChanged;
  final bool compact;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final entry = c.currentItem;
    final kind = entry?.kind ?? MediaKind.unknown;
    final totalMs = c.duration.inMilliseconds;
    final sliderMax = MediaControlPolicy.timelineMax(totalMs);
    return _MediaControlSurface(
      blur: 22,
      radius: dense ? 13 : 21,
      padding: dense
          ? const EdgeInsetsDirectional.fromSTEB(5, 1, 5, 2)
          : compact
              ? const EdgeInsetsDirectional.fromSTEB(7, 3, 7, 5)
              : const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<Duration>(
            valueListenable: c.positionNotifier,
            builder: (context, position, _) {
              final safeMs = MediaControlPolicy.timelineValue(
                position.inMilliseconds,
                totalMs,
              );
              return Row(
                children: [
                  Text(_formatDuration(position), style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: dense ? 9 : 11)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Slider(
                      value: safeMs.clamp(0, sliderMax).toDouble(),
                      max: sliderMax,
                      onChanged: !MediaControlPolicy.canSeek(totalMs) ? null : (value) {
                        c.positionNotifier.value = Duration(milliseconds: value.round());
                      },
                      onChangeEnd: !MediaControlPolicy.canSeek(totalMs) ? null : (value) {
                        unawaited(c.seekTo(Duration(milliseconds: value.round())));
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(_formatDuration(c.duration), style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: dense ? 9 : 11)),
                ],
              );
            },
          ),
          SizedBox(
            height: dense ? 24 : (compact ? 32 : 42),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('قبلی', 'Previous'),
                icon: Icons.skip_previous_rounded,
                onPressed: () => unawaited(c.previous()),
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('۱۰ ثانیه عقب', 'Back 10 seconds'),
                icon: Icons.replay_10_rounded,
                onPressed: !MediaControlPolicy.canSeek(totalMs)
                    ? null
                    : () => unawaited(c.seekBy(-10)),
              ),
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [c.accent, Theme.of(context).colorScheme.tertiary]),
                ),
                child: IconButton.filled(
                  tooltip: c.isPlaying ? c.t('مکث', 'Pause') : c.t('پخش', 'Play'),
                  onPressed: () => unawaited(c.togglePlayback()),
                  style: IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: Colors.white),
                  iconSize: dense ? 20 : (compact ? 23 : 27),
                  icon: Icon(c.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                ),
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('۱۰ ثانیه جلو', 'Forward 10 seconds'),
                icon: Icons.forward_10_rounded,
                onPressed: !MediaControlPolicy.canSeek(totalMs)
                    ? null
                    : () => unawaited(c.seekBy(10)),
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('بعدی', 'Next'),
                icon: Icons.skip_next_rounded,
                onPressed: () => unawaited(c.next()),
              ),
              PopupMenuButton<double>(
                padding: EdgeInsets.zero,
                constraints: BoxConstraints.tightFor(width: dense ? 26 : (compact ? 30 : 40), height: dense ? 26 : (compact ? 30 : 40)),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('سرعت پخش', 'Playback speed'),
                initialValue: c.speed,
                onOpened: () => onMenuVisibilityChanged(true),
                onCanceled: () => onMenuVisibilityChanged(false),
                onSelected: (value) {
                  onMenuVisibilityChanged(false);
                  unawaited(c.setSpeed(value));
                },
                icon: Icon(Icons.speed_rounded, color: Theme.of(context).colorScheme.onSurface),
                itemBuilder: (context) => [
                  for (final rate in _playbackRateOptions(c.speed))
                    PopupMenuItem<double>(
                      value: rate,
                      child: Text(_formatPlaybackRate(rate)),
                    ),
                ],
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('تصادفی', 'Shuffle'),
                icon: Icons.shuffle_rounded,
                selected: c.shuffle,
                onPressed: c.toggleShuffle,
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('تکرار', 'Repeat'),
                icon: c.repeatMode == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                selected: c.repeatMode != RepeatMode.off,
                onPressed: c.cycleRepeat,
              ),
              PopupMenuButton<double>(
                padding: EdgeInsets.zero,
                constraints: BoxConstraints.tightFor(width: dense ? 26 : (compact ? 30 : 40), height: dense ? 26 : (compact ? 30 : 40)),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('میزان صدا', 'Volume'),
                icon: Icon(Icons.volume_up_rounded, color: Theme.of(context).colorScheme.onSurface),
                onOpened: () => onMenuVisibilityChanged(true),
                onCanceled: () => onMenuVisibilityChanged(false),
                onSelected: (value) {
                  onMenuVisibilityChanged(false);
                  unawaited(c.setVolume(value));
                },
                itemBuilder: (context) => [
                  for (final level in <double>[0, 0.25, 0.5, 0.75, 1])
                    PopupMenuItem<double>(value: level, child: Text('${(level * 100).round()}%')),
                ],
              ),
              _OverlayActionButton(
                size: dense ? 26 : (compact ? 30 : 40),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.volume > 0 ? c.t('بی‌صدا', 'Mute') : c.t('باصدا', 'Unmute'),
                icon: c.volume > 0 ? Icons.volume_mute_rounded : Icons.volume_off_rounded,
                onPressed: () => unawaited(c.toggleMute()),
              ),
              IconButton(
                constraints: BoxConstraints.tightFor(width: dense ? 26 : (compact ? 30 : 40), height: dense ? 26 : (compact ? 30 : 40)),
                padding: EdgeInsets.zero,
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('ادیتور صوت', 'Audio editor'),
                onPressed: c.currentItem == null ? null : () => unawaited(_showMediaEditor(context, c, c.currentItem!)),
                icon: Icon(Icons.graphic_eq_rounded, color: Theme.of(context).colorScheme.onSurface),
              ),
              IconButton(
                constraints: BoxConstraints.tightFor(width: dense ? 26 : (compact ? 30 : 40), height: dense ? 26 : (compact ? 30 : 40)),
                padding: EdgeInsets.zero,
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('اطلاعات رسانه', 'Media information'),
                onPressed: onInfoTap,
                icon: Icon(Icons.info_outline_rounded, color: Theme.of(context).colorScheme.onSurface),
              ),
              if (MediaControlPolicy.supports(kind, MediaControlAction.audioPitch))
                PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                constraints: BoxConstraints.tightFor(width: dense ? 26 : (compact ? 30 : 40), height: dense ? 26 : (compact ? 30 : 40)),
                iconSize: dense ? 15 : (compact ? 17 : 21),
                tooltip: c.t('تنظیمات صوت', 'Audio tools'),
                icon: Icon(Icons.more_horiz_rounded, color: Theme.of(context).colorScheme.onSurface),
                onOpened: () => onMenuVisibilityChanged(true),
                onCanceled: () => onMenuVisibilityChanged(false),
                onSelected: (value) {
                  onMenuVisibilityChanged(false);
                  switch (value) {
                    case 'tracks':
                      unawaited(_showAudioTracks(context, c));
                      break;
                    case 'outputs':
                      unawaited(_showAudioDevices(context, c));
                      break;
                    case 'settings':
                      unawaited(_showMediaSettings(context, c));
                      break;
                    case 'external-audio':
                      unawaited(c.loadExternalAudioTrack());
                      break;
                    case 'queue':
                      unawaited(_showQueue(context, c));
                      break;
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(value: 'tracks', child: Text(c.t('ترک‌های صوتی', 'Audio tracks'))),
                  PopupMenuItem(value: 'outputs', child: Text(c.t('خروجی صدا', 'Audio output'))),
                  PopupMenuItem(value: 'settings', child: Text(c.t('سرعت و زیر و بمی صدا', 'Speed and pitch'))),
                  PopupMenuItem(value: 'external-audio', child: Text(c.t('بارگذاری ترک صوتی خارجی', 'Load external audio'))),
                  PopupMenuItem(value: 'queue', child: Text(c.t('صف پخش', 'Playback queue'))),
                ],
              ),
            ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayActionButton extends StatelessWidget {
  const _OverlayActionButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.selected = false,
    this.size = 40,
    this.iconSize = 21,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool selected;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: BoxConstraints.tightFor(width: size, height: size),
    color: selected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface,
    icon: Icon(icon, size: iconSize),
  );
}

Future<void> _showPlayerShortcutHelp(BuildContext context, AppController c) async {
  final shortcuts = <(String, String)>[
    ('Ctrl/⌘ + Shift + 1…6', c.t('رفتن به گالری، رسانه‌ها، پخش، زباله، تنظیمات و درباره', 'Navigate to Gallery, Media, Player, Trash, Settings and About')),
    ('Space / K', c.t('پخش یا مکث', 'Play / pause')),
    ('J / L', c.t('پرش ۱۰ ثانیه به عقب / جلو', 'Seek 10 seconds backward / forward')),
    ('← / →', c.t('عقب / جلو به اندازهٔ گام جست‌وجو', 'Seek backward / forward by the configured step')),
    ('Double tap', c.t('ویدیو/صوت: وسط پخش/مکث و کناره‌ها پرش ۱۰ ثانیه؛ تصویر: زوم ۲×', 'Video/audio: center play/pause and sides skip 10 seconds; image: toggle 2× zoom')),
    ('Drag horizontally', c.t('کشیدن افقی برای جست‌وجو؛ در ویدیوی بزرگ‌نمایی‌شده برای حرکت قاب', 'Horizontal drag to scrub; pan the frame when video is zoomed')),
    ('Drag vertically', c.t('در حالت زوم برای حرکت قاب؛ در ۲۰٪ سمت راست برای تنظیم صدا', 'Pan while zoomed; use the rightmost 20% to adjust volume')),
    ('Long press', c.t('نگه‌داشتن لمس ویدیو برای پخش موقت با سرعت ۲ برابر', 'Hold a video to temporarily play at 2× speed')),
    ('Shift + ← / →', c.t('پرش سه‌برابری', 'Seek by three times the configured step')),
    ('↑ / ↓', c.t('افزایش / کاهش صدا', 'Increase / decrease volume')),
    ('N / P · ← / →', c.t('رسانهٔ بعدی / قبلی در تصویر؛ جهت‌های چپ و راست برای پخش', 'Next / previous image; left/right seek during playback')),
    ('M', c.t('بی‌صدا / باصدا', 'Mute / unmute')),
    ('[ / ]', c.t('کاهش / افزایش سرعت پخش', 'Decrease / increase playback speed')),
    ('F / F11', c.t('تمام‌صفحه', 'Toggle fullscreen')),
    ('Esc', c.t('خروج از تمام‌صفحه یا بازنشانی نمای تصویر', 'Exit fullscreen or reset image viewport')),
    ('R', c.t('چرخش تصویر', 'Rotate image')),
    ('+ / − / 0', c.t('بزرگ‌نمایی تصویر یا ویدیو / کوچک‌نمایی / بازنشانی', 'Zoom image or video in / out / reset')),
    ('Pinch', c.t('بزرگ‌نمایی از نقطهٔ لمس؛ کشیدن تصویر یا ویدیو در حالت زوم برای دیدن بخش‌های دیگر', 'Pinch-to-zoom anchored at the touch point; drag while zoomed to inspect other areas')),
    ('Ctrl/⌘ + Arrow', c.t('حرکت افقی یا عمودی تصویر/ویدیو در حالت بزرگ‌نمایی', 'Pan a zoomed image/video horizontally or vertically')),
    ('Shift + Ctrl/⌘ + Arrow', c.t('حرکت سریع‌تر نمای بزرگ‌نمایی', 'Faster panning of the zoomed viewport')),
    ('Home / End', c.t('ابتدا / انتهای رسانه', 'Seek to start / end')),
  ];
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Row(children: [const Icon(Icons.keyboard_rounded), const SizedBox(width: 10), Expanded(child: Text(c.t('میانبرهای صفحه‌کلید', 'Keyboard shortcuts')))]),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in shortcuts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      SizedBox(width: 112, child: Align(alignment: AlignmentDirectional.centerStart, child: DecoratedBox(
                        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5), child: Text(item.$1, style: const TextStyle(fontWeight: FontWeight.w800))),
                      ))),
                      const SizedBox(width: 12),
                      Expanded(child: Text(item.$2)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(c.t('بستن', 'Close')))],
    ),
  );
}

KeyEventResult _handlePlayerKey(KeyEvent event, AppController c) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  final focusedContext = FocusManager.instance.primaryFocus?.context;
  if (focusedContext != null &&
      focusedContext.findAncestorWidgetOfExactType<EditableText>() != null) {
    return KeyEventResult.ignored;
  }
  final current = c.currentItem;
  final kind = current?.kind ?? MediaKind.unknown;
  final key = event.logicalKey;
  final shift = HardwareKeyboard.instance.isShiftPressed;
  final panModifier = HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;
  if (panModifier &&
      (kind == MediaKind.image || kind == MediaKind.video) &&
      (key == LogicalKeyboardKey.arrowLeft ||
       key == LogicalKeyboardKey.arrowRight ||
       key == LogicalKeyboardKey.arrowUp ||
       key == LogicalKeyboardKey.arrowDown)) {
    final step = shift ? 88.0 : 36.0;
    final delta = Offset(
      key == LogicalKeyboardKey.arrowLeft ? step :
          key == LogicalKeyboardKey.arrowRight ? -step : 0,
      key == LogicalKeyboardKey.arrowUp ? step :
          key == LogicalKeyboardKey.arrowDown ? -step : 0,
    );
    if (kind == MediaKind.image) {
      c.panImageBy(delta);
    } else {
      c.panVideoBy(delta);
    }
    return KeyEventResult.handled;
  }
  // Escape always restores the image viewport to its fitted state.
  // keyboard recovery path in addition to the visible Reset zoom control, so
  // an accidental pan/zoom cannot trap the user in an enlarged image view.
  if (kind == MediaKind.image && key == LogicalKeyboardKey.escape) {
    c.resetImageTransform();
    return KeyEventResult.handled;
  }
  if (kind == MediaKind.image && key == LogicalKeyboardKey.keyR) {
    c.rotateImageBy(1);
    return KeyEventResult.handled;
  }
  if (kind == MediaKind.image && key == LogicalKeyboardKey.keyN) {
    unawaited(c.next());
    return KeyEventResult.handled;
  }
  if (kind == MediaKind.image && key == LogicalKeyboardKey.keyP) {
    unawaited(c.previous());
    return KeyEventResult.handled;
  }
  if (kind == MediaKind.image &&
      (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowLeft)) {
    unawaited(key == LogicalKeyboardKey.arrowRight ? c.next() : c.previous());
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.space &&
      event is KeyDownEvent &&
      MediaControlPolicy.isPlayable(kind)) {
    unawaited(c.togglePlayback());
    return KeyEventResult.handled;
  }
  if (MediaControlPolicy.isPlayable(kind) &&
      (key == LogicalKeyboardKey.keyJ || key == LogicalKeyboardKey.keyL)) {
    final direction = key == LogicalKeyboardKey.keyL ? 1 : -1;
    unawaited(c.seekBy(direction * (shift ? 30 : 10)));
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.keyK &&
      event is KeyDownEvent &&
      MediaControlPolicy.isPlayable(kind)) {
    unawaited(c.togglePlayback());
    return KeyEventResult.handled;
  }
  if ((key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowLeft) &&
      MediaControlPolicy.isPlayable(kind) && c.duration > Duration.zero) {
    final direction = key == LogicalKeyboardKey.arrowRight ? 1 : -1;
    unawaited(c.seekBy(direction * (shift ? c.seekStep * 3 : c.seekStep)));
    return KeyEventResult.handled;
  }
  if (MediaControlPolicy.isPlayable(kind) &&
      key == LogicalKeyboardKey.home && c.duration > Duration.zero) {
    unawaited(c.seekTo(Duration.zero));
    return KeyEventResult.handled;
  }
  if (MediaControlPolicy.isPlayable(kind) &&
      key == LogicalKeyboardKey.end && c.duration > Duration.zero) {
    unawaited(c.seekTo(c.duration));
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.digit0) {
    if (kind == MediaKind.image) {
      c.resetImageTransform();
      return KeyEventResult.handled;
    }
    if (kind == MediaKind.video) {
      c.setVideoZoom(1.0);
      return KeyEventResult.handled;
    }
  }
  if ((key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) &&
      MediaControlPolicy.isPlayable(kind)) {
    final direction = key == LogicalKeyboardKey.arrowUp ? 1 : -1;
    unawaited(c.setVolume(c.volume + direction * 0.05));
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.keyN && MediaControlPolicy.isPlayable(kind)) {
    unawaited(c.next());
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.keyP && MediaControlPolicy.isPlayable(kind)) {
    unawaited(c.previous());
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.keyM && MediaControlPolicy.isPlayable(kind)) {
    unawaited(c.toggleMute());
    return KeyEventResult.handled;
  }
  if (MediaControlPolicy.isPlayable(kind) &&
      key == LogicalKeyboardKey.bracketRight) {
    unawaited(c.setSpeed(c.speed + 0.1));
    return KeyEventResult.handled;
  }
  if (MediaControlPolicy.isPlayable(kind) &&
      key == LogicalKeyboardKey.bracketLeft) {
    unawaited(c.setSpeed(c.speed - 0.1));
    return KeyEventResult.handled;
  }
  if ((kind == MediaKind.image || kind == MediaKind.video) &&
      (key == LogicalKeyboardKey.equal || key == LogicalKeyboardKey.add)) {
    if (kind == MediaKind.image) {
      c.setZoom(c.zoom + 0.1);
    } else {
      c.setVideoZoom(c.videoZoom + 0.1);
    }
    return KeyEventResult.handled;
  }
  if ((kind == MediaKind.image || kind == MediaKind.video) && key == LogicalKeyboardKey.minus) {
    if (kind == MediaKind.image) {
      c.setZoom(c.zoom - 0.1);
    } else {
      c.setVideoZoom(c.videoZoom - 0.1);
    }
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}

List<double> _videoColorMatrix(AppController c) {
  final contrast = 1.0 + c.contrast;
  final saturation = 1.0 + c.saturation;
  final offset = c.brightness * 100.0;
  const r = 0.2126;
  const g = 0.7152;
  const b = 0.0722;
  final sr = (1 - saturation) * r;
  final sg = (1 - saturation) * g;
  final sb = (1 - saturation) * b;
  return [
    (sr + saturation) * contrast,
    sg * contrast,
    sb * contrast,
    0,
    offset,
    sr * contrast,
    (sg + saturation) * contrast,
    sb * contrast,
    0,
    offset,
    sr * contrast,
    sg * contrast,
    (sb + saturation) * contrast,
    0,
    offset,
    0,
    0,
    0,
    1,
    0,
  ];
}

class _ImageViewport extends StatefulWidget {
  const _ImageViewport({
    super.key,
    required this.controller,
    required this.entry,
  });
  final AppController controller;
  final MediaEntry entry;

  @override
  State<_ImageViewport> createState() => _ImageViewportState();
}

class _ImageViewportState extends State<_ImageViewport> {
  late final TransformationController _transform;
  late double _syncedZoom;
  Size _viewportSize = Size.zero;
  final Map<int, Offset> _pointers = <int, Offset>{};
  Offset? _singlePointerStart;
  Offset? _singlePointerLast;
  bool _singlePointerMoved = false;
  bool _gestureHadMultiplePointers = false;
  bool _gestureWasTouch = false;
  double _gestureStartScale = 1.0;
  double _pinchStartDistance = 0.0;
  double _pinchStartScale = 1.0;
  Offset _pinchStartFocal = Offset.zero;
  Matrix4? _pinchStartMatrix;
  Offset? _lastTapPosition;
  DateTime? _lastTapTime;
  Timer? _tapResetTimer;
  Timer? _wheelCommitTimer;
  bool _trackpadActive = false;
  double _trackpadStartScale = 1.0;
  Offset _trackpadStartFocal = Offset.zero;
  Matrix4? _trackpadStartMatrix;

  @override
  void initState() {
    super.initState();
    _syncedZoom = widget.controller.zoom.clamp(1.0, 6.0).toDouble();
    _transform = TransformationController();
    widget.controller.imagePanNotifier.addListener(_syncExternalPan);
  }

  double get _scale =>
      _transform.value.getMaxScaleOnAxis().clamp(1.0, 6.0).toDouble();

  Offset _center() => Offset(_viewportSize.width / 2, _viewportSize.height / 2);

  Matrix4 _matrixFor(double scale, Size size, Offset pan) {
    final safeScale = scale.clamp(1.0, 6.0).toDouble();
    final center = Offset(size.width / 2, size.height / 2);
    return Matrix4.identity()
      ..[0] = safeScale
      ..[5] = safeScale
      ..[12] = (1 - safeScale) * center.dx + pan.dx
      ..[13] = (1 - safeScale) * center.dy + pan.dy;
  }

  Offset _panFromMatrix(double scale, Matrix4 matrix) {
    final center = _center();
    return Offset(
      matrix[12] - (1 - scale) * center.dx,
      matrix[13] - (1 - scale) * center.dy,
    );
  }

  Offset _boundedPan(double scale, Offset pan) {
    if (_viewportSize.isEmpty || scale <= 1.001) return Offset.zero;
    final maxX = _viewportSize.width * (scale - 1) / 2;
    final maxY = _viewportSize.height * (scale - 1) / 2;
    return Offset(
      pan.dx.clamp(-maxX, maxX).toDouble(),
      pan.dy.clamp(-maxY, maxY).toDouble(),
    );
  }

  void _setTransform(double requestedScale, Offset requestedPan) {
    if (_viewportSize.isEmpty) return;
    final scale = requestedScale.clamp(1.0, 6.0).toDouble();
    final pan = _boundedPan(scale, requestedPan);
    _transform.value = _matrixFor(scale, _viewportSize, pan);
    _syncedZoom = scale;
  }

  void _syncExternalPan() {
    if (!mounted || _viewportSize.isEmpty || _pointers.isNotEmpty || _trackpadActive) {
      return;
    }
    _setTransform(_scale, widget.controller.imagePan);
  }

  void _scheduleCenteredTransform(double scale, {bool resetPan = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _viewportSize.isEmpty || _pointers.isNotEmpty) return;
      _setTransform(
        scale,
        resetPan ? Offset.zero : widget.controller.imagePan,
      );
      if (resetPan) widget.controller.setImagePan(Offset.zero);
    });
  }

  void _applyScaleAboutPoint(double requestedScale, Offset focalPoint) {
    if (_viewportSize.isEmpty) return;
    final currentScale = _scale;
    final targetScale = requestedScale.clamp(1.0, 6.0).toDouble();
    if ((targetScale - currentScale).abs() < 0.001) return;
    final current = _transform.value;
    final factor = targetScale / currentScale;
    final translatedX = focalPoint.dx + (current[12] - focalPoint.dx) * factor;
    final translatedY = focalPoint.dy + (current[13] - focalPoint.dy) * factor;
    final center = _center();
    final requestedPan = Offset(
      translatedX - (1 - targetScale) * center.dx,
      translatedY - (1 - targetScale) * center.dy,
    );
    _setTransform(targetScale, requestedPan);
  }

  void _toggleZoomAt(Offset focalPoint) {
    final target = _scale <= 1.08 ? 2.0 : 1.0;
    _applyScaleAboutPoint(target, focalPoint);
    _commitTransform();
  }

  void _commitTransform() {
    if (_viewportSize.isEmpty) return;
    final scale = _scale;
    final pan = _boundedPan(scale, _panFromMatrix(scale, _transform.value));
    _setTransform(scale, pan);
    if ((widget.controller.zoom - scale).abs() > 0.01) {
      widget.controller.setZoom(scale);
    }
    widget.controller.setImagePan(pan);
  }

  void _clearTapSequence() {
    _tapResetTimer?.cancel();
    _lastTapPosition = null;
    _lastTapTime = null;
  }

  void _startPinch() {
    if (_pointers.length < 2) return;
    final points = _pointers.values.take(2).toList(growable: false);
    final distance = (points[0] - points[1]).distance;
    if (distance <= 0.5) return;
    _gestureHadMultiplePointers = true;
    _singlePointerMoved = true;
    _clearTapSequence();
    _pinchStartDistance = distance;
    _pinchStartScale = _scale;
    _pinchStartFocal = Offset(
      (points[0].dx + points[1].dx) / 2,
      (points[0].dy + points[1].dy) / 2,
    );
    _pinchStartMatrix = Matrix4.copy(_transform.value);
  }

  void _updatePinch() {
    if (_pointers.length < 2 ||
        _pinchStartDistance <= 0.5 ||
        _pinchStartMatrix == null) {
      return;
    }
    final points = _pointers.values.take(2).toList(growable: false);
    final distance = (points[0] - points[1]).distance;
    if (distance <= 0.5) return;
    final focal = Offset(
      (points[0].dx + points[1].dx) / 2,
      (points[0].dy + points[1].dy) / 2,
    );
    final scale = (_pinchStartScale * distance / _pinchStartDistance)
        .clamp(1.0, 6.0)
        .toDouble();
    final base = _pinchStartMatrix!;
    final sceneX = (_pinchStartFocal.dx - base[12]) / _pinchStartScale;
    final sceneY = (_pinchStartFocal.dy - base[13]) / _pinchStartScale;
    final tx = focal.dx - sceneX * scale;
    final ty = focal.dy - sceneY * scale;
    final center = _center();
    _setTransform(
      scale,
      Offset(
        tx - (1 - scale) * center.dx,
        ty - (1 - scale) * center.dy,
      ),
    );
  }

  void _panBy(Offset delta) {
    if (_viewportSize.isEmpty || _scale <= 1.001) return;
    final scale = _scale;
    final currentPan = _panFromMatrix(scale, _transform.value);
    _setTransform(scale, currentPan + delta);
  }

  bool _acceptPointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.mouse) {
      return (event.buttons & kPrimaryButton) != 0;
    }
    return event.kind == PointerDeviceKind.touch ||
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_acceptPointerDown(event)) return;
    final wasEmpty = _pointers.isEmpty;
    _pointers[event.pointer] = event.localPosition;
    if (wasEmpty) {
      _gestureStartScale = _scale;
      _gestureWasTouch = event.kind == PointerDeviceKind.touch ||
          event.kind == PointerDeviceKind.stylus ||
          event.kind == PointerDeviceKind.invertedStylus;
      _gestureHadMultiplePointers = false;
      _singlePointerStart = event.localPosition;
      _singlePointerLast = event.localPosition;
      _singlePointerMoved = false;
    } else {
      _startPinch();
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryButton) == 0) {
      return;
    }
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length >= 2) {
      _updatePinch();
      return;
    }

    final previous = _singlePointerLast;
    final start = _singlePointerStart;
    _singlePointerLast = event.localPosition;
    if (start != null &&
        (event.localPosition - start).distance > 10) {
      _singlePointerMoved = true;
      _clearTapSequence();
    }
    if (previous == null) return;
    final isDirectDrag = event.kind == PointerDeviceKind.mouse ||
        event.kind == PointerDeviceKind.touch ||
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (isDirectDrag && _scale > 1.001) {
      _panBy(event.localPosition - previous);
      _singlePointerMoved = true;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    final start = _singlePointerStart;
    final end = event.localPosition;
    final wasOnePointer = _pointers.length == 1;
    final wasTap = wasOnePointer &&
        !_gestureHadMultiplePointers &&
        !_singlePointerMoved &&
        start != null &&
        (end - start).distance <= 10;
    final wasTouchSwipe = wasOnePointer &&
        _gestureWasTouch &&
        !_gestureHadMultiplePointers &&
        _gestureStartScale <= 1.08 &&
        _scale <= 1.12 &&
        start != null &&
        (end - start).dx.abs() >= 76 &&
        (end - start).dy.abs() <= 84;

    _pointers.remove(event.pointer);

    if (_pointers.length >= 2) {
      _startPinch();
      return;
    }
    if (_pointers.length == 1) {
      final remaining = _pointers.entries.first;
      _singlePointerStart = remaining.value;
      _singlePointerLast = remaining.value;
      _singlePointerMoved = false;
      // A pinch has already taken place, so the remaining finger pans the
      // zoomed image instead of being reinterpreted as a gallery swipe/tap.
      return;
    }

    _singlePointerStart = null;
    _singlePointerLast = null;
    _commitTransform();

    if (wasTap) {
      final now = DateTime.now();
      final oldTime = _lastTapTime;
      final oldPosition = _lastTapPosition;
      final doubleTap = oldTime != null &&
          oldPosition != null &&
          now.difference(oldTime) <= const Duration(milliseconds: 330) &&
          (end - oldPosition).distance <= 34;
      if (doubleTap) {
        _clearTapSequence();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _toggleZoomAt(end);
        });
      } else {
        _lastTapTime = now;
        _lastTapPosition = end;
        _tapResetTimer?.cancel();
        _tapResetTimer = Timer(const Duration(milliseconds: 360), _clearTapSequence);
      }
    } else if (wasTouchSwipe) {
      widget.controller.setImagePan(Offset.zero);
      widget.controller.setZoom(1.0);
      _setTransform(1.0, Offset.zero);
      unawaited((end.dx < start.dx)
          ? widget.controller.next()
          : widget.controller.previous());
    }

    _gestureHadMultiplePointers = false;
    _gestureWasTouch = false;
    _gestureStartScale = _scale;
    _pinchStartMatrix = null;
    _pinchStartDistance = 0;
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.isEmpty) {
      _singlePointerStart = null;
      _singlePointerLast = null;
      _commitTransform();
      _gestureHadMultiplePointers = false;
      _gestureWasTouch = false;
      _pinchStartMatrix = null;
      _pinchStartDistance = 0;
    } else if (_pointers.length >= 2) {
      _startPinch();
    } else {
      final remaining = _pointers.values.first;
      _singlePointerStart = remaining;
      _singlePointerLast = remaining;
      _singlePointerMoved = false;
    }
  }

  void _onTrackpadStart(PointerPanZoomStartEvent event) {
    _trackpadActive = true;
    _trackpadStartScale = _scale;
    _trackpadStartFocal = event.localPosition;
    _trackpadStartMatrix = Matrix4.copy(_transform.value);
  }

  void _onTrackpadUpdate(PointerPanZoomUpdateEvent event) {
    final base = _trackpadStartMatrix;
    if (!_trackpadActive || base == null) return;
    final scale = (_trackpadStartScale * event.scale).clamp(1.0, 6.0).toDouble();
    final focal = _trackpadStartFocal + event.localPan;
    final sceneX = (_trackpadStartFocal.dx - base[12]) / _trackpadStartScale;
    final sceneY = (_trackpadStartFocal.dy - base[13]) / _trackpadStartScale;
    final tx = focal.dx - sceneX * scale;
    final ty = focal.dy - sceneY * scale;
    final center = _center();
    _setTransform(
      scale,
      Offset(
        tx - (1 - scale) * center.dx,
        ty - (1 - scale) * center.dy,
      ),
    );
  }

  void _onTrackpadEnd(PointerPanZoomEndEvent event) {
    if (!_trackpadActive) return;
    _trackpadActive = false;
    _trackpadStartMatrix = null;
    _commitTransform();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isMetaPressed) {
      return;
    }
    final factor = math.exp(-event.scrollDelta.dy * 0.0015);
    _applyScaleAboutPoint(_scale * factor, event.localPosition);
    _wheelCommitTimer?.cancel();
    _wheelCommitTimer = Timer(
      const Duration(milliseconds: 140),
      _commitTransform,
    );
  }

  @override
  void didUpdateWidget(covariant _ImageViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    final externalZoom = widget.controller.zoom.clamp(1.0, 6.0).toDouble();
    if (oldWidget.entry.id != widget.entry.id) {
      _pointers.clear();
      _clearTapSequence();
      _setTransform(1.0, Offset.zero);
      _syncedZoom = 1.0;
      _scheduleCenteredTransform(externalZoom, resetPan: true);
    } else if ((externalZoom - _syncedZoom).abs() > 0.001) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _viewportSize.isEmpty || _pointers.isNotEmpty) return;
        _applyScaleAboutPoint(
          externalZoom,
          Offset(_viewportSize.width / 2, _viewportSize.height / 2),
        );
        _commitTransform();
      });
    }
  }

  @override
  void dispose() {
    _tapResetTimer?.cancel();
    _wheelCommitTimer?.cancel();
    widget.controller.imagePanNotifier.removeListener(_syncExternalPan);
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        final size = Size(width, height);
        widget.controller.imageViewportSize = size;
        if (_viewportSize != size) {
          final hadViewport = !_viewportSize.isEmpty;
          _viewportSize = size;
          if (!_viewportSize.isEmpty) {
            _scheduleCenteredTransform(_syncedZoom, resetPan: hadViewport);
          }
        }

        final image = SizedBox(
          width: width,
          height: height,
          child: ColorFiltered(
            colorFilter: ColorFilter.matrix(_videoColorMatrix(widget.controller)),
            child: RotatedBox(
              quarterTurns: widget.controller.imageRotationQuarterTurns,
              child: _PlayerImage(
                entry: widget.entry,
                controller: widget.controller,
              ),
            ),
          ),
        );

        return SizedBox.expand(
          child: ClipRect(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
              onPointerSignal: _onPointerSignal,
              onPointerPanZoomStart: _onTrackpadStart,
              onPointerPanZoomUpdate: _onTrackpadUpdate,
              onPointerPanZoomEnd: _onTrackpadEnd,
              child: ValueListenableBuilder<Matrix4>(
                valueListenable: _transform,
                builder: (context, matrix, child) => Transform(
                  transform: matrix,
                  alignment: Alignment.topLeft,
                  child: child,
                ),
                child: image,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ImageNavigationButton extends StatelessWidget {
  const _ImageNavigationButton({
    required this.controller,
    required this.previous,
    required this.compact,
  });

  final AppController controller;
  final bool previous;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return _MediaControlSurface(
      blur: 20,
      radius: 99,
      padding: EdgeInsets.zero,
      child: SizedBox.square(
        dimension: compact ? 38 : 48,
        child: IconButton(
          tooltip: previous ? c.t('تصویر قبلی', 'Previous image') : c.t('تصویر بعدی', 'Next image'),
          visualDensity: VisualDensity.compact,
          onPressed: () => unawaited(previous ? c.previous() : c.next()),
          icon: Icon(
            previous ? FluentIcons.previous_24_regular : FluentIcons.next_24_regular,
            size: compact ? 20 : 24,
          ),
        ),
      ),
    );
  }
}

class _PlayerImage extends StatefulWidget {
  const _PlayerImage({required this.entry, required this.controller});
  final MediaEntry entry;
  final AppController controller;
  @override
  State<_PlayerImage> createState() => _PlayerImageState();
}

class _PlayerImageState extends State<_PlayerImage> {
  static const int _maxFullImageBytes = 64 * 1024 * 1024;
  Uint8List? _loadedBytes;
  bool _loading = false;
  bool _attempted = false;
  String? _loadError;
  int _loadRequestToken = 0;
  int _networkRetryCount = 0;
  bool _thumbnailFallbackUsed = false;
  bool _decodeErrorHandled = false;
  _PageWorkSession? _pageSession;

  @override
  void initState() {
    super.initState();
    // PlayerPage remains mounted in IndexedStack. Do not read/decode a full
    // image until the Player tab itself becomes the active page.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextSession = _PageActivityScope.sessionOf(context);
    if (identical(nextSession, _pageSession)) return;
    _pageSession = nextSession;
    if (nextSession?.isActive == true) {
      _scheduleOriginalLoad();
    } else {
      // Invalidate in-flight reads and release large decoded image buffers
      // while the Player tab is hidden behind another destination.
      _loadRequestToken++;
      _loadedBytes = null;
      _loading = false;
      _attempted = false;
    }
  }

  @override
  void didUpdateWidget(covariant _PlayerImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id) {
      _loadRequestToken++;
      _loadedBytes = null;
      _loading = false;
      _attempted = false;
      _loadError = null;
      _networkRetryCount = 0;
      _thumbnailFallbackUsed = false;
      _decodeErrorHandled = false;
      if (_pageSession?.isActive == true) _scheduleOriginalLoad();
    }
  }

  void _scheduleOriginalLoad() {
    if (_pageSession?.isActive != true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pageSession?.isActive != true || _attempted || _loading) return;
      unawaited(_loadOriginal());
    });
  }

  Future<void> _loadOriginal() async {
    if (_pageSession?.isActive != true || _attempted || _loading) return;
    _attempted = true;
    final entry = widget.entry;
    final requestToken = ++_loadRequestToken;
    if (entry.sizeBytes > _maxFullImageBytes) {
      if (mounted) {
        setState(() => _loadError = widget.controller.t(
          'حجم تصویر از سقف نمایش کامل ۶۴ مگابایت بیشتر است؛ پیش‌نمایش موجود نمایش داده می‌شود.',
          'The image exceeds the 64 MiB full-resolution preview limit; the available thumbnail is shown.',
        ));
      }
      return;
    }
    final sourceScheme = Uri.tryParse(entry.source.trim())?.scheme.toLowerCase() ?? '';
    final isStoredBrowserMedia = sourceScheme == _webMediaScheme;
    if (entry.readBytes == null && entry.assetId == null &&
        ((kIsWeb && !isStoredBrowserMedia) || {'http', 'https', 'blob', 'data'}.contains(sourceScheme))) {
      return;
    }
    setState(() { _loading = true; _loadError = null; });
    try {
      final sourceUri = Uri.tryParse(entry.source.trim());
      late Uint8List data;
      String? loadWarning;
      if (entry.assetId != null) {
        final asset = await pm.AssetEntity.fromId(entry.assetId!);
        if (asset == null) throw StateError('System media asset is no longer available.');
        final file = await asset.file;
        if (file == null) {
          final fallback = entry.thumbnailBytes ?? await asset.thumbnailData;
          if (fallback == null || fallback.isEmpty) {
            throw StateError('The system denied the original image and no preview is available.');
          }
          data = fallback;
          loadWarning = widget.controller.t(
            'سیستم فقط پیش‌نمایش تصویر را در اختیار برنامه گذاشته است.',
            'The operating system only provided a thumbnail preview for this image.',
          );
        } else {
          final original = uio.File(file.path);
          final size = await original.length();
          if (size > _maxFullImageBytes) throw UnsupportedError('Image exceeds full-resolution preview memory limit.');
          data = await original.readAsBytes();
        }
      } else if (kIsWeb && sourceUri?.scheme.toLowerCase() == _webMediaScheme) {
        data = await widget.controller.readEntryBytes(entry, maxBytes: _maxFullImageBytes);
      } else if (entry.readBytes != null) {
        if (!kIsWeb) {
          final scheme = sourceUri?.scheme.toLowerCase() ?? '';
          if (scheme.isEmpty || scheme == 'file') {
            final localPath = scheme == 'file' ? sourceUri!.toFilePath() : entry.source;
            final localFile = uio.File(localPath);
            if (await localFile.exists() && await localFile.length() > _maxFullImageBytes) {
              throw UnsupportedError('Image exceeds full-resolution preview memory limit.');
            }
          }
        }
        try {
          data = await entry.readBytes!();
        } catch (readError) {
          if (kIsWeb || sourceScheme == 'content' || entry.assetId != null) {
            rethrow;
          }
          final fallbackPath = sourceUri?.scheme.toLowerCase() == 'file'
              ? sourceUri!.toFilePath()
              : entry.source;
          final fallbackFile = uio.File(fallbackPath);
          if (!await fallbackFile.exists()) rethrow;
          final fallbackLength = await fallbackFile.length();
          if (fallbackLength <= 0 || fallbackLength > _maxFullImageBytes) {
            rethrow;
          }
          try {
            data = await fallbackFile.readAsBytes();
          } catch (_) {
            Error.throwWithStackTrace(readError, StackTrace.current);
          }
        }
      } else if (sourceUri?.scheme.toLowerCase() == 'content') {
        data = await _readAndroidContentUriBytes(entry.source, maxBytes: _maxFullImageBytes);
      } else {
        final path = sourceUri?.scheme.toLowerCase() == 'file' ? sourceUri!.toFilePath() : entry.source;
        final original = uio.File(path);
        if (!await original.exists()) throw StateError('The original image file is no longer available.');
        final length = await original.length();
        if (length > _maxFullImageBytes) throw UnsupportedError('Image exceeds full-resolution preview memory limit.');
        data = await original.readAsBytes();
      }
      if (data.isEmpty) throw StateError('The selected image returned an empty byte stream.');
      if (data.length > _maxFullImageBytes) throw UnsupportedError('Image exceeds full-resolution preview memory limit.');
      if (mounted &&
          _pageSession?.isActive == true &&
          requestToken == _loadRequestToken &&
          widget.entry.id == entry.id) {
        setState(() {
          _loadedBytes = data;
          _loadError = loadWarning;
        });
      }
    } catch (error) {
      if (mounted &&
          _pageSession?.isActive == true &&
          requestToken == _loadRequestToken &&
          widget.entry.id == entry.id) {
        setState(() => _loadError = error.toString());
      }
    } finally {
      if (mounted &&
          _pageSession?.isActive == true &&
          requestToken == _loadRequestToken) {
        setState(() => _loading = false);
      }
    }
  }

  void _handleImageDecodeError(Object error) {
    if (!mounted || _decodeErrorHandled) return;
    final thumbnail = widget.entry.thumbnailBytes;
    final visibleBytes =
        _loadedBytes ?? widget.entry.previewBytes ?? thumbnail;
    // Fall back once only when the bytes currently on screen are not already
    // the thumbnail. If the thumbnail itself is corrupt, show a stable error
    // card instead of scheduling setState on every errorBuilder rebuild.
    if (!_thumbnailFallbackUsed &&
        thumbnail != null &&
        thumbnail.isNotEmpty &&
        !identical(visibleBytes, thumbnail)) {
      _thumbnailFallbackUsed = true;
      setState(() {
        _loadedBytes = thumbnail;
        _loadError = widget.controller.t(
          'نسخهٔ اصلی تصویر decode نشد؛ پیش‌نمایش جایگزین شده است.',
          'The full-resolution image could not be decoded; a saved preview is shown instead.',
        );
      });
      return;
    }
    _decodeErrorHandled = true;
    final message = widget.controller.t(
      'دادهٔ تصویر قابل رمزگشایی نیست؛ فایل دیگری را امتحان کنید یا دوباره وارد کنید.',
      'The image data could not be decoded. Try another file or import it again.',
    );
    if (_loadError != message) setState(() => _loadError = message);
  }

  void _retry() {
    if (!mounted) return;
    _thumbnailFallbackUsed = false;
    _decodeErrorHandled = false;
    final scheme = Uri.tryParse(widget.entry.source.trim())?.scheme.toLowerCase() ?? '';
    if (widget.entry.readBytes == null && {'http', 'https', 'blob', 'data'}.contains(scheme)) {
      setState(() { _networkRetryCount++; _loadError = null; });
      return;
    }
    setState(() { _attempted = false; _loadError = null; _loadedBytes = null; });
    unawaited(_loadOriginal());
  }

  Widget _failureCard(BuildContext context, String message) {
    final c = widget.controller;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: GlassPanel(
          radius: 22,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image_outlined, size: 48, color: Theme.of(context).colorScheme.error),
              const SizedBox(height: 10),
              Text(c.t('نمایش تصویر ناموفق بود', 'Could not display image'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(message, maxLines: 4, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(onPressed: _retry, icon: const Icon(Icons.refresh_rounded), label: Text(c.t('تلاش دوباره', 'Retry'))),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // PlayerPage remains mounted inside IndexedStack. The original and even a
    // cached thumbnail must not be decoded while another destination is active.
    if (_pageSession?.isActive != true) {
      return const SizedBox.expand(
        child: Center(child: Icon(Icons.photo_outlined, color: Colors.white70, size: 64)),
      );
    }
    final entry = widget.entry;
    final bytes = _loadedBytes ?? entry.previewBytes ?? entry.thumbnailBytes;
    final uri = Uri.tryParse(entry.source.trim());
    final isRemote = uri != null && {'https', 'http', 'blob', 'data'}.contains(uri.scheme.toLowerCase());
    late final Widget image;
    if (bytes != null) {
      if (entry.extension.toLowerCase() == 'svg') {
        image = SvgPicture.memory(
          bytes, fit: BoxFit.contain,
          placeholderBuilder: (_) => const Center(child: CircularProgressIndicator(color: Colors.white70)),
          errorBuilder: (_, error, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _handleImageDecodeError(error));
            return _loading ? const Center(child: CircularProgressIndicator()) : _failureCard(context, _loadError ?? error.toString());
          },
        );
      } else {
        image = Image.memory(
          bytes, fit: BoxFit.contain, gaplessPlayback: true,
          errorBuilder: (_, error, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _handleImageDecodeError(error));
            return _loading ? const Center(child: CircularProgressIndicator()) : _failureCard(context, _loadError ?? error.toString());
          },
        );
      }
    } else if (isRemote && entry.extension.toLowerCase() == 'svg') {
      image = SvgPicture.network(
        entry.source, key: ValueKey('svg-${entry.id}-$_networkRetryCount'), fit: BoxFit.contain,
        placeholderBuilder: (_) => const Center(child: CircularProgressIndicator(color: Colors.white70)),
        errorBuilder: (_, error, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _handleImageDecodeError(error));
            return _loading ? const Center(child: CircularProgressIndicator()) : _failureCard(context, _loadError ?? error.toString());
          },
      );
    } else if (isRemote) {
      image = Image.network(
        entry.source, key: ValueKey('img-${entry.id}-$_networkRetryCount'), fit: BoxFit.contain,
        errorBuilder: (_, error, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _handleImageDecodeError(error));
            return _loading ? const Center(child: CircularProgressIndicator()) : _failureCard(context, _loadError ?? error.toString());
          },
      );
    } else if (_loadError != null && bytes == null) {
      image = _failureCard(context, _loadError!);
    } else {
      image = Center(
        child: _loading
            ? const CircularProgressIndicator(color: Colors.white70)
            : Icon(entry.kind.icon, size: 100, color: Colors.white70),
      );
    }

    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: image),
          if (_loading)
            const PositionedDirectional(top: 12, start: 12, child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70))),
          if (_loadError != null && bytes != null)
            PositionedDirectional(
              start: 12, end: 12, bottom: 12,
              child: Align(
                alignment: AlignmentDirectional.center,
                child: GlassPanel(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), radius: 14,
                  child: Wrap(
                    alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8,
                    children: [
                      const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 18),
                      Text(widget.controller.t('پیش‌نمایش نمایش داده می‌شود؛ بارگذاری اصلی ناموفق بود.', 'Showing preview; full-resolution load failed.'), style: Theme.of(context).textTheme.labelSmall),
                      TextButton(onPressed: _retry, child: Text(widget.controller.t('تلاش دوباره', 'Retry'))),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}


class _AudioVisual extends StatefulWidget {
  const _AudioVisual({
    required this.entry,
    required this.playing,
    required this.controller,
  });

  final MediaEntry entry;
  final bool playing;
  final AppController controller;

  @override
  State<_AudioVisual> createState() => _AudioVisualState();
}

class _AudioVisualState extends State<_AudioVisual> {
  Uint8List? _embeddedArtwork;
  bool _artworkLoading = false;
  String? _artworkAttemptedFor;
  _PageWorkSession? _pageSession;
  int _artworkRequestToken = 0;

  @override
  void initState() {
    super.initState();
    // Artwork extraction is deferred until this page/pane is actually active.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextSession = _PageActivityScope.sessionOf(context);
    if (identical(nextSession, _pageSession)) return;
    _pageSession = nextSession;
    _ThumbnailWorkQueue.setAudioPlaybackPriority(
      this,
      nextSession?.isActive == true && widget.playing,
    );
    _artworkRequestToken++;
    if (nextSession?.isActive == true && widget.playing) {
      _loadEmbeddedArtwork();
    } else {
      _artworkLoading = false;
    }
  }

  @override
  void didUpdateWidget(covariant _AudioVisual oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ThumbnailWorkQueue.setAudioPlaybackPriority(
      this,
      _pageSession?.isActive == true && widget.playing,
    );
    if (oldWidget.entry.id != widget.entry.id) {
      _artworkRequestToken++;
      _embeddedArtwork = null;
      _artworkAttemptedFor = null;
      if (_pageSession?.isActive == true && widget.playing) _loadEmbeddedArtwork();
    } else if (!oldWidget.playing && widget.playing && _pageSession?.isActive == true) {
      _loadEmbeddedArtwork();
    }
  }

  @override
  void dispose() {
    _ThumbnailWorkQueue.setAudioPlaybackPriority(this, false);
    super.dispose();
  }

  Future<void> _loadEmbeddedArtwork() async {
    final entry = widget.entry;
    final session = _pageSession;
    final cachedArtwork = entry.previewBytes ?? entry.thumbnailBytes;
    if (session?.isActive != true ||
        entry.kind != MediaKind.audio ||
        (cachedArtwork?.isNotEmpty ?? false) ||
        _artworkAttemptedFor == entry.id) {
      return;
    }
    final requestToken = ++_artworkRequestToken;
    _artworkAttemptedFor = entry.id;
    _artworkLoading = true;
    try {
      Uint8List? bytes;
      if (kIsWeb) {
        final scheme = Uri.tryParse(entry.source.trim())?.scheme.toLowerCase() ?? '';
        if (scheme == _webMediaScheme || entry.readBytes != null) {
          final raw = await widget.controller.readEntryBytes(entry, maxBytes: 32 * 1024 * 1024);
          if (session?.isActive != true) return;
          bytes = _extractEmbeddedAudioArtwork(raw, entry.extension);
        }
      } else {
        try {
          final metadata = await widget.controller.readEmbeddedMetadata(entry);
          bytes = metadata?.imageMetadata?.data;
        } catch (_) {
          // Use bounded parser fallback below.
        }
        if ((bytes == null || bytes.isEmpty) && session?.isActive == true) {
          final raw = await widget.controller.readEntryBytes(entry, maxBytes: 32 * 1024 * 1024);
          if (session?.isActive != true) return;
          bytes = _extractEmbeddedAudioArtwork(raw, entry.extension);
        }
      }
      if (!mounted ||
          session?.isActive != true ||
          !identical(session, _pageSession) ||
          requestToken != _artworkRequestToken ||
          widget.entry.id != entry.id) {
        return;
      }
      if (bytes != null && bytes.isNotEmpty && bytes.length <= 16 * 1024 * 1024) {
        widget.controller.cacheGeneratedPreview(entry, bytes, null);
        setState(() => _embeddedArtwork = bytes);
      }
    } catch (_) {
      // Missing/corrupt embedded cover art is a normal media condition. Keep
      // the animated fallback rather than failing the player surface.
    } finally {
      if (mounted &&
          session?.isActive == true &&
          identical(session, _pageSession) &&
          requestToken == _artworkRequestToken &&
          widget.entry.id == entry.id) {
        setState(() => _artworkLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_pageSession?.isActive != true) {
      return Center(
        child: Icon(
          Icons.graphic_eq_rounded,
          size: 76,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    // Embedded album artwork is authoritative for audio. Existing gallery
    // thumbnails remain a fallback when a file has no embedded picture.
    final artwork = _embeddedArtwork ??
        widget.entry.previewBytes ?? widget.entry.thumbnailBytes;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final availableHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        final availableArtworkHeight =
            (availableHeight - 160.0).clamp(80.0, 820.0).toDouble();
        final artSize = math.min(availableWidth * 0.90, availableArtworkHeight);
        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    width: artSize,
                    height: artSize,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [c.accent.withValues(alpha: 0.34), scheme.tertiary.withValues(alpha: 0.22), scheme.surfaceContainerHighest],
                      ),
                      border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.48)),
                      boxShadow: [BoxShadow(color: c.accent.withValues(alpha: widget.playing ? 0.28 : 0.12), blurRadius: widget.playing ? 42 : 24, spreadRadius: widget.playing ? 2 : 0)],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(30),
                      child: artwork != null
                          ? Image.memory(artwork, fit: BoxFit.cover, errorBuilder: (_, _, _) => _audioFallbackArtwork(context, c))
                          : _audioFallbackArtwork(context, c),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(widget.entry.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w800)),
                  if (widget.entry.artist.trim().isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(widget.entry.artist, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 20),
                  _AudioWaveform(accent: c.accent, active: widget.playing),
                  if (_artworkLoading) ...[
                    const SizedBox(height: 5),
                    Text(c.t('در حال بررسی کاور فایل…', 'Checking embedded artwork…'), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _audioFallbackArtwork(BuildContext context, AppController c) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c.accent.withValues(alpha: 0.56), Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.28), const Color(0xFF111525)],
            ),
          ),
        ),
        Center(
          child: Container(
            width: 142,
            height: 142,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.075),
              border: Border.all(color: Colors.white.withValues(alpha: 0.24), width: 1.2),
              boxShadow: [BoxShadow(color: c.accent.withValues(alpha: 0.30), blurRadius: 36, spreadRadius: 4)],
            ),
            child: const Icon(Icons.graphic_eq_rounded, size: 94, color: Colors.white),
          ),
        ),
        PositionedDirectional(
          top: 16,
          end: 16,
          child: Icon(Icons.music_note_rounded, size: 26, color: Colors.white.withValues(alpha: 0.38)),
        ),
        PositionedDirectional(
          bottom: 16,
          start: 16,
          child: Icon(Icons.equalizer_rounded, size: 26, color: Colors.white.withValues(alpha: 0.38)),
        ),
      ],
    );
  }
}

class _AudioWaveform extends StatefulWidget {
  const _AudioWaveform({required this.accent, required this.active});
  final Color accent;
  final bool active;

  @override
  State<_AudioWaveform> createState() => _AudioWaveformState();
}

class _AudioWaveformState extends State<_AudioWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  );

  @override
  void initState() {
    super.initState();
  }

  @override
  void didUpdateWidget(covariant _AudioWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active || oldWidget.accent != widget.accent) {
      _syncAnimation();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  void _syncAnimation() {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (widget.active && !reduced) {
      if (!_phase.isAnimating) _phase.repeat();
    } else {
      _phase.stop();
      _phase.value = 0.18;
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = math.max(
      72.0,
      math.min(MediaQuery.sizeOf(context).width * 0.72, 360.0),
    ).toDouble();
    return SizedBox(
      width: width,
      height: 48,
      child: AnimatedBuilder(
        animation: _phase,
        builder: (context, _) => CustomPaint(
          painter: _AudioWaveformPainter(
            accent: widget.accent,
            phase: _phase.value,
            active: widget.active,
          ),
        ),
      ),
    );
  }
}

class _AudioWaveformPainter extends CustomPainter {
  const _AudioWaveformPainter({required this.accent, required this.phase, required this.active});
  final Color accent;
  final double phase;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 31;
    final gap = 2.0;
    final barWidth = math
        .max(1.0, (size.width - gap * (count - 1)) / count)
        .toDouble();
    final centerY = size.height / 2;
    final paint = Paint()..color = accent.withValues(alpha: active ? 0.94 : 0.58);
    for (var index = 0; index < count; index++) {
      final wave = (math.sin(phase * math.pi * 2 + index * 0.56) + 1) / 2;
      final envelope = math.sin((index + 1) / (count + 1) * math.pi).abs();
      final intensity = active ? (0.18 + wave * 0.82) : 0.28;
      final height = (5 + 35 * intensity * (0.35 + envelope * 0.65)).clamp(4.0, size.height).toDouble();
      final left = index * (barWidth + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, centerY - height / 2, barWidth, height),
          const Radius.circular(4),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AudioWaveformPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.phase != phase || oldDelegate.active != active;
}

Future<void> _showAboutQuickPanel(
  BuildContext context,
  AppController c, {
  required VoidCallback onOpenPage,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: GlassPanel(
          margin: const EdgeInsets.all(12),
          radius: 26,
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 88,
                height: 88,
                child: Image.asset(
                  _appLogoAssetPath,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Icon(Icons.perm_media_rounded, size: 60, color: c.accent),
                ),
              ),
              const SizedBox(height: 10),
              Text(appName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text('v$appVersion', textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.primary)),
              const SizedBox(height: 8),
              Text(c.creatorDisplayName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 16),
              Text(
                c.t(
                  'کتابخانهٔ یکپارچهٔ تصویر، ویدیو و صوت با آلبوم‌ها، شمارندهٔ رسانه، اسکن افزایشی پس‌زمینه، پخش‌کننده و ابزارهای ویرایش.',
                  'A unified image, video and audio library with album counts, incremental background indexing, a media player and editing tools.',
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  onOpenPage();
                },
                icon: const Icon(Icons.info_outline_rounded),
                label: Text(c.t('صفحهٔ کامل دربارهٔ برنامه', 'Open full About page')),
              ),
              TextButton(onPressed: () => Navigator.of(sheetContext).pop(), child: Text(c.t('بستن', 'Close'))),
            ],
          ),
        ),
      ),
    ),
  );
}

String _trackDisplayName(dynamic track, int index, AppController c) {
  final title = (track.title as String?)?.trim() ?? '';
  final language = (track.language as String?)?.trim() ?? '';
  final codec = (track.codec as String?)?.trim() ?? '';
  final id = (track.id as String?)?.trim() ?? '$index';
  final parts = <String>[
    if (title.isNotEmpty) title,
    if (language.isNotEmpty && language != title) language,
    if (codec.isNotEmpty) codec.toUpperCase(),
  ];
  if (parts.isEmpty) return '${c.t('ترک', 'Track')} $id';
  return parts.join(' · ');
}

Future<void> _showSubtitleTracks(BuildContext context, AppController c) async {
  final tracks = c.player.state.tracks.subtitle;
  if (tracks.isEmpty) {
    c.reportStatus(c.t('ترک زیرنویسی برای این رسانه گزارش نشده است.', 'No subtitle tracks were reported for this media.'));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (sheetContext) => GlassPanel(
      margin: const EdgeInsets.all(10),
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(c.t('انتخاب زیرنویس', 'Select subtitles'), style: const TextStyle(fontWeight: FontWeight.w800))),
            ListTile(leading: const Icon(Icons.subtitles_off_rounded), title: Text(c.t('خاموش', 'Off')), onTap: () async { try { await c.player.setSubtitleTrack(SubtitleTrack.no()); if (sheetContext.mounted) Navigator.pop(sheetContext); } catch (e) { c.reportError(e); } }),
            ListTile(leading: const Icon(Icons.auto_awesome_rounded), title: Text(c.t('خودکار', 'Auto')), onTap: () async { try { await c.player.setSubtitleTrack(SubtitleTrack.auto()); if (sheetContext.mounted) Navigator.pop(sheetContext); } catch (e) { c.reportError(e); } }),
            for (var i = 0; i < tracks.length; i++)
              ListTile(
                leading: Icon(c.player.state.track.subtitle == tracks[i] ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                title: Text(_trackDisplayName(tracks[i], i + 1, c)),
                subtitle: Text('ID ${tracks[i].id}${tracks[i].isDefault == true ? ' · ${c.t('پیش‌فرض', 'Default')}' : ''}'),
                onTap: () async { try { await c.player.setSubtitleTrack(tracks[i]); if (sheetContext.mounted) Navigator.pop(sheetContext); } catch (e) { c.reportError(e); } },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

Future<void> _showAudioTracks(BuildContext context, AppController c) async {
  final tracks = c.player.state.tracks.audio;
  if (tracks.isEmpty) {
    c.reportStatus(c.t('ترک صوتی جداگانه‌ای برای این رسانه گزارش نشده است.', 'No selectable audio tracks were reported for this media.'));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (sheetContext) => GlassPanel(
      margin: const EdgeInsets.all(10),
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(c.t('انتخاب ترک صوتی', 'Select audio track'), style: const TextStyle(fontWeight: FontWeight.w800))),
            ListTile(leading: const Icon(Icons.volume_off_rounded), title: Text(c.t('بی‌صدا', 'No audio')), onTap: () async { try { await c.player.setAudioTrack(AudioTrack.no()); if (sheetContext.mounted) Navigator.pop(sheetContext); } catch (e) { c.reportError(e); } }),
            ListTile(leading: const Icon(Icons.auto_awesome_rounded), title: Text(c.t('خودکار', 'Auto')), onTap: () async { try { await c.player.setAudioTrack(AudioTrack.auto()); if (sheetContext.mounted) Navigator.pop(sheetContext); } catch (e) { c.reportError(e); } }),
            for (var i = 0; i < tracks.length; i++)
              ListTile(
                leading: Icon(c.player.state.track.audio == tracks[i] ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                title: Text(_trackDisplayName(tracks[i], i + 1, c)),
                subtitle: Text('ID ${tracks[i].id}${tracks[i].isDefault == true ? ' · ${c.t('پیش‌فرض', 'Default')}' : ''}'),
                onTap: () async { try { await c.player.setAudioTrack(tracks[i]); if (sheetContext.mounted) Navigator.pop(sheetContext); } catch (e) { c.reportError(e); } },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

Future<void> _showAudioDevices(BuildContext context, AppController c) async {
  final devices = c.player.state.audioDevices;
  if (devices.isEmpty) {
    c.reportStatus(c.t('این پلتفرم فهرست خروجی صوتی قابل انتخاب ارائه نکرد.', 'This platform did not expose selectable audio output devices.'));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (sheetContext) => GlassPanel(
      margin: const EdgeInsets.all(10),
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(c.t('خروجی صدا', 'Audio output'), style: const TextStyle(fontWeight: FontWeight.w800))),
            for (final device in devices)
              ListTile(
                leading: Icon(c.player.state.audioDevice == device ? Icons.radio_button_checked_rounded : Icons.headphones_rounded),
                title: Text(device.description.isEmpty ? device.name : device.description),
                subtitle: Text(device.name),
                onTap: () async { try { await c.player.setAudioDevice(device); if (sheetContext.mounted) Navigator.pop(sheetContext); } catch (e) { c.reportError(e); } },
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _showMediaSettings(BuildContext context, AppController c) async {
  final kind = c.currentItem?.kind ?? MediaKind.unknown;
  if (kind == MediaKind.unknown) return;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheetState) => GlassPanel(
        margin: const EdgeInsets.all(10),
        radius: 24,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [Expanded(child: Text(c.t('تنظیمات و افکت‌های ${kind.label(true)}', '${kind.label(false)} settings & effects'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))), IconButton(onPressed: () => Navigator.of(sheetContext).pop(), icon: const Icon(Icons.close_rounded))]),
              if (kind == MediaKind.image || kind == MediaKind.video) ...[
                _SliderSetting(title: c.t('روشنایی', 'Brightness'), valueLabel: c.brightness.toStringAsFixed(2), value: c.brightness, min: -1, max: 1, onChanged: (v) { c.setBrightness(v); setSheetState(() {}); }),
                _SliderSetting(title: c.t('کنتراست', 'Contrast'), valueLabel: c.contrast.toStringAsFixed(2), value: c.contrast, min: -1, max: 1, onChanged: (v) { c.setContrast(v); setSheetState(() {}); }),
                _SliderSetting(title: c.t('اشباع رنگ', 'Saturation'), valueLabel: c.saturation.toStringAsFixed(2), value: c.saturation, min: -1, max: 1, onChanged: (v) { c.setSaturation(v); setSheetState(() {}); }),
                Align(alignment: AlignmentDirectional.centerEnd, child: TextButton.icon(onPressed: () { c.setBrightness(0); c.setContrast(0); c.setSaturation(0); setSheetState(() {}); }, icon: const Icon(Icons.restart_alt_rounded), label: Text(c.t('بازنشانی افکت‌ها', 'Reset effects')))),
              ],
              if (kind == MediaKind.video) ...[
                _SliderSetting(title: c.t('اندازهٔ زیرنویس', 'Subtitle size'), valueLabel: '${c.subtitleSize.round()} px', value: c.subtitleSize, min: 12, max: 52, onChanged: (v) { c.setSubtitleSize(v); setSheetState(() {}); }),
                _SliderSetting(title: c.t('شفافیت پس‌زمینهٔ زیرنویس', 'Subtitle background opacity'), valueLabel: '${(c.subtitleBackgroundOpacity * 100).round()}%', value: c.subtitleBackgroundOpacity, min: 0.1, max: 1, onChanged: (v) { c.setSubtitleBackgroundOpacity(v); setSheetState(() {}); }),
                Wrap(spacing: 8, children: [FilledButton.tonalIcon(onPressed: () => unawaited(c.loadExternalSubtitle()), icon: const Icon(Icons.subtitles_rounded), label: Text(c.t('زیرنویس خارجی', 'External subtitle'))), FilledButton.tonalIcon(onPressed: () => unawaited(c.captureVideoFrame()), icon: const Icon(Icons.photo_camera_rounded), label: Text(c.t('ثبت فریم', 'Capture frame')))]),
              ],
              if (kind == MediaKind.audio) ...[
                _SliderSetting(title: c.t('سرعت پخش', 'Playback speed'), valueLabel: '${c.speed.toStringAsFixed(2)}×', value: c.speed, min: 0.25, max: 4.0, onChanged: (v) { unawaited(c.setSpeed(v)); setSheetState(() {}); }),
                Text(c.t('تغییر زیر و بمی مستقل در موتور مشترک صوت/ویدیو غیرفعال است تا کنترل سرعت واقعی و همگام‌سازی تصویر و صدا حفظ شود.', 'Independent pitch shifting is disabled in the shared audio/video engine to preserve true playback-rate control and audio/video synchronization.'), style: Theme.of(context).textTheme.bodySmall),
                FilledButton.tonalIcon(onPressed: () => unawaited(c.loadExternalAudioTrack()), icon: const Icon(Icons.library_music_rounded), label: Text(c.t('ترک صوتی خارجی', 'External audio track'))),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final features = <(IconData, String, String)>[
          (Icons.photo_library_rounded, 'گالری پوشه‌محور و کتابخانهٔ رسانه', 'Folder gallery and unified media library'),
          (Icons.movie_rounded, 'پخش ویدیوی چندترکه و کنترل شناور', 'Multi-track video playback and floating controls'),
          (Icons.graphic_eq_rounded, 'پخش و پردازش صوت', 'Audio playback and processing'),
          (Icons.notifications_active_outlined, 'نشست رسانه و کنترل پخش در سطوح پشتیبانی‌شده', 'System/browser media-session controls where supported'),
          (Icons.auto_fix_high_rounded, 'ویرایش پیشرفتهٔ تصویر', 'Advanced image editing'),
          (Icons.folder_special_rounded, 'اسکن پوشه‌ها و دسته‌بندی رسانه', 'Folder scanning and media organization'),
          (FluentIcons.scan_24_regular, 'کشف افزایشی و پایدار رسانه', 'Persistent incremental media discovery'),
          (Icons.history_toggle_off_rounded, 'گزارش پایدار آخرین بررسی کتابخانه', 'Persistent last-library-check summary'),
          (FluentIcons.album_24_regular, 'شمارندهٔ رسانه در آلبوم و گروه', 'Media counts in album and group cards'),
          (FluentIcons.image_arrow_forward_24_regular, 'پیمایش تصویر با کنترل‌های یکپارچه', 'Image navigation with unified player controls'),
          (Icons.dashboard_customize_rounded, 'نمای فهرست، شبکه، کاشی و موزاییکی', 'List, grid, tiles and masonry layouts'),
          (Icons.translate_rounded, 'فارسی RTL و انگلیسی LTR با انتخاب سریع', 'Persian RTL and English LTR with quick switching'),
          (FluentIcons.settings_24_regular, 'تنظیم حالت نمایش و شخصی‌سازی ظاهر', 'Appearance mode and visual customization'),
          (Icons.palette_outlined, 'مجموعه‌ای از پالت‌های رنگی قابل‌انتخاب', 'Selectable accent palettes'),
          (Icons.text_fields_rounded, 'اندازهٔ متن و آیکون‌ها با حفظ مقیاس دسترس‌پذیری سیستم', 'Adjustable app typography and icon scaling while preserving system accessibility scaling'),
          (Icons.dashboard_customize_rounded, 'فضای چندپنجره‌ای تصویر، ویدیو و صوت با تمرکز و سطح صدای مستقل', 'In-app image/video/audio workspace with independent volume and audio focus'),
          (Icons.keyboard_rounded, 'میانبرهای صفحه‌کلید، زوم دو‌انگشتی و جابه‌جایی با لمس و ماوس', 'Keyboard shortcuts, two-finger pinch and touch/mouse media panning'),
          (Icons.lock_outline_rounded, 'حفاظت از اعتبارنامه با PBKDF2 نمک‌دار و ذخیره‌سازی امن سیستم‌عامل؛ فایل اصلی رسانه‌ها رمزگذاری نمی‌شود', 'Salted PBKDF2 credential verification and platform secure storage; original media files are not encrypted'),
        ];
        final technologies = <(IconData, String, String, String)>[
          (Icons.flutter_dash_rounded, 'Flutter / Dart', 'رابط کاربری چندسکویی', 'Cross-platform application UI'),
          (Icons.play_circle_outline_rounded, 'media_kit / libmpv', 'موتور پخش بومی در پلتفرم‌های پشتیبانی‌شده', 'Native playback engine on supported platforms'),
          (Icons.image_rounded, 'ProImageEditor', 'ویرایش تصویر · BSD-3-Clause', 'Image editing · BSD-3-Clause'),
          (Icons.movie_filter_outlined, 'FFmpegKit Full · FFmpeg 8.1.3', 'پردازش و تبدیل بومی · بستهٔ غیر-GPL با مجوز کتابخانهٔ LGPL-3.0', 'Native media processing · non-GPL build; plugin library LGPL-3.0'),
          (Icons.storage_rounded, 'Hive CE / SharedPreferences', 'ذخیره‌سازی کتابخانه و تنظیمات', 'Library and settings persistence'),
          (Icons.notifications_active_outlined, 'flutter_media_session', 'Native media controls / Browser Media Session API', 'کنترل‌های رسانهٔ سیستم‌عامل و API رسانهٔ مرورگر'),
        ];

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const pageHorizontalInset = 18.0;
                final contentWidth = math.max(
                  0.0,
                  constraints.maxWidth - pageHorizontalInset * 2,
                ).toDouble();
                final twoColumns = contentWidth >= 760;
                const gap = 14.0;
                // Wrap uses fractional logical pixels. Keep a small safety
                // inset so the two cards never fall onto separate rows because
                // of rounding or platform text-scale differences.
                final cardWidth = twoColumns
                    ? (contentWidth - gap - 12) / 2
                    : contentWidth - 4;
                // The feature panel has its own 18 px padding on both sides.
                final featureInnerWidth = math.max(0.0, contentWidth - 36 - 12).toDouble();
                final featureColumns = contentWidth >= 820 ? 2 : 1;
                final featureWidth = (featureInnerWidth - (featureColumns - 1) * 10) /
                    featureColumns;

                Widget centerText(String text, TextStyle? style) => SizedBox(
                  width: double.infinity,
                  child: Text(text, textAlign: TextAlign.center, style: style),
                );

                return ListView(
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 18, 18, 32),
                  children: [
                    GlassPanel(
                      radius: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            width: 132,
                            height: 132,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(34),
                              gradient: RadialGradient(
                                colors: [
                                  c.accent.withValues(alpha: 0.22),
                                  scheme.tertiary.withValues(alpha: 0.09),
                                  scheme.surface.withValues(alpha: 0.04),
                                ],
                              ),
                              border: Border.all(
                                color: c.accent.withValues(alpha: 0.28),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: c.accent.withValues(alpha: 0.16),
                                  blurRadius: 34,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Image.asset(
                              _appLogoAssetPath,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => Icon(
                                Icons.perm_media_rounded,
                                size: 72,
                                color: c.accent,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          centerText(appName, theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                          const SizedBox(height: 6),
                          centerText(
                            c.t('گالری هوشمند و پخش‌کنندهٔ چندرسانه‌ای', 'Intelligent media gallery and media player'),
                            theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Chip(avatar: const Icon(Icons.verified_rounded, size: 17), label: Text('v$appVersion')),
                              const Chip(avatar: Icon(Icons.code_rounded, size: 17), label: Text('Flutter / Dart')),
                              const Chip(avatar: Icon(Icons.balance_rounded, size: 17), label: Text('MIT')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        SizedBox(
                          width: cardWidth,
                          child: GlassPanel(
                            radius: 22,
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Icon(Icons.person_outline_rounded, size: 30, color: scheme.primary),
                                const SizedBox(height: 8),
                                centerText(c.t('دربارهٔ سازنده', 'Creator'), theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                                const SizedBox(height: 8),
                                centerText(c.t('طراح و توسعه‌دهنده', 'Designer & developer'), theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                                const SizedBox(height: 4),
                                SizedBox(width: double.infinity, child: SelectableText(c.creatorDisplayName, textAlign: TextAlign.center, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
                                const SizedBox(height: 12),
                                centerText(c.t('زبان برنامه', 'Application languages'), theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                                const SizedBox(height: 4),
                                centerText(c.t('فارسی با راست‌چین کامل و انگلیسی با چپ‌چین کامل', 'Persian with full RTL and English with full LTR layout'), theme.textTheme.bodyMedium),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(
                          width: cardWidth,
                          child: GlassPanel(
                            radius: 22,
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Icon(Icons.integration_instructions_outlined, size: 30, color: scheme.primary),
                                const SizedBox(height: 8),
                                centerText(c.t('فناوری و مجوزها', 'Technology & licenses'), theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                                const SizedBox(height: 14),
                                LayoutBuilder(
                                  builder: (context, techConstraints) {
                                    final techColumns = techConstraints.maxWidth >= 360 ? 2 : 1;
                                    final techGap = 9.0;
                                    final techWidth = math.max(
                                      0.0,
                                      techConstraints.maxWidth - techGap * (techColumns - 1) - 6,
                                    ) / techColumns;
                                    return Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: techGap,
                                      runSpacing: techGap,
                                      children: [
                                        for (final item in technologies)
                                          SizedBox(
                                            width: techWidth,
                                            child: Container(
                                              constraints: const BoxConstraints(minHeight: 112),
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 12,
                                              ),
                                              decoration: BoxDecoration(
                                                color: scheme.surfaceContainerHighest
                                                    .withValues(alpha: 0.44),
                                                borderRadius: BorderRadius.circular(15),
                                                border: Border.all(
                                                  color: scheme.outlineVariant
                                                      .withValues(alpha: 0.52),
                                                ),
                                              ),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                crossAxisAlignment: CrossAxisAlignment.center,
                                                children: [
                                                  Icon(item.$1, size: 22, color: c.accent),
                                                  const SizedBox(height: 6),
                                                  centerText(
                                                    item.$2,
                                                    theme.textTheme.bodyMedium?.copyWith(
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  centerText(
                                                    c.isPersian ? item.$3 : item.$4,
                                                    theme.textTheme.bodySmall?.copyWith(
                                                      color: scheme.onSurfaceVariant,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                                centerText(c.t('مجوز سورس برنامه: MIT', 'Application source license: MIT'), theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 3),
                                centerText('LICENSE · THIRD_PARTY_NOTICES.md', theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    GlassPanel(
                      radius: 22,
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(Icons.auto_awesome_rounded, size: 30, color: scheme.primary),
                          const SizedBox(height: 8),
                          centerText(c.t('قابلیت‌های اصلی', 'Core capabilities'), theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 14),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final feature in features)
                                SizedBox(
                                  width: featureWidth,
                                  child: Container(
                                    constraints: const BoxConstraints(minHeight: 106),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                                    decoration: BoxDecoration(
                                      color: scheme.surfaceContainerHighest.withValues(alpha: 0.46),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.42)),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        CircleAvatar(backgroundColor: c.accent.withValues(alpha: 0.12), child: Icon(feature.$1, color: c.accent)),
                                        const SizedBox(height: 8),
                                        centerText(c.isPersian ? feature.$2 : feature.$3, theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    GlassPanel(
                      radius: 20,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          centerText(c.t('مخزن پروژه', 'Project repository'), theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 7),
                          Semantics(
                            link: true,
                            label: c.t('بازکردن مخزن پروژه در GitHub', 'Open project repository on GitHub'),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () async {
                                final uri = Uri.parse(
                                  'https://github.com/AmitarSAME122/Amitar-Gallery-Player',
                                );
                                try {
                                  final opened = await launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                  if (!opened && context.mounted) {
                                    c.reportStatus(c.t(
                                      'بازکردن پیوند ممکن نشد؛ نشانی مخزن را کپی کنید.',
                                      'Could not open the repository link; copy the address instead.',
                                    ));
                                  }
                                } catch (error) {
                                  if (context.mounted) c.reportError(error);
                                }
                              },
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 2),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: scheme.primary.withValues(alpha: 0.22),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.open_in_new_rounded, size: 17, color: scheme.primary),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        'github.com/AmitarSAME122/Amitar-Gallery-Player',
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          fontSize: 9.5,
                                          height: 1.12,
                                          color: scheme.primary,
                                          fontWeight: FontWeight.w700,
                                          decoration: TextDecoration.underline,
                                          decorationColor: scheme.primary.withValues(alpha: 0.55),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          centerText('$appName · $appCreator', theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class TrashPage extends StatelessWidget {
  const TrashPage({super.key, required this.controller});

  final AppController controller;

  Future<void> _confirmClear(BuildContext context) async {
    final c = controller;
    if (c.trash.isEmpty || c.isBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(c.t('پاک‌سازی سطل زباله؟', 'Clear trash?')),
        content: Text(c.t(
          'فایل‌هایی که به سطل داخلی برنامه منتقل شده‌اند برای همیشه حذف می‌شوند. ارجاع‌های معمولی فقط از سطل برنامه پاک می‌شوند و موارد سطل Android که سیستم هنوز نگه داشته است حفظ می‌شوند.',
          'Files physically moved into the app trash will be permanently deleted. Ordinary references are removed only from app trash, and Android system-trash items that the OS retains are preserved.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(c.t('انصراف', 'Cancel')),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(c.t('پاک‌سازی', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed == true) await c.clearTrashRecords();
  }

  Future<void> _confirmDelete(BuildContext context, MediaEntry entry) async {
    final c = controller;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(c.t('حذف دائمی؟', 'Delete permanently?')),
        content: Text(c.t(
          entry.trashedOriginalSource != null
              ? 'این فایل از فضای داخلی سطل برنامه به‌صورت فیزیکی حذف خواهد شد و قابل بازیابی نیست.'
              : 'این ارجاع از سطل برنامه حذف می‌شود. فایل اصلی در محل اصلی خود تغییر نمی‌کند، مگر اینکه سیستم‌عامل آن را در سطل سیستمی نگه داشته باشد.',
          entry.trashedOriginalSource != null
              ? 'This file will be physically deleted from the app trash and cannot be restored.'
              : 'This reference will be removed from app trash. The original file is not changed unless the operating system still manages it in system trash.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(c.t('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: Text(c.t('حذف دائمی', 'Delete permanently')),
          ),
        ],
      ),
    );
    if (confirmed == true) await c.permanentlyDeleteTrashEntry(entry.id);
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final entries = c.trash;
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      c.t('سطل زباله', 'Trash'),
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Text('${entries.length}'),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: c.t('پاک‌سازی سطل', 'Clear trash'),
                    onPressed: entries.isEmpty || c.isBusy ? null : () => unawaited(_confirmClear(context)),
                    icon: const Icon(Icons.delete_sweep_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: entries.isEmpty
                    ? _EmptyState(
                        icon: Icons.delete_outline_rounded,
                        title: c.t('سطل زباله خالی است', 'Trash is empty'),
                        subtitle: c.t('مواردی که از کتابخانه کنار می‌گذارید، در صورت پشتیبانی در این بخش قابل بازیابی هستند.', 'Items removed from the library appear here when the platform supports recovery.'),
                      )
                    : ListView.separated(
                        itemCount: entries.length,
                        padding: const EdgeInsets.only(bottom: 24),
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final origin = entry.inSystemTrash
                              ? c.t('سطل رسانهٔ Android', 'Android system trash')
                              : entry.trashedOriginalSource != null
                                  ? c.t('انتقال فیزیکی به سطل برنامه', 'Moved into app trash')
                                  : c.t('ارجاع کتابخانه', 'Library reference');
                          return GlassPanel(
                            radius: 18,
                            padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 8, 8),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    width: 58,
                                    height: 58,
                                    child: _Thumbnail(entry: entry, controller: c, fit: BoxFit.cover),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 4),
                                      Text('${entry.kind.label(c.isPersian)} · ${entry.album} · ${_formatBytes(entry.sizeBytes)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                      const SizedBox(height: 3),
                                      Text(origin, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: c.t('بازیابی', 'Restore'),
                                  onPressed: c.isBusy ? null : () => unawaited(c.restoreFromTrash(entry.id)),
                                  icon: const Icon(Icons.restore_rounded),
                                ),
                                PopupMenuButton<String>(
                                  tooltip: c.t('عملیات بیشتر', 'More actions'),
                                  onSelected: (value) {
                                    if (value == 'restore') unawaited(c.restoreFromTrash(entry.id));
                                    if (value == 'delete') unawaited(_confirmDelete(context, entry));
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(value: 'restore', child: Text(c.t('بازیابی', 'Restore'))),
                                    PopupMenuItem(value: 'delete', child: Text(c.t('حذف دائمی', 'Delete permanently'))),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    required this.onAboutSelected,
  });
  final AppController controller;
  final VoidCallback onAboutSelected;
  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 18, 28),
      children: [
        GlassPanel(
          radius: 24,
          padding: const EdgeInsetsDirectional.fromSTEB(18, 17, 18, 17),
          child: Row(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(19),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      c.accent,
                      Theme.of(context).colorScheme.tertiary,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: c.accent.withValues(alpha: 0.24),
                      blurRadius: 20,
                      offset: const Offset(0, 7),
                    ),
                  ],
                ),
                child: const Icon(Icons.tune_rounded, color: Colors.white, size: 29),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.t('تنظیمات', 'Settings'),
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      c.t(
                        'ظاهر، کتابخانه و تجربهٔ پخش را یکپارچه مدیریت کنید.',
                        'Personalize appearance, library behavior and playback.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _SettingsStatusChip(
                          icon: Icons.translate_rounded,
                          label: c.locale.languageCode == 'fa' ? 'فارسی' : 'English',
                        ),
                        _SettingsStatusChip(
                          icon: c.themeMode == ThemeMode.dark
                              ? Icons.dark_mode_rounded
                              : c.themeMode == ThemeMode.light
                                  ? Icons.light_mode_rounded
                                  : Icons.brightness_auto_rounded,
                          label: c.themeMode == ThemeMode.dark
                              ? c.t('تاریک', 'Dark')
                              : c.themeMode == ThemeMode.light
                                  ? c.t('روشن', 'Light')
                                  : c.t('سیستم', 'System'),
                        ),
                        _SettingsStatusChip(
                          icon: c.albumViewMode.icon,
                          label: c.albumViewMode.label(c.isPersian),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SettingsSection(
          title: c.t('ظاهر و تجربهٔ کاربری', 'Appearance & experience'),
          icon: Icons.palette_outlined,
          children: [
            _SettingRow(
              title: c.t('زبان برنامه', 'Application language'),
              subtitle: c.t(
                'فارسی زبان پیش‌فرض است.',
                'Persian is the default language.',
              ),
              trailing: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'fa', label: Text('فارسی')),
                  ButtonSegment(value: 'en', label: Text('English')),
                ],
                selected: {c.locale.languageCode},
                onSelectionChanged: (value) => c.setLocale(
                  value.first == 'en'
                      ? const Locale('en', 'US')
                      : const Locale('fa', 'IR'),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.t('حالت نمایش', 'Theme mode'),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    c.t('تغییر نرم بین روشن، تاریک و پوستهٔ سیستم', 'Animated switch between light, dark and system appearance'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 9),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: const Icon(Icons.brightness_auto_rounded),
                          label: Text(c.t('سیستم', 'System')),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: const Icon(Icons.light_mode_rounded),
                          label: Text(c.t('روشن', 'Light')),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: const Icon(Icons.dark_mode_rounded),
                          label: Text(c.t('تاریک', 'Dark')),
                        ),
                      ],
                      selected: {c.themeMode},
                      onSelectionChanged: (value) => c.setThemeMode(value.first),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.t('جنس سطح', 'Surface material'),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    c.t('ظاهر شیشه‌ای پنل‌ها و کارت‌ها را انتخاب کنید.', 'Choose the glass treatment used by panels and cards.'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final item in <(SurfaceMaterial, String, IconData)>[
                        (SurfaceMaterial.auto, c.t('خودکار', 'Auto'), Icons.auto_awesome_rounded),
                        (SurfaceMaterial.micaAlt, 'Mica Alt', Icons.layers_rounded),
                        (SurfaceMaterial.acrylic, 'Acrylic', Icons.blur_on_rounded),
                        (SurfaceMaterial.aeroGlass, 'Aero Glass', Icons.water_drop_outlined),
                      ])
                        ChoiceChip(
                          selected: c.surfaceMaterial == item.$1,
                          showCheckmark: false,
                          avatar: Icon(item.$3, size: 17),
                          label: Text(item.$2),
                          onSelected: (_) => c.setSurfaceMaterial(item.$1),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            GlassPanel(
              padding: const EdgeInsets.all(13),
              radius: 18,
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(
                        colors: [c.accent, Theme.of(context).colorScheme.tertiary],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: c.accent.withValues(alpha: 0.24),
                          blurRadius: 16,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.blur_on_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          switch (c.surfaceMaterial) {
                            SurfaceMaterial.auto => c.t('تنظیم خودکار سطح', 'Automatic surface'),
                            SurfaceMaterial.micaAlt => c.t('میکا آلترناتیو · Mica Alt', 'Mica Alt'),
                            SurfaceMaterial.acrylic => c.t('آکریلیک · Acrylic', 'Acrylic'),
                            SurfaceMaterial.aeroGlass => c.t('شیشهٔ آئرو · Aero Glass', 'Aero Glass'),
                          },
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          switch (c.surfaceMaterial) {
                            SurfaceMaterial.auto => c.t('در موبایل آکریلیک و در نمایشگرهای عریض میکا انتخاب می‌شود.', 'Acrylic on compact layouts; Mica Alt on wide layouts.'),
                            SurfaceMaterial.micaAlt => c.t('سطح آرام‌تر با تیرگی بیشتر و محوشدگی ملایم.', 'A calmer, more opaque surface with subtle blur.'),
                            SurfaceMaterial.acrylic => c.t('شفافیت بیشتر و عبور رنگ پس‌زمینه از پنل.', 'Higher translucency with more background color bleed.'),
                            SurfaceMaterial.aeroGlass => c.t('درخشش لبه و بازتاب روشن‌تر با عمق بیشتر.', 'Brighter glass rim and deeper translucent depth.'),
                          },
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                c.t('پالت گرادیانی', 'Gradient palette'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: AccentPalette.values.map((palette) {
                final color = palette.color;
                return Tooltip(
                  message: palette.label(c.isPersian),
                  child: InkWell(
                    onTap: () => c.setPalette(palette),
                    borderRadius: BorderRadius.circular(30),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [color, color.withValues(alpha: 0.45)],
                        ),
                        border: Border.all(
                          color: c.palette == palette
                              ? Theme.of(context).colorScheme.onSurface
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: c.palette == palette
                          ? const Icon(Icons.check_rounded, color: Colors.white)
                          : null,
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            _SliderSetting(
              title: c.t('اندازهٔ متن برنامه', 'Application text size'),
              valueLabel: '${(c.fontScale * 100).round()}%',
              value: c.fontScale,
              min: _platformMinFontScale(),
              max: _platformMaxFontScale(),
              onChanged: c.setFontScale,
            ),
            Text(
              c.t('مقیاس متناسب با پلتفرم اعمال می‌شود و بزرگ‌نمایی دسترس‌پذیری سیستم نیز حفظ می‌شود.', 'The scale is tuned for this platform and preserves the operating system accessibility text scaling.'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        _SettingsSection(
          title: c.t('پخش و کنترل', 'Playback & control'),
          icon: Icons.graphic_eq_rounded,
          children: [
            _SettingRow(
              title: c.t('ناوبری کوچک و محوشونده در صفحهٔ پخش', 'Compact auto-hide navigation on Player'),
              subtitle: c.t(
                'فقط در صفحهٔ پخش، نوار پایین موبایل یا سایدبار دسکتاپ/وب کوچک و پس از چند ثانیه بی‌تعامل محو می‌شود؛ با لمس یا حرکت نشانگر دوباره ظاهر می‌شود. سایر صفحات تغییر نمی‌کنند.',
                'Only on the Player page, the mobile bottom bar or desktop/Web sidebar becomes compact and fades after inactivity; touch or pointer movement reveals it. Other pages are unchanged.',
              ),
              trailing: _SettingsStatusChip(
                icon: Icons.visibility_off_rounded,
                label: c.t('فعال', 'On'),
              ),
            ),
            _SliderSetting(
              title: c.t('صدای پیش‌فرض', 'Default volume'),
              valueLabel: '${(c.volume * 100).round()}%',
              value: c.volume,
              min: 0,
              max: 1,
              onChanged: c.setVolume,
            ),
            _SettingRow(
              title: c.t('کنترل رسانه در اعلان و مرکز کنترل سیستم', 'System media controls'),
              subtitle: c.t(
                'نمایش عنوان رسانه و کنترل پخش/مکث/جلو/عقب در سطحی که Android، iOS، دسکتاپ یا مرورگر پشتیبانی می‌کند. مجوز اعلان فقط هنگام شروع پخش درخواست می‌شود.',
                'Publish media metadata and play/pause/seek controls to the OS or browser media surface. Notification permission is requested only when playback starts.',
              ),
              trailing: Switch.adaptive(
                value: c.mediaSessionEnabled,
                onChanged: c.setMediaSessionEnabled,
              ),
            ),
            _SliderSetting(
              title: c.t('گام جابه‌جایی', 'Seek interval'),
              valueLabel: '${c.seekStep.round()}s',
              value: c.seekStep,
              min: 3,
              max: 90,
              onChanged: c.setSeekStep,
            ),
            _SettingRow(
              title: c.t('حالت نمایش گالری', 'Gallery layout'),
              subtitle: c.t('فهرست، شبکه، کاشی یا نمایش موزاییکی', 'List, grid, tiles or masonry'),
              trailing: _CollectionViewPicker(
                value: c.mediaViewMode,
                controller: c,
                onSelected: c.setMediaViewMode,
              ),
            ),
            _SettingRow(
              title: c.t('حالت نمایش آلبوم‌ها', 'Album layout'),
              subtitle: c.t('چیدمان فهرست، شبکه‌ای، کاشی یا موزاییکی', 'List, grid, tiles or masonry layouts'),
              trailing: _CollectionViewPicker(
                value: c.albumViewMode,
                controller: c,
                onSelected: c.setAlbumViewMode,
              ),
            ),
            _SettingRow(
              title: c.t('موارد مخفی', 'Hidden items'),
              subtitle: c.t(
                'برای نمایش یا بازیابی، احراز هویت گاوصندوق لازم است.',
                'Authentication is required before viewing or restoring hidden items.',
              ),
              trailing: FilledButton.tonalIcon(
                onPressed: () => unawaited(_openHiddenVault(context, c)),
                icon: Icon(c.showHidden ? Icons.visibility_off_rounded : Icons.lock_open_rounded),
                label: Text(c.showHidden ? c.t('بستن گاوصندوق', 'Lock vault') : c.t('بازکردن', 'Unlock')),
              ),
            ),
          ],
        ),
        _SettingsSection(
          title: c.t('تصویر و زیرنویس', 'Video & subtitles'),
          icon: Icons.subtitles_outlined,
          children: [
            _SliderSetting(
              title: c.t('اندازهٔ زیرنویس', 'Subtitle size'),
              valueLabel: '${c.subtitleSize.round()} px',
              value: c.subtitleSize,
              min: 12,
              max: 52,
              onChanged: c.setSubtitleSize,
            ),
            _SliderSetting(
              title: c.t(
                'شفافیت پس‌زمینهٔ زیرنویس',
                'Subtitle background opacity',
              ),
              valueLabel: '${(c.subtitleBackgroundOpacity * 100).round()}%',
              value: c.subtitleBackgroundOpacity,
              min: 0.1,
              max: 1,
              onChanged: c.setSubtitleBackgroundOpacity,
            ),
            _SettingRow(
              title: c.t('رنگ متن زیرنویس', 'Subtitle text color'),
              subtitle: c.t(
                'رنگ قابل‌خواندن روی پس‌زمینهٔ ویدیو',
                'Text color over the video background',
              ),
              trailing: DropdownButton<int>(
                value: c.subtitleColorValue,
                onChanged: (value) {
                  if (value != null) c.setSubtitleColorValue(value);
                },
                items: [
                  DropdownMenuItem(
                    value: 0xFFFFFFFF,
                    child: Text(c.t('سفید', 'White')),
                  ),
                  DropdownMenuItem(
                    value: 0xFFFFF176,
                    child: Text(c.t('زرد', 'Yellow')),
                  ),
                  DropdownMenuItem(
                    value: 0xFF80DEEA,
                    child: Text(c.t('فیروزه‌ای', 'Cyan')),
                  ),
                ],
              ),
            ),
            _SliderSetting(
              title: c.t('روشنایی', 'Brightness'),
              valueLabel: c.brightness.toStringAsFixed(2),
              value: c.brightness,
              min: -1,
              max: 1,
              onChanged: c.setBrightness,
            ),
            _SliderSetting(
              title: c.t('کنتراست', 'Contrast'),
              valueLabel: c.contrast.toStringAsFixed(2),
              value: c.contrast,
              min: -1,
              max: 1,
              onChanged: c.setContrast,
            ),
            _SliderSetting(
              title: c.t('اشباع رنگ', 'Saturation'),
              valueLabel: c.saturation.toStringAsFixed(2),
              value: c.saturation,
              min: -1,
              max: 1,
              onChanged: c.setSaturation,
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: c.loadExternalSubtitle,
                icon: const Icon(Icons.subtitles_rounded),
                label: Text(
                  c.t('بارگذاری زیرنویس خارجی', 'Load external subtitle'),
                ),
              ),
            ),
          ],
        ),
        _SettingsSection(
          title: c.t('کتابخانه و اسکن خودکار', 'Library & automatic scanning'),
          icon: Icons.folder_special_rounded,
          children: [
            _SettingRow(
              title: c.t('اسکن خودکار هنگام اجرا', 'Scan automatically on startup'),
              subtitle: c.t(
                'کتابخانهٔ ذخیره‌شده فوراً بازیابی می‌شود؛ اگر fingerprint تغییر نکرده باشد اسکن صفحه‌ای دستگاه رد می‌شود. در غیر این صورت فقط موارد جدید یا تغییرکرده بررسی می‌شوند.',
                'The saved library is restored first. Unchanged device-library fingerprints skip paging; only new or changed items are reconciled.',
              ),
              trailing: Switch.adaptive(
                value: c.autoScanOnStartup,
                onChanged: (value) => unawaited(c.setAutoScanOnStartup(value)),
              ),
            ),
            if (c.supportsSystemMediaLibrary)
              Text(
                c.t(
                  'در Android و Apple، برنامه فقط به کتابخانهٔ رسانه‌ای دسترسی دارد که سیستم‌عامل اجازه دهد؛ دسترسی محدود iOS/Android نیز رعایت می‌شود.',
                  'On Android and Apple platforms, the app scans only the media library granted by the OS; limited Photos/Media access is respected.',
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            if (c.supportsFolderScanning) ...[
              Text(
                c.t(
                  'پوشه‌ها و درایوهای مجاز (${c.scanRoots.length})',
                  'Authorized folders and drives (${c.scanRoots.length})',
                ),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (c.scanRoots.isEmpty)
                Text(
                  c.t(
                    'هنوز مسیری ذخیره نشده است. از دکمهٔ پوشه در گالری، پوشه یا ریشهٔ درایوی مانند C:\\ یا D:\\ را یک‌بار انتخاب کنید.',
                    'No folder is saved yet. Use the folder button in Gallery to select a directory or a drive root such as C:\\ or D:\\ once.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              if (c.scanRoots.isNotEmpty)
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: c.scanRoots
                      .map(
                        (root) => InputChip(
                          avatar: const Icon(Icons.folder_rounded, size: 17),
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 260),
                            child: Text(
                              root,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          onDeleted: () => unawaited(c.removeScanRoot(root)),
                        ),
                      )
                      .toList(growable: false),
                ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: c.isBusy
                          ? null
                          : () => unawaited(c.scanChosenFolder()),
                      icon: const Icon(Icons.add_rounded),
                      label: Text(c.t('افزودن مسیر', 'Add folder/drive')),
                    ),
                    TextButton.icon(
                      onPressed: c.isBusy || c.scanRoots.isEmpty
                          ? null
                          : () => unawaited(c.rescanSavedFolders()),
                      icon: const Icon(Icons.sync_rounded),
                      label: Text(c.t('اسکن دوباره', 'Rescan')),
                    ),
                  ],
                ),
              ),
            ],
            Text(
              c.t(
                'رکوردهای قبلی دوباره وارد نمی‌شوند. هنگام اجرای برنامه، watcher تغییرات را دریافت می‌کند؛ در شروع بعدی فقط مسیر، اندازه و زمان تغییر برای کشف تغییرات زمان بسته‌بودن برنامه تطبیق داده می‌شود. فایل بدون تغییر دوباره خوانده یا thumbnail آن بازسازی نمی‌شود.',
                'Existing records are not imported again. While the app is open, folder watchers receive changes; on the next launch, path, size and modification time are reconciled to detect changes made while closed. Unchanged bytes and thumbnails are not re-read or rebuilt.',
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        _SettingsSection(
          title: c.t('امنیت و قفل برنامه', 'Security & app lock'),
          icon: Icons.shield_outlined,
          children: [
            _SettingRow(
              title: c.t('قفل هنگام ورود', 'Lock on app launch'),
              subtitle: c.appLockConfigured
                  ? c.t('فعال · ${AppLockService.methodLabel(c.appLockMethod, persian: true)}', 'Enabled · ${AppLockService.methodLabel(c.appLockMethod)}')
                  : c.t('غیرفعال · رمز، PIN یا الگو تعیین کنید.', 'Disabled · Set a password, PIN or pattern.'),
              trailing: FilledButton.tonalIcon(
                onPressed: () => unawaited(_configureAppLock(context, c)),
                icon: Icon(c.appLockConfigured ? Icons.password_rounded : Icons.lock_outline_rounded),
                label: Text(c.appLockConfigured ? c.t('تغییر قفل', 'Change') : c.t('تنظیم قفل', 'Set up')),
              ),
            ),
            if (c.appLockConfigured)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => unawaited(c.lockApplication()),
                    icon: const Icon(Icons.lock_rounded),
                    label: Text(c.t('قفل‌کردن اکنون', 'Lock now')),
                  ),
                  TextButton.icon(
                    onPressed: () => unawaited(_removeAppLock(context, c)),
                    icon: const Icon(Icons.lock_open_rounded),
                    label: Text(c.t('حذف قفل', 'Remove lock')),
                  ),
                ],
              ),
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4),
              child: Text(
                c.t(
                  'اطلاعات ورود به‌صورت متن خام ذخیره نمی‌شود. موارد مخفی از رابط برنامه محافظت می‌شوند؛ فایل اصلی رسانه رمزگذاری یا جابه‌جا نمی‌شود. امنیت ذخیره‌سازی رمز به قابلیت‌های امن سیستم‌عامل یا مرورگر وابسته است.',
                  'Credentials are not stored in plaintext. Hidden items are gated in the app UI; original media files are not encrypted or moved. Credential storage protection depends on the OS or browser secure-storage implementation.',
                ),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        _SettingsSection(
          title: c.t('ذخیره‌سازی و حریم خصوصی', 'Storage & privacy'),
          icon: Icons.storage_rounded,
          children: [
            _SettingRow(
              title: c.t('دسترسی فایل', 'File access'),
              subtitle: c.t(
                'فقط از طریق انتخاب‌گر سیستم و فایل‌هایی که خودتان انتخاب می‌کنید.',
                'Only through the system picker and files you explicitly select.',
              ),
              trailing: const Icon(Icons.verified_user_outlined),
            ),
            _SettingRow(
              title: c.t('سطل زباله', 'Trash'),
              subtitle: c.t(
                'حذف از کتابخانه، فایل اصلی را پاک نمی‌کند.',
                'Removing from this library never deletes the original file.',
              ),
              trailing: Text('${c.trash.length}'),
            ),
            _SettingRow(
              title: c.t('خروجی گرفتن', 'Export'),
              subtitle: c.t(
                'ذخیرهٔ یک نسخه از فایل با پنجرهٔ ذخیره‌سازی سیستم یا دانلود مرورگر.',
                'Save a copy with the native save dialog or browser download.',
              ),
              trailing: const Icon(Icons.file_download_outlined),
            ),
          ],
        ),
        GlassPanel(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(
              child: Icon(Icons.info_outline_rounded),
            ),
            title: Text(c.t('دربارهٔ برنامه', 'About AmitarGalleryPlayer')),
            subtitle: Text('${c.t('نسخه', 'Version')} $appVersion · ${c.creatorDisplayName}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: onAboutSelected,
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            '$appName · MIT · $appVersion',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
    );
  }
}

class _SettingsStatusChip extends StatelessWidget {
  const _SettingsStatusChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.62),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(
        color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45),
      ),
    ),
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 9, 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 5),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    ),
  );
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 9),
              Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });
  final String title;
  final String subtitle;
  final Widget trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          fit: FlexFit.loose,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: trailing,
          ),
        ),
      ],
    ),
  );
}

class _SliderSetting extends StatelessWidget {
  const _SliderSetting({
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });
  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              valueLabel,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: GlassPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: 0.10),
              ),
              child: Icon(
                icon,
                size: 34,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add_rounded),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(label),
  );
}

String _formatDuration(Duration value) {
  final totalSeconds = value.inSeconds < 0 ? 0 : value.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return hours > 0
      ? '${two(hours)}:${two(minutes)}:${two(seconds)}'
      : '${two(minutes)}:${two(seconds)}';
}

String _formatBytes(int value) {
  if (value <= 0) return '—';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = value.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}
