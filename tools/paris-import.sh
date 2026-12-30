#!/bin/zsh
# Build the survey converter without the game. All outputs stay in .out unless --out is supplied.
# --area sixth (default) or --area first, plus proof, quick and twice in any order.
# Override the selected survey, first survey, national layers or boundary with
# --data DIR, --first-data DIR, --ign DIR and --outline FILE.
set -e
cd "${0:A:h}/.."
build=$PWD/.out/paris
mkdir -p "$build" .out/mc
src=(Sources/{Flat,PlanFile}.swift tools/import/*.swift tools/paris-import.swift)
for f in $src tools/paris-import.sh; do
    if [[ ! -x $build/paris-import || $f -nt $build/paris-import ]]; then
        lockf -k -t 1200 .out/build.lock xcrun swiftc -O -j 4 -swift-version 5 -parse-as-library \
            -target arm64-apple-macosx14.0 -module-cache-path .out/mc -module-name ParisImport \
            $src -o "$build/paris-import"
        break
    fi
done
args=()
out=$build
name=paris-layout
twice=0
while (( $# )); do
    case "$1" in
        twice) twice=1 ;;
        proof)
            name=paris-layout-proof
            args+=(proof)
            ;;
        --out)
            shift
            out=${1:?Missing output directory}
            ;;
        *) args+=("$1") ;;
    esac
    shift
done
"$build/paris-import" $args --out "$out"
if (( twice )); then
    "$build/paris-import" $args quick --out "$out/second"
    for suffix in plan txt; do
        cmp "$out/$name.$suffix" "$out/second/$name.$suffix"
    done
    echo "PASS  two runs give the same bytes"
    shasum -a 256 "$out/$name.plan"
fi
