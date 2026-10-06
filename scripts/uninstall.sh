#!/bin/zsh
set -euo pipefail

user_home="${LAUNCHKEY_LUNA_HOME:-$HOME}"
label="com.codex.launchkey-luna-autostart"
target_plist="$user_home/Library/LaunchAgents/$label.plist"
install_dir="$user_home/Library/Application Support/LaunchkeyLunaBridge"
user_uid="$(id -u)"

launchctl bootout "gui/$user_uid/$label" >/dev/null 2>&1 || true
rm -f "$target_plist" "$install_dir/bridge.pid" "$install_dir/launchkey-luna-bridge"
echo "Launchkey LUNA Bridge autostart removed."
echo "Logs and any previous plist backup were kept."
