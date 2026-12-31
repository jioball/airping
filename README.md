# AirPing

Find your iPhone with your AirPods — a native SwiftUI app for iOS 16+.

## What it does

AirPods have no GPS and no link to Apple's Find My network for third-party apps,
so the app uses the things your AirPods *do* give it:

1. **Tap your AirPods to ring the phone.** While armed, AirPing plays a
   near-silent loop and takes the Now Playing slot. A single, double or triple
   stem press (play/pause, next, previous) arrives as a media remote command
   and the iPhone immediately blasts a looping siren on its **speaker**
   (audio route forced to speaker), flashes the torch, vibrates and shows the
   alarm state. Works while locked or in another app thanks to `audio`
   background mode. Press the AirPods again to silence it.
2. **Hot / cold sonar.** Scans BLE advertisements (Apple manufacturer ID with
   an `AirPods` name, or any AirPods-named advertisement), smooths RSSI and
   plays ticks through the AirPods that get faster and higher-pitched as you
   approach the phone, plus an on-screen distance estimate.
3. A manual **Ring My iPhone** button for testing.

## Limits

- AirPods cannot be used as a remote GPS tracker. This is a **nearby finder**
  (Bluetooth range, roughly 10 m), not a network/off-city tracker. For remote
  location use Apple's own Find My.
- Third-party apps cannot access Apple's Find My network, UWB Precision
  Finding, or AirPods' private pairing protocol.
- The stem trigger needs the AirPods connected and AirPing to have been
  launched and armed (it auto-arms on first open).
- Sonar is most reliable while AirPing is on screen: iOS restricts background
  BLE scanning without service UUID filters, and AirPods' advertisement
  presence varies by model.
- If you are playing music when you arm it, the media session is taken over
  (the silent loop replaces Now Playing). That is intentional — otherwise the
  AirPods click would control your music, not this app.

## Build

Built on GitHub Actions macOS runner (no Mac needed locally):

```
xcodegen generate
xcodebuild -project AirPing.xcodeproj -scheme AirPing \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

Pushing to `main` runs `.github/workflows/build.yml`, which packages
`AirPing-1.0.0-build<N>.ipa` and publishes a GitHub release.

## Install

- **SideStore**: My Apps → + → install from URL (release IPA), or stage the IPA
  in Files / LiveContainer Documents and pick it. Note the free-account 3-active
  app limit: keep WDA active and deactivate another app first if needed.
- **LiveContainer**: `+` → import the IPA as a guest (no extra SideStore slot).
- Unsigned IPA; SideStore/iLoader signs it with your certificate.

## Files

- `AirPing/FinderEngine.swift` — audio session, Now Playing remote commands,
  alarm, torch/vibration, BLE sonar.
- `AirPing/ContentView.swift` — single-screen SwiftUI UI.
- `AirPing/SoundFactory.swift` — in-memory WAV siren, tick, and silent loop.
- `tools/make_icon.py` — renders the app icon.
