#!/bin/zsh
# Keep stdout suitable for open "$(tools/picture.sh ...)".
set -eu
cd "${0:A:h}/.."
usage() {
    print -u2 'Usage: tools/picture.sh "Pont Neuf" [hour] [clear|rain]  or  tools/picture.sh x z [hour] [0..1]'
    exit 2
}
(( $# )) || usage
place=$1
shift
number='^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
if [[ $place =~ $number ]]; then
    (( $# )) || usage
    [[ $1 =~ $number ]] || usage
    place="$place $1"
    shift
fi
(( $# <= 2 )) || usage
hour=${1:-14}
rain=${2:-clear}
case $rain in
    clear|dry|sun) rain=0 ;;
    rain|wet) rain=1 ;;
esac
[[ $hour =~ $number && $rain =~ $number ]] || usage
(( hour >= 0 && hour < 24 && rain >= 0 && rain <= 1 )) || usage
app=${PANAME_APP:-$PWD/PANAME.app}
if [[ ! -x $app/Contents/MacOS/Paname || ! -s $app/Contents/Resources/town.plan ]]; then
    print -u2 "Build the district first with zsh build.sh"
    exit 1
fi
mkdir -p .out/pictures
dir=$(mktemp -d "$PWD/.out/pictures/view.XXXXXXXX")
export PANAME_VIEW="$place" PANAME_HOUR="$hour" PANAME_RAIN="$rain"
"$app/Contents/MacOS/Paname" --test "$dir" town picture >&2
if [[ ! -s $dir/view.jpg ]]; then
    print -u2 'The town scenario did not write a picture.'
    exit 1
fi
print -r -- "$dir/view.jpg"
