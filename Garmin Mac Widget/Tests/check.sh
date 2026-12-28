#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/garmin-proof.XXXXXX")
echo "$dir"
if grep -E 'TrackBadge|figure.run.circle.fill|Text\("Garmin"\)' Shared/Face.swift Widget/Widget.swift || [[ -e Shared/TrackBadge.png ]]; then
    echo 'Unexpected branding on a widget face.' >&2
    exit 1
fi
case "${1:-}" in
    '') set -- ;;
    --community) set -- -D COMMUNITY ;;
    *) echo "Use check.sh or check.sh --community" >&2; exit 2 ;;
esac
xcrun swiftc -D PROOF "$@" Shared/*.swift Host/*.swift Widget/*.swift Tests/*.swift -o "$dir/Proof"
"$dir/Proof" "$dir"
