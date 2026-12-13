#!/bin/zsh
# Builds the local-only Mac app. Use the Xcode schemes for signed iCloud builds.
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug Swift build, install
#        ./build.sh --open     install, then restart the app
#        ./build.sh --dmg      install, then write dist/backlog buddy-<version>.dmg
#        ./build.sh --clean    remove all build output and stop (the installed app and your data stay)
#        VERSION=1.2.0 ./build.sh --dmg   the version to stamp (the release workflow passes the tag)
set -euo pipefail
here=${0:A:h}
cd "$here"

name="backlog buddy"
version=${VERSION:-0.1.0}
config=release
[[ " $* " == *" --debug "* ]] && config=debug
scratch="$HOME/Library/Developer/$name/build"

if [[ " $* " == *" --clean "* ]]; then
  rm -rf "$scratch" dist
  echo "cleaned"
  exit 0
fi


echo "swift app ($config)"
# Shipped builds (--dmg) leave out the snapshot and stress runners and sample data; they build in
# their own folder so switching doesn't rebuild everything.
if [[ " $* " == *" --dmg "* ]]; then
  swift_scratch="$scratch/ship"
  test_tools=()
else
  swift_scratch="$scratch"
  test_tools=(-Xswiftc -DTEST_TOOLS)
fi
bin="$swift_scratch/$config/BacklogBuddy"
build_log=$(mktemp)
swift_build() { swift build -c "$config" --product BacklogBuddy --scratch-path "$swift_scratch" "${test_tools[@]}" > "$build_log" 2>&1; }
if ! swift_build; then
  # A Swift compiler that crashes (a signal) on the size optimizer gets one more try with -O.
  if [[ "$config" == release ]] && grep -q "due to signal" "$build_log"; then
    crash=$(grep -E -m3 "error:|While (evaluating|emitting|type-checking|SILGen|running pass)" "$build_log" | tr '\n' ' ')
    echo "the compiler crashed with -Osize; trying -O ($crash)"
    [[ -n "${CI:-}" ]] && echo "::warning title=Swift compiler crashed with -Osize, retried with -O::$crash"
    export BACKLOGBUDDY_SWIFT_OPTIMIZE=-O
    swift_build && build_ok=1
  fi
  if [[ -z "${build_ok:-}" ]]; then
    grep -E "error|warning:" "$build_log" | grep -v "^\[" || tail -20 "$build_log"
    if [[ -n "${CI:-}" ]]; then
      # Annotations show on the run page without signing in; the log doesn't.
      grep -E -m8 "error:|Stack dump|While (evaluating|emitting|type-checking|SILGen|running pass)" "$build_log" | while IFS= read -r line; do echo "::error title=swift build::$line"; done
      tail -150 "$build_log"
    else
      grep -E -A3 "Stack dump|While (evaluating|emitting|type-checking|SILGen|running pass)" "$build_log" | head -40
    fi
    rm -f "$build_log"
    echo "build failed"
    exit 1
  fi
fi
# The Command Line Tools link with Xcode-only search paths; those warnings are harmless.
grep -E "warning:" "$build_log" | grep -v -e "search path '/Library/Developer/CommandLineTools/Developer" || true
rm -f "$build_log"
stale=$(find Sources -name '*.swift' -newer "$bin" | head -1)
[[ -z "$stale" ]] || { echo "build failed: binary is older than $stale"; exit 1; }

# The icon style and look chosen in Settings › Icon, unless APP_ICON and APP_ICON_LOOK name them.
icon_style=${APP_ICON:-$(defaults read com.owlmedia.backlogbuddy appIcon 2>/dev/null || echo columns)}
icon_look=${APP_ICON_LOOK:-$(defaults read com.owlmedia.backlogbuddy appIconLook 2>/dev/null || echo light)}
icon_tool="$scratch/make_icon"
if [[ ! -x "$icon_tool" || tools/make_icon.swift -nt "$icon_tool" || "Sources/$name/AppIconArt.swift" -nt "$icon_tool" ]]; then
  swiftc -parse-as-library -O tools/make_icon.swift "Sources/$name/AppIconArt.swift" -o "$icon_tool"
fi
icon="$scratch/AppIcon-$icon_style-$icon_look.icns"
if [[ ! -f "$icon" || "$icon_tool" -nt "$icon" ]]; then
  iconset="$scratch/AppIcon.iconset"
  rm -rf "$iconset"
  "$icon_tool" "$icon_style" "$iconset" "$icon_look"
  iconutil -c icns "$iconset" -o "$icon"
fi

app="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
# Symbols are only for debugging; nothing looks them up at run time. Dropping them halves the app.
[[ $config == release ]] && /usr/bin/strip "$app/Contents/MacOS/$name"
cp "$icon" "$app/Contents/Resources/AppIcon.icns"
sed -e "s/__VERSION__/$version/" -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" -e "s/__ICON__/$icon_style/" -e "s/__ICON_LOOK__/$icon_look/" Info.plist.in > "$app/Contents/Info.plist"
xattr -cr "$app"
# Ad hoc unless SIGN_IDENTITY names a certificate: fine for this Mac and for sharing a DMG with friends.
codesign --force --sign "${SIGN_IDENTITY:--}" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app ($(du -sh "$app" | cut -f1))"

if [[ " $* " == *" --dmg "* ]]; then
  mkdir -p dist
  stage=$(mktemp -d)
  cp -R "$app" "$stage/"
  ln -s /Applications "$stage/Applications"
  dmg="dist/$name-$version.dmg"
  hdiutil create -quiet -volname "$name" -srcfolder "$stage" -ov -format UDZO "$dmg"
  rm -rf "$stage"
  echo "wrote $dmg ($(du -h "$dmg" | cut -f1))"
fi

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
