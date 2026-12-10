#!/usr/bin/env bash
# Wrapper: run the gascity pack's gate of the same name with a PyYAML-capable python3.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PACK="$("$HERE/../pack-dir.sh")"
[ -n "$PACK" ] || { echo "gate wrapper: gascity pack scripts not found under ~/.gc/cache/repos" >&2; exit 1; }
export PATH="$HERE/../bin:$PATH"
exec bash "$PACK/checks/$(basename "$0")" "$@"
