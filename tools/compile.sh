#!/bin/zsh
# usage: compile.sh <output> <builddir> file.swift ...   (parallel + incremental)
# PANAME_JOBS=3 lets only three compilers run at once.
set -e
out=$1
bd=$2
shift 2
mkdir -p "$bd"
python3 -I - "$bd" "$@" <<'PY'
import json
import os
import sys

bd = sys.argv[1]
files = {"": {"swift-dependencies": bd + "/master.swiftdeps"}}
for source in sys.argv[2:]:
    base = bd + "/" + os.path.basename(source)[:-6]
    files[source] = {"object": base + ".o", "swift-dependencies": base + ".swiftdeps", "dependencies": base + ".d"}
data = json.dumps(files)
path = bd + "/map.json"
if not os.path.exists(path) or open(path).read() != data:
    with open(path, "w") as output:
        output.write(data)
PY
xcrun swiftc -module-cache-path "$bd/mc" -O -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 \
    -module-name Paname -enable-batch-mode -incremental -j ${PANAME_JOBS:-10} -output-file-map "$bd/map.json" \
    ${=PANAME_FLAGS} "$@" -o "$out"
