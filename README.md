# HALO

Your own app to see and control all your devices (Windows + Android), with no third-party sync app.

- Pair in person (matching 6-digit code), then devices find each other on Wi-Fi.
- End-to-end encrypted (X25519 + ChaCha20-Poly1305); optional self-hosted relay (`relay/`) to reach devices on other networks.
- Live dashboard: device avatars drawn from each model's look, glowing links that pulse with real traffic.
- Status, lock/sleep/volume/media, ring phone, lost mode, clipboard, links, files, remote file browser, trackpad and keyboard, scenes, alerts, auto-lock when your phone leaves, activity log, per-device permissions.

Download the APK and EXE from Releases.

Relay: `cd relay && dart run bin/relay.dart` (env `PORT`, `HALO_IDS=id1,id2`), behind HTTPS, then set `wss://your-host` in the app settings.
