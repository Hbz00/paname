#!/bin/zsh
# Build just the plan code. A failed compile must never run yesterday's tests.
set -e
cd "${0:A:h}/.."
out=$PWD/.out/plan
mkdir -p "$out"
src=(Sources/{Flat,PlanTest,PlanFile,TestTown,PlotHouse,Loader,TownGraph,TownEdge,Math,TownLay}.swift
    tools/laycheck/rim.swift tools/plan/main.swift)
for file in $src "$0"; do
    if [[ ! -x $out/plan || $file -nt $out/plan ]]; then
        lockf -k -t 120 "$out/build.lock" xcrun swiftc -j ${PANAME_JOBS:-6} -O -swift-version 5 -target arm64-apple-macosx14.0 \
            -module-cache-path "$PWD/.out/mc" -module-name Plan $src -o "$out/plan"
        break
    fi
done
exec "$out/plan" "$@"
