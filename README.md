# androtv-connect

Universal TV controller mobile application.

A Flutter remote-control starter for Android TV and Google TV. The app opens to a short placeholder splash screen and then shows a labeled remote control.

## Set up

Install Flutter, then run:

```sh
flutter create --platforms=android,ios .
flutter pub get
flutter run
```

## Current scope

- Android TV Remote v2 mDNS discovery (`_androidtvremote2._tcp.local`).
- Google TV remote key mappings encoded as protobuf and length-prefixed for transport.
- TLS client transport and certificate storage using `flutter_secure_storage`.
- Android multicast lock bridge for reliable mDNS discovery.
- TalkBack-friendly labels, system/light/dark appearance, and a high-contrast option.
- Trackpad mode maps swipes and taps to D-pad/Select keys and two-finger scrolls to page keys; an optional gyroscope air-mouse is shown only on phones that report a gyroscope.
- Presenter mode adds big Previous/Next slide buttons, horizontal swipe/tap controls, an optional gyroscope air-flick, a slide timer with start/pause/reset, media/Back/Home shortcuts, and keeps the screen awake while presenting.
- The Assistant mic button opens the TV voice session (`KEYCODE_SEARCH`) and streams the phone microphone's 16-bit 8 kHz mono PCM over the existing TLS connection; recording only runs while listening and requires microphone permission.

The Google TV pairing handshake and certificate generation are not implemented yet. A discovered TV cannot accept commands until pairing material has been securely provisioned. The current controls implement common navigation, power, volume, mute, and play/pause keys; other TV brands will need their own protocol adapters.