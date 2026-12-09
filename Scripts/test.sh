#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$project_dir/build/tests"
/usr/bin/swiftc -swift-version 5 -module-cache-path "$project_dir/build/module-cache/tests" \
    "$project_dir/Sources/Counts.swift" "$project_dir/Sources/Release.swift" \
    "$project_dir/Sources/Settings.swift" "$project_dir/Sources/PopoverLayout.swift" "$project_dir/Tests/TestMain.swift" \
    -o "$project_dir/build/tests/InboxCountsTests"
"$project_dir/build/tests/InboxCountsTests"
python3 "$project_dir/Tests/installer.py"
/usr/bin/osacompile -o "$project_dir/build/tests/Mail.scpt" "$project_dir/Scripts/Mail.applescript"
/usr/bin/osascript "$project_dir/Tests/mail-count.applescript" "$project_dir/build/tests/Mail.scpt"
bash -n "$project_dir/Scripts/InstallUpdate.sh" "$project_dir/Scripts/package-release.sh" "$project_dir/build.sh"
