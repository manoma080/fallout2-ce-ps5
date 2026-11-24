#!/usr/bin/env bash
# Fail if the working tree contains machine-specific or personal data.
#
# Scans tracked files only (not history — see docs/privacy-audit.md) for the
# categories that leaked in the past: local home/workspace paths, Windows user
# paths, LAN addresses, console log captures and personal identifiers.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"

# This audit document and this script quote the patterns they hunt for.
skip='^(docs/privacy-audit\.md|tools/privacy-check\.sh):'

patterns=(
    '\$HOME/\.hermes'
    '\.hermes/workspace'
    '/home/[a-z][a-z0-9_-]*/'
    '/Users/[A-Za-z][A-Za-z0-9_-]*/'
    'C:\\\\Users'
    '\b192\.168\.[0-9]+\.[0-9]+'
    '\b10\.(0|1|2|3|10|20|30)\.[0-9]+\.[0-9]+\b'
    '\bphuong[a-z0-9_]*\b'
    '\bklog(\.txt)?\b'
    'BEGIN [A-Z ]*PRIVATE KEY'
    '\bgh[pousr]_[A-Za-z0-9]{20,}'
    'xox[baprs]-[A-Za-z0-9-]{10,}'
)

status=0
for pattern in "${patterns[@]}"; do
    hits=$(git grep -I -n -E "$pattern" -- . 2>/dev/null | grep -Ev "$skip" || true)
    if [[ -n $hits ]]; then
        printf 'privacy-check: pattern %s matched:\n%s\n' "$pattern" "$hits" >&2
        status=1
    fi
done

if [[ $status -eq 0 ]]; then
    echo 'privacy-check: no machine-specific or personal data in the tracked tree'
fi
exit "$status"
