#!/bin/bash
# Rebuilds FogRide from the local main branch with a fresh 7-day free-team
# profile and reinstalls it on an iPhone. Meant to be run by launchd; --force
# skips the "not due yet" and "app is running" checks.
#
# Settings are read from $DIR/config, a shell file that must set TEAM (Xcode
# team ID) and DEVICE (iPhone UDID, see `xcrun devicectl list devices`). It may
# also set REPO and BUNDLE.
set -uo pipefail

DIR="$HOME/Library/Application Support/FogRide-redeploy"
REPO="$HOME/Projects/fogride"
BUNDLE=dev.fogride.FogRide
TEAM=
DEVICE=
# shellcheck source=/dev/null
[[ -f "$DIR/config" ]] && source "$DIR/config"
if [[ -z $TEAM || -z $DEVICE ]]; then
  echo "Set TEAM and DEVICE in $DIR/config" >&2
  exit 1
fi

EVERY=$((3 * 86400))      # renew once the last renewal is this old
WARN=$((2 * 86400))       # notify on failure with less than this left
URGENT=$((1 * 86400))     # reinstall even if the app is running

PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
WORK="$DIR/work"
BACKUP="$DIR/old-profiles"
force=0
[[ "${1:-}" == "--force" ]] && force=1

log() { echo "$(date '+%F %T') $*"; }
read_num() { cat "$DIR/$1" 2>/dev/null || echo 0; }

mkdir "$DIR/lock" 2>/dev/null || { log "another run holds $DIR/lock"; exit 0; }
restore=0
cleanup() {
  # Put the old profile back if no new one replaced it.
  if ((restore)); then mv -n "$BACKUP"/*.mobileprovision "$PROFILES"/ 2>/dev/null; fi
  rmdir "$DIR/lock"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

now=$(date +%s)
expiry=$(read_num expiry)
left=$((expiry - now))

fail() {
  log "FAILED: $*"
  if ((left < WARN)); then
    /usr/bin/osascript -e "display notification \"$* See redeploy.log.\" with title \"FogRide is about to expire\""
  fi
  exit 1
}

if ((!force && now - $(read_num last_success) < EVERY)); then exit 0; fi

procs=$(xcrun devicectl device info processes --device "$DEVICE" --timeout 60 2>&1) ||
  fail "iPhone not reachable."
if ((!force && left > URGENT)) && grep -q '/FogRide.app/FogRide' <<<"$procs"; then
  fail "FogRide is open on the iPhone; close it so it can be updated."
fi

rm -rf "$WORK" "$BACKUP"
mkdir -p "$WORK/src" "$BACKUP"
git -C "$REPO" archive main | tar -x -C "$WORK/src" || fail "Could not export main."

# Xcode reuses a cached profile until it expires, so set ours aside first.
for p in "$PROFILES"/*.mobileprovision; do
  [[ -e $p ]] || continue
  id=$(security cms -D -i "$p" 2>/dev/null | plutil -extract Entitlements.application-identifier raw -o - - 2>/dev/null)
  if [[ $id == "$TEAM.$BUNDLE" ]]; then restore=1; mv "$p" "$BACKUP"/; fi
done

xcodebuild -project "$WORK/src/FogRide.xcodeproj" -scheme FogRide -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath "$WORK/dd" \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" build >"$DIR/build.log" 2>&1 ||
  fail "Build or signing failed (build.log)."
restore=0

APP="$WORK/dd/Build/Products/Debug-iphoneos/FogRide.app"
date_str=$(security cms -D -i "$APP/embedded.mobileprovision" | plutil -extract ExpirationDate raw -o - -)
new_expiry=$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$date_str" +%s) || fail "Cannot read the new expiry."

xcrun devicectl device install app --device "$DEVICE" --timeout 180 "$APP" || fail "Install failed."

echo "$new_expiry" >"$DIR/expiry"
date +%s >"$DIR/last_success"
log "installed $(git -C "$REPO" rev-parse --short main), expires $date_str"
((new_expiry > expiry)) || fail "Installed, but the expiry did not move forward."
