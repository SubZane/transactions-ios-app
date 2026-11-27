#!/bin/bash
# Claude Code Stop hook: when the app's files changed since the last run, build the Transactions scheme once and
# install + launch it on every booted iOS simulator. Runs in the background (async); exit code 2 wakes Claude with
# the build errors. Nothing happens when no simulator is booted or nothing changed.
set -u

repo="$(cd "$(dirname "$0")/../.." && pwd)"
project="$repo/Transactions/Transactions.xcodeproj"
derived="$repo/.build/SimulatorRun"
marker="$repo/.build/simulator-run.marker"
lock="$repo/.build/simulator-run.lock"
log="$repo/.build/simulator-run.log"
bundle_id="com.lee-norman.transactions"
mkdir -p "$repo/.build"

# One run at a time; a run that starts while another builds is skipped (the next Stop picks up its changes).
mkdir "$lock" 2>/dev/null || exit 0
trap 'rmdir "$lock"' EXIT

# Only when app sources, assets, the project or plist/entitlements changed since the last successful run.
changed="$(find "$repo/Transactions/Transactions" "$project/project.xcproj" "$repo/Transactions/Info.plist" \
    "$repo/Transactions/Transactions.entitlements" -type f -newer "$marker" -print -quit 2>/dev/null)"
if [ -f "$marker" ] && [ -z "$changed" ]; then exit 0; fi

booted="$(xcrun simctl list devices booted -j | /usr/bin/jq -r '.devices[][] | select(.state=="Booted") | .udid')"
[ -z "$booted" ] && exit 0

# Marked before building, so edits made during the build trigger the next run.
touch "$marker.pending"

if ! xcodebuild build -project "$project" -scheme Transactions -configuration Debug \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath "$derived" -quiet >"$log" 2>&1; then
    echo "Simulatorbygget misslyckades (Transactions):" >&2
    grep -E "error:" "$log" | sort -u | head -20 >&2
    echo "Hela loggen: $log" >&2
    rm -f "$marker.pending"
    exit 2
fi

app="$derived/Build/Products/Debug-iphonesimulator/Transactions.app"
for udid in $booted; do
    xcrun simctl terminate "$udid" "$bundle_id" >/dev/null 2>&1
    xcrun simctl install "$udid" "$app" >>"$log" 2>&1 && xcrun simctl launch "$udid" "$bundle_id" >>"$log" 2>&1
done

mv "$marker.pending" "$marker"
exit 0
