<div align="center">

<img src="docs/assets/banner.svg" alt="androtv-connect — animated banner showing a swipe-to-power phone remote" width="100%" />

<br/>

### Your TV remote, reimagined — locally, privately, beautifully.

A local-first Android app that turns your phone into a complete **Android TV / Google TV** remote with a gesture touchpad, gyroscope air mouse, presenter controls, voice assistant, phone keyboard text entry, app launcher, game controls, and Cast sharing — all over your own Wi-Fi.

<br/>

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?style=for-the-badge&logo=dart&logoColor=white)](https://dart.dev)
[![Android](https://img.shields.io/badge/Android-3DDC84?style=for-the-badge&logo=android&logoColor=white)](https://www.android.com)
[![Remote v2](https://img.shields.io/badge/Protocol-Remote%20v2-137C73?style=for-the-badge)](https://github.com/Eshwar02/androtv-connect)
[![Tests](https://img.shields.io/badge/Tests-38%20passing-22E06B?style=for-the-badge&logo=checkmarx&logoColor=white)](https://github.com/Eshwar02/androtv-connect)
[![Local only](https://img.shields.io/badge/Cloud-None-FF2D2D?style=for-the-badge&logo=icloud&logoColor=white)](#-security--privacy)

<br/>

[**Features**](#-feature-showcase) · [**Modes**](#-modes--controls) · [**Architecture**](#-architecture) · [**Get Started**](#-getting-started) · [**Roadmap**](#-roadmap)

</div>

---

## ✨ Overview

**androtv-connect** is a Flutter remote for **Android TV and Google TV** built on the native **Android TV Remote v2** protocol. No TV-side app. No companion service. No accounts. No cloud. Just your phone, your TV, and your local network.

> **Why it feels different**
>
> Most TV remotes make you stab at tiny arrow buttons. androtv-connect gives you a calm, responsive surface: **swipe to navigate, tilt to point, tap to select, speak to search, type on the TV, launch apps, game with a virtual pad, and cast media** — while still keeping classic buttons one tap away.

Built carefully for low-end phones:
- Touchpad navigation works **without any sensors**
- Gyro features appear **only when the phone reports a gyroscope**
- Key emission is **rate-limited** with deadzones and direction locks
- Microphone and sensors are **never kept alive in the background**

---

## 🚀 Feature Showcase

| | Feature | What it does |
|---|---|---|
| 🎬 | **Swipe-to-power splash** | An animated remote powers on as you swipe up — with gradient sweep, glowing LEDs, haptics, and a tap fallback for accessibility. Respects reduced-motion settings. |
| 🎮 | **Digital remote** | Classic D-pad, Select, Back, Home, Power, Mute, Volume, Play/Pause, and an Assistant mic key — all with TalkBack-friendly labels. |
| 👆 | **Touchpad mode** | Swipe in any direction to send D-pad keys, tap to select, and two-finger scroll to send Page Up/Page Down. Direction-locked and rate-limited. |
| 🌀 | **Air mouse** | Optional gyroscope input converts natural hand tilt into relative D-pad navigation with deadzone filtering and sensitivity scaling. Shown only if hardware exists. |
| 🎤 | **TV voice assistant** | Tap the Assistant key to open the TV's voice session with `KEYCODE_SEARCH`, then stream phone microphone audio (16-bit, 8 kHz, mono PCM) over TLS. |
| 📽️ | **Presenter mode** | Big Previous/Next slide buttons, swipe/tap slide control, optional gyro air-flick, a presentation timer, media/Back/Home shortcuts, and keep-screen-on. |
| 📺 | **Cast to TV** | Send a direct media URL or pick a local video/audio/image and play it on Chromecast built-in TVs with play/pause, seek, stop, and volume controls. |
| ⌨️ | **Phone keyboard for TV** | Type into the TV's focused text or number field with IME batch edits; shows a helper message and opens the keyboard when the TV requests text entry. |
| 🧩 | **TV app launcher** | Launch suggested apps such as YouTube, Netflix, and Play Games by deep link or package, or open the TV's app drawer for every other installed app. |
| 🕹️ | **Game controls** | On-screen virtual joystick (8-way including diagonals), face/shoulder buttons, Select/Start, haptics, and hold-for-long-press game input. |
| 🎨 | **Liquid-glass UI** | Deep-purple and warm-orange backdrop, frosted glossy buttons with gradient highlights, crisp short labels, short-character overflow-safe controls, System / Light / Dark themes, high contrast, and reduced-motion support. |
| 🔐 | **Pinned local TLS** | Pair once with the 6-character TV code; the TV certificate is pinned and stored in Android secure storage. Every command stays encrypted on your LAN. |

---

## 🕹️ Modes & Controls

<table>
<tr>
<td width="33%" valign="top">

### 🎮 Remote
The familiar layout, elevated.
- D-pad + Select
- Power & Mute
- Back, Home & Assistant
- Volume & Play/Pause

</td>
<td width="33%" valign="top">

### 👆 Trackpad
A surface that understands gestures.
- Swipe → D-pad
- Tap → Select
- Two-finger scroll → Page Up/Down
- Optional gyro air-mouse

</td>
<td width="33%" valign="top">

### 📽️ Presenter
Built for talks and slideshows.
- Previous / Next
- Swipe or air-flick
- Slide timer + reset
- Screen stays awake

</td>
</tr>
<tr>
<td width="33%" valign="top">

### 🕹️ Games
All game controls live on the phone.
- 8-way virtual joystick
- Face + shoulder buttons
- Select / Start
- Hold for continuous actions

</td>
<td width="33%" valign="top">

### ⌨️ Keyboard & Apps
Phone input and quick launches.
- Types into focused TV fields
- Auto-opens on TV request
- Suggested app shortcuts
- TV app drawer button

</td>
<td width="33%" valign="top">

### 📺 Cast & Assistant
Share media or talk to the TV.
- Cast URLs or local files
- Play/pause, seek & volume
- Voice search over TLS
- Auto-stops when paused

</td>
</tr>
</table>

---

## 🧠 Architecture

```mermaid
flowchart LR
  subgraph Phone["📱 Android Phone — Flutter + Kotlin"]
    direction TB
    S["Swipe-to-power splash"] --> UI["Remote · Trackpad · Presenter · Games"]
    UI --> MAP["Input mappers & detectors<br/>swipe · gyro · flick · joystick · voice"]
    MAP --> PROTO["Remote v2 protobuf<br/>keys · IME · apps · voice · ping"]
    PROTO --> TLS["TLS socket<br/>pinned TV certificate"]
    NAT["MainActivity<br/>mDNS lock · sensors · mic · keep-screen-on · file picker"] -. MethodChannel .-> UI
    UI --> CAST["Cast v2 + local LAN media server"]
  end

  TLS -->|"Local Wi-Fi · Remote v2"| TV["📺 Android TV / Google TV<br/>Remote v2 + Cast receiver"]
  CAST -->|"Local Wi-Fi · Cast v2 + HTTP"| TV
```

### How a command travels

1. **Input** — a touch gesture, gyro sample, button press, or microphone chunk is captured.
2. **Mapping** — motion mappers turn gestures/tilt/joystick drags into rate-limited `RemoteKey` commands (`DPAD_*` including diagonals, `PAGE_UP/DOWN`, gamepad keys, etc.).
3. **Encoding** — `GoogleTvProtocol` serializes protobuf messages (keys, IME batch edits, app launches, voice, ping) and applies varint length framing; Cast uses its own Cast v2 framing.
4. **Transport** — `GoogleTvRemoteClient` writes frames over the pinned TLS connection to the TV.
5. **Response handling** — configure handshakes, ping requests, voice-session events, focused IME fields, and current app packages are read back and answered automatically.

> **No TV-side app is required.** Android TV and Google TV include the Remote v2 service; this app speaks directly to it.

---

## 🛠️ Tech Stack

<div align="center">

| Layer | Technology |
|---|---|
| **App framework** | Flutter (Material 3) |
| **Language** | Dart 3 + Kotlin (small Android bridge) |
| **Transport** | TLS over local network, `dart:io` `SecureSocket` |
| **Discovery** | mDNS `_androidtvremote2._tcp.local` and optional `_googlecast._tcp.local` via `multicast_dns` |
| **Cast** | Cast v2 over local TLS `:8009` + local HTTP Range streaming server |
| **Wire format** | Protobuf (`protobuf` + `CodedBufferWriter/Reader`) for Remote v2 and Cast v2 |
| **Crypto & identity** | Self-signed RSA client identity via `basic_utils` + `crypto` |
| **Storage** | `flutter_secure_storage` for pairing credentials, `shared_preferences` for appearance |
| **Android sensors** | `SensorManager` gyroscope stream via `EventChannel` |
| **Android audio** | `AudioRecord` 8 kHz / 16-bit / mono capture via `EventChannel` |
| **Native picker** | Android `ACTION_OPEN_DOCUMENT` -> app cache via MethodChannel |

</div>

---

## 🚦 Getting Started

### Prerequisites

- A computer with the **Flutter SDK** (Dart 3.3+)
- **Android Studio / Android SDK** and an Android device or emulator
- A phone and an **Android TV / Google TV** on the **same Wi-Fi network**
- Android TV Remote service enabled on the TV (usually on by default)

### Clone & Run

```bash
git clone https://github.com/Eshwar02/androtv-connect.git
cd androtv-connect

flutter pub get
flutter run
```

### Build an APK

```bash
# Debug build
flutter build apk --debug

# Release build
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/`.

### Pair with Your TV

1. Open the app and **swipe up** (or tap **Tap to open remote**) to power on the remote.
2. Tap the **Find a TV** icon in the header.
3. Pick your TV from the discovered devices.
4. Check the pairing prompt on your TV and enter the **6-character pairing code**.
5. The app pins the TV certificate and connects — you're ready to control.

> **Reconnecting:** After pairing once, credentials are stored securely on the phone. You can reconnect without pairing again.
>
> **Certificate note:** Many TVs present a certificate whose name does not match their IP address. The app verifies the TV against the exact certificate pinned during pairing, so legitimate self-signed TV certificates connect without weakening verification.

---

## 🔐 Security & Privacy

| Principle | Implementation |
|---|---|
| **Local only** | Commands travel directly to the TV over your LAN. No cloud relay, accounts, analytics, or telemetry. |
| **Encrypted transport** | Remote v2 key, voice, IME, app, and control messages use TLS to the TV; Cast v2 also uses local TLS. |
| **Certificate pinning** | The certificate received during pairing is stored in `flutter_secure_storage` and must match on reconnect. |
| **Least privilege** | Microphone permission is requested only when Assistant is used; recording runs only while listening. |
| **Lifecycle-aware** | Sensors, microphone capture, and timers stop when the app is paused, disconnected, or disposed. |
| **No background keep-alive** | The app does not maintain hidden background connections; the local media server runs only while casting. |

---

## 📱 Accessibility & Responsiveness

- **TalkBack-friendly** labels and semantics on controls and gesture surfaces.
- **High-contrast theme** option alongside System, Light, and Dark modes.
- **Reduced motion** respected by the splash screen: looping hints stop and transitions skip animation.
- **Tap fallback** on the splash screen for users who prefer not to swipe.
- **Small-screen safe** layouts with scrollable remote controls, constrained labels, and adaptive splash sizing.
- **Large text safe** with text scaling handled in layouts.

---

## 📂 Project Structure

```text
.
├── lib/
│   ├── main.dart                         # App entry + theme (system/light/dark/high-contrast)
│   ├── app_settings.dart                 # Persisted appearance settings
│   ├── data/
│   │   └── tv_apps.dart                  # Suggested TV app catalog + package names
│   ├── models/
│   │   └── tv_device.dart                # Discovered TV model
│   ├── screens/
│   │   ├── splash_screen.dart            # Animated swipe-to-power splash
│   │   ├── remote_screen.dart            # Remote, trackpad, presenter, games & voice UI
│   │   ├── keyboard_screen.dart          # Phone keyboard -> TV IME text entry
│   │   ├── apps_screen.dart              # Suggested apps + TV app drawer launcher
│   │   └── cast_screen.dart              # Cast URL/file picker + playback controls
│   ├── input/
│   │   ├── input_pad.dart                # Multiplexed touch gesture surface
│   │   ├── game_joystick.dart            # Virtual 8-way joystick -> D-pad keys
│   │   ├── motion_mapper.dart            # Gesture deltas -> rate-limited D-pad/page keys
│   │   ├── gyro_pointer.dart             # Gyroscope -> pointer delta math
│   │   ├── flick_detector.dart           # Gyro flick -> next/previous slide
│   │   ├── presenter_pad.dart            # Presenter touch gesture surface
│   │   └── sensor_input.dart             # Flutter wrapper for gyroscope channel
│   └── services/
│       ├── tv_discovery.dart             # Remote v2 mDNS discovery
│       ├── google_tv_identity.dart       # Self-signed RSA client identity
│       ├── google_tv_pairing_protocol.dart # Pairing protobuf messages
│       ├── google_tv_protocol.dart       # Remote v2 protobuf + framing
│       ├── google_tv_remote_client.dart  # TLS connection, pairing, keys, IME, apps, voice
│       ├── cast_protocol.dart            # Cast v2 protobuf framing
│       ├── cast_discovery.dart           # `_googlecast._tcp.local` mDNS discovery
│       ├── cast_client.dart              # Cast v2 TLS receiver/media client
│       ├── cast_media_server.dart        # Local HTTP Range streaming server
│       ├── cast_media_picker.dart        # Native file picker bridge
│       ├── cast_controller.dart          # Cast session lifecycle wrapper
│       ├── voice_input.dart              # Microphone permission + PCM stream
│       └── system_control.dart           # Keep-screen-on bridge
├── android/app/src/main/kotlin/.../MainActivity.kt  # mDNS lock, gyro, audio, screen, file picker bridge
├── proto/                                # Trimmed Remote v2 / pairing protobuf references
├── test/                                 # 38 unit & widget tests
├── docs/assets/banner.svg                # Animated README banner
└── ss/                                   # Original splash concept reference
```

---

## 🧪 Testing & Quality

```bash
flutter analyze
flutter test
flutter build apk --debug
```

Current checks cover:
- Liquid-glass remote controls, short labels, small-screen and large-text layouts, high contrast mode
- Remote v2 protobuf key encoding, framing, configuration, ping, voice, IME text edits and app launch parsing
- Cast v2 framing, receiver/media messages, and local HTTP Range media serving
- Pairing protocol and RSA identity generation
- Motion mapping, page scrolling, gyroscope math, flick detection, and virtual joystick mapping
- Splash, keyboard, and apps screens on small high-text-scale layouts + splash navigation

**Status:** `flutter analyze` clean · 38 tests passing · debug APK builds successfully.

---

## ⚠️ Compatibility & Known Limitations

- **Target platform:** Android (Flutter project currently contains Android platform files).
- **Protocol:** Android TV Remote v2. TVs from other ecosystems need their own protocol adapters.
- **Voice:** Depends on the TV exposing its Google Assistant voice service over Remote v2; behavior varies by TV model and firmware.
- **Pointer cursor:** Remote v2 has no pointer-delta message. Gestures and air mouse map to D-pad/Page/Select keys; a true on-screen cursor or laser overlay would require Bluetooth HID or a companion receiver on the display side.
- **Slide navigation:** Page keys advance slides in presenter apps that accept Page Up/Page Down; video players may interpret them differently.
- **Installed apps:** Remote v2 exposes app-launch requests but no installed-app inventory endpoint. The launcher shows suggested apps and opens the TV's own app drawer for everything else installed.
- **TV keyboard:** Text injection depends on the TV's focused IME field reporting status; the keyboard screen auto-opens when the TV sends an IME show request and includes a top-right keyboard button and helper banner.
- **Cast:** Requires a TV with Chromecast built-in on the same Wi-Fi; the phone must stay reachable while streaming a local file. Cast v2 uses TLS to the TV but is not certificate-pinned like the Remote v2 pairing session.
- **Games:** Game controls map to standard Remote v2 gamepad key codes and D-pad directions (no analog stick, motion, or Bluetooth HID).

---

## 🗺️ Roadmap

- [x] mDNS discovery + multicast lock bridge
- [x] Pairing flow with RSA identity and pinned TLS certificate
- [x] D-pad, navigation, media, power, and volume keys
- [x] Swipe-to-power animated splash
- [x] Touchpad gestures with rate limiting and direction lock
- [x] Optional gyroscope air mouse and air flick
- [x] Presenter mode with slide timer and keep-screen-on
- [x] Assistant voice search with in-app microphone capture
- [x] Adaptive themes, high contrast, and reduced motion support
- [x] Cast media URLs and local files to Chromecast built-in TVs
- [x] Text entry / IME keyboard integration
- [x] TV app launcher with suggested apps + app drawer shortcut
- [x] Game controls with virtual joystick and held buttons
- [x] Long-press held controls (`START_LONG` / `END_LONG`)
- [ ] Customizable trackpad sensitivity and key layouts
- [ ] Optional Bluetooth HID pointer path

---

## 🤝 Contributing

Contributions are welcome!

1. Fork the repository
2. Create a feature branch: `git checkout -b feat/your-feature`
3. Keep changes focused and add tests where practical
4. Run `flutter analyze` and `flutter test`
5. Open a pull request with a clear description

Found a bug or have an idea? [Open an issue](https://github.com/Eshwar02/androtv-connect/issues).

---

## 🙏 Acknowledgements

- Protocol references: [tronikos/androidtvremote2](https://github.com/tronikos/androidtvremote2)
- Input inspiration: KDE Connect's touchpad / gyro mouse model
- Built with [Flutter](https://flutter.dev) and Material 3

---

<div align="center">

**Built for the big screen, controlled from your pocket.**

If androtv-connect made movie night easier, consider giving the repo a ⭐

[⬆ Back to top](#-overview)

</div>
