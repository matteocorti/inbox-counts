#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")" && pwd)"
destination="${1:-$project_dir/build}"
app="$destination/Inbox Counts.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$project_dir/build"
cp "$project_dir/Info.plist" "$app/Contents/Info.plist"
cp "$project_dir/Scripts/InstallUpdate.sh" "$app/Contents/Resources/InstallUpdate.sh"

/usr/bin/swift -module-cache-path "$project_dir/build/module-cache/icon" \
    "$project_dir/Scripts/make-icon.swift" "$project_dir/build/AppIcon.iconset" \
    "$app/Contents/Resources/AppIcon.icns"

for script in Mail Outlook; do
    /usr/bin/osacompile -o "$app/Contents/Resources/$script.scpt" "$project_dir/Scripts/$script.applescript"
done

for arch in arm64 x86_64; do
    /usr/bin/swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
        -module-cache-path "$project_dir/build/module-cache/$arch" \
        "$project_dir"/Sources/*.swift -o "$project_dir/build/InboxCounts-$arch"
done

/usr/bin/lipo -create "$project_dir/build/InboxCounts-arm64" "$project_dir/build/InboxCounts-x86_64" \
    -output "$app/Contents/MacOS/InboxCounts"
/usr/bin/codesign --force --sign - "$app"
