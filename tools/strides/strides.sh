#!/bin/zsh
# strides.sh DATASET [--check] [--pictures] [--odd]
set -eu
(( $# )) || { echo 'usage: strides.sh DATASET [--check] [--pictures] [--odd]' >&2; exit 2; }
src=${1:A}; shift; cd "${0:A:h}/../.."
mkdir -p .out/mc
files=(tools/strides/*.swift Sources/ScanFormat.swift Sources/Strides.swift)
for f in $files tools/strides/strides.sh; do
    [[ -x .out/strides && .out/strides -nt $f ]] && continue
    swiftc -O -whole-module-optimization -swift-version 5 -DSTRIDES_TOOL -target arm64-apple-macosx14.0 -module-cache-path .out/mc $files -o .out/strides
    break
done
exec .out/strides "$src" "$@"
