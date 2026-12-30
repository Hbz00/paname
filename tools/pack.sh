#!/bin/zsh
# usage: pack.sh <recipe.json> <source folder> <out.pack>     builds the packing tool if needed, then packs scans for the game
set -e
r=${1:A}; s=${2:A}; o=${3:A}; cd "${0:A:h}/.."; bd=${PANAME_BUILD:-$PWD/.build}/pack; mkdir -p "$bd"
newest=(tools/pack/*.swift Sources/ScanFormat.swift Sources/ScanMend.swift Sources/Scene.swift Sources/Math.swift(om))
if [[ ! -x "$bd/pack" ]] || [[ -n $(find $newest -newer "$bd/pack") ]]; then swiftc -O -swift-version 5 -module-name Pack -target arm64-apple-macosx14.0 tools/pack/*.swift Sources/ScanFormat.swift Sources/ScanMend.swift Sources/Scene.swift Sources/Math.swift -o "$bd/pack"; fi
exec "$bd/pack" "$r" "$s" "$o"
