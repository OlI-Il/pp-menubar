# puppy-menubar

macOS menu bar animated puppy app (AppKit, no Xcode project or `Package.swift`).

## Build & Test

- **Build**: `./build.sh` -> outputs `build/PuppyMenuBar.app` (uses `xcrun --find swiftc` with `build/ModuleCache`).
- **Test**: `Tests/run.sh` compiles and runs the standalone Swift test suites.

## Architecture (`Sources/`)

- `PuppyStateEngine.swift`: Animation/CPU/idle/sleep/interaction state machine.
- `StatusBarController.swift`: `NSStatusItem`, animation timer, click handling.
- `PuppySprites.swift`: Loads `@2x` sprites on demand and shares their representations across icon sizes.
- `CpuMonitor.swift`, `PuppyMenuBuilder.swift`, `PuppyPreferences.swift`, `LaunchAtLogin.swift`, `main.swift`.

## Sprites

- Every sprite needs `<name>@2x.png` and `mono_<name>@2x.png` in `Resources/Sprites/` and must be listed in `SpriteAssets.names` (`Sources/SpriteAssets.swift`). The build validates and stages the registered pairs.
