#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/garmin-proof.XXXXXX")
echo "$dir"
cp Shared/TrackBadge.png "$dir/TrackBadge.png"
xcrun swiftc -D PROOF Shared/*.swift Host/*.swift Widget/*.swift Tests/*.swift -o "$dir/Proof"
"$dir/Proof" "$dir"
