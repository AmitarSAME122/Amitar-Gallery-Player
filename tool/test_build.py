"""Unit tests for deterministic artifact packaging helpers."""
from __future__ import annotations

import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

import build


class BuildPackagingTests(unittest.TestCase):
    def test_zip_tree_preserves_relative_tree_and_verifies(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "source"
            (source / "nested").mkdir(parents=True)
            (source / "app.bin").write_bytes(b"binary")
            (source / "nested/data.txt").write_text("hello", encoding="utf-8")
            output = root / "result.zip"

            build.zip_tree(source, output, "AmitarGalleryPlayer")

            with zipfile.ZipFile(output) as archive:
                self.assertEqual(
                    set(archive.namelist()),
                    {
                        "AmitarGalleryPlayer/app.bin",
                        "AmitarGalleryPlayer/nested/data.txt",
                    },
                )
                self.assertEqual(archive.read("AmitarGalleryPlayer/nested/data.txt"), b"hello")

    def test_flutter_build_uses_stable_main_bridge_for_named_application(self) -> None:
        with mock.patch.object(build, "sdk_command", side_effect=lambda name, *args: [name, *args]), mock.patch.object(build, "run") as run:
            build.flutter_build("web", "--release")
        args = run.call_args.args[0]
        self.assertEqual(args[:3], ["flutter", "build", "web"])
        self.assertEqual(args[-2:], ["--target", "lib/main.dart"])

    def test_deb_packaging_produces_valid_package_when_dpkg_is_available(self) -> None:
        if not build.shutil.which("dpkg-deb"):
            self.skipTest("dpkg-deb is not installed on this host")
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "bundle"
            source.mkdir()
            executable = source / "amitar_gallery_player"
            executable.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            executable.chmod(0o755)
            icon_root = root / "assets/icons"
            icon_root.mkdir(parents=True)
            (icon_root / "linux-256.png").write_bytes(b"linux-256-icon")
            (icon_root / "linux-512.png").write_bytes(b"linux-512-icon")
            dist = root / "dist"
            dist.mkdir()
            with mock.patch.object(build, "ROOT", root), mock.patch.object(build, "DIST", dist):
                result = build.create_deb(source)

            self.assertIsNotNone(result)
            assert result is not None
            self.assertTrue(result.is_file())
            info = subprocess.run(
                ["dpkg-deb", "--field", str(result), "Package", "Version", "Architecture", "Depends"],
                check=True,
                capture_output=True,
                text=True,
            ).stdout.splitlines()
            fields = {line.partition(": ")[0]: line.partition(": ")[2] for line in info}
            self.assertEqual(fields["Package"], "amitar-gallery-player")
            self.assertEqual(fields["Version"], build.APP_VERSION)
            self.assertTrue(fields["Architecture"])
            self.assertIn("libgtk-3-0", fields["Depends"])
            self.assertIn("libmpv2 | libmpv1", fields["Depends"])
            self.assertIn("libsecret-1-0", fields["Depends"])
            self.assertIn("libjson-glib-1.0-0", fields["Depends"])
            self.assertNotIn("libglib2.0-0", fields["Depends"])  # already pulled by GTK
            extracted = root / "extracted"
            extracted.mkdir()
            subprocess.run(["dpkg-deb", "--extract", str(result), str(extracted)], check=True)
            self.assertEqual(
                (extracted / "usr/share/icons/hicolor/256x256/apps/amitar-gallery-player.png").read_bytes(),
                b"linux-256-icon",
            )
            self.assertEqual(
                (extracted / "usr/share/icons/hicolor/512x512/apps/amitar-gallery-player.png").read_bytes(),
                b"linux-512-icon",
            )
            desktop = (extracted / "usr/share/applications/amitar-gallery-player.desktop").read_text(encoding="utf-8")
            self.assertIn("Name[fa]=آمیتار گالری پلیر", desktop)
            self.assertIn("Icon=amitar-gallery-player", desktop)
            self.assertIn("StartupWMClass=amitar_gallery_player", desktop)


    def test_flutter_android_java_version_parser_reads_major_versions(self) -> None:
        java_20 = "[✓] Android toolchain - develop for Android devices\n    • Java version OpenJDK Runtime Environment (build 20.0.1+1)\n"
        java_27 = "[✓] Android toolchain - develop for Android devices\n    • Java version OpenJDK Runtime Environment (build 27.0.1+1)\n"
        self.assertEqual(build.extract_flutter_android_java_major(java_20), 20)
        self.assertEqual(build.extract_flutter_android_java_major(java_27), 27)
        self.assertIsNone(build.extract_flutter_android_java_major("No Android toolchain details"))

    def test_android_build_preflight_rejects_java_28_with_fix_instructions(self) -> None:
        result = subprocess.CompletedProcess(
            args=["flutter", "doctor", "-v"],
            returncode=0,
            stdout="    • Java version OpenJDK Runtime Environment (build 28.0.1+1)\n",
            stderr="",
        )
        with mock.patch.object(build, "sdk_command", side_effect=lambda name, *args: [name, *args]), mock.patch.object(build.subprocess, "run", return_value=result):
            with self.assertRaisesRegex(RuntimeError, "using Java 28") as error:
                build.verify_android_java_runtime()
        self.assertIn("flutter config --jdk-dir <jdk-21-home>", str(error.exception))

    def test_android_build_preflight_rejects_non_pinned_java_runtime(self) -> None:
        result = subprocess.CompletedProcess(
            args=["flutter", "doctor", "-v"],
            returncode=0,
            stdout="    • Java version OpenJDK Runtime Environment (build 20.0.1+1)\n",
            stderr="",
        )
        with mock.patch.object(build, "sdk_command", side_effect=lambda name, *args: [name, *args]), mock.patch.object(build.subprocess, "run", return_value=result):
            with self.assertRaisesRegex(RuntimeError, "using Java 20"):
                build.verify_android_java_runtime()

    def test_android_build_preflight_accepts_only_pinned_jdk_21(self) -> None:
        for major in (21,):
            with self.subTest(java_major=major):
                result = subprocess.CompletedProcess(
                    args=["flutter", "doctor", "-v"],
                    returncode=0,
                    stdout=(
                        "    • Java version OpenJDK Runtime Environment "
                        f"(build {major}.0.1+1)\n"
                    ),
                    stderr="",
                )
                with mock.patch.object(build, "sdk_command", side_effect=lambda name, *args: [name, *args]), mock.patch.object(build.subprocess, "run", return_value=result):
                    build.verify_android_java_runtime()


    def test_windows_cpp_toolchain_is_required_only_for_windows_desktop(self) -> None:
        with mock.patch.object(build.platform, "system", return_value="Windows"), \
             mock.patch.object(build, "windows_cpp_toolchain_available", return_value=False):
            with self.assertRaisesRegex(RuntimeError, "prerequisites are missing"):
                build.require_host("windows")
            build.require_host("android")
            build.require_host("web")

    def test_windows_cpp_toolchain_detection_accepts_developer_environment(self) -> None:
        with mock.patch.object(build.shutil, "which", side_effect=lambda name: "C:/VS/cl.exe" if name == "cl.exe" else None):
            self.assertTrue(build.windows_cpp_toolchain_available())

    def test_windows_atl_detection_requires_headers_and_x64_library(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            toolset = Path(folder)
            headers = toolset / "atlmfc/include"
            library = toolset / "atlmfc/lib/x64/atls.lib"
            headers.mkdir(parents=True)
            library.parent.mkdir(parents=True)
            (headers / "atlbase.h").write_text("// ATL base", encoding="utf-8")
            library.write_bytes(b"ATL import library")
            self.assertFalse(build._atl_files_available(toolset))
            (headers / "atlstr.h").write_text("// ATL string", encoding="utf-8")
            self.assertTrue(build._atl_files_available(toolset))

    def test_windows_atl_is_required_only_for_windows_desktop(self) -> None:
        with mock.patch.object(build.platform, "system", return_value="Windows"), \
             mock.patch.object(build.platform, "machine", return_value="AMD64"), \
             mock.patch.object(build, "windows_cpp_toolchain_available", return_value=True), \
             mock.patch.object(build, "windows_atl_toolchain_available", return_value=False):
            with self.assertRaisesRegex(RuntimeError, "ATL component"):
                build.require_host("windows")
            build.require_host("android")
            build.require_host("web")

    def test_android_jdk_guidance_does_not_mutate_machine_or_shell_settings(self) -> None:
        guide = (build.ROOT / "BUILD_GUIDE.md").read_text(encoding="utf-8")
        self.assertIn('flutter config --jdk-dir', guide)
        self.assertIn("do not set the developer's global", guide)
        self.assertFalse((build.ROOT / "tool/setup_android_jdk_windows.ps1").exists())
        self.assertFalse((build.ROOT / "tool/setup_android_jdk_windows.bat").exists())

    def test_ios_manifest_notes_distinguish_exported_ipa_from_unsigned_app(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            signed = build.artifact_notes([root / "Runner.ipa"])
            unsigned = build.artifact_notes([root / "AmitarGalleryPlayer-iOS-unsigned.zip"])
        self.assertTrue(any("IPA was exported" in item for item in signed))
        self.assertFalse(any("unsigned .app archive" in item for item in signed))
        self.assertTrue(any("unsigned .app archive" in item for item in unsigned))
        self.assertFalse(any("IPA was exported" in item for item in unsigned))

    def test_windows_installer_uses_release_version_and_project_icon(self) -> None:
        icon = build.ROOT / "assets/icons/app-icon.ico"
        if not icon.is_file():
            self.skipTest("Project icon was intentionally omitted from this reduced source archive.")
        script = (build.ROOT / "tool/installer/AmitarGalleryPlayer.iss").read_text(encoding="utf-8")
        self.assertIn('#define AppVersion "1.0.0"', script)
        self.assertIn('SetupIconFile={#ProjectRoot}\\assets\\icons\\app-icon.ico', script)
        build_source = (build.ROOT / "tool/build.py").read_text(encoding="utf-8")
        self.assertIn("portable ZIP", build_source)
        installer_function = build_source[build_source.index('def windows_installer'):build_source.index('def extract_flutter_android_java_major')]
        self.assertIn("def windows_installer(source: Path) -> Path | None", installer_function)
        self.assertIn("portable ZIP", installer_function)
        self.assertIn("return None", installer_function)
        self.assertIn("tool/ensure_windows_atl.ps1", (build.ROOT / "windows/CMakeLists.txt").read_text(encoding="utf-8"))
        self.assertTrue(icon.is_file())


    def test_flutter_build_windows_invokes_release_installer_from_cmake_install_phase(self) -> None:
        cmake = (build.ROOT / "windows/CMakeLists.txt").read_text(encoding="utf-8")
        script_path = build.ROOT / "windows/CreateWindowsInstaller.cmake"
        self.assertTrue(script_path.is_file())
        self.assertIn("install(SCRIPT", cmake)
        script = script_path.read_text(encoding="utf-8")
        self.assertIn('CMAKE_INSTALL_CONFIG_NAME STREQUAL "Release"', script)
        self.assertIn("find_program(AGP_ISCC_EXECUTABLE", script)
        self.assertIn("AmitarGalleryPlayer.iss", script)
        self.assertIn("amitar_gallery_player.exe", script)
        self.assertIn("AmitarGalleryPlayer-${AGP_APP_VERSION}-Windows-x64-Setup.exe", script)
        self.assertIn("AmitarGalleryPlayer-${AGP_APP_VERSION}-Windows-x64-Portable.zip", script)
        self.assertIn("flutter build windows", script)

    def test_windows_installer_is_optional_when_portable_output_exists(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            dist = root / "dist"
            dist.mkdir()
            with mock.patch.object(build, "ROOT", root), mock.patch.object(build, "DIST", dist), \
                 mock.patch.object(build.shutil, "which", return_value=None):
                result = build.windows_installer(root / "bundle")
            self.assertIsNone(result)
            self.assertFalse((dist / f"AmitarGalleryPlayer-{build.APP_VERSION}-Windows-x64-Setup.exe").exists())

    def test_windows_installer_failure_is_nonfatal_and_logged(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            dist = root / "dist"
            dist.mkdir()
            (root / "tool/installer").mkdir(parents=True)
            with mock.patch.object(build, "ROOT", root), mock.patch.object(build, "DIST", dist), \
                 mock.patch.object(build.shutil, "which", return_value="ISCC.exe"), \
                 mock.patch.object(build.subprocess, "run", return_value=subprocess.CompletedProcess(
                     args=["ISCC.exe"], returncode=2, stdout="compile failed", stderr="bad script"
                 )):
                result = build.windows_installer(root / "bundle")
            self.assertIsNone(result)
            self.assertFalse((dist / f"AmitarGalleryPlayer-{build.APP_VERSION}-Windows-x64-Setup.exe").exists())
            log = (dist / "windows-installer-fallback.log").read_text(encoding="utf-8")
            self.assertIn("compile failed", log)
            self.assertIn("bad script", log)

    def test_linux_desktop_build_rejects_unsupported_native_architectures(self) -> None:
        with mock.patch.object(build.platform, "system", return_value="Linux"), \
             mock.patch.object(build.platform, "machine", return_value="aarch64"):
            with self.assertRaisesRegex(RuntimeError, "x86_64/AMD64"):
                build.require_host("linux")

    def test_windows_desktop_build_rejects_unsupported_native_architectures(self) -> None:
        with mock.patch.object(build.platform, "system", return_value="Windows"), \
             mock.patch.object(build.platform, "machine", return_value="ARM64"):
            with self.assertRaisesRegex(RuntimeError, "x86_64/AMD64"):
                build.require_host("windows")

    def test_build_pipeline_never_applies_automatic_analyzer_rewrites(self) -> None:
        source = (build.ROOT / "tool/build.py").read_text(encoding="utf-8")
        self.assertNotIn('sdk_command("dart", "fix", "--apply")', source)
        self.assertIn('sdk_command("dart", "format", "--output=none", "--set-exit-if-changed", "lib", "test")', source)


if __name__ == "__main__":
    unittest.main()
