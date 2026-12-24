#!/bin/bash
# Open the preparation window only. Recording requires a click in the app.
set -eu
cd "$(dirname "$0")"
app="$PWD/build/静默专注.app"
exe="$app/Contents/MacOS/QuietFocus"
if [ ! -x "$exe" ]; then bash ./build.sh; fi
if "$exe" --request-guide; then
    exit 0
else
    result=$?
    if [ "$result" -ne 3 ]; then exit "$result"; fi
fi
exec /usr/bin/open -g "$app" --args --guide
