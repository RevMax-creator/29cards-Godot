# 29 Cards

29 Cards is a portrait-oriented digital version of the traditional four-player partnership trick-taking game. This Godot project includes solo play against AI opponents, bidding and trick scoring, player settings, audio, and multiplayer code.

> **Release status:** A signed Android 1.0.0 APK has been generated and statically verified locally. It has not been installed or tested on a physical Android device and has not been published. Public redistribution remains blocked pending confirmation of project and bundled artwork rights. See the [release checklist](docs/RELEASE_CHECKLIST.md).

## Features

- Four-seat partnership play with bidding, hidden trump, follow-suit, trick scoring, and match progression.
- Solo play against AI, with Casual, Standard, and Master difficulty choices.
- Player profile, audio controls, haptics setting, and saved solo-game support.
- Multiplayer session and transport code for LAN/ENet, WebRTC, Android hotspot, Wi-Fi Direct, and Nearby Connections. The Android transports and WebRTC service configuration still need physical-device testing.

Feature descriptions refer to the project code and UI; they do not imply that every transport has passed device acceptance testing.

## Android candidate

The locally generated APK candidate is at `release/v1.0.0/29-Cards-v1.0.0-Android.apk`. A signed AAB is also available locally in the same release directory. The candidate targets package `com.revmax.twentynine`, Android 8.0 or later (API 26), and ARM64 or x86_64 devices. Installation guidance and the matching SHA-256 value are in [docs/INSTALLATION.md](docs/INSTALLATION.md) and the release asset directory.

This APK is for the private handoff requested by the project owner. It is not a public download. The project license restricts redistribution, and some visual asset rights still need review.

## Development

The project uses Godot 4.7.2. See [Android build instructions](docs/BUILDING_ANDROID.md) for the export preset, Android plugin build, SDK versions, and release signing setup.

| Area | Responsibility |
| --- | --- |
| src/domain/ | Cards, rules, bidding, tricks, and scoring |
| src/ai/ | AI decisions and difficulty strategies |
| src/network/ | Multiplayer sessions, protocol, and transports |
| src/network/android/ | Hotspot, Wi-Fi Direct, and Nearby Connections plugins |
| src/persistence/ | Local save and restore |
| src/ui/ | Screens, table, cards, and theme |
| assets/ | Card artwork, avatars, splash artwork, and audio |
| tests/ | Automated rules, QA, and networking suites |
| signaling_server/ | Optional WebSocket signaling relay source |

## Verification

All listed automated suites passed during this preparation:

| Suite | Result |
| --- | ---: |
| Production test suite | 85 passed |
| Audit/QA | 59 passed |
| Card table | Passed |
| Audio assets | 47 passed |
| M3 acceptance | 30 passed |
| Mixed multiplayer | 34 passed |
| Network protocol | 13 passed |
| Network session | 19 passed |
| Pass 22.15 | 6 passed |
| Pass 22.16 | 11 passed |
| Responsive viewports | Passed |

These include simulated multiplayer checks, not device-to-device testing. No Android device was connected for installation, launch, audio, or gameplay verification.

## Privacy and networking

The game stores player profile, settings, and solo-match state in Godot's local user storage. Multiplayer sends player display names and game/session messages over the selected transport. WebRTC requires an operator-hosted signaling relay and suitable ICE configuration; the default signaling URL is a placeholder. No standalone privacy policy is present.

## License and repository information

The project code uses the restrictive Personal and Non-Commercial Use License in [LICENSE.md](LICENSE.md); it does not grant general public redistribution rights. Third-party assets remain subject to their own terms. The audio manifest records sources and claimed terms for many audio files, but visual asset provenance is incomplete. The card fan addon's README claims MIT terms; verify and include its license text before public release.

Suggested GitHub description: **Godot project for a portrait 29-card partnership trick-taking game, with Android multiplayer code.**

Suggested topics after rights and runtime validation: godot, godot-engine, gdscript, card-game, trick-taking-game, 29-card-game, android, multiplayer.
