# Puppy Menu Bar

A lightweight macOS menu bar app featuring an animated puppy that reacts to system CPU usage, idles, naps, and responds to interactions.

## Requirements

- macOS 14.0+ (Apple Silicon & Intel)
- Xcode or Xcode Command Line Tools (`swiftc`)

## Build & Run

```bash
./build.sh
open build/PuppyMenuBar.app
```

> Note: `build.sh` uses ad-hoc code signing (`-`). The menu UI is currently in Simplified Chinese.

## Test

```bash
CLANG_MODULE_CACHE_PATH=build/ModuleCache swiftc \
  -sdk "$(xcrun --show-sdk-path)" -target "$(uname -m)-apple-macosx14.0" \
  -module-cache-path build/ModuleCache \
  Sources/PuppyStateEngine.swift Sources/CpuMonitor.swift Sources/PuppyPreferences.swift \
  Tests/ReproductionTests.swift -o /tmp/repro_tests && /tmp/repro_tests
```

## License

MIT — see [LICENSE](LICENSE).
