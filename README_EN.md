<div align="center">
  <img src="App/Canker/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="120" alt="Canker icon" />
  <h1>Canker</h1>
  <p><strong>Monitor and control the Anker Prime 160W from your iPhone and iPad.</strong></p>
  <p><a href="README.md">简体中文</a> · English</p>
</div>

<p align="center">
  <img src="docs/screenshots/overview.png" width="230" alt="Overview" />
  <img src="docs/screenshots/charging.png" width="230" alt="Charging modes" />
  <img src="docs/screenshots/energy.png" width="230" alt="Energy" />
</p>

Canker is an unofficial, open-source iOS and iPadOS app for the **Anker Prime 160W (A2687)**, talking to the
charger directly over Bluetooth. It builds on the protocol work in [Charker](https://github.com/qzz0518/Charker)
(macOS / Windows) with an interface rewritten in native SwiftUI using the Liquid Glass design language.

> [!IMPORTANT]
> Canker is an independent project, not affiliated with or endorsed by Anker. The protocol layer is Charker's,
> verified on a 160W running Bluetooth firmware `v0.0.5.2`. Controls Charker marks as unverified on hardware
> (custom charging mode, fixed allocation) are unverified here too.

## Features

- **Live overview**: total output against the 160 W budget; per-port power, voltage, current, cable rating and
  fast-charge protocol; a stacked five-minute power chart.
- **Port control**: switch C1 / C2 / C3 on and off; auto-off timers (15 min – 8 h) with a live countdown.
- **Charging modes**: AI, Standard (C1 priority / dual laptop), and Custom (each port off or 15–140 W, 160 W total,
  optional return to AI mode).
- **Display**: brightness, auto-lock, language, auto-rotate and manual orientation.
- **Energy**: per-day, per-port energy, 7 / 30-day charts, electricity cost, CSV export.
- **Account**: email or mainland-China SMS sign-in used only to look up the account ID the charger is bound to,
  or enter it by hand.
- **Background & reconnect**: Bluetooth background mode and state restoration; reconnects automatically.
- **Demo charger**: try everything without hardware; demo data never enters your history.
- **English and Simplified Chinese.**

Not yet ported from Charker: screensaver image upload, Apple Home (Matter), and the 250W (A2345) cloud charger.

## Design

`TabView` with `Tab` (floating glass tab bar that minimizes on scroll; a sidebar on iPad), a
`tabViewBottomAccessory` live-power bar, `glassEffect` cards tinted by port inside a `GlassEffectContainer`,
`.glass` / `.glassProminent` buttons, `ToolbarSpacer`, and a load-reactive `MeshGradient` behind it all. Everything
else is stock: `Form`, `Gauge`, Swift Charts, `ContentUnavailableView`, `ShareLink`, SF Symbol effects.

## Connect

1. **Fully quit the Anker app on your phone**: the charger takes one Bluetooth connection at a time.
2. Sign in under **Settings › Anker Account** (or paste the account ID). Newer firmware only streams to its owner.
3. Choose your charger from **Overview › Find Charger**. Canker reconnects on its own after that.
4. To switch ports or set timers, turn on **Settings › Allow Port Control**.

## Build

Requires Xcode 27 (iOS 27 SDK). Open `App/Canker.xcodeproj`, pick your team, and run on a device (Bluetooth does
not work in the simulator). In the simulator, launch with `-demo` (and optionally `-tab energy`) to use the
demo charger. Protocol and session tests run on the Mac: `cd Packages/ChargerKit && swift test`.

## Privacy

Charger data stays on local Bluetooth. Your password goes, encrypted, only to Anker to look up your account ID;
Canker keeps the ID and nothing else. History and settings stay on the device. No server, no analytics.

## Credits and License

Protocol implementation from [Charker](https://github.com/qzz0518/Charker), which draws on
[SolixBLE](https://github.com/flip-dots/SolixBLE),
[Anker_Prime_160W_WebBLE](https://github.com/Hyper-Beast/Anker_Prime_160W_WebBLE) and
[anker-solix-api](https://github.com/thomluther/anker-solix-api).
Released under the [MIT License](LICENSE); see [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md).
