#!/usr/bin/env bash
# Builds helper/.dev: an Archipelago checkout with Universal Tracker, and a Python 3.13 venv.
set -euo pipefail

DEV="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.dev"
AP="$DEV/Archipelago"
source "$(dirname "${BASH_SOURCE[0]}")/pins.env"
mkdir -p "$DEV"

if [ ! -d "$AP/.git" ]; then
  git clone --filter=blob:none https://github.com/ArchipelagoMW/Archipelago.git "$AP"
fi
git -C "$AP" checkout --quiet "$AP_COMMIT"

if [ "$(cat "$AP/worlds/tracker/.ut-commit" 2>/dev/null)" != "$UT_COMMIT" ]; then
  tmp="$(mktemp -d)"
  git clone --depth 1 --branch "$UT_TAG" https://github.com/FarisTheAncient/Archipelago.git "$tmp/ut"
  [ "$(git -C "$tmp/ut" rev-parse HEAD)" = "$UT_COMMIT" ] || { echo "Universal Tracker tag $UT_TAG is not $UT_COMMIT" >&2; exit 1; }
  rm -rf "$AP/worlds/tracker"
  cp -R "$tmp/ut/worlds/tracker" "$AP/worlds/tracker"
  echo "$UT_COMMIT" > "$AP/worlds/tracker/.ut-commit"
  rm -rf "$tmp"
fi

mkdir -p "$AP/Players"

[ -x "$DEV/venv/bin/python" ] || uv venv --python "$PYTHON_VERSION" "$DEV/venv"

grep -viE '^(kivy|kivymd|pyshortcuts|pymem)([^A-Za-z0-9_.-]|$)' "$AP/requirements.txt" > "$DEV/requirements.txt"
pins="archipelago=$AP_COMMIT ut=$UT_COMMIT requirements=$(shasum -a 256 "$DEV/requirements.txt" | cut -d' ' -f1)"
if [ "$(cat "$DEV/.requirements-installed" 2>/dev/null)" != "$pins" ]; then
  uv pip install --python "$DEV/venv/bin/python" -r "$DEV/requirements.txt" 'setuptools<81'
  echo "$pins" > "$DEV/.requirements-installed"
fi

if [ ! -f "$AP/host.yaml" ]; then
  (cd "$AP" && SKIP_REQUIREMENTS_UPDATE=1 "$DEV/venv/bin/python" -c "import settings; settings.get_settings()")
fi

echo "Archipelago: $AP"
echo "Python:      $DEV/venv/bin/python"
