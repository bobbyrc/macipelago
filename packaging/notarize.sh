#!/usr/bin/env bash
# Usage: packaging/notarize.sh path/to/Pallago.app
# Notarizes a Developer ID build (keychain profile pallago-notary), staples it, and requires Gatekeeper to accept it.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-}"
[ -d "$APP" ] || { echo "notarize: no such app: ${APP:-<missing argument>}" >&2; exit 1; }
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
ZIP="$ROOT/build/Pallago.zip"

ditto -c -k --keepParent "$APP" "$ZIP"
out="$(xcrun notarytool submit "$ZIP" --keychain-profile pallago-notary --wait 2>&1)" || true
echo "$out"
if ! grep -q 'status: Accepted' <<<"$out"; then
  id="$(awk '/^ *id:/{print $2; exit}' <<<"$out")"
  [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile pallago-notary
  echo "notarize: not accepted" >&2
  exit 1
fi
xcrun stapler staple "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"
out="$(spctl -a -t exec -vv "$APP" 2>&1)"; echo "$out"
grep -q 'source=Notarized Developer ID' <<<"$out"
