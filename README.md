# Puppy

*A ragdoll cat who lives in your menu bar — she naps through quiet moments, stretches after a good rest, and pounces when the CPU gets busy.*

![Platform: macOS 14+, Language: Swift, UI: AppKit, License: MIT](docs/assets/badges.svg)

![Puppy in the macOS menu bar](docs/assets/hero.gif)

## Features

- **Five modes** — Auto, Walk, Run, Sit, and Nap.
- **Auto mode** — sits when calm, walks or runs as CPU usage rises, pounces on load spikes, and naps after a quiet spell before waking with a stretch.
- **Icon options** — 21 / 27 / 32 pt sizes, optional CPU % readout, and monochrome silhouette.
- **Live metrics** — CPU and storage usage bars in the menu panel.
- **Launch at login · Pauses when you're away · No network access · No telemetry**

## Build & Run

Requires macOS 14.0 or later and Xcode (or the Xcode Command Line Tools, for `swiftc`).

```bash
./build.sh
open build/PuppyMenuBar.app
```

The build is ad-hoc signed and not notarized. If Gatekeeper blocks the first launch, right-click `PuppyMenuBar.app` in Finder and choose **Open**, or allow it in **System Settings → Privacy & Security**. The menu UI is currently in Simplified Chinese.

## Privacy

Puppy makes no network requests and collects no telemetry. Everything stays on your Mac.

## License

MIT — see [LICENSE](LICENSE).
