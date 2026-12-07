#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$project_dir/Info.plist")
if [ "$#" -gt 0 ] && [ "$1" != "v$version" ]; then
    echo "Release tag must match Info.plist: v$version" >&2
    exit 1
fi
bash "$project_dir/build.sh"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent \
    "$project_dir/build/Inbox Counts.app" "$project_dir/build/Inbox-Counts.zip"
echo "Upload build/Inbox-Counts.zip to the GitHub release tagged v$version."
