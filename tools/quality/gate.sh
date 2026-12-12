#!/usr/bin/env bash
# Quality gate: format, lint and project rules over all tracked and new GDScript files.
set -euo pipefail
cd "$(dirname "$0")/../.."
PY="${GDTOOLKIT_PYTHON:-$HOME/.local/share/pipx/venvs/gdtoolkit/bin/python}"
git ls-files --cached --others --exclude-standard -z '*.gd' | {
    scripts=()
    while IFS= read -r -d '' file; do
        if [[ -f "$file" ]]; then
            scripts+=("$file")
        fi
    done
    gdformat --check "${scripts[@]}"
    gdlint "${scripts[@]}"
}
"$PY" tools/quality/check_gdscript.py
echo "GATE OK"
