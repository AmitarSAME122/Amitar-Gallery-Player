#!/usr/bin/env python3
"""Validate, build and package AmitarGalleryPlayer for one native host at a time."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from datetime import datetime, timezone
from pathlib import Path

from flutter_command import resolve_tool, sdk_command
from bootstrap_platforms import ensure_app_entrypoint, ensure_web_host

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
ENTRYPOINT = "lib/main.dart"
GRADLE_WRAPPER_SHA256 = "497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7"
def read_app_version() -> str:
    pubspec = ROOT / "pubspec.yaml"
    match = re.search(r"(?m)^version:\s*['\"]?(\d+\.\d+\.\d+)\+\d+['\"]?\s*$", pubspec.read_text(encoding="utf-8"))
    if not match:
        raise RuntimeError("pubspec.yaml must declare a semantic version with a build number, e.g. 1.0.0+1.")
    return match.group(1)


APP_VERSION = read_app_version()
TARGETS = {"android", "web", "linux", "windows", "macos", "ios"}


def run(command: list[str], *, cwd: Path = ROOT) -> None:
    print("+", " ".join(str(value) for value in command), flush=True)
    subprocess.run([str(value) for value in command], cwd=cwd, check=True)


def verify_zip(path: Path) -> None:
    with zipfile.ZipFile(path) as archive:
        if not archive.infolist():
            raise RuntimeError(f"Archive is empty: {path}")
        damaged = archive.testzip()
        if damaged is not None:
            raise RuntimeError(f"ZIP integrity check failed at {damaged}: {path}")


def zip_tree(source: Path, output: Path, root_name: str) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=8) as archive:
        for path in sorted(source.rglob("*")):
            if path.is_file():
                archive.write(path, Path(root_name) / path.relative_to(source))
    verify_zip(output)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def windows_cpp_toolchain_available() -> bool:
    """Detect MSVC via PATH, VSINSTALLDIR or Visual Studio Installer vswhere."""
    if shutil.which("cl.exe") or shutil.which("cl"):
        return True
    if os.environ.get("VCToolsInstallDir") and Path(os.environ["VCToolsInstallDir"]).is_dir():
        return True
    program_files_x86 = os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")
    vswhere = Path(program_files_x86) / "Microsoft Visual Studio/Installer/vswhere.exe"
    if not vswhere.is_file():
        return False
    result = subprocess.run(
        [str(vswhere), "-latest", "-products", "*", "-requires",
         "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"],
        cwd=ROOT, check=False, capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    return result.returncode == 0 and bool(result.stdout.strip())


def _atl_files_available(vc_tools_root: Path) -> bool:
    """Return whether one MSVC toolset contains the ATL headers and x64 library."""
    return (
        (vc_tools_root / "atlmfc/include/atlstr.h").is_file()
        and (vc_tools_root / "atlmfc/include/atlbase.h").is_file()
        and (vc_tools_root / "atlmfc/lib/x64/atls.lib").is_file()
    )


def windows_atl_toolchain_available() -> bool:
    """Detect the optional ATL component required by flutter_secure_storage_windows."""
    roots: list[Path] = []
    vctools = os.environ.get("VCToolsInstallDir")
    if vctools:
        roots.append(Path(vctools))

    visual_studio = os.environ.get("VSINSTALLDIR")
    if visual_studio:
        roots.extend(sorted((Path(visual_studio) / "VC/Tools/MSVC").glob("*"), reverse=True))

    program_files_x86 = os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")
    vswhere = Path(program_files_x86) / "Microsoft Visual Studio/Installer/vswhere.exe"
    if vswhere.is_file():
        result = subprocess.run(
            [str(vswhere), "-latest", "-products", "*", "-requires",
             "Microsoft.VisualStudio.Component.VC.ATL", "-property", "installationPath"],
            cwd=ROOT, check=False, capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
        if result.returncode == 0:
            for installation in result.stdout.splitlines():
                if installation.strip():
                    roots.extend(sorted((Path(installation.strip()) / "VC/Tools/MSVC").glob("*"), reverse=True))

    cl_path = shutil.which("cl.exe") or shutil.which("cl")
    if cl_path:
        # Walk upward from the selected compiler; a toolset root contains `atlmfc`.
        roots.extend(Path(cl_path).resolve().parents)

    seen: set[str] = set()
    for root in roots:
        key = str(root).casefold()
        if key in seen:
            continue
        seen.add(key)
        if _atl_files_available(root):
            return True
    return False


def require_host(target: str) -> None:
    host = platform.system().lower()
    machine = platform.machine().lower()
    if target == "windows" and host != "windows":
        raise RuntimeError("Windows desktop builds must run on a Windows host with Visual Studio C++ build tools.")
    if target == "windows" and machine not in {"x86_64", "amd64"}:
        raise RuntimeError(
            "Windows release builds are supported only on x86_64/AMD64 hosts because the bundled "
            "FFmpeg native binaries target x64. ARM64 Windows hosts must use an x64 build runner."
        )
    if target == "windows" and not windows_cpp_toolchain_available():
        raise RuntimeError(
            "Windows desktop build prerequisites are missing. Install Visual Studio 2022 or newer "
            "(or Build Tools) with the 'Desktop development with C++' workload, MSVC x64/x86 tools, "
            "Windows 10/11 SDK, CMake and Ninja. Android and Web builds do not require Visual Studio."
        )
    if target == "windows" and not windows_atl_toolchain_available():
        raise RuntimeError(
            "Windows desktop build requires the optional Visual Studio C++ ATL component because "
            "flutter_secure_storage_windows depends on ATL. Open Visual Studio Installer > Modify > "
            "Individual components and install 'C++ ATL for latest v143 build tools (x86 & x64)'."
        )
    if target in {"macos", "ios"} and host != "darwin":
        raise RuntimeError(f"{target} builds must run on macOS with Xcode installed.")
    if target == "linux" and host != "linux":
        raise RuntimeError("Linux desktop builds must run on Linux with Flutter's GTK/Clang/CMake/Ninja build dependencies.")
    if target == "linux" and machine not in {"x86_64", "amd64"}:
        raise RuntimeError(
            "Linux release builds are supported only on x86_64/AMD64 hosts. The bundled FFmpeg Kit "
            "Linux binaries do not provide an ARM64 target in this project."
        )


def flutter_build(target: str, *args: str) -> None:
    run(sdk_command("flutter", "build", target, *args, "--target", ENTRYPOINT))


def create_deb(source: Path) -> Path | None:
    """Create a conventional Debian package when dpkg-deb is available."""
    dpkg_deb = shutil.which("dpkg-deb")
    if not dpkg_deb:
        return None

    machine = platform.machine().lower()
    # ffmpeg_kit_flutter_new_full 3.x ships Linux x86_64 binaries only.
    # Never label an ARM/i386 package as supported when its native editor runtime is absent.
    architecture = {"x86_64": "amd64", "amd64": "amd64"}.get(machine)
    if architecture is None:
        print(f"Skipping .deb: unsupported Debian architecture mapping for {machine!r}.")
        return None

    with tempfile.TemporaryDirectory(prefix="amitar-deb-") as temp_dir:
        package_root = Path(temp_dir) / "package"
        app_root = package_root / "opt/amitar-gallery-player"
        control = package_root / "DEBIAN"
        desktop = package_root / "usr/share/applications"
        icon_256_dir = package_root / "usr/share/icons/hicolor/256x256/apps"
        icon_512_dir = package_root / "usr/share/icons/hicolor/512x512/apps"
        metainfo = package_root / "usr/share/metainfo"
        app_root.mkdir(parents=True)
        control.mkdir(parents=True)
        desktop.mkdir(parents=True)
        icon_256_dir.mkdir(parents=True)
        icon_512_dir.mkdir(parents=True)
        metainfo.mkdir(parents=True)
        shutil.copytree(source, app_root, dirs_exist_ok=True)
        icon_256 = ROOT / "assets/icons/linux-256.png"
        icon_512 = ROOT / "assets/icons/linux-512.png"
        if not icon_256.is_file() or not icon_512.is_file():
            raise FileNotFoundError("Linux DEB requires both assets/icons/linux-256.png and linux-512.png.")
        shutil.copy2(icon_256, icon_256_dir / "amitar-gallery-player.png")
        shutil.copy2(icon_512, icon_512_dir / "amitar-gallery-player.png")
        (desktop / "amitar-gallery-player.desktop").write_text(
            "[Desktop Entry]\n"
            "Version=1.0\n"
            "Type=Application\n"
            "Name=AmitarGalleryPlayer\n"
            "Name[fa]=آمیتار گالری پلیر\n"
            "GenericName=Media Player\n"
            "GenericName[fa]=پخش‌کننده رسانه\n"
            "Comment=Media library, gallery and player\n"
            "Comment[fa]=مدیریت کتابخانه و پخش رسانه\n"
            "Exec=/opt/amitar-gallery-player/amitar_gallery_player\n"
            "Icon=amitar-gallery-player\n"
            "Terminal=false\n"
            "StartupWMClass=amitar_gallery_player\n"
            "Categories=AudioVideo;Player;Audio;Video;\n",
            encoding="utf-8",
        )
        (metainfo / "com.amitar.AmitarGalleryPlayer.metainfo.xml").write_text(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            "<component type=\"desktop-application\">\n"
            "  <id>com.amitar.AmitarGalleryPlayer</id>\n"
            "  <name>AmitarGalleryPlayer</name>\n"
            "  <summary>Cross-platform media gallery and player</summary>\n"
            "  <metadata_license>CC0-1.0</metadata_license>\n"
            "  <project_license>MIT</project_license>\n"
            "  <description><p>Manage and play authorized photos, videos and audio files.</p></description>\n"
            "  <launchable type=\"desktop-id\">amitar-gallery-player.desktop</launchable>\n"
            "</component>\n",
            encoding="utf-8",
        )
        (control / "control").write_text(
            "Package: amitar-gallery-player\n"
            f"Version: {APP_VERSION}\n"
            f"Architecture: {architecture}\n"
            "Section: sound\n"
            "Priority: optional\n"
            "Maintainer: AmitarGalleryPlayer Maintainers\n"
            "Depends: libgtk-3-0 | libgtk-3-0t64, libmpv2 | libmpv1, libsecret-1-0, libjson-glib-1.0-0\n"
            "Description: Cross-platform media library, gallery and player\n"
            " A media organizer and playback application built with Flutter.\n",
            encoding="utf-8",
        )
        output = DIST / f"AmitarGalleryPlayer-Linux-{architecture}.deb"
        run([dpkg_deb, "--build", "--root-owner-group", str(package_root), str(output)])
    if not output.is_file() or output.stat().st_size <= 0:
        raise RuntimeError("dpkg-deb did not produce a non-empty package.")
    return output


def windows_installer(source: Path) -> Path | None:
    """Build the optional Setup EXE; never discard a valid portable release."""
    compiler = shutil.which("ISCC.exe") or shutil.which("ISCC") or shutil.which("iscc")
    if compiler is None:
        program_files = Path(os.environ.get("ProgramFiles", r"C:\Program Files"))
        program_files_wow = Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)"))
        program_files_w6432 = Path(os.environ.get("ProgramW6432", str(program_files)))
        local_programs = Path(os.environ.get("LOCALAPPDATA", str(Path.home() / "AppData/Local"))) / "Programs"
        candidates = [
            program_files / "Inno Setup 7/ISCC.exe",
            program_files / "Inno Setup 6/ISCC.exe",
            program_files_w6432 / "Inno Setup 7/ISCC.exe",
            program_files_w6432 / "Inno Setup 6/ISCC.exe",
            program_files_wow / "Inno Setup 7/ISCC.exe",
            program_files_wow / "Inno Setup 6/ISCC.exe",
            local_programs / "Inno Setup 7/ISCC.exe",
            local_programs / "Inno Setup 6/ISCC.exe",
        ]
        compiler_path = next((candidate for candidate in candidates if candidate.is_file()), None)
        if compiler_path is not None:
            compiler = str(compiler_path)

    output = DIST / f"AmitarGalleryPlayer-{APP_VERSION}-Windows-x64-Setup.exe"
    output.unlink(missing_ok=True)
    if compiler is None:
        print("WARNING: Inno Setup ISCC.exe was not found; keeping the Windows portable ZIP.")
        return None

    script = ROOT / "tool/installer/AmitarGalleryPlayer.iss"
    command = [
        compiler,
        f'/DBuildRoot="{source.resolve()}"',
        f'/DAppVersion="{APP_VERSION}"',
        f'/DOutputDir="{DIST.resolve()}"',
        f'/DProjectRoot="{ROOT.resolve()}"',
        str(script),
    ]
    print("+", " ".join(command), flush=True)
    try:
        result = subprocess.run(
            command,
            cwd=ROOT,
            check=False,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
    except OSError as error:
        print(f"WARNING: could not start Inno Setup ({error}); portable ZIP remains available.")
        return None

    log = DIST / "windows-installer-fallback.log"
    log.write_text(
        f"Compiler: {compiler}\nCommand exit: {result.returncode}\n"
        f"--- stdout ---\n{result.stdout or ''}\n--- stderr ---\n{result.stderr or ''}\n",
        encoding="utf-8",
    )
    if result.returncode != 0 or not output.is_file() or output.stat().st_size < 1024:
        output.unlink(missing_ok=True)
        print(
            "WARNING: Inno Setup did not create a valid Windows Setup EXE; "
            f"portable ZIP remains available. Diagnostics: {log}"
        )
        return None
    return output


def extract_flutter_android_java_major(doctor_output: str) -> int | None:
    """Return the Java major version reported by `flutter doctor -v`."""
    for line in doctor_output.splitlines():
        if "Java version" not in line:
            continue
        match = re.search(r"\b(?:build\s+)?(\d+)\.\d+", line, flags=re.IGNORECASE)
        if match:
            return int(match.group(1))
    return None


def verify_android_java_runtime() -> None:
    """Fail early unless Flutter selects a JDK supported by the pinned toolchain.

    This application compiles Java/Kotlin bytecode for JVM 21 and deliberately
    requires Flutter to select the project-pinned JDK 21 for consistent local
    and CI builds.
    """
    result = subprocess.run(
        sdk_command("flutter", "doctor", "-v"),
        cwd=ROOT,
        check=False,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    output = f"{result.stdout or ''}\n{result.stderr or ''}"
    major = extract_flutter_android_java_major(output)
    if major is None:
        raise RuntimeError(
            "Could not determine the Java runtime selected by Flutter. Run `flutter doctor -v` "
            "and confirm that the Android toolchain reports Java 21."
        )
    if major != 21:
        raise RuntimeError(
            f"Flutter is using Java {major}, but this project compiles Java/Kotlin bytecode for JVM 21 "
            "and requires JDK 21 for reproducible local and CI builds. "
            "Select an installed JDK 21 for Flutter with `flutter config --jdk-dir <jdk-21-home>`, "
            "then verify the selection with `flutter doctor -v`. The repository does not modify "
            "machine-wide Java, PATH, or terminal settings."
        )
    if result.returncode != 0:
        print(
            "WARNING: `flutter doctor -v` reported other environment issues; a supported JDK 21 runtime was detected. "
            "Review the doctor output before building.",
            file=sys.stderr,
        )


def verify_android_gradle_wrapper() -> None:
    wrapper = ROOT / "android/gradle/wrapper/gradle-wrapper.jar"
    if not wrapper.is_file():
        raise RuntimeError(
            "The verified Gradle Wrapper JAR is missing. Run "
            "`python tool/bootstrap_platforms.py` before an Android build."
        )
    actual = sha256(wrapper)
    if actual != GRADLE_WRAPPER_SHA256:
        raise RuntimeError(
            "Gradle Wrapper JAR SHA-256 mismatch. Run "
            "`python tool/bootstrap_platforms.py` to fetch and verify the official Gradle 9.5.0 wrapper."
        )


def build_target(target: str) -> list[Path]:
    require_host(target)
    if target == "android":
        verify_android_java_runtime()
        verify_android_gradle_wrapper()
        # media_kit_libs_android_video 1.3.8 uses Java URL.openStream() to
        # fetch GitHub release assets. Pre-populate its exact Gradle cache with
        # curl/HTTPS downloads and upstream checksum verification first. This
        # avoids the known 406/timeout path without changing package binaries.
        run([sys.executable, "tool/prepare_media_kit_android_jars.py"])
        flutter_build("apk", "--release", "--split-per-abi")
        flutter_build("appbundle", "--release")
        apk_dir = ROOT / "build/app/outputs/flutter-apk"
        aab_dir = ROOT / "build/app/outputs/bundle/release"
        outputs = sorted(apk_dir.glob("*.apk")) + sorted(aab_dir.glob("*.aab"))
        apks = sorted(apk_dir.glob("*.apk"))
        if not apks or not aab_dir.is_dir() or not sorted(aab_dir.glob("*.aab")):
            raise FileNotFoundError("Android build did not produce at least one APK and one AAB.")
        direct: list[Path] = []
        for item in outputs:
            destination = DIST / item.name
            shutil.copy2(item, destination)
            direct.append(destination)
        archive = DIST / "AmitarGalleryPlayer-Android-packages.zip"
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=8) as bundle:
            for item in direct:
                bundle.write(item, Path("Android") / item.name)
        verify_zip(archive)
        return [*direct, archive]

    if target == "web":
        flutter_build("web", "--release")
        source = ROOT / "build/web"
        if not (source / "index.html").is_file():
            raise FileNotFoundError("Web build did not produce build/web/index.html.")
        output = DIST / "AmitarGalleryPlayer-Web.zip"
        zip_tree(source, output, "AmitarGalleryPlayer-Web")
        return [output]

    if target == "linux":
        flutter_build("linux", "--release")
        candidates = [ROOT / "build/linux/x64/release/bundle"]
        source = next((item for item in candidates if item.is_dir()), None)
        if source is None or not any(source.iterdir()):
            raise FileNotFoundError("Linux release bundle was not found or is empty under build/linux.")
        architecture = source.parent.parent.name
        tar_output = DIST / f"AmitarGalleryPlayer-Linux-{architecture}.tar.gz"
        with tarfile.open(tar_output, "w:gz") as archive:
            archive.add(source, arcname="AmitarGalleryPlayer")
        with tarfile.open(tar_output, "r:gz") as archive:
            members = archive.getmembers()
            if not members or not any(item.isfile() for item in members):
                raise RuntimeError(f"Linux tarball is empty or contains no files: {tar_output}")
        deb_output = create_deb(source)
        return [tar_output, *([deb_output] if deb_output else [])]

    if target == "windows":
        flutter_build("windows", "--release")
        candidates = [
            ROOT / "build/windows/x64/runner/Release",
            ROOT / "build/windows/runner/Release",
            ROOT / "build/windows/x64/Release",
        ]
        source = next(
            (
                item for item in candidates
                if (item / "amitar_gallery_player.exe").is_file()
                and (item / "data/flutter_assets").is_dir()
            ),
            None,
        )
        if source is None:
            raise FileNotFoundError(
                "Windows Release bundle is incomplete: expected amitar_gallery_player.exe "
                "and data/flutter_assets under build/windows/."
            )

        # CMake normally generates this archive during Flutter's INSTALL phase.
        # Recreate it here if the hook was skipped by an IDE/custom generator.
        portable = DIST / f"AmitarGalleryPlayer-{APP_VERSION}-Windows-x64-Portable.zip"
        if not portable.is_file() or portable.stat().st_size < 1024:
            zip_tree(source, portable, "AmitarGalleryPlayer")
        verify_zip(portable)
        with zipfile.ZipFile(portable) as archive:
            names = set(archive.namelist())
            if "AmitarGalleryPlayer/amitar_gallery_player.exe" not in names:
                raise RuntimeError("Windows portable ZIP does not contain the application executable.")
            if not any(name.startswith("AmitarGalleryPlayer/data/flutter_assets/") for name in names):
                raise RuntimeError("Windows portable ZIP does not contain Flutter assets.")

        installer = DIST / f"AmitarGalleryPlayer-{APP_VERSION}-Windows-x64-Setup.exe"
        if not installer.is_file() or installer.stat().st_size < 1024:
            installer = windows_installer(source)
        artifacts = [portable]
        if installer is not None:
            artifacts.insert(0, installer)
        return artifacts

    if target in {"macos", "ios"}:
        if target == "macos":
            flutter_build("macos", "--release")
            search_root = ROOT / "build/macos/Build/Products/Release"
            label = "macOS-unsigned"
        else:
            export_options = os.environ.get("AMITAR_IOS_EXPORT_OPTIONS_PLIST", "").strip()
            if export_options:
                export_plist = Path(export_options).expanduser()
                if not export_plist.is_absolute():
                    export_plist = ROOT / export_plist
                if not export_plist.is_file():
                    raise FileNotFoundError(
                        "AMITAR_IOS_EXPORT_OPTIONS_PLIST points to a missing file: "
                        f"{export_plist}"
                    )
                flutter_build(
                    "ipa", "--release", f"--export-options-plist={export_plist}"
                )
                ipa_files = sorted((ROOT / "build/ios/ipa").glob("*.ipa"))
                if not ipa_files:
                    raise FileNotFoundError(
                        "Signed iOS build completed without producing build/ios/ipa/*.ipa. "
                        "Check Xcode signing identities, provisioning profiles and export options."
                    )
                outputs: list[Path] = []
                for ipa in ipa_files:
                    destination = DIST / ipa.name
                    shutil.copy2(ipa, destination)
                    verify_zip(destination)
                    outputs.append(destination)
                return outputs
            flutter_build("ios", "--release", "--no-codesign")
            search_root = ROOT / "build/ios/iphoneos"
            label = "iOS-unsigned"
        apps = sorted(search_root.glob("*.app")) if search_root.exists() else []
        if not apps:
            raise FileNotFoundError(f"{label} .app bundle not found under {search_root}.")
        if shutil.which("ditto") is None:
            raise RuntimeError("The macOS ditto utility is required to package Apple .app bundles.")
        outputs: list[Path] = []
        for app in apps:
            zip_output = DIST / f"AmitarGalleryPlayer-{label}.zip"
            run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app), str(zip_output)])
            verify_zip(zip_output)
            outputs.append(zip_output)
            if target == "macos":
                dmg_output = DIST / "AmitarGalleryPlayer-macOS-unsigned.dmg"
                run([
                    "hdiutil", "create", "-volname", "AmitarGalleryPlayer",
                    "-srcfolder", str(app), "-ov", "-format", "UDZO", str(dmg_output),
                ])
                if not dmg_output.is_file() or dmg_output.stat().st_size <= 0:
                    raise RuntimeError("hdiutil did not produce a non-empty macOS disk image.")
                outputs.append(dmg_output)
        return outputs

    raise ValueError(f"Unknown target: {target}")


def artifact_notes(artifact_files: list[Path]) -> list[str]:
    """Describe only artifact types that are actually present in the output directory."""
    artifact_names = {item.name for item in artifact_files}
    notes: list[str] = []
    if any(name.endswith(".apk") for name in artifact_names):
        notes.append("Android APKs are direct QA/install packages; production publishing needs the publisher's own upload/release signing configuration.")
    if any(name.endswith(".aab") for name in artifact_names):
        notes.append("Android AAB is a store-upload bundle and cannot be installed directly as an APK.")
    if any(name.endswith(".exe") and "Windows-x64-Setup" in name for name in artifact_names):
        notes.append("Windows Setup EXE is not Authenticode-signed unless the publisher signs it separately.")
    if any("Windows-x64-Portable.zip" in name for name in artifact_names):
        notes.append("Windows portable ZIP contains the complete Flutter Release bundle; the target PC still needs a compatible Microsoft Visual C++ runtime unless the runtime DLLs are deployed app-locally.")
    if any(name.endswith(".deb") for name in artifact_names):
        notes.append("Linux .deb declares runtime dependencies; validate installation on each target distribution.")
    if any("Linux-" in name and name.endswith(".tar.gz") for name in artifact_names):
        notes.append("Linux TAR.GZ is a portable bundle and depends on compatible host runtime libraries.")
    if any(name.endswith(".dmg") or "macOS-unsigned" in name for name in artifact_names):
        notes.append("macOS DMG/APP outputs are unsigned and not notarized unless a separate publisher signing workflow is configured.")
    if any(name.endswith(".ipa") for name in artifact_names):
        notes.append("An iOS IPA was exported using publisher-provided Xcode export options; verify its signing identity and provisioning profile before distribution.")
    elif any("iOS-unsigned" in name for name in artifact_names):
        notes.append("iOS output is an unsigned .app archive, not an installable IPA; Apple signing and provisioning are required for device installation and distribution.")
    if any("Web.zip" in name for name in artifact_names):
        notes.append("Web output is a static site bundle; serve it from HTTPS for secure browser APIs where required.")
    return notes


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=sorted(TARGETS | {"all"}), nargs="?", default="all")
    parser.add_argument("--skip-bootstrap", action="store_true", help="Do not generate/check native and web host folders.")
    parser.add_argument("--skip-checks", action="store_true", help="Skip dependency resolution, formatting, analysis and tests.")
    parser.add_argument("--keep-dist", action="store_true", help="Keep artifacts created by earlier build.py calls in dist/.")
    args = parser.parse_args()

    try:
        ensure_app_entrypoint()
        ensure_web_host()
        flutter_executable = resolve_tool("flutter")
        dart_executable = resolve_tool("dart")
    except FileNotFoundError as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 2
    entrypoint = ROOT / ENTRYPOINT
    if not entrypoint.is_file():
        print(f"ERROR: Flutter app entrypoint missing: {ENTRYPOINT}", file=sys.stderr)
        return 2
    if DIST.exists() and not args.keep_dist:
        shutil.rmtree(DIST)
    DIST.mkdir(parents=True, exist_ok=True)

    if not args.skip_bootstrap:
        run([sys.executable, "tool/bootstrap_platforms.py"])
    if not args.skip_checks:
        run(sdk_command("flutter", "pub", "get"))
        # Builds are validation operations: never rewrite source with analyzer quick-fixes
        # or silently reformat files. Developers must apply and review fixes explicitly.
        run(sdk_command("dart", "format", "--output=none", "--set-exit-if-changed", "lib", "test"))
        run(sdk_command("flutter", "analyze", "--fatal-infos"))
        run(sdk_command("flutter", "test", "--reporter", "expanded"))

    run(sdk_command("dart", "run", "flutter_launcher_icons"))
    run([sys.executable, "tool/verify_platform_icons.py"])

    if args.target == "all":
        host = platform.system().lower()
        selected = ["android", "web"]
        if host == "linux":
            if platform.machine().lower() in {"x86_64", "amd64"}:
                selected.append("linux")
            else:
                print("Skipping Linux desktop target: this project ships FFmpeg Kit Linux x86_64 binaries only.")
        elif host == "windows":
            if platform.machine().lower() not in {"x86_64", "amd64"}:
                print("Skipping Windows desktop target: this project ships FFmpeg Kit Windows x64 binaries only.")
            elif windows_cpp_toolchain_available() and windows_atl_toolchain_available():
                selected.append("windows")
            elif not windows_cpp_toolchain_available():
                print("Skipping Windows desktop target: Visual Studio C++ Build Tools are not installed. Android and Web will still be built.")
            else:
                print("Skipping Windows desktop target: the Visual Studio C++ ATL component required by secure storage is not installed. Android and Web will still be built.")
        elif host == "darwin":
            selected.extend(["macos", "ios"])
        else:
            raise RuntimeError(f"Unsupported build host: {host}")
    else:
        selected = [args.target]

    outputs: list[Path] = []
    for target in selected:
        outputs.extend(build_target(target))

    flutter_version = subprocess.run(
        sdk_command("flutter", "--version"), cwd=ROOT, check=True, capture_output=True, text=True
    ).stdout.splitlines()[0]
    artifact_files = sorted(
        item for item in DIST.iterdir()
        if item.is_file() and item.name not in {"BUILD-MANIFEST.json", "SHA256SUMS.txt"}
    )
    notes = artifact_notes(artifact_files)

    manifest = {
        "application": "AmitarGalleryPlayer",
        "version": APP_VERSION,
        "entrypoint": ENTRYPOINT,
        "built_at_utc": datetime.now(timezone.utc).isoformat(),
        "host": platform.platform(),
        "python": platform.python_version(),
        "flutter": flutter_version,
        "artifacts": [
            {"file": item.name, "bytes": item.stat().st_size, "sha256": sha256(item)}
            for item in artifact_files
        ],
        "notes": notes,
    }
    (DIST / "BUILD-MANIFEST.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    sums = "".join(
        f"{sha256(item)}  {item.name}\n"
        for item in artifact_files
    )
    (DIST / "SHA256SUMS.txt").write_text(sums, encoding="utf-8")
    print("\nBuild artifacts:")
    for item in outputs:
        print(f"  {item.relative_to(ROOT)} ({item.stat().st_size:,} bytes; SHA-256 {sha256(item)})")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (subprocess.CalledProcessError, OSError, RuntimeError, ValueError) as error:
        print(f"BUILD FAILED: {error}", file=sys.stderr)
        raise SystemExit(1)
