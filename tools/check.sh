#!/bin/zsh
# No app bundle, window, sound device, Metal compiler or downloaded data.
# PANAME_JOBS=3 is the gentle way: one check after the other, with three compilers at most.
set -eu
unsetopt BG_NICE
cd "${0:A:h}/.."
out=$PWD/.out/check
mkdir -p "$out" .out/mc
survey=()
for candidate in "${PANAME_PLAN:-}" plans/sixth-1.plan; do
    if [[ -n $candidate && ( -f $candidate || $candidate == "${PANAME_PLAN:-}" ) ]]; then
        survey=("$candidate")
        break
    fi
done
unset PANAME_FLAGS PANAME_TOWN PANAME_PLAN PICS
export PANAME_SCANS=off
typeset -a jobsList labels
failed=0

start() {
    local label=$1
    shift
    "$@" > "$out/$label.log" 2>&1 &
    jobsList+=($!)
    labels+=("$label")
    [[ -n ${PANAME_JOBS:-} ]] || return 0
    while kill -0 $jobsList[-1] 2>/dev/null; do sleep 0.3; done
}

report() {
    local label=$1
    if wait "$2"; then
        print "PASS  $label"
    else
        print -u2 "FAIL  $label  (.out/check/$label.log)"
        grep -m 10 -E '(^FAIL|error:|shops.txt:|^--- )' "$out/$label.log" >&2 || tail -6 "$out/$label.log" >&2
        failed=1
    fi
}

formatCheck() {
    # Compare formatted copies. Lint alone also flags comments the formatter leaves intact.
    local copy="$out/format"
    mkdir -p "$copy" || return 1
    # each file keeps its folder: several are called main.swift
    local -a files=(Sources/*.swift tools/fronts/*.swift tools/sound/*.swift tools/soundpack/*.swift) together
    [[ -n ${PANAME_JOBS:-} ]] || together=(--parallel)
    local file errors=0
    for file in $files; do
        mkdir -p "$copy/${file:h}" && cp "$file" "$copy/$file" || return 1
    done
    xcrun swift-format format $together --in-place --configuration .swift-format "$copy"/${^files} || return 1
    for file in $files; do
        diff -u "$file" "$copy/$file" || errors=1
    done
    return $errors
}

shopCheck() {
    xcrun swiftc -parse-as-library -D CHECK_SHOPS -module-cache-path .out/mc Sources/ShopWords.swift -o "$out/shops" &&
        "$out/shops" content/shops.txt
}

soundCheck() {
    # The mixer has a timing limit. Optimise only this small standalone runner.
    xcrun swiftc -O -j ${PANAME_JOBS:-4} -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path .out/mc \
        Sources/{Math,Settings,Bank,Synth,SoundPack,EngineLevels,Music,SceneCity,SoundLab,SoundTest}.swift tools/soundpack/{Builder,Table}.swift \
        tools/sound/*.swift -o "$out/audio" &&
        "$out/audio" "$out/sound" &&
        { [[ ! -s sounds/sounds.pack ]] || "$out/audio" "$out/sound" file:sounds/sounds.pack; }
}

# Type-check and link settings once. Deal the largest files across workers to balance the batches.
typesCheck() {
    local -a bySize=(Sources/*.swift(OL)) files
    local i j
    for ((i=1; i<=8; i++)); do
        for ((j=i; j<=${#bySize}; j+=8)); do
            files+=("$bySize[j]")
        done
    done
    PANAME_FLAGS="-Onone -D FRONT_CHECK -driver-batch-count 8" zsh tools/compile.sh "$out/Settings" "$out/debug" $files tools/fronts/FrontCheck.swift
}

if [[ ${1:-} == --fronts-only ]]; then
    typesCheck && "$out/Settings" --fronts "${survey[@]}"
    exit
fi

start types typesCheck
start sound soundCheck
start plan zsh tools/plan.sh
start format formatCheck
start shops shopCheck
report types "$jobsList[1]"
if (( failed )); then
    print -u2 'SKIP  settings  (type check or link failed)'
else
    start fronts "$out/Settings" --fronts "${survey[@]}"
    start settings "$out/Settings" --test "$out/settings-test" settings
fi
for ((i=2; i<=${#labels}; i++)); do
    report "$labels[i]" "$jobsList[i]"
done
exit $failed
