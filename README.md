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

Google TV pairing uses the Android TV Remote v2 Polo handshake, generated RSA client identity, and a six-character hexadecimal TV code. Paired certificates are stored with `flutter_secure_storage`.

The app has no images, bundled fonts, analytics, or background services. Only control, discovery, pairing, and system-theme code are included, keeping the Android package suitable for lower-end devices.

## Validation

```sh
flutter analyze
flutter test
flutter build apk --debug
```

The current controls implement common navigation, power, volume, mute, and play/pause keys. Other TV brands require their own protocol adapter.