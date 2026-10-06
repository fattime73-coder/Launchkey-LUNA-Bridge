#!/bin/zsh
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="$project_dir/.build"
mkdir -p "$build_dir/module-cache" "$project_dir/bin"

for architecture in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 \
    -target "$architecture-apple-macosx12.0" \
    -module-cache-path "$build_dir/module-cache" \
    "$project_dir/src/LaunchkeyLunaBridge.swift" \
    -o "$build_dir/launchkey-luna-bridge-$architecture"
done

xcrun lipo -create \
  "$build_dir/launchkey-luna-bridge-arm64" \
  "$build_dir/launchkey-luna-bridge-x86_64" \
  -output "$project_dir/bin/launchkey-luna-bridge"
codesign --force --sign - --identifier com.launchkeyluna.bridge \
  "$project_dir/bin/launchkey-luna-bridge"
echo "Built: $project_dir/bin/launchkey-luna-bridge"
