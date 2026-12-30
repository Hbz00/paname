#!/bin/zsh
# soundpack.sh <folder of recordings> [sounds.pack]: makes the pack out of sounds/recipes
# soundpack.sh table <folder with table.csv and sounds> <folder of recordings, or -> [sounds.pack]: the same, and the finished sounds of the table take the place of what they name. With - only the table goes in.
# soundpack.sh look <recording> [from] [to]: finds single sounds in a long recording. soundpack.sh names: all names of the game
# The recipes and the table are explained in sounds/README.md
set -eu
here=${0:A:h:h}
if (( $# < 1 )) || [[ $1 == table && $# < 3 ]]; then
    sed -n 2,5p $0
    exit 2
fi
mkdir -p $here/.out/mc
tool=$here/.out/soundpack
src=($here/Sources/{Math,Settings,Bank,Synth,SoundPack}.swift $here/tools/soundpack/{Builder,Table,main}.swift)
fresh=1
for f in $src; do [[ $tool -nt $f ]] || fresh=0; done
if (( ! fresh )); then
    nice -n 15 xcrun swiftc -O -j ${PANAME_JOBS:-4} -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path $here/.out/mc $src -o $tool
fi
case $1 in
look | names) exec nice -n 15 $tool "$@" ;;
table) exec nice -n 15 $tool table $2 $here/sounds/recipes $3 ${4:-$here/sounds/sounds.pack} ;;
*) exec nice -n 15 $tool $here/sounds/recipes $1 ${2:-$here/sounds/sounds.pack} ;;
esac
