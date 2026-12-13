#!/bin/zsh
# Opens the installed app on a fresh sample store in /tmp, saves a light and a
# dark PNG of every page to /tmp/backlog buddy-shots, then quits.
set -euo pipefail
name="backlog buddy"
store_dir=/tmp/$name-snap
shots=/tmp/$name-shots

rm -rf "$store_dir" "$shots"

APP_STORE="$store_dir/store.sqlite" APP_SEED=1 APP_SNAPSHOT="$shots" \
  "$HOME/Applications/$name.app/Contents/MacOS/$name"
