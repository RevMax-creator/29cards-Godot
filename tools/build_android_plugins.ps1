param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$androidBuild = Join-Path $repoRoot 'android\build'
$gradleWrapper = Join-Path $androidBuild 'gradlew.bat'

if (-not (Test-Path -LiteralPath $gradleWrapper)) {
    throw 'Install the Godot Android build template first (Project > Install Android Build Template).'
}

$plugins = @(
    @{ Project = 'nearby_connections_plugin'; Name = 'NearbyConnections' },
    @{ Project = 'wifi_direct_plugin'; Name = 'WifiDirect' },
    @{ Project = 'local_hotspot_plugin'; Name = 'LocalHotspot' }
)

$settingsPath = Join-Path $androidBuild 'settings.gradle'
$settingsText = Get-Content -LiteralPath $settingsPath -Raw
$moduleSettings = @(
    "include ':nearby_connections_plugin'`r`nproject(':nearby_connections_plugin').projectDir = file('../../src/network/android/nearby_connections_plugin')",
    "include ':wifi_direct_plugin'`r`nproject(':wifi_direct_plugin').projectDir = file('../../src/network/android/wifi_direct_plugin')",
    "include ':local_hotspot_plugin'`r`nproject(':local_hotspot_plugin').projectDir = file('../../src/network/android/local_hotspot_plugin')"
)
foreach ($plugin in $plugins) {
    if ($settingsText -notmatch "include\s+['`"]:$($plugin.Project)['`"]") {
        Add-Content -LiteralPath $settingsPath -Value ($moduleSettings | Where-Object { $_ -like "include ':$($plugin.Project)'*" }) -Encoding UTF8
    }
}

$tasks = $plugins | ForEach-Object { ":$($_.Project):assembleRelease" }
Push-Location $repoRoot
try {
    & $gradleWrapper -p $androidBuild --no-daemon @tasks
    if ($LASTEXITCODE -ne 0) {
        throw "Gradle failed while building Android plugins (exit code $LASTEXITCODE)."
    }

    foreach ($plugin in $plugins) {
        $module = Join-Path $repoRoot "src\network\android\$($plugin.Project)"
        $sourceAar = Join-Path $module "build\outputs\aar\$($plugin.Project)-release.aar"
        if (-not (Test-Path -LiteralPath $sourceAar)) {
            throw "Expected plugin archive was not produced: $sourceAar"
        }

        $pluginDir = Join-Path $repoRoot 'android\plugins'
        New-Item -ItemType Directory -Force -Path $pluginDir | Out-Null
        Copy-Item -LiteralPath $sourceAar -Destination (Join-Path $pluginDir "$($plugin.Name)Plugin.aar") -Force
        Copy-Item -LiteralPath (Join-Path $module 'plugin.gdap') -Destination (Join-Path $pluginDir "$($plugin.Name).gdap") -Force
    }
}
finally {
    Pop-Location
}

Write-Output 'Built and staged the NearbyConnections, WifiDirect, and LocalHotspot Android plugins.'
