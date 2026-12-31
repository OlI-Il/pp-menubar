#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

export CLANG_MODULE_CACHE_PATH=build/ModuleCache
mkdir -p "$CLANG_MODULE_CACHE_PATH"
swiftc="$(xcrun --find swiftc)"
flags=(-sdk "$(xcrun --show-sdk-path)" -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$CLANG_MODULE_CACHE_PATH")

"$swiftc" "${flags[@]}" Sources/{PuppyStateEngine,CpuMonitor,PuppyPreferences,SpriteAssets}.swift \
    Tests/ReproductionTests.swift -o build/reproduction-tests
build/reproduction-tests

"$swiftc" "${flags[@]}" Sources/WorkspaceActivity.swift Tests/WorkspaceActivityTests.swift -o build/activity-tests
build/activity-tests

"$swiftc" "${flags[@]}" Sources/{CpuMonitor,StorageMonitor,MenuStorageRefresh}.swift \
    Tests/MenuStorageRefreshTests.swift -o build/menu-storage-tests
build/menu-storage-tests
