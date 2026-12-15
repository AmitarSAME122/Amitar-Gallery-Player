[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$RepoRoot,

    [string]$BaseBranch = "Amitar",

    [string]$UpdateBranch = "refresh/AmitarGalleryPlayer-1.0.0",

    [switch]$Publish
)

$ErrorActionPreference = "Stop"
$SourceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ResolvedRepoRoot = (Resolve-Path $RepoRoot).Path

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )
    & $FilePath @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed ($LASTEXITCODE): $FilePath $($Arguments -join ' ')"
    }
}

$separator = [IO.Path]::DirectorySeparatorChar
$repoPrefix = $ResolvedRepoRoot.TrimEnd('\', '/') + $separator
$sourcePrefix = $SourceRoot.TrimEnd('\', '/') + $separator
if ($SourceRoot.Equals($ResolvedRepoRoot, [StringComparison]::OrdinalIgnoreCase) -or
    $SourceRoot.StartsWith($repoPrefix, [StringComparison]::OrdinalIgnoreCase) -or
    $ResolvedRepoRoot.StartsWith($sourcePrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Extract the release ZIP outside the Git clone; source and clone must be separate directories."
}

$gitRoot = (& git -C $ResolvedRepoRoot rev-parse --show-toplevel 2>$null).Trim()
if ($LASTEXITCODE -ne 0 -or -not $gitRoot) {
    throw "RepoRoot is not a valid Git clone."
}
if ((Resolve-Path $gitRoot).Path -ne $ResolvedRepoRoot) {
    throw "RepoRoot must point to the top-level directory of the Git clone."
}

$currentBranch = (& git -C $ResolvedRepoRoot branch --show-current).Trim()
if ($LASTEXITCODE -ne 0 -or $currentBranch -ne $BaseBranch) {
    throw "Checkout '$BaseBranch' before running this script. Current branch: '$currentBranch'."
}

$workingTree = (& git -C $ResolvedRepoRoot status --porcelain --untracked-files=normal).Trim()
if ($LASTEXITCODE -ne 0 -or $workingTree) {
    throw "The Git working tree must be clean. Commit or stash existing work first.`n$workingTree"
}

$origin = (& git -C $ResolvedRepoRoot remote get-url origin).Trim()
if ($LASTEXITCODE -ne 0 -or $origin -notmatch 'github\.com[:/]AmitarSAME122/Amitar-Gallery-Player(?:\.git)?$') {
    throw "The origin remote is not AmitarSAME122/Amitar-Gallery-Player: $origin"
}

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$backupBranch = "backup/$BaseBranch-before-1.0.0-$timestamp"
& git -C $ResolvedRepoRoot branch $backupBranch
if ($LASTEXITCODE -ne 0) { throw "Could not create backup branch '$backupBranch'." }
& git -C $ResolvedRepoRoot switch --create $UpdateBranch
if ($LASTEXITCODE -ne 0) { throw "Could not create update branch '$UpdateBranch'." }

Push-Location $ResolvedRepoRoot
try {
    $python = (Get-Command python -ErrorAction Stop).Source
    Invoke-Checked -FilePath $python -Arguments @(
        (Join-Path $SourceRoot "tool/apply_release_snapshot.py"),
        "--source", $SourceRoot,
        "--repo-root", $ResolvedRepoRoot,
        "--apply"
    )

    # Resolve all Dart packages before the strict source/lock contract runs.
    Invoke-Checked -FilePath $python -Arguments @("tool/run_sdk.py", "flutter", "pub", "get")
    Invoke-Checked -FilePath $python -Arguments @("tool/run_sdk.py", "dart", "format", "lib", "test")
    Invoke-Checked -FilePath $python -Arguments @("tool/run_sdk.py", "flutter", "analyze", "--fatal-infos")
    Invoke-Checked -FilePath $python -Arguments @("tool/run_sdk.py", "flutter", "test", "--reporter", "expanded")
    Invoke-Checked -FilePath $python -Arguments @("tool/validate_source_contracts.py", "--require-resolved-editors")
    Invoke-Checked -FilePath $python -Arguments @("tool/check_release_version.py")
    Invoke-Checked -FilePath $python -Arguments @("tool/update_source_checksums.py")
    Invoke-Checked -FilePath $python -Arguments @("tool/verify_source_checksums.py")

    Invoke-Checked -FilePath "git" -Arguments @("add", "-A")
    Invoke-Checked -FilePath "git" -Arguments @("diff", "--cached", "--check")
    & git status --short

    if (-not $Publish) {
        Write-Host "Validation succeeded. No commit or push was performed." -ForegroundColor Green
        Write-Host "Review the staged diff. Do not rerun this script on this branch; publish manually with:" 
        Write-Host "  git commit -m `"fix: complete AmitarGalleryPlayer 1.0.0 media workspace`""
        Write-Host "  git push -u origin $UpdateBranch"
        return
    }

    $stagedDiff = (& git diff --cached --quiet; $LASTEXITCODE)
    if ($stagedDiff -eq 0) {
        Write-Host "No source changes are staged; nothing to publish." -ForegroundColor Yellow
        return
    }

    Invoke-Checked -FilePath "git" -Arguments @("commit", "-m", "fix: complete AmitarGalleryPlayer 1.0.0 media workspace")
    Invoke-Checked -FilePath "git" -Arguments @("push", "-u", "origin", $UpdateBranch)

    $gh = Get-Command gh -ErrorAction SilentlyContinue
    if ($gh) {
        Invoke-Checked -FilePath $gh.Source -Arguments @(
            "pr", "create",
            "--repo", "AmitarSAME122/Amitar-Gallery-Player",
            "--base", $BaseBranch,
            "--head", $UpdateBranch,
            "--title", "AmitarGalleryPlayer 1.0.0 — media player and MDI fixes",
            "--body", "Automated source refresh for the pinned 1.0.0 release. Includes media-pane lifecycle, responsive MDI workspace, centered About surfaces, localization regression coverage and source checksum updates. Please wait for the complete CI build matrix before merging."
        )
    } else {
        Write-Host "Branch pushed. Install/authenticate GitHub CLI, then open a PR:" -ForegroundColor Green
        Write-Host "https://github.com/AmitarSAME122/Amitar-Gallery-Player/compare/$BaseBranch...$UpdateBranch?expand=1"
    }
} finally {
    Pop-Location
}
