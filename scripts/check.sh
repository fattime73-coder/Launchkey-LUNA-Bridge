#!/bin/zsh
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
for script in "$project_dir"/*.command "$project_dir"/scripts/*.sh; do
  zsh -n "$script"
done
binary="$project_dir/bin/launchkey-luna-bridge"
"$binary" --help >/dev/null
xcrun lipo "$binary" -verify_arch arm64 x86_64
codesign --verify --strict "$binary"

test_root="$(mktemp -d "$project_dir/.build/installation check.XXXXXX")"
trap 'rm -rf "$test_root"' EXIT
test_home="$test_root/home with spaces & symbols"
LAUNCHKEY_LUNA_HOME="$test_home" "$project_dir/scripts/install.sh" --prepare-only
plist="$test_home/Library/LaunchAgents/com.codex.launchkey-luna-autostart.plist"
expected_binary="$test_home/Library/Application Support/LaunchkeyLunaBridge/launchkey-luna-bridge"
actual_binary="$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$plist")"
[[ "$actual_binary" == "$expected_binary" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:2' "$plist")" == "$test_home/Library/Application Support/LaunchkeyLunaBridge/bridge.pid" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :RunAtLoad' "$plist")" == true ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :KeepAlive' "$plist")" == true ]]
cmp "$binary" "$expected_binary"
"$expected_binary" --help >/dev/null
LAUNCHKEY_LUNA_HOME="$test_home" "$project_dir/scripts/install.sh" --prepare-only
[[ -f "$plist.backup" ]]
cmp "$plist" "$plist.backup"
echo "Build, signatures, portable installation and reinstall checks passed."
