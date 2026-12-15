# puppy-menubar

macOS menu bar animated puppy app (AppKit, no Xcode project or `Package.swift`).

## Build & Test

- **Build**: `./build.sh` -> outputs `build/PuppyMenuBar.app` (uses `/Library/Developer/CommandLineTools/usr/bin/swiftc` with `build/ModuleCache`).
- **Test**: `Tests/ReproductionTests.swift` is a standalone `@main` runner (not `swift test`):
  ```bash
  CLANG_MODULE_CACHE_PATH=build/ModuleCache /Library/Developer/CommandLineTools/usr/bin/swiftc \
    -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk -target arm64-apple-macosx14.0 \
    -module-cache-path build/ModuleCache \
    Sources/PuppyStateEngine.swift Sources/CpuMonitor.swift Sources/PuppyPreferences.swift \
    Tests/ReproductionTests.swift -o /tmp/repro_tests && /tmp/repro_tests
  ```

## Architecture (`Sources/`)

- `PuppyStateEngine.swift`: Animation/CPU/idle/sleep/interaction state machine.
- `StatusBarController.swift`: `NSStatusItem`, animation timer, click handling.
- `PuppySprites.swift`: Preloads `@2x` sprites from `Resources/Sprites/` (`MenuSpriteCache.spriteNames`).
- `CpuMonitor.swift`, `PuppyMenuBuilder.swift`, `PuppyPreferences.swift`, `LaunchAtLogin.swift`, `main.swift`.

## Sprites

- Every sprite needs `<name>@2x.png` and `mono_<name>@2x.png` in `Resources/Sprites/` and must be listed in `MenuSpriteCache.spriteNames` (`Sources/PuppySprites.swift`).
- When adding or updating sprite animations, use the `puppy-sprite-frames` skill.
