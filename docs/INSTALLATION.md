# Installation

## Local candidate

The signed 1.0.0 candidate APK is available in this checkout at:

release/v1.0.0/29-Cards-v1.0.0-Android.apk

It is a private candidate build, not a public release. Package ID: com.revmax.twentynine. Minimum Android version: 8.0 (API 26). Architectures: ARM64 and x86_64.

Before transfer or installation, verify the file against release/v1.0.0/29-Cards-v1.0.0-Android.apk.sha256. The SHA-256 is:

61EC3476610A119D11F62466882C6AD3930E89D84005EB30E708AAB9D2EB70D5

On Windows, compare it with this PowerShell command:

    Get-FileHash .\29-Cards-v1.0.0-Android.apk -Algorithm SHA256

To install privately, copy the APK to the Android device, open it, and allow installation from that file source if prompted. This build has not yet been installed or launched on a physical device.

## Multiplayer

LAN, hotspot, Wi-Fi Direct, and Nearby Connections need compatible local network/device support. WebRTC needs an operator-hosted signaling relay and suitable ICE servers; the default signaling URL is a placeholder. No transport has been verified between physical devices for this build.
