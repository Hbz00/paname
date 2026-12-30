#!/bin/zsh
# From the repository root. Keep even temporary views out of the asset tree.
set -eu
cd "${0:A:h}/../.."
if (( $# < 6 )); then
    print -u2 'usage: zsh tools/fronts/sheets.sh PLAN minX minZ maxX maxZ photos.json [photos.json ...] [options]'
    exit 2
fi
plan=$1
bounds=("$2" "$3" "$4" "$5")
shift 5
out=.out/fronts
PANAME_PLAN=$plan zsh tools/check.sh
.out/check/Settings --fronts "$plan" "${bounds[@]}"
xcrun swiftc -O -module-cache-path .out/mc tools/fronts/Sheet.swift -o "$out/sheet"
python3 tools/fronts/photos.py "$@" --box "${bounds[@]}"
