#!/usr/bin/env bash
# Quality gate: format, lint and project rules over all tracked and new GDScript files.
set -euo pipefail
cd "$(dirname "$0")/../.."
PY="${GDTOOLKIT_PYTHON:-$HOME/.local/share/pipx/venvs/gdtoolkit/bin/python}"
git ls-files --cached --others --exclude-standard -z '*.gd' | xargs -0 gdformat --check
git ls-files --cached --others --exclude-standard -z '*.gd' | xargs -0 gdlint
"$PY" tools/quality/check_gdscript.py
echo "GATE OK"
