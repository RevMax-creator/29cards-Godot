# Building for Android

## Verified configuration

The 1.0.0 APK was exported with Godot 4.7.2 and matching Android templates, JDK 17, Android SDK platform 36, build tools 36.1.0, and NDK 29.0.14206865. Google Android SDK licenses were accepted for this build.

The tracked export_presets.cfg configures package com.revmax.twentynine, app name 29 Cards, version name 1.0.0, version code 1, minimum API 26, target API 36, and ARM64/x86_64. The release key uses alias revmax-release and certificate subject CN=revmax creator. The export includes the Nearby Connections, Wi-Fi Direct, and local hotspot plugins and their network permissions. WebRTC Android release libraries are included for ARM64 and x86_64.

## Build prerequisites

1. Install Godot 4.7.2 and its matching Android export templates.
2. Install JDK 17 and Android SDK platform 36, build tools 36.1.0, and NDK 29.0.14206865. Set JAVA_HOME, ANDROID_HOME, and ANDROID_SDK_ROOT for your local installations.
3. In Godot, install the Android build template (Project > Install Android Build Template).
4. Create a release keystore controlled by the project owner. Configure its path and password in the local Godot export credentials. Never commit the keystore or password.
5. From PowerShell at the repository root, build and stage the Android plugin archives:

    .\tools\build_android_plugins.ps1

The script compiles each release AAR, copies it and its .gdap descriptor to the root Android plugin directory, and adds the modules to the generated Gradle settings.

## Export

Set the Godot console executable path and Java/Android environment variables for your machine, then run:

    & 'C:\path\to\Godot_v4.7.2-stable_win64_console.exe' --headless --path . --export-release Android 'release/v1.0.0/29-Cards-v1.0.0-Android.apk'

To create an AAB, set Gradle Build > Export Format to AAB in the same signed Android preset and export to the .aab path; return the preset to APK for APK exports.

The local export preset refers to release/private/revmax-cards-release.p12, which is intentionally ignored by Git. Store that key and its password in a secure owner-controlled backup; losing it prevents signing updates with the same app identity. Godot's local export credentials are kept under .godot/ and are ignored.

## Validation

Check the package name, version, Android APIs, architectures, requested permissions, native libraries, and signature with Android SDK tools. Calculate a SHA-256 checksum from the final APK. Install and launch on a physical device before describing the build as device-tested. Test complete solo play, persistence, audio, and each multiplayer transport separately. See the release checklist.
