#!/bin/sh
# Builds and tests TodoList.app, puts the latest copy (and a .zip) in install/,
# installs it to /Applications, and restarts it from there. Usage: ./install.sh
set -e
cd "$(dirname "$0")"

./build.sh
TodoList.app/Contents/MacOS/TodoList --self-test

APP=TodoList.app
rm -rf install
mkdir -p install
ditto "$APP" "install/$APP"
ditto -c -k --keepParent "$APP" install/TodoList.zip

# Only this app, not any process that happens to be called TodoList.
pkill -f 'TodoList\.app/Contents/MacOS/TodoList$' 2>/dev/null && sleep 1 || true
rm -rf "/Applications/$APP"
ditto "$APP" "/Applications/$APP"
open "/Applications/$APP"
echo "Installed /Applications/$APP (copy and zip in install/)"
