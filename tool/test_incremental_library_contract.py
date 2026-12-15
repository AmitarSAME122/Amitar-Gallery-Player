"""Regression contracts for persistent/incremental media indexing and album routes."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")
MAIN = (ROOT / "lib/main.dart").read_text(encoding="utf-8")


class IncrementalLibraryContractTests(unittest.TestCase):
    def test_album_routes_inherit_locale_and_surface_context_above_navigator(self):
        app = SOURCE.split("class AmitarGalleryPlayerApp", 1)[1]
        builder = app.split("builder: (context, child) {", 1)[1].split("home:", 1)[0]
        self.assertIn("SurfaceMaterialScope(", builder)
        self.assertIn("material: activeController.surfaceMaterial", builder)
        self.assertIn("Directionality(", builder)
        self.assertIn("activeController.isPersian", builder)
        detail = SOURCE.split("class AlbumDetailPage", 1)[1].split("class PlayerPage", 1)[0]
        self.assertIn("Directionality(", detail)
        self.assertIn("c.isPersian ? TextDirection.rtl : TextDirection.ltr", detail)
        self.assertIn("SurfaceMaterialScope(", detail)
        self.assertIn("_AmbientBackground(material: c.surfaceMaterial)", detail)

    def test_album_detail_uses_persisted_gallery_mode_and_reports_item_count(self):
        detail = SOURCE.split("class AlbumDetailPage", 1)[1].split("class PlayerPage", 1)[0]
        self.assertIn("value: c.mediaViewMode", detail)
        self.assertIn("mode: c.mediaViewMode", detail)
        self.assertIn("items.length", detail)
        albums = SOURCE.split("class _AlbumsPageState", 1)[1].split("class AlbumDetailPage", 1)[0]
        self.assertIn("itemCount: visibleEntries.length", albums)

    def test_device_library_scanner_uses_audio_all_types_and_incremental_filters(self):
        scan = SOURCE.split("Future<void> scanDeviceLibrary", 1)[1].split("bool get supportsFolderScanning", 1)[0]
        self.assertIn("pm.RequestType.all", scan)
        self.assertIn("const permissionOptions = pm.PermissionRequestOption(", scan)
        self.assertIn("requestOption: permissionOptions", scan)
        self.assertIn("androidPermission: pm.AndroidPermission(", scan)
        self.assertIn("type: pm.RequestType.all", scan)
        self.assertIn("pm.AssetType.audio => MediaKind.audio", scan)
        self.assertIn("createTimeCond:", scan)
        self.assertIn("updateTimeCond:", scan)
        self.assertIn("agp.deviceScanWatermark", scan)
        self.assertIn("existingByAssetId[asset.id]", scan)
        self.assertIn("sourceModifiedAt: modifiedAt", scan)
        self.assertIn("mimeType = (asset.mimeType ?? '')", scan)


    def test_restored_library_deduplicates_legacy_records_and_preserves_user_state(self):
        identity = SOURCE.split("String? _restoredMediaIdentity", 1)[1].split("MediaEntry _mergeRestoredDuplicate", 1)[0]
        merge = SOURCE.split("MediaEntry _mergeRestoredDuplicate", 1)[1].split("bool _deduplicateRestoredCollections", 1)[0]
        dedupe = SOURCE.split("bool _deduplicateRestoredCollections", 1)[1].split("void _normalizeInitialCollectionMetadata", 1)[0]
        self.assertIn("entry.assetId", identity)
        self.assertIn("photo-manager://", identity)
        self.assertIn("uri.scheme.toLowerCase() == 'content'", identity)
        self.assertIn("p.normalize(value)", identity)
        self.assertIn("favorite: kept.favorite || incoming.favorite", merge)
        self.assertIn("hidden: kept.hidden || incoming.hidden", merge)
        self.assertIn("playCount: math.max", merge)
        self.assertIn("lastPlayedAt: newest", merge)
        self.assertIn("thumbnailBytes: preferredBytes", merge)
        self.assertIn("previewBytes: preferredBytes", merge)
        self.assertIn("for (final records in <List<MediaEntry>>[_library, _trash])", dedupe)
        self.assertIn("_deduplicateRestoredCollections()", SOURCE)

    def test_permission_state_is_rechecked_after_resume_and_limited_access_reconciles(self):
        self.assertIn("pm.PhotoManager.getPermissionState(", SOURCE)
        self.assertIn("pm.PermissionState.limited", SOURCE)
        self.assertIn("hasLimitedLibraryAccess", SOURCE)
        lifecycle = SOURCE.split("void didChangeAppLifecycleState", 1)[1].split("Future<void> _reconcileAuthorizedMediaOnResume", 1)[0]
        resume = SOURCE.split("Future<void> _reconcileAuthorizedMediaOnResume", 1)[1].split("void dispose()", 1)[0]
        self.assertIn("AppLifecycleState.resumed", lifecycle)
        self.assertIn("forceIncremental: true", resume)
        self.assertIn("rescanSavedFolders(automatic: true)", resume)

    def test_desktop_folder_roots_are_recursively_indexed_and_rechecked(self):
        self.assertIn("FilePicker.pickDirectory()", SOURCE)
        self.assertIn("directory.list(followLinks: false)", SOURCE)
        startup = SOURCE.split("Future<void> _runStartupScan", 1)[1].split("Future<String?> _pickDirectLocalDirectoryPath", 1)[0]
        self.assertIn("agp.initialFolderGrantPrompted", startup)
        self.assertIn("rescanSavedFolders(automatic: true)", startup)
        self.assertIn("uio.Directory(selectedPath).exists()", startup)

    def test_legacy_device_library_reconciles_once_without_duplicate_imports(self):
        scan = SOURCE.split("Future<void> scanDeviceLibrary", 1)[1].split("bool get supportsFolderScanning", 1)[0]
        self.assertIn("Upgrade existing libraries without forcing a complete re-index", scan)
        self.assertIn("if (lastCompletedScan == null &&", scan)
        self.assertIn("savedInitialScanPage == 0", scan)
        self.assertIn("latestKnownSource", scan)
        self.assertIn("if (!metadataChanged)", scan)
        self.assertIn("if (!mediaChanged)", scan)
        self.assertIn("existingByAssetId[asset.id]", scan)
        self.assertNotIn("lastCompletedScan = DateTime.now();", scan)

    def test_strict_collection_save_propagates_failures_without_poisoning_queue(self):
        save = SOURCE.split("Future<void> _saveCollections(", 1)[1].split("// Only known playable media", 1)[0]
        self.assertIn("bool rethrowOnFailure = false", save)
        self.assertIn("if (rethrowOnFailure) rethrow;", save)
        self.assertIn("_collectionSaveChain = operation.then<void>(", save)
        self.assertIn("onError: (Object _, StackTrace _) {}", save)
        scan = SOURCE.split("Future<void> scanDeviceLibrary", 1)[1].split("bool get supportsFolderScanning", 1)[0]
        folder = SOURCE.split("Future<void> _scanFolderPath", 1)[1].split("Future<void> deleteSystemAsset", 1)[0]
        self.assertIn("await _saveCollections(rethrowOnFailure: true);", scan)
        self.assertIn("await _saveCollections(rethrowOnFailure: true);", folder)

    def test_device_scanner_persists_inside_try_before_error_handlers(self):
        scan = SOURCE.split("Future<void> scanDeviceLibrary", 1)[1].split("bool get supportsFolderScanning", 1)[0]
        success = scan.index("await _saveCollections(rethrowOnFailure: true);")
        watermark = scan.index("await _prefs.setString(watermarkKey, now.toIso8601String());")
        catch = scan.index("} catch (error) {")
        finalizer = scan.index("} finally {")
        self.assertLess(success, watermark)
        self.assertLess(watermark, catch)
        self.assertLess(catch, finalizer)
        self.assertIn("for (final query in queries)", scan)
        self.assertIn("for (var page = storedPage; page < pages; page++)", scan)
        self.assertIn("for (final asset in assets)", scan)
        self.assertIn("if (forceIncremental)", scan)
        self.assertIn("_schedulePendingDeviceLibraryChange();", scan)

    def test_folder_scanner_deduplicates_by_path_and_skips_unchanged_bytes(self):
        scan = SOURCE.split("Future<void> _scanFolderPath", 1)[1].split("Future<void> deleteSystemAsset", 1)[0]
        self.assertIn("cachedDirectoryEntities(root)", scan)
        self.assertIn("directory.list(followLinks: false)", scan)
        self.assertIn("directorySnapshotKey", scan)
        self.assertIn("allowDirectoryFastSkip", scan)
        self.assertIn("_folderDeepAuditInterval", scan)
        self.assertIn("followLinks: false", scan)
        self.assertIn("existingByPath[key]", scan)
        self.assertIn("previous.sizeBytes == stat.size", scan)
        self.assertIn("previousModified.isAtSameMomentAs(stat.modified)", scan)
        self.assertIn("if (unchanged) {", scan)
        self.assertIn("const Uint8List? thumbnail = null;", scan)
        self.assertIn("const Uint8List? preview = null;", scan)
        self.assertIn("readBytes: () => uio.File(path).readAsBytes()", scan)
        self.assertNotIn("await entity.readAsBytes()", scan)
        self.assertNotIn("_decodeScannedImage", scan)
        self.assertIn("sourceModifiedAt: stat.modified", scan)

    def test_windows_protected_directories_and_access_denied_subtrees_do_not_abort_scanning(self):
        scan = SOURCE.split("Future<void> _scanFolderPath", 1)[1].split("Future<void> deleteSystemAsset", 1)[0]
        self.assertIn("system volume information", scan)
        self.assertIn("r'$recycle.bin'", scan)
        self.assertIn("config.msi", scan)
        self.assertIn("safeWalkDirectory", scan)
        self.assertIn("on uio.FileSystemException catch (error)", scan)
        self.assertIn("recordDirectoryAccessFailure(directory.path, error)", scan)
        self.assertIn("!scanHadDirectoryErrors", scan)
        self.assertIn("inaccessibleDirectories", scan)
        self.assertIn("inaccessibleFiles", scan)
        self.assertIn("scanHadDirectoryErrors = true;", scan)
        self.assertIn("skipped an inaccessible media file during indexing", scan)
        self.assertNotIn("directory.list(\n            recursive: true", scan)

    def test_large_library_sort_and_album_caches_are_invalidated_only_on_data_mutation(self):
        cache = SOURCE.split("void _invalidateLibraryCaches()", 1)[1].split("@override", 1)[0]
        self.assertIn("_sortedLibraryCache = null", cache)
        self.assertIn("_sortedLibraryCacheMode = null", cache)
        self.assertIn("_albumsCache = null", cache)
        notify = SOURCE.split("void notifyListeners()", 1)[1].split("bool _isExpectedSourceSwitchError", 1)[0]
        self.assertNotIn("_invalidateLibraryCaches()", notify)
        self.assertIn("_invalidateLibraryCaches();\n    _library.insert", SOURCE)
        self.assertIn("_invalidateLibraryCaches();\n    _library[index] = updated", SOURCE)
        cache_preview = SOURCE.split("void cacheGeneratedPreview", 1)[1].split("Future<Uint8List> readEntryBytes", 1)[0]
        self.assertNotIn("_invalidateLibraryCaches()", cache_preview)
        self.assertIn("_sortedLibraryCache", cache_preview)
        self.assertIn("_albumsCache", cache_preview)
        self.assertIn("List<MediaEntry>.unmodifiable(replacement)", cache_preview)

    def test_folder_startup_uses_directory_snapshots_and_periodic_metadata_audit(self):
        folder = SOURCE.split("Future<void> _scanFolderPath", 1)[1].split("Future<void> deleteSystemAsset", 1)[0]
        self.assertIn("folder.directorySnapshot.", folder)
        self.assertIn("folder.directoryAuditAt.", folder)
        self.assertIn("directory.stat()", folder)
        self.assertIn("allowDirectoryFastSkip && previousDirectorySnapshot[directoryKey] == stamp", folder)
        self.assertIn("_folderDeepAuditInterval", folder)
        self.assertIn("Duration(hours: 24)", SOURCE)
        self.assertIn("directory.list(followLinks: false)", folder)
        self.assertNotIn("await entity.readAsBytes()", folder)

    def test_audio_permissions_and_audio_formats_are_present(self):
        manifest = (ROOT / "android/app/src/main/AndroidManifest.xml").read_text(encoding="utf-8")
        self.assertIn("android.permission.READ_MEDIA_AUDIO", manifest)
        for extension in ("mp3", "m4a", "flac", "wav", "ogg", "opus", "wma"):
            self.assertIn(f"'{extension}'", SOURCE)

    def test_security_is_user_opt_in_and_password_is_not_hardcoded(self):
        self.assertIn("bool appLockConfigured = false", SOURCE)
        self.assertIn("isAppUnlocked = !appLockConfigured", SOURCE)
        self.assertIn("_configureAppLock(context, c)", SOURCE)
        self.assertIn("Future<void> configureAppLock", SOURCE)

    def test_default_flutter_entrypoint_remains_a_forwarder(self):
        self.assertIn("import 'AmitarGalleryPlayer.dart' as application;", MAIN)
        self.assertIn("Future<void> main() => application.main();", MAIN)
        for script in ("tool/run_web_chrome_windows.bat", "tool/build_web_windows.bat"):
            content = (ROOT / script).read_text(encoding="utf-8")
            self.assertIn("--target lib/main.dart", content)
            self.assertIn("tool\\ensure_flutter_entrypoint.py", content)
            self.assertNotIn("lib/main.dart (created)", content)

    def test_primary_navigation_uses_verified_fluent_icon_glyphs(self):
        nav = SOURCE.split("const _navIcons = [", 1)[1].split("];", 1)[0]
        for icon in (
            "FluentIcons.album_24_regular",
            "FluentIcons.image_24_regular",
            "FluentIcons.play_circle_24_regular",
            "FluentIcons.delete_24_regular",
            "FluentIcons.settings_24_regular",
            "FluentIcons.info_24_regular",
        ):
            self.assertIn(icon, nav)

    def test_theme_and_surface_selectors_are_visual_and_animated(self):
        settings = SOURCE.split("class SettingsPage", 1)[1].split("class AboutPage", 1)[0]
        self.assertIn("SegmentedButton<ThemeMode>", settings)
        self.assertIn("ChoiceChip(", settings)
        self.assertIn("themeAnimationDuration: const Duration(milliseconds: 420)", SOURCE)

    def test_device_library_fast_path_skips_paging_until_a_change_is_signalled(self):
        scan = SOURCE.split("Future<void> scanDeviceLibrary", 1)[1].split("bool get supportsFolderScanning", 1)[0]
        self.assertIn("_readDeviceLibraryFingerprint()", scan)
        self.assertIn("previousFingerprint == currentFingerprint", scan)
        self.assertIn("!forceIncremental", scan)
        self.assertIn("return;", scan[scan.index("previousFingerprint == currentFingerprint"):])
        self.assertIn("pm.PhotoManager.addChangeCallback(onDeviceLibraryChange)", SOURCE)
        self.assertIn("forceIncremental: true", SOURCE)
        self.assertIn("_deviceLibraryChangePending", SOURCE)

    def test_photo_library_audio_backfill_is_marked_complete_once_per_platform(self):
        scan = SOURCE.split("Future<void> scanDeviceLibrary", 1)[1].split("bool get supportsFolderScanning", 1)[0]
        self.assertIn("pm.RequestType.audio", scan)
        self.assertIn("defaultTargetPlatform != TargetPlatform.android && !audioBackfillComplete", scan)
        self.assertIn("agp.deviceAudioBackfillComplete", scan)
        self.assertIn("READ_MEDIA_AUDIO", (ROOT / "android/app/src/main/AndroidManifest.xml").read_text(encoding="utf-8"))

    def test_folder_changes_are_watched_and_unchanged_files_are_metadata_only(self):
        self.assertIn("Directory(root).watch(recursive: true)", SOURCE)
        self.assertIn("_queueFolderWatchChange(root", SOURCE)
        drain = SOURCE.split("Future<void> _drainFolderWatchChanges", 1)[1].split("List<String> _normalizeScanRoots", 1)[0]
        self.assertIn("changedPaths: paths", drain)
        self.assertNotIn("for (final path in paths)", drain)
        folder = SOURCE.split("Future<void> _scanFolderPath", 1)[1].split("Future<void> deleteSystemAsset", 1)[0]
        self.assertIn("List<String>? changedPaths", folder)
        self.assertIn("Stream<uio.FileSystemEntity> requestedPathEntities() async*", folder)
        self.assertIn("for (final path in minimalRequestedPaths)", folder)
        self.assertIn("yield* entitiesForPath(path)", folder)
        self.assertIn(": requestedPathEntities();", folder)
        self.assertIn("processedPathKeys", folder)
        self.assertIn("hasScopedRequest", folder)
        self.assertIn("isSameOrDescendantPath", folder)
        self.assertIn("parentKey.endsWith('/')", folder)
        self.assertLess(folder.index("var added = 0"), folder.index("try {"))
        self.assertIn("previous.sizeBytes == stat.size", folder)
        self.assertIn("previousModified.isAtSameMomentAs(stat.modified)", folder)
        self.assertIn("if (unchanged) {", folder)
        self.assertIn("readBytes: () => uio.File(path).readAsBytes()", folder)
        self.assertIn("const Uint8List? thumbnail = null;", folder)
        self.assertNotIn("await entity.readAsBytes()", folder)
        self.assertNotIn("_decodeScannedImage", folder)

    def test_folder_watcher_batches_bursts_into_one_library_reconciliation(self):
        drain = SOURCE.split("Future<void> _drainFolderWatchChanges", 1)[1].split("List<String> _normalizeScanRoots", 1)[0]
        self.assertIn("changedPaths: paths", drain)
        self.assertEqual(drain.count("_scanFolderPath("), 1)
        scan = SOURCE.split("Future<void> _scanFolderPath", 1)[1].split("Future<void> deleteSystemAsset", 1)[0]
        self.assertIn("existingByPath", scan)
        self.assertIn("processedPathKeys", scan)
        self.assertIn("_saveCollections(rethrowOnFailure: true)", scan)
        self.assertLess(scan.index("var added = 0"), scan.index("try {"))
        self.assertLess(scan.index("var updated = 0"), scan.index("try {"))

    def test_linux_watches_each_directory_during_the_metadata_reconciliation_pass(self):
        watcher = SOURCE.split("void _ensureFolderWatchers()", 1)[1].split("void _watchLinuxDirectory", 1)[0]
        linux = SOURCE.split("void _watchLinuxDirectory", 1)[1].split("void _queueFolderWatchChange", 1)[0]
        folder = SOURCE.split("Future<void> _scanFolderPath", 1)[1].split("Future<void> deleteSystemAsset", 1)[0]
        self.assertIn("defaultTargetPlatform == TargetPlatform.linux", watcher)
        self.assertIn("_watchLinuxDirectory(root, key, root)", watcher)
        self.assertIn("watch(recursive: false)", linux)
        self.assertIn("seenLinuxDirectoryKeys.add(pathKey(directoryPath))", folder)
        self.assertIn("_watchLinuxDirectory(selected, _scanRootKey(selected), directoryPath)", folder)
        self.assertIn("_pruneLinuxDirectoryWatchers(rootKey, seenLinuxDirectoryKeys)", folder)
        drain = SOURCE.split("Future<void> _drainFolderWatchChanges", 1)[1].split("List<String> _normalizeScanRoots", 1)[0]
        self.assertNotIn("_refreshLinuxDirectoryWatchers", drain)
        self.assertIn("_linuxDirectoryWatchers", SOURCE.split("Future<void> disposeController", 1)[1].split("@override", 1)[0])

    def test_compact_navigation_is_fixed_while_browsing_and_auto_hides_only_in_player(self):
        shell = SOURCE.split("Widget? _buildBottomBar", 1)[1].split("bool _handleGalleryScroll", 1)[0]
        self.assertNotIn("_AutoHidePlayerChrome(", shell)
        self.assertIn("return SafeArea(top: false, child: navigation)", shell)
        self.assertIn("final shouldAutoHide = selectedIndex == 2 && c.autoHidePlayerSidebar && !_playerFullscreen", shell)
        self.assertIn("height: visible ? navHeight : 9", shell)
        self.assertIn("AnimatedOpacity(", shell)
        self.assertIn("IgnorePointer(", shell)
        self.assertIn("_playerNavigationIdleDelay()", SOURCE)
        self.assertIn("Duration(seconds: compact ? 7 : 5)", SOURCE)
        self.assertIn("compactLandscape ? 42", SOURCE)
        self.assertIn("bool _handleGalleryScroll(UserScrollNotification notification)", SOURCE)
        self.assertIn("ScrollDirection.reverse", SOURCE)
        self.assertIn("ScrollDirection.forward", SOURCE)

    def test_album_count_is_total_visible_album_media_not_search_result_count(self):
        albums = SOURCE.split("class _AlbumsPageState", 1)[1].split("class AlbumDetailPage", 1)[0]
        self.assertIn("itemCount: visibleEntries.length", albums)
        card = SOURCE.split("class _AlbumCollectionCard", 1)[1].split("class AlbumDetailPage", 1)[0]
        self.assertIn("$itemCount رسانه", card)
        self.assertIn("$itemCount items", card)
        self.assertIn("$imageCount عکس · $videoCount ویدیو · $audioCount صوت", card)
        self.assertIn("for (final entry in visibleEntries)", albums)
        self.assertIn("case MediaKind.image:", albums)
        self.assertIn("imageCount++", albums)
        self.assertIn("videoCount++", albums)
        self.assertIn("audioCount++", albums)

    def test_fifteen_accent_palettes_include_teal_and_have_centralized_colors(self):
        palette = SOURCE.split("enum AccentPalette", 1)[1].split("enum SurfaceMaterial", 1)[0]
        names = ["aurora", "violet", "ocean", "ember", "emerald", "teal", "sapphire", "rose", "amber", "indigo", "mint", "coral", "cyan", "lime", "graphite"]
        for name in names:
            self.assertIn(name, palette)
        self.assertIn("AccentPalette.teal => const Color(0xFF14B8A6)", palette)
        self.assertIn("Color get accent => palette.color", SOURCE)

    def test_platform_aware_font_scale_is_persisted_and_applied_to_theme(self):
        self.assertIn("double _platformDefaultFontScale()", SOURCE)
        self.assertIn("_prefs.getDouble('agp.fontScale')", SOURCE)
        self.assertIn("_prefs.setDouble('agp.fontScale', fontScale)", SOURCE)
        self.assertIn("void setFontScale(double value)", SOURCE)
        self.assertIn("class _PlatformTextScaler extends TextScaler", SOURCE)
        self.assertIn("systemScaler: platformMedia.textScaler", SOURCE)
        self.assertIn("applicationScale: activeController.fontScale", SOURCE)
        self.assertIn("applyTextScaling: true", SOURCE)
        self.assertIn("title: c.t('اندازهٔ متن برنامه', 'Application text size')", SOURCE)

    def test_header_theme_icon_combines_settings_with_the_active_day_night_mode(self):
        icon = SOURCE.split("class _AppearanceSettingsIcon", 1)[1].split("class _TopHeader", 1)[0]
        header = SOURCE.split("class _TopHeader", 1)[1].split("class _FeedbackStrip", 1)[0]
        for glyph in (
            "FluentIcons.settings_24_regular",
            "FluentIcons.weather_sunny_16_regular",
            "FluentIcons.weather_moon_16_regular",
        ):
            self.assertIn(glyph, icon)
        self.assertIn("ThemeMode.system => Row(", icon)
        self.assertIn("icon: _AppearanceSettingsIcon(mode: c.themeMode)", header)
        self.assertIn("FluentIcons.system_24_regular", header)
        self.assertIn("PopupMenuButton<ThemeMode>(", header)
        self.assertIn("onSelected: c.setThemeMode", header)
        self.assertIn("c.themeMode == value", header)
        self.assertNotIn("nextThemeMode", header)
        self.assertIn("c.isPersian ? 'FA' : 'EN'", header)
        self.assertIn("textDirection: TextDirection.ltr", header)

    def test_image_navigation_controls_share_the_player_reveal_and_hide_lifecycle(self):
        player = SOURCE.split("class PlayerPage extends StatefulWidget", 1)[1].split("class _PlayerWindowActions", 1)[0]
        chrome = SOURCE.split("class _AutoHidePlayerChromeState", 1)[1].split("class _FloatingVideoToolbar", 1)[0]
        buttons = SOURCE.split("class _ImageNavigationButton", 1)[1].split("class _PlayerImage", 1)[0]
        self.assertIn("_ImageNavigationButton(controller: c, previous: true", player)
        self.assertIn("_ImageNavigationButton(controller: c, previous: false", player)
        self.assertIn("c.visibleImageCount > 1", player)
        self.assertIn("onPointerDown: _onPointerDown", chrome)
        self.assertIn("onPointerMove: _onPointerMove", chrome)
        self.assertIn("onPointerHover: (_) => _reveal()", chrome)
        self.assertIn("onPointerSignal: (_) => _reveal()", chrome)
        self.assertIn("TickerMode(enabled: _visible, child: widget.child)", chrome)
        self.assertIn("IgnorePointer(", chrome)
        self.assertIn("ignoring: !_visible", chrome)
        self.assertIn("_activePointers.isNotEmpty", chrome)
        self.assertIn("unawaited(previous ? c.previous() : c.next())", buttons)

    def test_previous_image_uses_the_same_visible_sorted_image_sequence_as_next(self):
        navigation = SOURCE.split("Future<void> next({bool fromCompletion = false})", 1)[1].split(
            "void toggleShuffle()", 1
        )[0]
        previous = navigation.split("Future<void> previous() async {", 1)[1]
        previous_image = previous.split("if (position > const Duration(seconds: 3))", 1)[0]
        self.assertIn("sortedLibrary", previous_image)
        self.assertIn("entry.kind == MediaKind.image && isEntryVisible(entry)", previous_image)
        self.assertIn("(currentImageIndex - 1 + images.length) % images.length", previous_image)
        self.assertNotIn("_playHistory.removeLast()", previous_image)

    def test_scan_summary_is_persisted_and_no_change_path_does_not_page_existing_assets(self):
        self.assertIn("agp.scanSummary", SOURCE)
        self.assertIn("_restoreScanSummary()", SOURCE)
        self.assertIn("await _recordScanSummary(", SOURCE)
        scan = SOURCE.split("Future<void> scanDeviceLibrary", 1)[1].split("bool get supportsFolderScanning", 1)[0]
        fingerprint_branch = scan.split("previousFingerprint == currentFingerprint", 1)[1].split("String? assetIdFor", 1)[0]
        self.assertIn("fingerprintMatched: true", fingerprint_branch)
        self.assertNotIn("for (final query in queries)", fingerprint_branch)
        overview = SOURCE.split("class _LibraryIndexOverview", 1)[1].split("class GalleryPage", 1)[0]
        self.assertIn("lastScanChecked", overview)
        self.assertIn("lastScanAdded", overview)
        self.assertIn("lastScanUpdated", overview)
        self.assertIn("lastScanSkipped", overview)
        self.assertIn("lastScanSource", overview)
        self.assertIn("c.library.length} previously indexed items restored", overview)

    def test_background_scan_publishes_idle_state_after_unchanged_fast_path(self):
        for marker in ("Future<void> scanDeviceLibrary", "Future<void> _scanFolderPath"):
            start = SOURCE.index(marker)
            end_marker = "bool get supportsFolderScanning" if marker == "Future<void> scanDeviceLibrary" else "Future<void> deleteSystemAsset"
            scan = SOURCE[start:SOURCE.index(end_marker, start)]
            finalizer = scan.split("} finally {", 1)[1]
            self.assertIn("isBackgroundIndexing = false", finalizer)
            self.assertIn("if (!_controllerDisposed) notifyListeners();", finalizer)

    def test_video_and_audio_previews_are_cached_by_source_version(self):
        thumbnails = SOURCE.split("class _ThumbnailState", 1)[1].split("Widget _image(BuildContext context", 1)[0]
        self.assertIn("oldWidget.entry.sourceModifiedAt != widget.entry.sourceModifiedAt", thumbnails)
        self.assertIn("oldWidget.entry.sizeBytes != widget.entry.sizeBytes", thumbnails)
        self.assertIn("_videoThumbnailJobs.putIfAbsent", thumbnails)
        self.assertIn("_audioArtworkJobs.putIfAbsent", thumbnails)
        self.assertIn("${entry.id}:${entry.source}:$modified:${entry.sizeBytes}", thumbnails)
        self.assertIn("metadata?.imageMetadata?.data", thumbnails)

    def test_ungrouped_albums_are_not_rendered_as_a_synthetic_group(self):
        albums = SOURCE.split("class AlbumsPage", 1)[1].split("Future<String?> _askName", 1)[0]
        self.assertIn("name != 'بدون گروه'", albums)
        self.assertIn("name.toLowerCase() != 'ungrouped'", albums)
        self.assertIn("final ungroupedAlbumNames", albums)
        self.assertIn("_buildAlbumCollection(context, ungroupedAlbumNames)", albums)
        self.assertNotIn("'بدون گروه', ungroupedAlbumNames", albums)


if __name__ == "__main__":
    unittest.main()
