#!/bin/zsh
# Use a booted, dedicated test simulator. APP_SCREEN loads an in-memory board.
set -euo pipefail
cd "${0:A:h}/.."
device=${1:?Pass the UDID of a booted test iPhone simulator}
out=$(mktemp -d /tmp/BacklogBuddy-iPhone.XXXXXX)
derived="$out/DerivedData"
xcodebuild -project "backlog buddy.xcodeproj" -scheme "backlog buddy iPhone" -configuration Debug \
    -destination "id=$device" -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO build >"$out/build.log"
xcrun simctl install "$device" "$derived/Build/Products/Debug-iphonesimulator/backlog buddy.app"
initial=$(xcrun simctl ui "$device" appearance | tr '[:upper:]' '[:lower:]')
trap 'xcrun simctl ui "$device" appearance "$initial"' EXIT
for mode in light dark; do
    xcrun simctl ui "$device" appearance "$mode"
    for screen in Home Overdue NewTask Board Overview List Modules Labels Archive Task Project Settings; do
        SIMCTL_CHILD_APP_SCREEN="$screen" xcrun simctl launch --terminate-running-process "$device" com.owlmedia.backlogbuddy
        # Allow cold launches and sheet animations to settle on busy simulators.
        sleep 5
        xcrun simctl io "$device" screenshot "$out/$screen-$mode.png"
    done
done
echo "Screenshots saved in $out"
