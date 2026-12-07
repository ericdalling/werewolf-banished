#!/usr/bin/env bash
set -euo pipefail

device="$(xcrun simctl list devices available --json | jq -r '
  [.devices | to_entries[] | select(.key | contains("SimRuntime.iOS"))
   | .value[] | select(.name | startswith("iPad"))]
  | sort_by(if (.name | startswith("iPad mini")) then 0 else 1 end) | first.udid // empty
')"
if [[ -z "$device" ]]; then
  echo "::notice::No iPad simulator runtime is available for host captures."
  exit 0
fi

xcrun simctl boot "$device" 2>/dev/null || true

bundle=com.ericdalling.werewolfbanished
output="$RUNNER_TEMP/storybook-host-capture"
# Substitute the test app entry point in this checkout after packaging the real app.
cat Tests/HostScreens/Fixture.swift >> Apps/Shared/HostRoom.swift
: > Apps/Shared/WerewolfBanishedApp.swift
xcodebuild -quiet -project WerewolfBanished.xcodeproj -scheme WerewolfController \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$output" CODE_SIGNING_ALLOWED=NO build

xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time 9:41
xcrun simctl install "$device" "$output/Build/Products/Release-iphonesimulator/WerewolfController.app"
container="$(xcrun simctl get_app_container "$device" "$bundle" data)"
marker="$container/Documents/screen-ready"
mkdir -p "$(dirname "$marker")" host-screens
for screen in night dawn; do
  xcrun simctl terminate "$device" "$bundle" 2>/dev/null || true
  rm -f "$marker"
  xcrun simctl launch "$device" "$bundle" "$screen"
  # simctl reports a PID before SwiftUI runs the fixture on a cold simulator.
  for _ in {1..90}; do
    [[ -f "$marker" ]] && break
    sleep 1
  done
  if [[ ! -f "$marker" ]]; then
    echo "::error::Host screenshot fixture did not signal readiness for $screen after 90 polls."
    exit 1
  fi
  if [[ "$(cat "$marker")" != ready ]]; then
    echo "::error::Host screenshot fixture reported failure for $screen."
    cat "$marker"
    exit 1
  fi
  xcrun simctl io "$device" screenshot "host-screens/$screen.png"
done
