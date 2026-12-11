#!/usr/bin/env bash
set -euo pipefail
HELPER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HELPER/.dev/Archipelago"
SKIP_REQUIREMENTS_UPDATE=1 PYTHONPATH="$HELPER:." ../venv/bin/python -m unittest discover -s "$HELPER" -p 'test_*.py' "$@"
