[CmdletBinding()]
param(
    [switch]$BuildAndroid,
    [switch]$BuildWindows
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
Push-Location $projectRoot
try {
    function Invoke-Checked {
        param(
            [Parameter(Mandatory = $true)][string]$Executable,
            [Parameter(Mandatory = $true)][string[]]$Arguments,
            [Parameter(Mandatory = $true)][string]$Label
        )
        Write-Host "`n=== $Label ===" -ForegroundColor Cyan
        & $Executable @Arguments
        if ($LASTEXITCODE -ne 0) {
            throw "$Label failed with exit code $LASTEXITCODE. See the command output above."
        }
    }

    foreach ($tool in @('flutter', 'dart', 'java', 'javac')) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "Required command '$tool' was not found in PATH. Configure Flutter/Dart and JDK 21, then reopen PowerShell."
        }
    }

    $flutterMachine = (& flutter --version --machine | Out-String)
    if ($LASTEXITCODE -ne 0) { throw 'flutter --version --machine failed.' }
    $sdk = $flutterMachine | ConvertFrom-Json
    $flutterVersion = [version]([regex]::Match($sdk.frameworkVersion, '^\d+\.\d+\.\d+').Value)
    $dartVersion = [version]([regex]::Match($sdk.dartSdkVersion, '^\d+\.\d+\.\d+').Value)
    if ($flutterVersion -lt [version]'3.50.2') {
        throw "Flutter $($sdk.frameworkVersion) is too old. This source requires Flutter 3.50.2 or newer stable; bundled Dart must be at least 3.14.2."
    }
    if ($dartVersion -lt [version]'3.14.2') {
        throw "Dart $($sdk.dartSdkVersion) is too old. Dart 3.14.2 or newer is required."
    }
    if ($sdk.channel -ne 'stable') {
        throw "Flutter channel '$($sdk.channel)' is not the stable channel. Switch to stable before validating the release."
    }
    Write-Host "Flutter $($sdk.frameworkVersion) / Dart $($sdk.dartSdkVersion) ($($sdk.channel))" -ForegroundColor Green

    $doctor = (& flutter doctor -v 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) { Write-Warning 'flutter doctor reported environment issues; continuing only after checking the Android Java selection.' }
    $javaVersionMatch = [regex]::Match($doctor, '(?im)Java version[^\r\n]*?\b(?<major>\d+)\.\d+')
    if (-not $javaVersionMatch.Success -or [int]$javaVersionMatch.Groups['major'].Value -ne 21) {
        throw "Flutter is not using JDK 21 for Android. Select an installed JDK 21 with: flutter config --jdk-dir <jdk-21-home>; then reopen the terminal and rerun flutter doctor -v."
    }
    $javaOutput = (& java -version 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0 -or $javaOutput -notmatch '(?im)version\s+"?21\.') {
        throw 'The terminal java command is not JDK 21. Select the installed JDK 21 in your own development environment; this repository does not change system Java or terminal settings.'
    }
    Write-Host 'JDK 21 is active in Flutter and terminal.' -ForegroundColor Green

    $settings = Get-Content -Raw 'android/settings.gradle.kts'
    $wrapper = Get-Content -Raw 'android/gradle/wrapper/gradle-wrapper.properties'
    $appGradle = Get-Content -Raw 'android/app/build.gradle.kts'
    if ($settings -notmatch 'com\.android\.application"\) version "9\.3\.1"' -or
        $settings -notmatch 'org\.jetbrains\.kotlin\.android"\) version "2\.4\.20"' -or
        $wrapper -notmatch 'gradle-9\.5\.0-bin\.zip' -or
        $wrapper -notmatch 'distributionSha256Sum=553c78f50dafcd54d65b9a444649057857469edf836431389695608536d6b746' -or
        $appGradle -notmatch 'VERSION_21' -or $appGradle -notmatch 'JvmTarget\.JVM_21') {
        throw 'Android build configuration does not match the pinned AGP 9.3.1 / Gradle 9.5.0 / KGP 2.4.20 / JDK 21 / JVM 21 toolchain.'
    }

    Invoke-Checked -Executable 'dart' -Arguments @('format', 'lib', 'test') -Label 'Dart format'
    Invoke-Checked -Executable 'flutter' -Arguments @('pub', 'get') -Label 'Resolve dependencies and regenerate pubspec.lock'
    if (Get-Command python -ErrorAction SilentlyContinue) {
        Invoke-Checked -Executable 'python' -Arguments @('tool/validate_source_contracts.py', '--require-resolved-editors') -Label 'Validate resolved package/source contracts'
    }
    Invoke-Checked -Executable 'flutter' -Arguments @('analyze', '--fatal-warnings', '--fatal-infos') -Label 'Flutter static analysis'
    Invoke-Checked -Executable 'flutter' -Arguments @('test', '--reporter', 'expanded') -Label 'Flutter regression tests'
    Invoke-Checked -Executable 'flutter' -Arguments @('build', 'web', '--release', '--web-content-hash') -Label 'Web release build'

    if ($BuildAndroid) {
        if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
            throw 'Python is required to fetch and verify the Gradle Wrapper JAR before Android builds.'
        }
        Invoke-Checked -Executable 'python' -Arguments @('tool/bootstrap_platforms.py', '--skip-host-generation') -Label 'Prepare Android hosts and verify Gradle Wrapper'
        Invoke-Checked -Executable 'flutter' -Arguments @('build', 'apk', '--release', '--split-per-abi', '--target', 'lib/AmitarGalleryPlayer.dart') -Label 'Android release APKs'
        Invoke-Checked -Executable 'flutter' -Arguments @('build', 'appbundle', '--release', '--target', 'lib/AmitarGalleryPlayer.dart') -Label 'Android release App Bundle'
    }
    if ($BuildWindows) {
        Invoke-Checked -Executable 'flutter' -Arguments @('build', 'windows', '--release', '--target', 'lib/AmitarGalleryPlayer.dart') -Label 'Windows desktop release build'
    }

    Write-Host "`nSUCCESS: all requested validation/build stages completed." -ForegroundColor Green
}
finally {
    Pop-Location
}
