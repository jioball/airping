# AirPing

Find your iPhone with your AirPods — a native SwiftUI app for iOS 16+.

## What it does

1. **Tap your AirPods to ring the phone.** While armed, AirPing plays a
   near-silent loop and takes the Now Playing slot. A single, double or triple
   stem press (play/pause, next, previous) arrives as a media remote command
   and the iPhone immediately blasts a looping siren on its **speaker** (audio
   route forced to speaker), flashes the torch, vibrates and shows the alarm
   state. Works while locked or in another app thanks to `audio` background
   mode. Press the AirPods again to silence it.
2. **Hot / cold sonar.** Scans BLE advertisements (Apple manufacturer ID with
   an `AirPods` name, or any AirPods-named advertisement), smooths RSSI and
   plays ticks through the AirPods that get faster and higher-pitched as you
   approach the phone, plus an on-screen distance estimate.
3. A manual **Ring My iPhone** button for testing.

The app opens **unarmed** on purpose: AirPods clicks keep controlling your
music normally. Search mode is entered explicitly (switch or Shortcut below).

## Siri / Shortcuts (lost mode)

A Shortcut using LiveContainer's **"Launch App"** App Intent can cold-launch
the guest and pass an `open-url` command in the same action. Paste one of these
into the action's **Launch URL** field and give the Shortcut a Siri phrase
(e.g. *"I lost my phone"*, *"I found my phone"*):

| Command | Launch URL |
|---|---|
| Lost mode (arm + sonar) | `livecontainer://livecontainer-launch?bundle-name=com.samuel.airping.app&open-url=YWlycGluZzovL2xvc3Q%3D` |
| Found (stop + disarm) | `livecontainer://livecontainer-launch?bundle-name=com.samuel.airping.app&open-url=YWlycGluZzovL2ZvdW5k` |
| Ring now | `livecontainer://livecontainer-launch?bundle-name=com.samuel.airping.app&open-url=YWlycGluZzovL3Jpbmc%3D` |
| Stop ringing | `livecontainer://livecontainer-launch?bundle-name=com.samuel.airping.app&open-url=YWlycGluZzovL3N0b3A%3D` |

`bundle-name=com.samuel.airping.app` is the guest folder name for the
`com.samuel.airping` bundle; `container-folder-name` is omitted, so
LiveContainer uses the app's default data container.

App-level commands (also usable directly with Shortcuts' **Open URLs**, or on a
native install):

- `airping://lost` — arm and turn sonar on
- `airping://found` — stop alarm, sonar off, disarm
- `airping://ring` — arm if needed and ring
- `airping://stop` — silence the siren (stays armed)
- `airping://arm` / `airping://disarm` / `airping://sonar?on=1`
- `airping://lost?ring=1` — arm sonar and start the speaker alarm immediately

## Clicks and media

- **Unarmed** (normal state): 1/2/3 clicks are normal media controls.
- **Armed** (search mode): AirPing holds the Now Playing slot, so any stem
  press rings the iPhone; press again to stop. Don't start music while armed —
  run "found"/"disarm" first. (Third-party apps cannot observe AirPods clicks
  without being the Now Playing app, so there is no way to leave media controls
  untouched while armed.)

## Limits

- AirPods cannot be used as a remote GPS tracker. This is a **nearby finder**
  (Bluetooth range, roughly 10 m), not a network/off-city tracker. For remote
  location use Apple's own Find My.
- Third-party apps cannot access Apple's Find My network, UWB Precision
  Finding, or AirPods' private pairing protocol.
- The stem trigger needs the AirPods connected and AirPing armed.
- Sonar is most reliable while AirPing is on screen: iOS restricts background
  BLE scanning without service UUID filters, and AirPods' advertisement
  presence varies by model.
- The Shortcut's Launch App action runs through LiveContainer's
  LaunchAppExtension; if another guest occupies the only free LiveContainer
  instance, LiveContainer may ask to switch rather than cold-launching.
- A locked phone may defer foreground app launches; test the Siri phrases with
  the screen locked before relying on them.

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
- **LiveContainer**: `+` → Install from URL → import the IPA as a guest (no extra
  SideStore slot); on a duplicate prompt pick the existing bundle to replace.
- Unsigned IPA; SideStore/iLoader signs it with your certificate.

## Files

- `AirPing/FinderEngine.swift` — audio session, Now Playing remote commands,
  alarm, torch/vibration, BLE sonar, URL commands.
- `AirPing/ContentView.swift` — single-screen SwiftUI UI.
- `AirPing/SoundFactory.swift` — in-memory WAV siren, tick, and silent loop.
- `tools/make_icon.py` — renders the app icon.
