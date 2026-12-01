<div align="center">
  <img src="docs/icon.png" width="120" alt="Canker icon" />
  <h1>Canker</h1>
  <p><strong>Monitor and control the Anker Prime 160W from your iPhone and iPad.</strong></p>
  <p><a href="README.md">简体中文</a> · English</p>
  <p>
    <a href="https://github.com/cylllllll/canker/stargazers"><img src="https://img.shields.io/github/stars/cylllllll/canker?style=flat-square" alt="GitHub Stars" /></a>
    <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-27%2B-black?style=flat-square&logo=apple" alt="iOS 27+" />
    <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%C2%B7%20Liquid%20Glass-3478F6?style=flat-square" alt="SwiftUI · Liquid Glass" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT" /></a>
  </p>
</div>

<p align="center">
  <img src="docs/screenshots/overview.png" width="200" alt="Overview" />
  <img src="docs/screenshots/settings.png" width="200" alt="Settings" />
  <img src="docs/screenshots/welcome.png" width="200" alt="First-run setup" />
</p>
<p align="center">
  <img src="docs/screenshots/ipad.png" width="820" alt="Overview on iPad" />
</p>

Canker is an unofficial, open-source iOS and iPadOS app for the **Anker Prime 160W (A2687)**. It talks to the
charger directly over Bluetooth, with no cloud in between.

The protocol layer comes from [Charker](https://github.com/qzz0518/Charker) (macOS / Windows). The interface is
rewritten in native SwiftUI using the **Liquid Glass** design language, with one codebase for iPhone and iPad.

> [!IMPORTANT]
> Canker is an independent project, not affiliated with or endorsed by Anker.
> The protocol layer is the one Charker verified on a 160W running Bluetooth firmware `v0.0.5.2`, but
> **Canker itself has not yet been verified on hardware**. Controls Charker marks as unverified (custom charging
> mode, fixed allocation) are unverified here too. Test reports from owners are very welcome.

## Contents

- [Features](#features)
- [Design](#design)
- [Install and connect](#install-and-connect)
- [Troubleshooting](#troubleshooting)
- [Privacy](#privacy)
- [Build from source](#build-from-source)
- [How it works](#how-it-works)
- [Project layout](#project-layout)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [Credits and license](#credits-and-license)

## Features

| Area | What you get |
|---|---|
| **Live overview** | Total output against the 160 W budget; per-port power, voltage, current, cable rating (60 W / 100 W / 240 W EPR) and fast-charge protocol (Apple PD, Samsung, Huawei SCP, Xiaomi…); a stacked five-minute power chart |
| **Port control** | Switch C1 / C2 / C3 on and off (floating glass switches; turning off a charging port asks first); auto-off timers from presets or any 1 min – 23 h 55 min, with a live countdown; the USB vendor and ID of the plugged-in device |
| **Charging modes** | AI; Standard (C1 max power first / dual laptop); Custom (each port off or 15–140 W, 160 W total, optional return to AI mode) |
| **Display** | Brightness (25–100%), auto-lock (30 s to 12 h), language (EN / ZH / JA / DE), auto-rotate and manual orientation |
| **Energy** | Charker's energy ledger: session / today / week / month / all; energy, average and peak trends by hour, day or month; share by port; load profile; every connection session; end the current session by hand; cost estimates; clear by range; CSV and JSON export |
| **Custom screensavers** | Import up to four pictures, crop, zoom and vignette them; show one on the 3D model; push it to the charger's own screen (with an irreversibility acknowledgement and progress), and re-select a pushed cover |
| **Multiple chargers** | Save several chargers; rename, switch and forget them; entries merge by serial number |
| **Anker account** | Email + password, or mainland-China phone + SMS code, used only to look up the account ID the charger is bound to; or paste the ID |
| **Background & reconnect** | Bluetooth background mode and state restoration; automatic reconnect with backoff; remembers your charger |
| **Demo charger** | A built-in simulated charger to try every screen and control; demo data never enters your history |
| **Diagnostics** | Connection log, plus an exportable report (handshake, readings, firmware; serial, Bluetooth address and account redacted) |
| **iCloud sync** | Energy history (combined per device, never double-counted), the Anker account ID and charger and device names shared across your devices; while one device is connected to the charger, the others see its readings live through iCloud (about every 3 s, read-only) |
| **First-run setup** | Welcome → Anker account → find charger, or jump straight into the demo |
| **Languages** | English and Simplified Chinese (String Catalog) |

Charker features that don't fit iOS are not ported: the Mac menu-bar readout, in-app updates and Apple Home (Matter). The 250W (A2345) is not supported yet.

## Design

The home screen is built around **Anker's official A2687 3D model**, the same asset Charker uses, converted to USDZ
and rendered with RealityKit. The screen decal is replaced with live readings (or your screensaver), delivering ports
light up yellow, and attached ports show a plugged-in cable. Drag to orbit, pinch to zoom, double-tap to reset.
The model and its textures belong to Anker and are not covered by the MIT license; see
[`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md).

The interface follows Liquid Glass layering instead of turning everything into glass:

| Layer | What lives there |
|---|---|
| Background | The plain system background, no gradients |
| Content | The 3D model, readings and charts, on solid surfaces |
| Controls | Liquid Glass floating above the content: port switches (glass capsules with a USB-C icon in a `GlassEffectContainer`, tinted the blue of the charger's own ports when on), toolbar, tab bar, the `tabViewBottomAccessory` live-power bar, `.glass` / `.glassProminent` buttons |

There are three tabs: Overview, Energy and Settings. Charging mode, the charger's display and screensavers are
settings, so they live in Settings.

Colour is restrained: **yellow means charging**, so every reading that is delivering power is yellow; the C1 / C2 / C3
ports use a USB-C icon in the blue of the charger's own ports; everything else stays neutral. In light mode, text uses a deeper amber so it stays legible.

The app icon uses Icon Composer's layered format (`AppIcon.icon`): a glass gauge ring and a yellow glass bolt over
graphite, rendered by the system for light, dark and tinted appearances.

## Install and connect

Canker is not on the App Store yet; [build it from source](#build-from-source).

1. **Fully quit the Anker app on your phone.** The 160W accepts one Bluetooth connection at a time.
2. In Canker, open **Settings › Anker Account** and sign in with the account the charger is bound to (or paste
   the 40-character account ID).
3. Go to **Overview › Find Charger** and pick your charger. Its name usually starts with `ASHDJW`.
4. To switch ports or set timers, turn on **Settings › Allow Port Control**.

Canker remembers the charger and reconnects whenever it is in range.

## Troubleshooting

**The charger doesn't show up.** Something else is probably connected to it. Fully quit the Anker app; if needed,
disconnect it in the system Bluetooth settings, or unplug the charger and plug it back in.

**It connects, then drops, or stays on "Securing Connection…".** Newer firmware only streams to the account it is
bound to. Sign in with the right account; without an account ID the charger may disconnect every minute.

**"The charger did not accept this Anker account."** Readings may continue, but controls will be refused. Make
sure you signed in with the account that owns the charger in the Anker app.

**Port switches do nothing.** Turn on **Settings › Allow Port Control** first. It is off by default because turning
a port off cuts power to whatever is plugged in.

**Why do display language and standard allocation show "Not Set"?** The charger doesn't report these two settings
back, so Canker can only show the last value sent from this device.

**Why sign in at all? Is my password stored?** Only to get the account ID, which goes to the charger during the
Bluetooth handshake. The password is encrypted, sent only to Anker, and never stored.

## Privacy

- Charger data travels over local Bluetooth only.
- When you sign in, your password is encrypted the way Anker's own app does it (ECDH + AES) and sent only to Anker
  to look up your account ID. Canker keeps the ID and nothing else — no password, no token.
- Energy history and settings stay on the device; with iCloud sync on they go only to your own private iCloud database, visible to devices signed in to the same Apple Account. There is no Canker server and no analytics SDK.
- The serial number and Bluetooth address are blurred in Settings until you tap them.

## Build from source

**Requirements:** Xcode 27 (iOS 27 SDK) and a device running iOS / iPadOS 27.

```bash
git clone https://github.com/cylllllll/canker.git
cd canker
open App/Canker.xcodeproj
```

Put your signing settings in the git-ignored `App/Local.xcconfig`, once:

```
DEVELOPMENT_TEAM = YOUR_TEAM_ID
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.canker   // optional; defaults to io.github.canker.Canker
```

Then run on a device.

iCloud sync uses the CloudKit container `iCloud.<bundle identifier>`. Before the first device run, make sure it is ticked under **Signing & Capabilities › iCloud** (Xcode offers to register it). Before shipping to TestFlight or the App Store, deploy the development schema (`LiveStatus`, `EnergyLedger`) to production in the CloudKit Console.

Bluetooth only works on real hardware. In the simulator, use the demo charger:

```bash
# Start on the demo charger and open a tab: overview / charging / display / energy / settings
xcrun simctl launch booted io.github.canker.Canker -demo -tab energy
```

The protocol and session layer is a standalone Swift package that tests on the Mac:

```bash
cd Packages/ChargerKit
swift test
```

## How it works

```
┌──────────────────────────── App (SwiftUI) ────────────────────────────┐
│  Overview · Energy · Settings (charging mode · display · screensavers)                    │
│                     │ @Observable                                     │
│              ChargerStore ── EnergyLedger (local JSON)                │
│                     │ ChargerLink protocol                            │
│        ┌────────────┴─────────────┐                                   │
│  BLEChargerLink             SimulatedChargerLink (demo)               │
│        │ CoreBluetooth                                                │
└────────┼──────────────────────────────────────────────────────────────┘
         │  A2687Protocol: frames · TLV · AES-GCM · ECDH handshake · telemetry
         ▼
   Anker Prime 160W (GATT service 8C850001-…)
```

1. **Handshake**: negotiate capabilities and MTU under the firmware's static key, derive a session key over P-256
   ECDH, then send the time zone and account identity (`0x0027`).
2. **Start the stream**: read-all (`0x0200`), bind confirmation (`0x020A`) and the realtime trigger (`0x020B`);
   the charger then reports every port about once a second (`0x0300`).
3. **Keep-alive**: a probe every 6 s, with a read-all on alternate ticks; 20 s without data counts as a dead
   session and triggers a reconnect.
4. **Control**: port on/off `0x0207`, timers `0x0209`, charging mode `0x0206`, fixed allocation `0x0205`, display
   `0x0202`–`0x020D`. Every write is followed by a fresh read rather than trusting the ACK alone.

See the comments in `Packages/ChargerKit/Sources/A2687Protocol/` (from Charker) for the protocol details.

## Project layout

```
App/
  Canker.xcodeproj
  Canker/                      SwiftUI app (folder-synchronized group)
    App/CankerApp.swift        Entry point
    Views/                     Overview, charging, display, energy, settings, sign-in
    Support/                   Localized labels, error text, command runner
    Support/CloudSync.swift    iCloud sync: CloudKit live readings and energy, key-value settings
    Localizable.xcstrings      English / Simplified Chinese
    InfoPlist.xcstrings        Localized permission strings
    Model3D/ChargerModel.swift Loads and drives the official model: materials, live screen, cables
    Model3D/Assets/            A2687.usdz, A2687.hdr, decals (Anker assets, not MIT)
    AppIcon.icon               Layered Liquid Glass app icon
Packages/ChargerKit/
  Sources/A2687Protocol/       Frames, TLV, crypto, handshake, telemetry (from Charker)
  Sources/ChargerKit/
    BLEChargerLink.swift       CoreBluetooth link, handshake, polling, reconnect, restoration
    SimulatedChargerLink.swift Demo charger
    ChargerStore.swift         Observable state and preferences
    EnergyHistory.swift        Energy ledger: sessions, hour/day/month buckets, export (from Charker)
    CoverTransferSession.swift Screensaver push state machine (from Charker)
    SavedCharger.swift         Saved chargers
    AnkerAccountClient.swift   Account-ID lookup
  Tests/                       Protocol tests (XCTest) and ChargerKit tests (Swift Testing)
Scripts/glb2usdz/              Converts Charker's Draco GLB into the bundled USDZ
docs/screenshots/              README screenshots
```

## Roadmap

- [ ] Verify connection and every control on hardware
- [ ] Widgets and Control Center controls (total power, port switches)
- [ ] Live Activity / Dynamic Island for charging power
- [ ] App Intents and Shortcuts
- [ ] Verify screensaver pushes on hardware
- [ ] Anker Prime Charger 250W (A2345, via the Anker cloud)

## Contributing

Issues and pull requests are welcome.

- For device behaviour, include the firmware version (Settings › Device), steps to reproduce, and the connection log.
- **Do not** upload account IDs, serial numbers, Bluetooth addresses or raw captures.
- Run `swift test` and make sure the app builds for the iOS simulator before opening a PR.
- Add a Simplified Chinese translation in `Localizable.xcstrings` for any new interface text.

## Credits and license

- Protocol implementation from [Charker](https://github.com/qzz0518/Charker) (MIT) — thanks to
  [@zerah_eth](https://x.com/zerah_eth) for the reverse-engineering and hardware verification.
- Charker in turn draws on [SolixBLE](https://github.com/flip-dots/SolixBLE),
  [Anker_Prime_160W_WebBLE](https://github.com/Hyper-Beast/Anker_Prime_160W_WebBLE) and
  [anker-solix-api](https://github.com/thomluther/anker-solix-api).

Released under the [MIT License](LICENSE); see [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md).
Anker and Anker Prime are trademarks of Anker Innovations and are not covered by this license.
