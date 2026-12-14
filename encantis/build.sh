#!/bin/sh
set -e
cd "$(dirname "$0")"
. ./versions
ENCANTIS=${ENCANTIS:-encantis}
WASM2C=${WASM2C:-wasm2c}
have=$($ENCANTIS --version 2>/dev/null | awk '{print $2}')
[ "$have" = "$ENCANTIS_VERSION" ] || { echo "build.sh: needs encantis $ENCANTIS_VERSION (versions), found ${have:-none} at $ENCANTIS" >&2; exit 1; }
have=$($WASM2C --version 2>/dev/null) || true
[ "$have" = "$WABT_VERSION" ] || { echo "build.sh: needs wabt $WABT_VERSION's wasm2c (versions), found ${have:-none} at $WASM2C" >&2; exit 1; }
export WASM2C
mkdir -p c
$ENCANTIS wasm src/core.ents --release -o ../tv/web/core.wasm
$ENCANTIS lib src/core.ents -o c --checks bounds --release
