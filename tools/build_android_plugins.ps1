param(
    # Folder with the JDK 17 used for Android builds (defaults to $env:JAVA_HOME).
    [string]$JavaHome = $env:JAVA_HOME,
    # Android SDK folder (defaults to $env:ANDROID_HOME).
    [string]$AndroidSdk = $env:ANDROID_HOME
)

# Builds the WifiDirect, LocalHotspot and NearbyConnections Android plugins
# (src/network/android) and stages the AARs in addons/card29_android_plugins/bin,
# where the addon's export plugin adds them to Android exports.
# Needs the Godot Android build template installed (android/build).

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$pluginsRoot = Join-Path $repoRoot 'src\network\android'
$gradleWrapper = Join-Path $repoRoot 'android\build\gradlew.bat'
$godotLib = Join-Path $repoRoot 'android\build\libs\release\godot-lib.template_release.aar'
$binDir = Join-Path $repoRoot 'addons\card29_android_plugins\bin'

if (-not (Test-Path -LiteralPath $gradleWrapper) -or -not (Test-Path -LiteralPath $godotLib)) {
    throw 'Install the Godot Android build template first (Project > Install Android Build Template).'
}
if ($JavaHome) { $env:JAVA_HOME = $JavaHome }
if ($AndroidSdk) {
    $env:ANDROID_HOME = $AndroidSdk
    $sdkPath = ($AndroidSdk -replace '\\', '/') -replace ':', '\:'
    Set-Content -LiteralPath (Join-Path $pluginsRoot 'local.properties') -Value "sdk.dir=$sdkPath" -Encoding ASCII
}

$plugins = @(
    @{ Module = 'wifi_direct_plugin'; Name = 'WifiDirect' },
    @{ Module = 'local_hotspot_plugin'; Name = 'LocalHotspot' },
    @{ Module = 'nearby_connections_plugin'; Name = 'NearbyConnections' }
)

# javac prints harmless notes (e.g. "uses a deprecated API") to stderr; with
# 'Stop' Windows PowerShell treats those as fatal. Judge by Gradle's exit code.
$ErrorActionPreference = 'Continue'
& $gradleWrapper -p $pluginsRoot --no-daemon assembleRelease 2>&1 | ForEach-Object { "$_" }
$gradleExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($gradleExit -ne 0) {
    throw "Gradle failed while building the Android plugins (exit code $gradleExit)."
}

New-Item -ItemType Directory -Force -Path $binDir | Out-Null
foreach ($plugin in $plugins) {
    $aar = Join-Path $pluginsRoot "$($plugin.Module)\build\outputs\aar\$($plugin.Module)-release.aar"
    if (-not (Test-Path -LiteralPath $aar)) {
        throw "Expected plugin archive was not produced: $aar"
    }
    Copy-Item -LiteralPath $aar -Destination (Join-Path $binDir "$($plugin.Name).aar") -Force
}

Write-Output 'Built the WifiDirect, LocalHotspot and NearbyConnections Android plugins.'
