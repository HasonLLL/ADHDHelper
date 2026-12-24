#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=${1:-build}
app="$PWD/$out/静默专注.app"
mkdir -p "$app/Contents/MacOS"
plutil -lint Info.plist
cp Info.plist "$app/Contents/Info.plist"
clang -std=c11 -Wall -Werror tests.c -o "$out/testRules"
"$out/testRules"
clang -std=c11 -Wall -Werror focus_tests.c -o "$out/testFocus"
"$out/testFocus"
clang -O2 -Wall -Werror -fobjc-arc -fblocks -framework Foundation GoalTests.m Goal.m -o "$out/testGoal"
"$out/testGoal"
clang -O2 -Wall -Werror -fobjc-arc -fblocks -framework AppKit -framework ApplicationServices \
 -framework AVFoundation -framework Vision -framework CoreMedia -framework CoreVideo \
 -framework QuartzCore Main.m Camera.m Praise.m Guide.m Trial.m History.m Goal.m -o "$app/Contents/MacOS/QuietFocus"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/QuietFocus" --self-test
