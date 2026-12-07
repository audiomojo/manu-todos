#!/bin/sh
# Builds TodoList.app in the project root. Usage: ./build.sh [--run]
set -e
cd "$(dirname "$0")"

swift build -c release
APP=TodoList.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/TodoList" "$APP/Contents/MacOS/TodoList"
cp Info.plist "$APP/Contents/Info.plist"
cp icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Hardened runtime: other programs can't inject code into the app (e.g. with DYLD_INSERT_LIBRARIES).
# A signing failure stops the build instead of shipping an unsigned app.
codesign --force --options runtime --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"

if [ "$1" = "--run" ]; then
    open "$APP"
fi
