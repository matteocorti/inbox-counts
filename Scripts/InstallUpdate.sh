#!/bin/bash
# Arguments are passed directly by Process, never interpolated into shell source.
set -euo pipefail
pid="$1"
destination="$2"
staging="$3"
backup="$staging/Previous.app"
replacement="$staging/Inbox Counts.app"

fail() {
    trap - ERR
    if [ -d "$backup" ]; then
        rm -rf -- "$destination"
        mv -- "$backup" "$destination"
    fi
    /usr/bin/osascript -e 'display alert "Inbox Counts could not finish updating" message "Your previous app has been kept. Try installing the release manually from GitHub."' || true
    /usr/bin/open "$destination" || true
    rm -rf -- "$staging"
    exit 1
}
trap fail ERR

# Give the existing app time to quit; never replace a still-running app.
for ((attempt=0; attempt<60; attempt++)); do
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    /bin/sleep 1
done
if kill -0 "$pid" 2>/dev/null; then
    rm -rf -- "$staging"
    exit 1
fi
[ -d "$replacement" ]
mv -- "$destination" "$backup"
mv -- "$replacement" "$destination"
/usr/bin/open "$destination"
trap - ERR
rm -rf -- "$staging"
