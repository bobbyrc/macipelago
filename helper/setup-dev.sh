#!/usr/bin/env bash
# Builds helper/.dev: an Archipelago checkout with Universal Tracker, and a Python 3.13 venv.
set -euo pipefail

DEV="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.dev"
AP="$DEV/Archipelago"
mkdir -p "$DEV"

if [ ! -d "$AP/.git" ]; then
  git clone --filter=blob:none https://github.com/ArchipelagoMW/Archipelago.git "$AP"
fi
git -C "$AP" checkout --quiet e460ba5

if [ ! -f "$AP/worlds/tracker/TrackerCore.py" ]; then
  tmp="$(mktemp -d)"
  git clone --depth 1 --branch Tracker_v0.3.9 https://github.com/FarisTheAncient/Archipelago.git "$tmp/ut"
  rm -rf "$AP/worlds/tracker"
  cp -R "$tmp/ut/worlds/tracker" "$AP/worlds/tracker"
  rm -rf "$tmp"
fi

mkdir -p "$AP/Players"

[ -x "$DEV/venv/bin/python" ] || uv venv --python 3.13 "$DEV/venv"

if [ ! -f "$DEV/.requirements-installed" ]; then
  grep -viE '^(kivy|kivymd|pyshortcuts|pymem)([^A-Za-z0-9_.-]|$)' "$AP/requirements.txt" > "$DEV/requirements.txt"
  uv pip install --python "$DEV/venv/bin/python" -r "$DEV/requirements.txt" 'setuptools<81'
  touch "$DEV/.requirements-installed"
fi

if [ ! -f "$AP/host.yaml" ]; then
  (cd "$AP" && SKIP_REQUIREMENTS_UPDATE=1 "$DEV/venv/bin/python" -c "import settings; settings.get_settings()")
fi

echo "Archipelago: $AP"
echo "Python:      $DEV/venv/bin/python"
