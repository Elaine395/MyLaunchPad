#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build_dir="${MYLAUNCHPAD_BUILD_DIR:-$project_root/.build}"
app_path="$project_root/dist/MyLaunchPad.app"
iconset="$build_dir/Packaging/AppIcon.iconset"

swift build --package-path "$project_root" --configuration release --scratch-path "$build_dir"
bin_path="$(swift build --package-path "$project_root" --configuration release --scratch-path "$build_dir" --show-bin-path)"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
install -m 755 "$bin_path/MyLaunchPad" "$app_path/Contents/MacOS/MyLaunchPad"
install -m 644 "$project_root/Packaging/Info.plist" "$app_path/Contents/Info.plist"
swift "$project_root/Scripts/make-icon.swift" "$iconset"
/usr/bin/iconutil -c icns "$iconset" -o "$app_path/Contents/Resources/AppIcon.icns"
/usr/bin/plutil -lint "$app_path/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$app_path"
/usr/bin/codesign --verify --strict --verbose=2 "$app_path"
touch "$app_path"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app_path" "$project_root/dist/MyLaunchPad.zip"
printf '\nReady: %s\n' "$app_path"
