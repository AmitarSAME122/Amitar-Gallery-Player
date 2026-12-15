"""Regression tests for the `flutter build windows` Inno Setup install hook."""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class WindowsInstallerCMakeTests(unittest.TestCase):
    def test_installer_defines_quote_paths_that_contain_spaces(self) -> None:
        script = (ROOT / "windows/CreateWindowsInstaller.cmake").read_text(encoding="utf-8")
        self.assertIn('"/DBuildRoot=\\"${AGP_BUNDLE_DIR}\\""', script)
        self.assertIn('"/DOutputDir=\\"${AGP_OUTPUT_DIR}\\""', script)
        self.assertIn('"/DProjectRoot=\\"${AGP_PROJECT_ROOT}\\""', script)
        self.assertIn("WORKING_DIRECTORY \"${AGP_PROJECT_ROOT}\"", script)
        self.assertIn("build/windows/x64/runner/Release", script)
        self.assertIn("Inno Setup 7", script)
        self.assertIn('C:/Program Files/Inno Setup 7/ISCC.exe', script)
        self.assertIn('installer-build.log', script)
        self.assertIn('file(APPEND "${AGP_INSTALLER_LOG}"', script)
        self.assertTrue(script.startswith("cmake_minimum_required(VERSION 3.14)"))

    def test_explicit_inno_setup_7_compiler_path_and_diagnostic_log_are_supported(self) -> None:
        script = (ROOT / "windows/CreateWindowsInstaller.cmake").read_text(encoding="utf-8")
        self.assertIn('set(_AGP_EXPLICIT_ISCC "C:/Program Files/Inno Setup 7/ISCC.exe")', script)
        self.assertIn('if(DEFINED AGP_ISCC_EXECUTABLE AND EXISTS "${AGP_ISCC_EXECUTABLE}")', script)
        self.assertIn('set(AGP_INSTALLER_LOG "${AGP_INSTALLER_LOG_DIR}/installer-build.log")', script)
        self.assertIn('ISCC stdout', script)
        self.assertIn('ISCC stderr', script)
        self.assertIn('PORTABLE SUCCESS:', script)
        self.assertIn('AmitarGalleryPlayer-${AGP_APP_VERSION}-Windows-x64-Portable.zip', script)
        self.assertIn('-E tar cf', script)
        self.assertIn('message(WARNING', script)
        self.assertIn('The portable ZIP is ready', script)

    def test_cmp0175_default_is_set_before_flutter_plugin_subdirectories(self) -> None:
        cmake = (ROOT / "windows/CMakeLists.txt").read_text(encoding="utf-8")
        policy = cmake.index("set(CMAKE_POLICY_DEFAULT_CMP0175 OLD)")
        flutter_subdir = cmake.index("add_subdirectory(${FLUTTER_MANAGED_DIR})")
        plugin_include = cmake.index("include(flutter/generated_plugins.cmake)")
        self.assertLess(policy, flutter_subdir)
        self.assertLess(policy, plugin_include)

    def test_real_cmake_install_hook_preserves_project_paths_with_spaces(self) -> None:
        cmake = shutil.which("cmake")
        if not cmake:
            self.skipTest("CMake is not installed on this host")

        with tempfile.TemporaryDirectory(prefix="agp installer path ") as temp_dir:
            root = Path(temp_dir) / "Amitar Gallery Player Project"
            bundle = root / "build/windows/x64/runner/Release"
            (bundle / "data/flutter_assets").mkdir(parents=True)
            (bundle / "amitar_gallery_player.exe").write_bytes(b"MZ" + bytes(range(256)) * 16)
            (root / "assets/icons").mkdir(parents=True)
            (root / "assets/icons/app-icon.ico").write_bytes(b"ICO")
            (root / "tool/installer").mkdir(parents=True)
            (root / "tool/installer/AmitarGalleryPlayer.iss").write_text("; test script\n", encoding="utf-8")
            (root / "pubspec.yaml").write_text("name: amitar_gallery_player\nversion: 1.0.0+1\n", encoding="utf-8")
            (root / "windows").mkdir()
            shutil.copy2(ROOT / "windows/CreateWindowsInstaller.cmake", root / "windows/CreateWindowsInstaller.cmake")

            fake_bin = Path(temp_dir) / "fake compiler bin"
            fake_bin.mkdir()
            compiler = fake_bin / "ISCC"
            compiler.write_text(
                "#!/usr/bin/env python3\n"
                "import json, os, pathlib, sys\n"
                "args = sys.argv[1:]\n"
                "defines = {}\n"
                "for arg in args:\n"
                "    if arg.startswith('/D') and '=' in arg:\n"
                "        name, value = arg[2:].split('=', 1)\n"
                "        if not (value.startswith('\\\"') and value.endswith('\\\"')):\n"
                "            raise SystemExit('unquoted define: ' + arg)\n"
                "        defines[name] = value[1:-1]\n"
                "required = {'BuildRoot', 'AppVersion', 'OutputDir', 'ProjectRoot'}\n"
                "if set(defines) != required:\n"
                "    raise SystemExit('missing/extra defines: ' + repr(defines))\n"
                "if ' ' not in defines['ProjectRoot'] or ' ' not in defines['BuildRoot']:\n"
                "    raise SystemExit('test paths should contain spaces')\n"
                "out = pathlib.Path(defines['OutputDir'])\n"
                "out.mkdir(parents=True, exist_ok=True)\n"
                "(out / ('AmitarGalleryPlayer-' + defines['AppVersion'] + '-Windows-x64-Setup.exe')).write_bytes(b'MZ' + b'X' * 2048)\n"
                "(pathlib.Path(defines['ProjectRoot']) / 'captured-iscc-args.json').write_text(json.dumps({'args': args, 'defines': defines}), encoding='utf-8')\n",
                encoding="utf-8",
            )
            compiler.chmod(0o755)

            env = os.environ.copy()
            env["PATH"] = str(fake_bin) + os.pathsep + env.get("PATH", "")
            completed = subprocess.run(
                [cmake, f"-DCMAKE_INSTALL_CONFIG_NAME=Release", f"-DCMAKE_INSTALL_PREFIX={bundle}", "-P", str(root / "windows/CreateWindowsInstaller.cmake")],
                cwd=root,
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(completed.returncode, 0, completed.stdout + "\n" + completed.stderr)
            capture = json.loads((root / "captured-iscc-args.json").read_text(encoding="utf-8"))
            self.assertEqual(Path(capture["defines"]["ProjectRoot"]), root)
            self.assertEqual(Path(capture["defines"]["BuildRoot"]), bundle)
            setup = root / "dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Setup.exe"
            self.assertGreater(setup.stat().st_size, 1024)
            portable = root / "dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Portable.zip"
            self.assertGreater(portable.stat().st_size, 1024)
            with zipfile.ZipFile(portable) as archive:
                names = set(archive.namelist())
                self.assertIn("AmitarGalleryPlayer/amitar_gallery_player.exe", names)
                self.assertIn("AmitarGalleryPlayer/data/flutter_assets/", names)
            log = (root / "build/windows/installer/installer-build.log").read_text(encoding="utf-8")
            self.assertIn("PORTABLE SUCCESS:", log)
            self.assertIn("INSTALLER SUCCESS:", log)

    def test_portable_zip_succeeds_when_inno_setup_is_not_installed(self) -> None:
        cmake = shutil.which("cmake")
        if not cmake:
            self.skipTest("CMake is not installed on this host")

        with tempfile.TemporaryDirectory(prefix="agp portable only ") as temp_dir:
            root = Path(temp_dir) / "Amitar Gallery Player Project"
            bundle = root / "build/windows/x64/runner/Release"
            (bundle / "data/flutter_assets").mkdir(parents=True)
            (bundle / "amitar_gallery_player.exe").write_bytes(b"MZ" + bytes(range(256)) * 16)
            (root / "windows").mkdir()
            (root / "pubspec.yaml").write_text(
                "name: amitar_gallery_player\nversion: 1.0.0+1\n", encoding="utf-8"
            )
            shutil.copy2(ROOT / "windows/CreateWindowsInstaller.cmake", root / "windows/CreateWindowsInstaller.cmake")

            env = os.environ.copy()
            env["PATH"] = ""
            completed = subprocess.run(
                [cmake, "-DCMAKE_INSTALL_CONFIG_NAME=Release", f"-DCMAKE_INSTALL_PREFIX={bundle}",
                 "-P", str(root / "windows/CreateWindowsInstaller.cmake")],
                cwd=root,
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(completed.returncode, 0, completed.stdout + "\n" + completed.stderr)
            portable = root / "dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Portable.zip"
            self.assertTrue(portable.is_file())
            self.assertGreater(portable.stat().st_size, 1024)
            self.assertFalse((root / "dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Setup.exe").exists())
            log = (root / "build/windows/installer/installer-build.log").read_text(encoding="utf-8")
            self.assertIn("PORTABLE SUCCESS:", log)
            self.assertIn("INSTALLER SKIPPED:", log)

    def test_installer_compilation_failure_does_not_fail_portable_packaging(self) -> None:
        cmake = shutil.which("cmake")
        if not cmake:
            self.skipTest("CMake is not installed on this host")

        with tempfile.TemporaryDirectory(prefix="agp installer failure ") as temp_dir:
            root = Path(temp_dir) / "Amitar Gallery Player Project"
            bundle = root / "build/windows/x64/runner/Release"
            (bundle / "data/flutter_assets").mkdir(parents=True)
            (bundle / "amitar_gallery_player.exe").write_bytes(b"MZ" + bytes(range(256)) * 16)
            (root / "assets/icons").mkdir(parents=True)
            (root / "assets/icons/app-icon.ico").write_bytes(b"ICO")
            (root / "tool/installer").mkdir(parents=True)
            (root / "tool/installer/AmitarGalleryPlayer.iss").write_text("; test script\n", encoding="utf-8")
            (root / "pubspec.yaml").write_text("name: app\nversion: 1.0.0+1\n", encoding="utf-8")
            (root / "windows").mkdir()
            shutil.copy2(ROOT / "windows/CreateWindowsInstaller.cmake", root / "windows/CreateWindowsInstaller.cmake")
            fake_bin = Path(temp_dir) / "fake compiler"
            fake_bin.mkdir()
            compiler = fake_bin / "ISCC"
            compiler.write_text("#!/usr/bin/env python3\nraise SystemExit(2)\n", encoding="utf-8")
            compiler.chmod(0o755)
            env = os.environ.copy()
            env["PATH"] = str(fake_bin) + os.pathsep + env.get("PATH", "")

            completed = subprocess.run(
                [cmake, "-DCMAKE_INSTALL_CONFIG_NAME=Release", f"-DCMAKE_INSTALL_PREFIX={bundle}",
                 "-P", str(root / "windows/CreateWindowsInstaller.cmake")],
                cwd=root,
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(completed.returncode, 0, completed.stdout + "\n" + completed.stderr)
            self.assertTrue((root / "dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Portable.zip").is_file())
            self.assertFalse((root / "dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Setup.exe").exists())
            log = (root / "build/windows/installer/installer-build.log").read_text(encoding="utf-8")
            self.assertIn("INSTALLER FAILED:", log)

    def test_cmp0175_default_propagates_to_unupdated_plugin_directory(self) -> None:
        cmake = shutil.which("cmake")
        if not cmake:
            self.skipTest("CMake is not installed on this host")
        version = subprocess.run([cmake, "--version"], capture_output=True, text=True, check=True).stdout
        import re
        match = re.search(r"cmake version (\d+)\.(\d+)", version)
        if not match or tuple(map(int, match.groups())) < (3, 31):
            self.skipTest("CMP0175 exists starting with CMake 3.31")

        with tempfile.TemporaryDirectory(prefix="agp cmp0175 ") as temp_dir:
            root = Path(temp_dir)
            (root / "plugin").mkdir()
            (root / "CMakeLists.txt").write_text(
                "cmake_minimum_required(VERSION 3.14)\n"
                "project(PolicyProbe NONE)\n"
                "cmake_policy(VERSION 3.14...3.25)\n"
                "if(POLICY CMP0175)\n"
                "  cmake_policy(SET CMP0175 OLD)\n"
                "  set(CMAKE_POLICY_DEFAULT_CMP0175 OLD)\n"
                "endif()\n"
                "add_subdirectory(plugin)\n",
                encoding="utf-8",
            )
            (root / "plugin/CMakeLists.txt").write_text(
                "cmake_minimum_required(VERSION 3.14)\n"
                "project(UnupdatedPlugin NONE)\n"
                "add_custom_target(plugin_target)\n"
                "add_custom_command(TARGET plugin_target COMMAND ${CMAKE_COMMAND} -E echo plugin)\n",
                encoding="utf-8",
            )
            completed = subprocess.run(
                [cmake, "-S", str(root), "-B", str(root / "build")],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(completed.returncode, 0, completed.stdout + "\n" + completed.stderr)
            self.assertNotIn("Policy CMP0175 is not set", completed.stdout + completed.stderr)


if __name__ == "__main__":
    unittest.main()
