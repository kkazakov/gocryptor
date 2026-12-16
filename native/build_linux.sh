#!/usr/bin/env bash
# Builds the same Go core for the host so flutter tests can exercise real gocryptfs vaults.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/native/build/linux-x64"
mkdir -p "$OUT"
(cd "$ROOT/native/gocryptfs" && CGO_ENABLED=1 go build -tags without_openssl -buildmode=c-shared -o "$OUT/libgocryptfs_core.so" .)
echo "Built $OUT/libgocryptfs_core.so"
