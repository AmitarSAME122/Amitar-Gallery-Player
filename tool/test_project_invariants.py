"""Static invariants for release-sensitive application and CI paths."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "lib/AmitarGalleryPlayer.dart"


class ProjectInvariantTests(unittest.TestCase):
    def test_named_source_is_preserved_and_standard_main_is_a_forwarder(self) -> None:
        self.assertTrue(SOURCE.is_file())
        main = (ROOT / "lib/main.dart").read_text(encoding="utf-8")
        self.assertIn("import 'AmitarGalleryPlayer.dart' as application;", main)
        self.assertIn("application.main()", main)
        self.assertIn("Future<void> main()", SOURCE.read_text(encoding="utf-8"))
        build = (ROOT / "tool/build.py").read_text(encoding="utf-8")
        self.assertIn('ENTRYPOINT = "lib/main.dart"', build)
        for relative in ("tool/bootstrap_platforms.py", "tool/check_release_version.py", "tool/finalize_artifacts.py"):
            self.assertIn("lib/AmitarGalleryPlayer.dart", (ROOT / relative).read_text(encoding="utf-8"))
        old_entrypoint_name = "AmitarGallery" + "Play.dart"
        self.assertNotIn(old_entrypoint_name, "\n".join(
            path.read_text(encoding="utf-8")
            for path in ROOT.rglob("*")
            if path.is_file() and path != Path(__file__)
            and path.suffix in {".py", ".md", ".kts", ".yaml", ".yml", ".txt"}
            and "__pycache__" not in path.parts
        ))



    def test_android_content_uri_cache_preserves_safe_media_extension(self) -> None:
        source = (ROOT / "android/app/src/main/kotlin/com/amitar/amitar_gallery_player/MainActivity.kt").read_text(encoding="utf-8")
        self.assertIn('call.argument<String>("extension")', source)
        self.assertIn('it.matches(Regex("^[a-z0-9]{1,10}$"))', source)
        self.assertIn('amitar-content-${UUID.randomUUID()}.$extension', source)
        dart = SOURCE.read_text(encoding="utf-8")
        self.assertIn("'extension': safeExtension", dart)
        self.assertIn('finally {', dart.split('Future<media_meta.Metadata?> readEmbeddedMetadata', 1)[1].split('String _browserMimeType', 1)[0])

    def test_android_gradle_plugins_and_versions_are_consistent(self) -> None:
        settings = (ROOT / "android/settings.gradle.kts").read_text(encoding="utf-8")
        app = (ROOT / "android/app/build.gradle.kts").read_text(encoding="utf-8")
        wrapper = (ROOT / "android/gradle/wrapper/gradle-wrapper.properties").read_text(encoding="utf-8")
        self.assertIn('id("dev.flutter.flutter-plugin-loader")', settings)
        self.assertNotIn('id("dev.flutter.flutter-plugin-loader")', app)
        self.assertIn('id("dev.flutter.flutter-gradle-plugin")', app)
        self.assertIn("compilerOptions", app)
        self.assertIn("JvmTarget.JVM_21", app)
        self.assertNotIn("kotlinOptions", app)
        android_section = app.split("android {", 1)[1].split("\n}\n\nkotlin {", 1)[0]
        self.assertNotIn("compilerOptions", android_section)
        self.assertIn("\n}\n\nkotlin {\n    compilerOptions", app)
        self.assertIn('version "9.3.1"', settings)
        self.assertNotIn('org.jetbrains.kotlin.android', settings)
        self.assertIn('requested.id.namespace == "com.android"', settings)
        self.assertIn('useModule("com.android.tools.build:gradle:${requested.version}")', settings)
        self.assertIn('System.getenv("AMITAR_GOOGLE_MAVEN_MIRROR")', settings)
        self.assertIn('google()', settings)
        self.assertIn('System.getenv("AMITAR_GOOGLE_MAVEN_MIRROR")', (ROOT / "android/build.gradle.kts").read_text(encoding="utf-8"))
        diagnostic = (ROOT / "tool/check_android_maven_windows.ps1").read_text(encoding="utf-8")
        self.assertIn("com/android/tools/build/gradle/$agpVersion/gradle-$agpVersion.pom", diagnostic)
        self.assertIn("androidx/concurrent/concurrent-futures/1.1.0/concurrent-futures-1.1.0.jar", diagnostic)
        self.assertIn("0ce067c514a0d1049d1bebdf709e344ed3266fe9744275682937cdcb13334e9e", diagnostic)
        self.assertIn("maven.aliyun.com/repository/google", diagnostic)
        self.assertNotIn("repo1.maven.org/maven2", diagnostic)
        bootstrap = (ROOT / "tool/bootstrap_platforms.py").read_text(encoding="utf-8")
        self.assertIn("AmitarGoogleMavenMirror", bootstrap)
        self.assertNotIn("AndroidXConcurrentCentralFallback", bootstrap)
        self.assertIn("gradle-9.5.0-bin.zip", wrapper)
        self.assertIn("distributionSha256Sum=553c78f50dafcd54d65b9a444649057857469edf836431389695608536d6b746", wrapper)
        bootstrap = (ROOT / "tool/bootstrap_platforms.py").read_text(encoding="utf-8")
        self.assertIn("GRADLE_WRAPPER_SHA256 = \"497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7\"", bootstrap)
        self.assertIn("ensure_verified_gradle_wrapper_jar()", bootstrap)
        self.assertIn("GRADLE_WRAPPER_SOURCE_REF = \"v9.5.0\"", bootstrap)
        self.assertIn("raw.githubusercontent.com/gradle/gradle/", bootstrap)
        self.assertIn("gradle/wrapper/gradle-wrapper.jar", bootstrap)
        self.assertIn("android.builtInKotlin=true", bootstrap)
        self.assertIn("android.newDsl=false", bootstrap)
        self.assertIn("android.builtInKotlin=true", (ROOT / "android/gradle.properties").read_text(encoding="utf-8"))
        build_entry = (ROOT / "tool/build.py").read_text(encoding="utf-8")
        self.assertIn("tool/verify_platform_icons.py", build_entry)
        self.assertLess(build_entry.index("flutter_launcher_icons"), build_entry.index("tool/verify_platform_icons.py"))
        self.assertIn("retries=3", wrapper)
        self.assertIn('namespace = "com.amitar.amitar_gallery_player"', app)
        self.assertIn('applicationId = "com.amitar.amitar_gallery_player"', app)
        self.assertIn("https://maven.aliyun.com/repository/google", settings)
        self.assertNotIn("jitpack.io", settings + app)


    def test_public_release_version_is_pinned_to_1_0_0(self) -> None:
        import re
        pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
        source = SOURCE.read_text(encoding="utf-8")
        installer = (ROOT / "tool/installer/AmitarGalleryPlayer.iss").read_text(encoding="utf-8")
        self.assertRegex(pubspec, r"(?m)^version: 1\.0\.0\+1$")
        self.assertIn("const String appVersion = '1.0.0';", source)
        self.assertIn('#define AppVersion "1.0.0"', installer)

    def test_hive_uses_pure_dart_core_without_native_cbuilder_dependency(self) -> None:
        pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
        source = SOURCE.read_text(encoding="utf-8")
        self.assertNotIn("hive_ce_flutter:", pubspec)
        self.assertNotIn("package:hive_ce_flutter", source)
        self.assertIn("getApplicationSupportDirectory()", source)
        self.assertIn("if (kIsWeb)", source)
        self.assertIn("hive.Hive.init(null)", source)
        self.assertIn("hive.Hive.init(hiveDirectory.path)", source)
        self.assertNotIn("await hive.Hive.init(", source)

    def test_readme_branding_order_and_creator_metadata(self) -> None:
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        logo = readme.index("assets/AmitarGalleryPlayer.png")
        poster_one = readme.index("AmitarGalleryPlayer_Poster_FA-EN_A3_300dpi_Preview_1.png")
        poster_two = readme.index("AmitarGalleryPlayer_Poster_FA-EN_A3_300dpi_Preview_2.png")
        creator = readme.index("Seyed Amir Mohammad Emami")
        self.assertLess(logo, poster_one)
        self.assertLess(poster_one, poster_two)
        self.assertLess(poster_two, creator)


    def test_readmes_are_paired_and_switchable_with_matching_structure(self) -> None:
        import re
        english = (ROOT / "README.md").read_text(encoding="utf-8")
        persian = (ROOT / "README.fa.md").read_text(encoding="utf-8")
        self.assertIn('[English](README.md)', persian)
        self.assertIn('[فارسی](README.fa.md)', english)
        self.assertEqual(
            len(re.findall(r"^#{1,3} ", english, flags=re.MULTILINE)),
            len(re.findall(r"^#{1,3} ", persian, flags=re.MULTILINE)),
        )
        self.assertIn("MEDIA_LIBRARY_SCAN_GUIDE.md", english)
        self.assertIn("MEDIA_LIBRARY_SCAN_GUIDE_FA.md", persian)
        self.assertIn("assets/AmitarGalleryPlayer.png", english)
        self.assertIn("presentation/AmitarGalleryPlayer_Poster_FA_A3.pdf", persian)

    def test_build_pipeline_is_non_mutating_and_never_runs_analyzer_quick_fixes(self) -> None:
        build = (ROOT / "tool/build.py").read_text(encoding="utf-8")
        self.assertNotIn('sdk_command("dart", "fix", "--apply")', build)
        self.assertIn('sdk_command("dart", "format", "--output=none", "--set-exit-if-changed", "lib", "test")', build)
        self.assertIn('sdk_command("flutter", "analyze", "--fatal-infos")', build)

    def test_vscode_workspace_has_portable_tasks_launch_and_recommendations(self) -> None:
        import json
        vscode = ROOT / ".vscode"
        self.assertFalse((vscode / "settings.json").read_text(encoding="utf-8").find("D:/") >= 0)
        tasks = json.loads((vscode / "tasks.json").read_text(encoding="utf-8"))
        launch = json.loads((vscode / "launch.json").read_text(encoding="utf-8"))
        extensions = json.loads((vscode / "extensions.json").read_text(encoding="utf-8"))
        labels = {item["label"] for item in tasks["tasks"]}
        self.assertIn("Amitar: Build Android", labels)
        self.assertIn("Amitar: Test", labels)
        self.assertTrue(any(item.get("deviceId") == "chrome" for item in launch["configurations"]))
        self.assertTrue(any(item.get("deviceId") == "edge" for item in launch["configurations"]))
        self.assertIn("Amitar: Run Web (Chrome)", labels)
        self.assertIn("Amitar: Build Web (release)", labels)
        self.assertIn("Amitar: Pub get", labels)
        self.assertNotIn("Amitar: Full Flutter reset + Pub repair + analyze + test", labels)
        self.assertIn("Dart-Code.flutter", extensions["recommendations"])

    def test_unix_gradle_wrapper_keeps_its_executable_bit(self) -> None:
        import os
        wrapper = ROOT / "android/gradlew"
        self.assertTrue(wrapper.is_file())
        self.assertTrue(os.access(wrapper, os.X_OK), "android/gradlew must be executable on Unix hosts")

    def test_android_build_refuses_missing_or_unverified_gradle_wrapper(self) -> None:
        build = (ROOT / "tool/build.py").read_text(encoding="utf-8")
        self.assertIn("def verify_android_gradle_wrapper()", build)
        self.assertIn("GRADLE_WRAPPER_SHA256 = \"497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7\"", build)
        self.assertIn("verify_android_gradle_wrapper()", build)
        gitignore = (ROOT / ".gitignore").read_text(encoding="utf-8")
        self.assertIn("android/gradle/wrapper/gradle-wrapper.jar", gitignore)


    def test_android_jdk_is_pinned_and_setup_is_documented(self) -> None:
        build = (ROOT / "tool/build.py").read_text(encoding="utf-8")
        self.assertIn("def verify_android_java_runtime()", build)
        self.assertIn("verify_android_java_runtime()", build)
        guide = (ROOT / "BUILD_GUIDE_FA.md").read_text(encoding="utf-8")
        self.assertIn("JDK 21", guide)
        self.assertIn("flutter config --jdk-dir", guide)
        self.assertIn("تنظیمات کاربری VS Code را تغییر نمی", guide)
        self.assertFalse((ROOT / "tool/setup_android_jdk_windows.ps1").exists())
        self.assertFalse((ROOT / "Reset-Flutter-Environment.bat").exists())

    def test_ci_android_publisher_signing_is_required_for_version_tags(self) -> None:
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        for secret in (
            "AMITAR_ANDROID_KEYSTORE_BASE64",
            "AMITAR_ANDROID_STORE_PASSWORD",
            "AMITAR_ANDROID_KEY_PASSWORD",
            "AMITAR_ANDROID_KEY_ALIAS",
        ):
            self.assertIn(secret, workflow)
        self.assertIn("$RUNNER_TEMP/amitar-gallery-player-release.jks", workflow)
        self.assertIn('"$configured" -ne 4', workflow)
        self.assertIn('if [[ "${GITHUB_REF_TYPE:-}" == "tag" ]]', workflow)
        self.assertIn("cannot publish Android artifacts signed with an ephemeral debug key", workflow)
        self.assertIn("android/key.properties", workflow)
        guide = (ROOT / "README.fa.md").read_text(encoding="utf-8")
        self.assertIn("AMITAR_ANDROID_KEYSTORE_BASE64", guide)
        gitignore = (ROOT / ".gitignore").read_text(encoding="utf-8")
        self.assertIn("android/key.properties", gitignore)
        self.assertIn("*.jks", gitignore)

    def test_no_personal_android_sdk_path_is_committed(self) -> None:
        import subprocess

        # `flutter create` legitimately generates android/local.properties on a
        # CI runner. Its presence in the working tree is therefore not evidence
        # that a machine-specific SDK path was committed. Check the Git index,
        # which is the property this invariant is intended to protect.
        gitignore = (ROOT / ".gitignore").read_text(encoding="utf-8")
        self.assertIn("android/local.properties", gitignore)
        self.assertIn("android/key.properties", gitignore)

        repository = subprocess.run(
            ["git", "rev-parse", "--is-inside-work-tree"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        if repository.returncode != 0:
            self.skipTest("Git index check requires a Git working tree")

        tracked = subprocess.run(
            ["git", "ls-files", "--error-unmatch", "--", "android/local.properties"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(
            tracked.returncode,
            0,
            "android/local.properties must remain ignored and must never be committed",
        )

    def test_device_scan_uses_incremental_time_filters_and_bounded_thumbnail_memory(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        start = source.index("Future<void> scanDeviceLibrary({bool automatic = false, bool forceIncremental = false})")
        end = source.index("bool get supportsFolderScanning", start)
        scan = source[start:end]
        self.assertNotIn("asset.thumbnailData", scan)
        self.assertNotIn("_decodeScannedImage", scan)
        self.assertIn("agp.deviceScanWatermark", scan)
        self.assertIn("createTimeCond:", scan)
        self.assertIn("updateTimeCond:", scan)
        self.assertIn("existingByAssetId[asset.id]", scan)
        self.assertIn("sourceModifiedAt: modifiedAt", scan)
        # Do not impose a prefix cap: it would skip later media forever on every
        # startup unless a durable paging cursor was also persisted.
        self.assertNotIn("_maxScanItems", scan)

    def test_folder_scan_does_not_follow_symlinks_and_skips_unchanged_files(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        start = source.index("Future<void> _scanFolderPath(")
        end = source.index("Future<void> deleteSystemAsset", start)
        scan = source[start:end]
        self.assertIn("followLinks: false", scan)
        # Folder scan is metadata-only; preview bytes are generated lazily by
        # _Thumbnail for visible cards, not decoded during recursive import.
        self.assertIn("cachedDirectoryEntities(root)", scan)
        self.assertIn("directorySnapshotKey", scan)
        self.assertIn("const Uint8List? thumbnail = null", scan)
        self.assertIn("const Uint8List? preview = null", scan)
        self.assertNotIn("await entity.readAsBytes()", scan)
        self.assertNotIn("_decodeScannedImage", scan)
        self.assertIn("previous.sizeBytes == stat.size", scan)
        self.assertIn("previousModified.isAtSameMomentAs(stat.modified)", scan)
        self.assertIn("if (unchanged) {", scan)
        self.assertIn("final containingFolder = p.dirname(path)", scan)
        self.assertIn("final albumPath = containingFolder", scan)
        self.assertIn("final folderName = p.basename(containingFolder)", scan)
        self.assertIn("final album = folderName.isEmpty", scan)
        self.assertNotIn("_maxScanItems", scan)

    def test_automatic_media_library_scan_is_opt_in_persisted_and_permission_aware(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        self.assertIn("bool autoScanOnStartup = true", source)
        self.assertIn("agp.autoScanOnStartup", source)
        self.assertIn("agp.scanRoots", source)
        self.assertIn("WidgetsBinding.instance.addPostFrameCallback", source)
        self.assertIn("PhotoManager.requestPermissionExtend()", source)
        self.assertIn("scanDeviceLibrary(automatic: true)", source)
        self.assertIn("rescanSavedFolders(automatic: true)", source)
        startup = source.split("Future<void> _runStartupScan()", 1)[1].split("Future<String?> _pickDirectLocalDirectoryPath()", 1)[0]
        self.assertLess(startup.index("scanDeviceLibrary(automatic: true)"), startup.index("rescanSavedFolders(automatic: true)"))
        self.assertIn("asset.relativePath", source)
        scan = source.split('Future<void> scanDeviceLibrary', 1)[1].split('Future<void> _scanFolderPath', 1)[0]
        self.assertIn("final albumPath = pieces.join('/')", scan)
        self.assertIn('pieces.last', scan)
        self.assertEqual(source.count("bool get supportsFolderScanning"), 1)
        self.assertEqual(source.count("Future<String?> _pickDirectLocalDirectoryPath()"), 1)

    def test_scan_platform_boundaries_are_explicit(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        self.assertIn("defaultTargetPlatform == TargetPlatform.android", source)
        self.assertIn("defaultTargetPlatform == TargetPlatform.iOS", source)
        self.assertIn("defaultTargetPlatform == TargetPlatform.macOS", source)
        self.assertIn("defaultTargetPlatform == TargetPlatform.windows", source)
        self.assertIn("defaultTargetPlatform == TargetPlatform.linux", source)
        self.assertIn("selectedUri.scheme.toLowerCase() != 'file'", source)
        self.assertIn("MediaStore/PhotoManager permissions", source)

    def test_android_build_uses_google_maven_mirror_and_in_process_kotlin(self) -> None:
        gradle = (ROOT / "android/gradle.properties").read_text(encoding="utf-8")
        self.assertIn("kotlin.compiler.execution.strategy=in-process", gradle)
        self.assertIn("org.gradle.workers.max=1", gradle)
        self.assertIn("kotlin.incremental=false", gradle)
        self.assertIn("kotlin.incremental.useClasspathSnapshot=false", gradle)
        self.assertIn("org.gradle.parallel=false", gradle)
        root_gradle = (ROOT / "android/build.gradle.kts").read_text(encoding="utf-8")
        self.assertIn("AmitarGoogleMavenMirror", root_gradle)
        self.assertIn("https://maven.aliyun.com/repository/google", root_gradle)
        self.assertNotIn("repo1.maven.org", root_gradle)
        self.assertIn("google()", root_gradle)
        self.assertIn("mavenCentral()", root_gradle)

    def test_mobile_import_stages_streamed_files_and_cleans_failed_staging(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        start = source.index("Future<int> addPickedFiles(")
        end = source.index("String _folderFromPath", start)
        method = source[start:end]
        self.assertIn("await _stagePickedFileOnMobile(file)", method)
        self.assertIn("finally", method)
        self.assertIn("await staged.delete()", method)
        self.assertIn("const Uint8List? thumbnail = null", method)
        self.assertIn("const Uint8List? preview = null", method)
        self.assertNotIn("_decodeScannedImage", method)
        self.assertNotIn("_makeImagePreview", method)

    def test_media_kit_video_bundle_is_not_duplicated_with_audio_bundle(self) -> None:
        pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
        self.assertIn("media_kit_libs_video:", pubspec)
        self.assertNotIn("media_kit_libs_audio:", pubspec)

    def test_ci_actions_are_pinned_to_verified_patch_tags(self) -> None:
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        for action in (
            "actions/checkout@v7.0.1",
            "actions/setup-java@v6.1.0",
            "actions/upload-artifact@v7.0.2",
            "actions/download-artifact@v8.0.2",
            "subosito/flutter-action@v2.23.0",
        ):
            self.assertIn(action, workflow)
        self.assertNotRegex(workflow, r"actions/(?:checkout|setup-java|upload-artifact|download-artifact)@v\d+\s")


    def test_quality_job_preserves_metadata_but_resolves_new_lock_after_pub_get(self) -> None:
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        bootstrap = workflow.index("run: python3 tool/bootstrap_platforms.py")
        restore = workflow.index("git restore --source=HEAD --worktree -- .metadata")
        verify_restore = workflow.index("git diff --exit-code HEAD -- .metadata")
        python_tests = workflow.index("python3 -m unittest discover -s tool -p 'test_*.py' -v")
        pub_get = workflow.index("run: flutter pub get")
        source_contracts = workflow.index("python3 tool/validate_source_contracts.py")
        lock_artifact = workflow.index("name: agp-pubspec-lock")
        self.assertLess(bootstrap, restore)
        self.assertLess(restore, verify_restore)
        self.assertLess(verify_restore, python_tests)
        self.assertLess(python_tests, pub_get)
        self.assertLess(pub_get, source_contracts)
        self.assertLess(source_contracts, lock_artifact)
        self.assertNotIn("git restore --source=HEAD --worktree -- .metadata pubspec.lock", workflow)
        self.assertNotIn("git diff --exit-code HEAD -- .metadata pubspec.lock", workflow)

    def test_ci_uses_one_source_snapshot_for_every_native_build(self) -> None:
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        quality_job = workflow.split("  quality:", 1)[1].split("  linux-android-web:", 1)[0]
        self.assertIn("python3 tool/validate_source_contracts.py", quality_job)
        self.assertIn("dart format --output=none --set-exit-if-changed lib test", quality_job)
        self.assertNotIn("dart format lib test", quality_job)
        self.assertIn("tool/collect_ci_snapshot.py", quality_job)
        self.assertIn("name: agp-quality-source-snapshot", quality_job)
        self.assertNotIn("run: dart fix --apply", quality_job)

        for job_name, next_job in (
            ("linux-android-web", "windows"),
            ("windows", "apple"),
            ("apple", "persist-quality-source-snapshot"),
        ):
            job = workflow.split(f"  {job_name}:", 1)[1].split(f"  {next_job}:", 1)[0]
            bootstrap = job.index("tool/bootstrap_platforms.py")
            source_download = job.index("agp-quality-source-snapshot")
            lock_download = job.index("agp-pubspec-lock")
            apply_snapshot = job.index("tool/apply_ci_snapshot.py")
            enforce_lock = job.index("flutter pub get --enforce-lockfile")
            build = job.index("tool/build.py")
            self.assertLess(bootstrap, source_download)
            self.assertLess(source_download, apply_snapshot)
            self.assertLess(lock_download, apply_snapshot)
            self.assertLess(apply_snapshot, enforce_lock)
            self.assertLess(enforce_lock, build)

    def test_quality_snapshot_persistence_commits_only_reviewed_snapshot_lock_and_manifest_after_all_builds(self) -> None:
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        persist_start = workflow.index("  persist-quality-source-snapshot:")
        persist_end = workflow.index("  publish-github-release:", persist_start)
        persist_job = workflow[persist_start:persist_end]
        self.assertIn("needs: [quality, linux-android-web, windows, apple]", persist_job)
        self.assertIn("if: github.event_name != 'pull_request' && github.ref_type == 'branch'", persist_job)
        self.assertIn("permissions:\n      contents: write", persist_job)
        self.assertIn("agp-quality-source-snapshot", persist_job)
        self.assertIn("agp-pubspec-lock", persist_job)
        self.assertIn("tool/apply_ci_snapshot.py", persist_job)
        self.assertIn('git diff --quiet "$GITHUB_SHA" FETCH_HEAD -- "${protected_paths[@]}"', persist_job)
        self.assertIn('git worktree add --detach "$worktree_dir" FETCH_HEAD', persist_job)
        self.assertIn('git add -- "${snapshot_files[@]}"', persist_job)
        self.assertIn("git add -- pubspec.lock", persist_job)
        self.assertIn("python3 tool/update_source_checksums.py", persist_job)
        self.assertIn("git add -- SHA256SUMS.txt", persist_job)
        self.assertIn('git push origin "HEAD:${BRANCH_NAME}"', persist_job)
        self.assertNotIn("contents: write", workflow.split("  quality:", 1)[1].split("  linux-android-web:", 1)[0])

    def test_ci_does_not_run_unsafe_analyzer_quick_fixes(self) -> None:
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        self.assertNotIn("run: dart fix --apply", workflow)
        contract = workflow.index("python3 tool/validate_source_contracts.py")
        icons = workflow.index("dart run flutter_launcher_icons")
        formatting = workflow.index("dart format --output=none --set-exit-if-changed lib test")
        post_format_checksums = workflow.index(
            "name: Refresh canonical source checksums after dependency and icon generation"
        )
        checksum_verify = workflow.index("python3 tool/verify_source_checksums.py", post_format_checksums)
        source_snapshot = workflow.index("tool/collect_ci_snapshot.py")
        analysis = workflow.index("run: flutter analyze")
        tests = workflow.index("run: flutter test --reporter expanded")
        self.assertLess(contract, icons)
        self.assertLess(icons, formatting)
        self.assertLess(formatting, post_format_checksums)
        self.assertLess(post_format_checksums, checksum_verify)
        self.assertLess(checksum_verify, source_snapshot)
        self.assertLess(source_snapshot, analysis)
        self.assertLess(analysis, tests)

    def test_snapshot_helpers_are_present_and_source_contract_is_executable(self) -> None:
        for relative in (
            "tool/collect_ci_snapshot.py",
            "tool/apply_ci_snapshot.py",
            "tool/validate_source_contracts.py",
            "tool/test_ci_snapshot.py",
        ):
            self.assertTrue((ROOT / relative).is_file(), relative)
        import subprocess
        import sys
        result = subprocess.run(
            [sys.executable, str(ROOT / "tool/validate_source_contracts.py")],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_manifest_refresh_workflow_is_manual_to_avoid_racing_build_persistence(self) -> None:
        workflow = (ROOT / ".github/workflows/refresh-source-manifest.yml").read_text(encoding="utf-8")
        self.assertIn("workflow_dispatch:", workflow)
        self.assertNotIn("  push:", workflow)
        self.assertIn("permissions:\n      contents: write", workflow)
        self.assertIn("tool/update_source_checksums.py", workflow)

    def test_queue_reordering_uses_current_flutter_callback_contract(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        self.assertIn("onReorderItem: c.reorderQueue", source)
        start = source.index("void reorderQueue(int oldIndex, int newIndex)")
        end = source.index("void moveToAlbum", start)
        method = source[start:end]
        self.assertNotIn("newIndex--", method)
        self.assertIn("newIndex >= _queueIds.length", method)
        self.assertIn("_queueIds.insert(newIndex, moved)", method)

    def test_intentional_app_entrypoint_filename_and_svg_byte_import_are_explicit(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        self.assertTrue(source.startswith("// ignore_for_file: file_names"))
        # Local SVG previews are read with a strict byte bound and rendered via
        # SvgPicture.memory, so Uint8List is an intentional shared-code import.
        self.assertIn("import 'dart:typed_data';", source)
        self.assertIn("Future<Uint8List?> _readLocalSvgBytes", source)
        self.assertIn("SvgPicture.memory(", source)

    def test_ci_triggers_on_project_branch_and_transfers_verified_wrapper(self) -> None:
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        self.assertIn("branches: [ Amitar, main, master ]", workflow)
        self.assertEqual(workflow.count("name: agp-gradle-wrapper-9.5.0"), 4)
        self.assertEqual(workflow.count("Download the checksum-verified Gradle Wrapper JAR"), 3)
        self.assertIn("Upload the verified Gradle Wrapper JAR for native build jobs", workflow)
        self.assertIn("path: android/gradle/wrapper/gradle-wrapper.jar", workflow)
        self.assertIn("timeout-minutes: 120", workflow)

    def test_ci_uses_the_latest_verified_flutter_stable_patch(self) -> None:
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        self.assertGreaterEqual(workflow.count("flutter-version: '3.50.3'"), 4)
        self.assertNotIn("flutter-version: '3.50.2'", workflow)
        self.assertIn("Flutter 3.50.3 / Dart 3.14.3", (ROOT / "BUILD_GUIDE.md").read_text(encoding="utf-8"))

    def test_release_validation_script_pins_sdk_and_checks_all_gates(self) -> None:
        script = (ROOT / "tool/verify_release_windows.ps1").read_text(encoding="utf-8")
        self.assertIn("3.50.2", script)
        self.assertIn("3.14.2", script)
        self.assertIn("AGP 9.3.1", script)
        self.assertTrue((ROOT / ".vscode/settings.json").is_file())
        workspace_settings = (ROOT / ".vscode/settings.json").read_text(encoding="utf-8")
        self.assertNotIn("C:\\Users\\", workspace_settings)
        self.assertNotIn("JAVA_HOME", workspace_settings)
        self.assertFalse((ROOT / "Configure-VSCode-JDK21.ps1").exists())
        self.assertTrue((ROOT / ".vscode/launch.json").is_file())
        self.assertTrue((ROOT / ".vscode/tasks.json").is_file())
        self.assertIn("Gradle 9.5.0", script)
        self.assertIn("JDK 21", script)
        self.assertIn("Arguments @('pub', 'get')", script)
        self.assertIn("Arguments @('analyze', '--fatal-warnings', '--fatal-infos')", script)
        self.assertIn("Arguments @('test', '--reporter', 'expanded')", script)
        self.assertIn("Arguments @('build', 'web', '--release', '--web-content-hash')", script)
        self.assertIn("bootstrap_platforms.py", script)
        self.assertTrue((ROOT / "tool/verify_release_windows.ps1").is_file())

    def test_dependabot_covers_pub_and_github_actions(self) -> None:
        config = (ROOT / ".github/dependabot.yml").read_text(encoding="utf-8")
        self.assertIn("package-ecosystem: pub", config)
        self.assertIn("package-ecosystem: github-actions", config)
        self.assertEqual(config.count("interval: monthly"), 2)


    def test_file_picker_dependency_does_not_conflict_with_cross_file_040(self) -> None:
        pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
        source = SOURCE.read_text(encoding="utf-8")
        lock_path = ROOT / "pubspec.lock"
        if not lock_path.is_file():
            self.skipTest("pubspec.lock is resolved locally with flutter pub get")
        lock = lock_path.read_text(encoding="utf-8")
        self.assertIn("file_picker: ^13.6.1", pubspec)
        self.assertNotRegex(pubspec, r"(?m)^\s*cross_file:")
        self.assertNotIn("package:cross_file/", source)
        self.assertNotIn("XFile.", source)
        self.assertIn("name: cross_file", lock)
        import re
        match = re.search(r"(?ms)^  cross_file:\n(.*?)(?=^  [A-Za-z0-9_]+:\n|\Z)", lock)
        self.assertIsNotNone(match)
        cross_file_block = match.group(1)
        self.assertIn("dependency: transitive", cross_file_block)
        self.assertIn('version: "0.3.5+5"', cross_file_block)
        for obsolete in (
            "cross_file_android:",
            "cross_file_darwin:",
            "cross_file_io:",
            "cross_file_platform_interface:",
            "cross_file_web:",
        ):
            self.assertNotIn(obsolete, lock)

    def test_persisted_content_uri_playback_uses_bounded_reader_after_restart(self) -> None:
        source = (ROOT / "lib/AmitarGalleryPlayer.dart").read_text(encoding="utf-8")
        play_start = source.index("  Future<void> playAt(")
        play_end = source.index("  Future<void> togglePlayback(", play_start)
        play_method = source[play_start:play_end]
        self.assertIn("final sourceScheme = sourceUri?.scheme.toLowerCase() ?? '';", play_method)
        self.assertIn("sourceScheme == 'content'", play_method)
        self.assertIn("readEntryBytes(\n            item,\n            maxBytes: _maxScopedPlaybackBytes,\n          )", play_method)
        self.assertNotIn("item.readBytes == null", play_method)
        self.assertNotIn("item.readBytes!()", play_method)

    def test_directory_picker_uses_uri_api_without_converting_content_uris_to_paths(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        self.assertIn("FilePicker.pickDirectory()", source)
        self.assertIn("selectedUri.scheme.toLowerCase() != 'file'", source)
        self.assertIn("return selectedUri.toFilePath();", source)
        self.assertNotIn("FilePicker.getDirectoryPath()", source)
        pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
        self.assertIn("file_picker: ^13.6.1", pubspec)

    def test_android_legacy_content_uri_bridge_is_bounded_and_off_ui_thread(self) -> None:
        source = SOURCE.read_text(encoding="utf-8")
        activity = (ROOT / "android/app/src/main/kotlin/com/amitar/amitar_gallery_player/MainActivity.kt").read_text(encoding="utf-8")
        self.assertIn("_readAndroidContentUriBytes", source)
        self.assertIn("maxBytes: maxBytes", source)
        self.assertIn("com.amitar.amitar_gallery_player/content_uri", source)
        self.assertIn("Executors.newSingleThreadExecutor()", activity)
        self.assertIn("contentResolver.openInputStream(uri)", activity)
        self.assertIn("COPY_BUFFER_BYTES = 64 * 1024", activity)
        self.assertIn("totalBytes > maxBytes - count.toLong()", activity)
        self.assertIn("runOnUiThread { result.success(copiedPath) }", activity)
        self.assertIn("contentUriExecutor.shutdown()", activity)
        self.assertIn("maxBytes > MAX_COPY_BYTES", activity)
        self.assertIn("uri.scheme?.equals(ContentResolver.SCHEME_CONTENT, ignoreCase = true)", activity)
        bootstrap = (ROOT / "tool/bootstrap_platforms.py").read_text(encoding="utf-8")
        self.assertIn("MainActivity.kt", bootstrap)

    def test_source_checksum_generator_uses_tracked_files_and_excludes_local_android_state(self) -> None:
        generator = (ROOT / "tool/update_source_checksums.py").read_text(encoding="utf-8")
        self.assertIn('["git", "ls-files", "-z"]', generator)
        self.assertIn('"android/local.properties"', generator)
        self.assertIn('"android/key.properties"', generator)
        manifest = (ROOT / "SHA256SUMS.txt").read_text(encoding="utf-8")
        listed_paths = {line.partition("  ")[2] for line in manifest.splitlines()}
        self.assertNotIn("android/local.properties", listed_paths)
        self.assertNotIn("android/key.properties", listed_paths)
        self.assertNotIn("android/gradle/wrapper/gradle-wrapper.jar", listed_paths)
        self.assertNotIn("pubspec.lock", listed_paths)

    def test_checksum_generator_normalizes_extensionless_flutter_metadata(self) -> None:
        import importlib.util

        generator_path = ROOT / "tool/update_source_checksums.py"
        spec = importlib.util.spec_from_file_location("agp_checksum_generator", generator_path)
        self.assertIsNotNone(spec)
        self.assertIsNotNone(spec.loader)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)

        windows_metadata = b"version:\r\n  revision: abc123\r\n"
        linux_metadata = b"version:\n  revision: abc123\n"
        self.assertEqual(
            module.canonicalize_source_bytes(".metadata", windows_metadata),
            linux_metadata,
        )
        self.assertEqual(
            module.canonicalize_source_bytes("pubspec.lock", windows_metadata),
            linux_metadata,
        )
        binary_png = b"\x89PNG\r\n\x1a\n\r\n"
        self.assertEqual(
            module.canonicalize_source_bytes("assets/icon.png", binary_png),
            binary_png,
        )

    def test_canonical_source_checksum_verifier_exists_and_uses_same_generator(self) -> None:
        verifier = (ROOT / "tool/verify_source_checksums.py").read_text(encoding="utf-8")
        self.assertIn("from update_source_checksums import MANIFEST, build_manifest", verifier)
        self.assertIn("actual = build_manifest()", verifier)
        self.assertTrue((ROOT / "tool/update_source_checksums.py").is_file())

    def test_source_checksum_manifest_verifies_all_listed_files(self) -> None:
        import hashlib
        import importlib.util
        import subprocess

        # The manifest is also expected to validate in a source ZIP without .git.
        generator_path = ROOT / "tool/update_source_checksums.py"
        spec = importlib.util.spec_from_file_location("agp_checksum_generator", generator_path)
        self.assertIsNotNone(spec)
        self.assertIsNotNone(spec.loader)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)

        manifest = ROOT / "SHA256SUMS.txt"
        if not manifest.is_file():
            self.skipTest("Source checksum manifest is not present yet")
        for line in manifest.read_text(encoding="utf-8").splitlines():
            expected, _, relative = line.partition("  ")
            target = ROOT / relative
            self.assertTrue(target.is_file(), relative)
            # Use the exact same canonicalization routine as the generator.
            # This explicitly covers extensionless `.metadata` on Windows.
            actual_bytes = module.canonicalize_source_bytes(relative, target.read_bytes())
            actual = hashlib.sha256(actual_bytes).hexdigest()
            self.assertEqual(actual, expected, relative)


if __name__ == "__main__":
    unittest.main()
