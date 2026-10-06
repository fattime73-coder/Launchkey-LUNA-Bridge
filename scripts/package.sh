#!/bin/zsh
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
version="${1:-0.1.0}"
if [[ ! "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
  echo "Expected a version such as 0.1.0" >&2
  exit 1
fi
"$project_dir/scripts/build.sh"

dist_dir="$project_dir/dist"
package_name="Launchkey-LUNA-Bridge-v$version-macOS-universal"
mkdir -p "$dist_dir"
staging_dir="$(mktemp -d "$project_dir/.build/package.XXXXXX")"
trap 'rm -rf "$staging_dir"' EXIT
package_dir="$staging_dir/$package_name"
mkdir -p "$package_dir/bin" "$package_dir/scripts"
cp "$project_dir/bin/launchkey-luna-bridge" "$package_dir/bin/"
cp "$project_dir/install.command" "$project_dir/uninstall.command" "$project_dir/README.md" "$package_dir/"
cp "$project_dir/scripts/install.sh" "$project_dir/scripts/uninstall.sh" "$package_dir/scripts/"
ditto -c -k --norsrc --keepParent "$package_dir" "$dist_dir/$package_name.zip"
(cd "$dist_dir" && shasum -a 256 "$package_name.zip" > "$package_name.zip.sha256")
echo "Packaged: $dist_dir/$package_name.zip"
