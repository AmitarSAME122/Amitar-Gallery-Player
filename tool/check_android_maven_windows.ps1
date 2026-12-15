[CmdletBinding()]
param(
    [int]$TimeoutSeconds = 20
)

$ErrorActionPreference = 'Stop'
$agpVersion = '9.3.1'
$officialBase = 'https://dl.google.com/dl/android/maven2'
$androidxConcurrentRelative = 'androidx/concurrent/concurrent-futures/1.1.0/concurrent-futures-1.1.0.jar'
$androidxConcurrentSha256 = '0ce067c514a0d1049d1bebdf709e344ed3266fe9744275682937cdcb13334e9e'
$agpPomRelative = "com/android/tools/build/gradle/$agpVersion/gradle-$agpVersion.pom"
$agpMarkerPomRelative = "com/android/application/com.android.application.gradle.plugin/$agpVersion/com.android.application.gradle.plugin-$agpVersion.pom"
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch {
    # Newer PowerShell/.NET versions may not expose this setter; use their defaults.
}

function Test-MavenPom {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][int]$Timeout,
        [Parameter(Mandatory = $true)][bool]$Required
    )

    try {
        $response = Invoke-WebRequest -Uri $Url -Method Get -TimeoutSec $Timeout -UseBasicParsing -MaximumRedirection 8
        if ([int]$response.StatusCode -ge 200 -and [int]$response.StatusCode -lt 300) {
            Write-Host "[OK] $Name ($($response.StatusCode))" -ForegroundColor Green
            return $true
        }
        Write-Host "[FAIL] $Name (HTTP $($response.StatusCode))" -ForegroundColor Red
        return (-not $Required)
    } catch {
        $status = $null
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
            $status = [int]$_.Exception.Response.StatusCode
        }
        $detail = if ($status) { "HTTP $status" } else { $_.Exception.Message }
        $prefix = if ($Required) { '[FAIL]' } else { '[INFO]' }
        $color = if ($Required) { 'Red' } else { 'Yellow' }
        Write-Host "$prefix $Name ($detail)" -ForegroundColor $color
        return (-not $Required)
    }
}

Write-Host "Checking Android Gradle Plugin $agpVersion and the AndroidX artifact that failed in the build log..." -ForegroundColor Cyan
$mirror = [Environment]::GetEnvironmentVariable('AMITAR_GOOGLE_MAVEN_MIRROR')
if ([string]::IsNullOrWhiteSpace($mirror)) {
    $mirror = 'https://maven.aliyun.com/repository/google'
}
if (-not $mirror.StartsWith('https://', [StringComparison]::OrdinalIgnoreCase)) {
    Write-Host '[FAIL] AMITAR_GOOGLE_MAVEN_MIRROR must use HTTPS.' -ForegroundColor Red
    exit 2
}

function Test-AndroidXJar {
    param([Parameter(Mandatory = $true)][string]$BaseUrl, [Parameter(Mandatory = $true)][string]$Name)
    $temporary = Join-Path ([IO.Path]::GetTempPath()) ("amitar-concurrent-futures-" + [Guid]::NewGuid().ToString('N') + '.jar')
    try {
        $url = "$($BaseUrl.TrimEnd('/'))/$androidxConcurrentRelative"
        Invoke-WebRequest -Uri $url -Method Get -TimeoutSec $TimeoutSeconds -UseBasicParsing -MaximumRedirection 8 -OutFile $temporary
        if (-not (Test-Path -LiteralPath $temporary) -or (Get-Item -LiteralPath $temporary).Length -le 0) {
            throw 'The downloaded JAR is empty.'
        }
        $actual = (Get-FileHash -LiteralPath $temporary -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $androidxConcurrentSha256) {
            throw "SHA-256 mismatch: expected $androidxConcurrentSha256, got $actual"
        }
        Write-Host "[OK] ${Name}: AndroidX concurrent-futures JAR downloaded and checksum verified." -ForegroundColor Green
        return $true
    } catch {
        Write-Host "[FAIL] ${Name}: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    } finally {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
    }
}

$agpPomUrl = "$officialBase/$agpPomRelative"
$agpPomPassed = Test-MavenPom -Name 'Google Maven AGP implementation POM' -Url $agpPomUrl -Timeout $TimeoutSeconds -Required $true
$agpMarkerPomUrl = "$officialBase/$agpMarkerPomRelative"
[void](Test-MavenPom -Name 'Google Maven AGP plugin-marker POM (informational)' -Url $agpMarkerPomUrl -Timeout $TimeoutSeconds -Required $false)
if (-not $agpPomPassed -and -not [string]::IsNullOrWhiteSpace($mirror)) {
    $mirrorAgpPomUrl = "$($mirror.TrimEnd('/'))/$agpPomRelative"
    $agpPomPassed = Test-MavenPom -Name 'Configured trusted mirror: AGP implementation POM' -Url $mirrorAgpPomUrl -Timeout $TimeoutSeconds -Required $true
}
$androidxPassed = Test-AndroidXJar -BaseUrl $officialBase -Name 'Google Maven'
if (-not $androidxPassed) {
    $androidxPassed = Test-AndroidXJar -BaseUrl $mirror -Name 'Google Maven mirror'
}

$repositoryPassed = $agpPomPassed -and $androidxPassed
if (-not $repositoryPassed) {
    Write-Host ''
    Write-Host 'The Android build repository probe did not verify all required artifacts.' -ForegroundColor Red
    Write-Host 'The exact missing artifact is androidx.concurrent:concurrent-futures:1.1.0.'
    Write-Host 'The build tries the configured/default Google-Maven mirror before the canonical Google Maven repository.'
    Write-Host 'Check DNS, proxy, firewall, TLS inspection, and HTTPS access to dl.google.com and maven.aliyun.com.'
    Write-Host 'AMITAR_GOOGLE_MAVEN_MIRROR may override the default third-party Google-Maven mirror; use HTTPS and a provider you trust.'
    exit 1
}

Write-Host ''
Write-Host 'The AGP POM and the previously missing AndroidX JAR are reachable and the JAR SHA-256 is verified.' -ForegroundColor Green
Write-Host 'Refresh Gradle metadata once, then run the app:'
Write-Host '  cd android'
Write-Host '  .\gradlew.bat --stop'
Write-Host '  .\gradlew.bat --refresh-dependencies :app:assembleRelease'
Write-Host '  cd ..'
Write-Host '  flutter build apk --release'
exit 0
