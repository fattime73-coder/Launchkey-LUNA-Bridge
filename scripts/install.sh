#!/bin/zsh
set -euo pipefail

prepare_only=false
case "${1:-}" in
  "") ;;
  --prepare-only) prepare_only=true ;;
  *) echo "Usage: $0 [--prepare-only]" >&2; exit 1 ;;
esac

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
source_binary="$project_dir/bin/launchkey-luna-bridge"
if [[ ! -x "$source_binary" ]]; then
  "$project_dir/scripts/build.sh"
fi

# A separate home override allows installation checks without changing a login session.
user_home="${LAUNCHKEY_LUNA_HOME:-$HOME}"
label="com.codex.launchkey-luna-autostart"
install_dir="$user_home/Library/Application Support/LaunchkeyLunaBridge"
log_dir="$user_home/Library/Logs/LaunchkeyLunaBridge"
agent_dir="$user_home/Library/LaunchAgents"
target_plist="$agent_dir/$label.plist"
installed_binary="$install_dir/launchkey-luna-bridge"
user_uid="$(id -u)"
mkdir -p "$install_dir" "$log_dir" "$agent_dir"
staged_plist="$(mktemp "$agent_dir/.launchkey-luna.XXXXXX")"
trap 'rm -f "$staged_plist"' EXIT

/usr/bin/plutil -create xml1 "$staged_plist"
plist_buddy=/usr/libexec/PlistBuddy
"$plist_buddy" -c "Add :Label string $label" "$staged_plist"
"$plist_buddy" -c "Add :ProgramArguments array" "$staged_plist"
"$plist_buddy" -c "Add :ProgramArguments:0 string $installed_binary" "$staged_plist"
"$plist_buddy" -c "Add :ProgramArguments:1 string --pid-file" "$staged_plist"
"$plist_buddy" -c "Add :ProgramArguments:2 string $install_dir/bridge.pid" "$staged_plist"
"$plist_buddy" -c "Add :RunAtLoad bool true" "$staged_plist"
"$plist_buddy" -c "Add :KeepAlive bool true" "$staged_plist"
"$plist_buddy" -c "Add :ThrottleInterval integer 10" "$staged_plist"
"$plist_buddy" -c "Add :StandardOutPath string $log_dir/bridge.log" "$staged_plist"
"$plist_buddy" -c "Add :StandardErrorPath string $log_dir/bridge-error.log" "$staged_plist"
plutil -lint "$staged_plist"

if [[ "$prepare_only" == false ]]; then
  launchctl bootout "gui/$user_uid/$label" >/dev/null 2>&1 || true
fi
if [[ -f "$target_plist" ]]; then
  cp -p "$target_plist" "$target_plist.backup"
fi
/usr/bin/install -m 755 "$source_binary" "$installed_binary"
/usr/bin/install -m 644 "$staged_plist" "$target_plist"

if [[ "$prepare_only" == true ]]; then
  echo "Prepared installation; login service was not started."
  exit 0
fi

launchctl enable "gui/$user_uid/$label"
launchctl bootstrap "gui/$user_uid" "$target_plist"
launchctl kickstart "gui/$user_uid/$label"
echo "Launchkey LUNA Bridge installed and started."
echo "In LUNA > Settings > Controllers, choose Launchkey LUNA Bridge for both Input and Output, then enable On."
