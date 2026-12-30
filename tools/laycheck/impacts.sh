#!/bin/zsh
# Use the offline fall replay's host buffers, survey tiles and fitted scans.
set -eu
cd "${0:A:h}/../.."
export PANAME_TOWN=1 PANAME_PLAN=${PANAME_PLAN:-plans/sixth-1.plan}
export PANAME_SCANS=${PANAME_SCANS:-scans/scans.pack} PANAME_STRIDES=movement/strides.pack
export PANAME_FALL_SEED=${PANAME_FALL_SEED:-1}
cpu=.out/cpu
for f in $cpu/{App,Closet,Hair,HeadMaps,Pages,Persona,Scene,Town,TownTile}.swift $cpu/game.closet "$PANAME_PLAN" "$PANAME_SCANS"; do
    [[ -f $f ]] || { print -u2 "Missing offline fall fixture $f"; exit 1; }
done
mode=${1:-impacts}
mkdir -p .out/lay
files=()
for f in Sources/*.swift; do
    if [[ -f $cpu/${f:t} ]]; then files+=($cpu/${f:t})
    elif [[ ${f:t} == FallCheck.swift && $mode == rest ]]; then files+=(.out/lay/FallCheck.swift)
    else files+=($f)
    fi
done
case $mode in
    rest)
        python3 tools/laycheck/record.py
        files+=($cpu/Extra.swift)
        ;;
    impacts) files+=(tools/laycheck/Impacts.swift) ;;
    *) exit 2 ;;
esac
# Older host fixtures predate Game's bin plan. Offline falls use the survey's posts.
if ! grep -q 'var bins ' "$cpu/Town.swift"; then
    print 'extension Town { var bins: BinPlan { BinPlan() } }' > .out/lay/OfflineBins.swift
    files+=(.out/lay/OfflineBins.swift)
fi
PANAME_FLAGS="-j 6 -driver-batch-count 15" zsh tools/compile.sh .out/$mode .out/$mode-obj $files
.out/$mode
