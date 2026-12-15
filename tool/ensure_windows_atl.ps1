[CmdletBinding()]
param(
    [switch]$InstallATL
)

$ErrorActionPreference = 'Stop'
$componentId = 'Microsoft.VisualStudio.Component.VC.ATL'
$requiredRelative = @(
    'atlmfc\include\atlstr.h',
    'atlmfc\include\atlbase.h',
    'atlmfc\lib\x64\atls.lib'
)

function Get-VisualStudioInstallations {
    $programFilesX86 = ${env:ProgramFiles(x86)}
    if ([string]::IsNullOrWhiteSpace($programFilesX86)) {
        $programFilesX86 = 'C:\Program Files (x86)'
    }
    $vswhere = Join-Path $programFilesX86 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) { return @() }
    $paths = & $vswhere -all -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    return @($paths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}

function Test-ATLAtInstallation([string]$installationPath) {
    $toolsetsPath = Join-Path $installationPath 'VC\Tools\MSVC'
    if (-not (Test-Path -LiteralPath $toolsetsPath)) { return $false }
    foreach ($toolset in (Get-ChildItem -LiteralPath $toolsetsPath -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        $allPresent = $true
        foreach ($relative in $requiredRelative) {
            if (-not (Test-Path -LiteralPath (Join-Path $toolset.FullName $relative))) {
                $allPresent = $false
                break
            }
        }
        if ($allPresent) { return $true }
    }
    return $false
}

$installations = @(Get-VisualStudioInstallations)
if ($installations.Count -eq 0) {
    throw "Visual Studio C++ Build Tools were not found. Install Visual Studio 2022 Build Tools with the Desktop development with C++ workload first."
}

foreach ($installation in $installations) {
    if (Test-ATLAtInstallation $installation) {
        Write-Host "ATL is installed and verified in: $installation" -ForegroundColor Green
        exit 0
    }
}

if (-not $InstallATL) {
    throw "ATL is missing. In Visual Studio Installer > Modify > Individual components, install 'C++ ATL for latest v143 build tools (x86 & x64)'. Or rerun this script with -InstallATL. Required: atlstr.h, atlbase.h and x64 atls.lib."
}

$programFilesX86 = ${env:ProgramFiles(x86)}
if ([string]::IsNullOrWhiteSpace($programFilesX86)) { $programFilesX86 = 'C:\Program Files (x86)' }
$installer = Join-Path $programFilesX86 'Microsoft Visual Studio\Installer\vs_installer.exe'
if (-not (Test-Path -LiteralPath $installer)) {
    throw "Visual Studio Installer executable was not found at: $installer"
}
$target = $installations[0]
Write-Host "Requesting ATL installation for: $target" -ForegroundColor Cyan
$process = Start-Process -FilePath $installer -ArgumentList @('modify', '--installPath', $target, '--add', $componentId) -Wait -PassThru
if ($process.ExitCode -ne 0) {
    throw "Visual Studio Installer exited with code $($process.ExitCode). Complete the installer UI, then rerun this script."
}
if (-not (Test-ATLAtInstallation $target)) {
    throw "The installer finished but ATL verification failed. Confirm the latest v143 ATL component is selected, then rerun."
}
Write-Host "ATL installed and verified successfully." -ForegroundColor Green
